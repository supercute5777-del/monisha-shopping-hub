alter table public.shop_payouts add column if not exists admin_paid_amount numeric(12,2),add column if not exists shop_received_amount numeric(12,2),add column if not exists shop_received_method text,add column if not exists shop_received_reference text,add column if not exists shop_receipt_status text not null default 'awaiting_admin_payment',add column if not exists shop_dispute_note text,add column if not exists shop_dispute_resolved_at timestamptz,add column if not exists shop_dispute_resolved_by uuid references public.profiles(id),add column if not exists shop_dispute_resolution text;
do $$ begin
 if not exists(select 1 from pg_constraint where conname='shop_payouts_receipt_status_valid') then alter table public.shop_payouts add constraint shop_payouts_receipt_status_valid check(shop_receipt_status in ('awaiting_admin_payment','awaiting_shop_confirmation','confirmed','disputed','resolved')); end if;
 if not exists(select 1 from pg_constraint where conname='shop_payouts_admin_paid_amount_nonnegative') then alter table public.shop_payouts add constraint shop_payouts_admin_paid_amount_nonnegative check(admin_paid_amount is null or admin_paid_amount>=0); end if;
 if not exists(select 1 from pg_constraint where conname='shop_payouts_shop_received_amount_nonnegative') then alter table public.shop_payouts add constraint shop_payouts_shop_received_amount_nonnegative check(shop_received_amount is null or shop_received_amount>=0); end if;
 if not exists(select 1 from pg_constraint where conname='shop_payouts_shop_received_method_valid') then alter table public.shop_payouts add constraint shop_payouts_shop_received_method_valid check(shop_received_method is null or shop_received_method in ('cash','upi','bank_transfer')); end if;
end $$;
update public.shop_payouts set admin_paid_amount=coalesce(admin_paid_amount,amount),shop_receipt_status=case when shop_confirmed_at is not null then 'confirmed' when payout_status='paid' then 'awaiting_shop_confirmation' else 'awaiting_admin_payment' end where admin_paid_amount is null or shop_receipt_status='awaiting_admin_payment';
CREATE OR REPLACE FUNCTION public.admin_mark_shop_payout_paid(p_payout_id uuid, p_payment_method text, p_payment_reference text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_payout public.shop_payouts%rowtype; v_ledger public.cod_ledger%rowtype;
begin
 if auth.uid() is null or not public.is_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 if p_payment_method not in ('cash','upi','bank_transfer') then raise exception 'Invalid payment method' using errcode='22023'; end if;
 if p_payment_method<>'cash' and nullif(btrim(coalesce(p_payment_reference,'')),'') is null then raise exception 'UPI/Bank reference is required' using errcode='22023'; end if;
 select * into v_payout from public.shop_payouts where id=p_payout_id for update;
 if not found then raise exception 'Shop payout not found' using errcode='P0002'; end if;
 if v_payout.payout_status='paid' then return jsonb_build_object('success',true,'already_paid',true,'receipt_status',v_payout.shop_receipt_status); end if;
 if v_payout.payout_status<>'pending' then raise exception 'Only pending payout can be paid' using errcode='22023'; end if;
 select * into v_ledger from public.cod_ledger where id=v_payout.cod_ledger_id and order_id=v_payout.order_id;
 if not found or v_ledger.verification_status<>'verified' or v_ledger.amount_collected<v_ledger.amount_due or v_ledger.amount_remitted<v_ledger.amount_due then
  raise exception 'Full COD must be verified before shop payout' using errcode='22023';
 end if;
 if v_ledger.collector_type='partner' then
  if v_ledger.admin_received_at is null or v_ledger.admin_received_amount<>v_ledger.amount_due then
   raise exception 'Admin must confirm actual Partner remittance before shop payout' using errcode='22023';
  end if;
 elsif v_ledger.collector_type='shop' then
  if v_ledger.verified_by is null then raise exception 'Admin must confirm shop self-delivery COD first' using errcode='22023'; end if;
 else
  raise exception 'COD collector type is missing; Admin review required' using errcode='22023';
 end if;
 if v_payout.amount is null or v_payout.amount<=0 then raise exception 'Calculated shop due invalid' using errcode='22023'; end if;
 update public.shop_payouts set payout_status='paid',payment_method=p_payment_method,
  payment_reference=coalesce(nullif(btrim(p_payment_reference),''),case when p_payment_method='cash' then 'Cash handover recorded by Admin' end),
  paid_by=auth.uid(),paid_at=now(),admin_paid_amount=amount,shop_receipt_status='awaiting_shop_confirmation',
  shop_received_amount=null,shop_received_method=null,shop_received_reference=null,shop_confirmed_at=null,
  shop_confirmed_by=null,shop_dispute_note=null,shop_dispute_resolved_at=null,shop_dispute_resolved_by=null,
  shop_dispute_resolution=null where id=p_payout_id;
 return jsonb_build_object('success',true,'payout_id',p_payout_id,'amount_paid',v_payout.amount,'receipt_status','awaiting_shop_confirmation');
end;
$function$


CREATE OR REPLACE FUNCTION public.admin_get_shop_payouts()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_rows jsonb;
begin
 if not public.is_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 update public.orders o set payment_status='paid' from public.cod_ledger cl
 where cl.order_id=o.id and o.order_status='delivered' and o.payment_method='cod' and cl.verification_status='verified'
  and coalesce(cl.amount_collected,0)>=coalesce(cl.amount_due,0) and coalesce(cl.amount_remitted,0)>=coalesce(cl.amount_due,0)
  and o.payment_status is distinct from 'paid';
 insert into public.shop_payouts(shop_id,order_id,cod_ledger_id,admin_received_amount,amount,product_sales,platform_margin)
 select o.shop_id,o.id,cl.id,cl.amount_remitted,sum(oi.quantity*oi.unit_cost_snapshot),sum(oi.quantity*oi.unit_price),
  sum(oi.quantity*(oi.unit_price-oi.unit_cost_snapshot))
 from public.orders o join public.order_items oi on oi.order_id=o.id join public.cod_ledger cl on cl.order_id=o.id
 where o.order_status='delivered' and o.payment_method='cod' and o.payment_status='paid' and o.shop_id is not null
  and cl.verification_status='verified' and coalesce(cl.amount_collected,0)>=coalesce(cl.amount_due,0)
  and coalesce(cl.amount_remitted,0)>=coalesce(cl.amount_due,0)
 group by o.id,o.shop_id,cl.id,cl.amount_remitted having count(*)=count(oi.unit_cost_snapshot)
 on conflict(order_id) do nothing;
 select coalesce(jsonb_agg(jsonb_build_object(
  'id',sp.id,'shop_id',sp.shop_id,'shop_name',s.shop_name,'owner_name',p.full_name,'owner_phone',coalesce(p.phone,s.phone),
  'order_id',sp.order_id,'amount',sp.amount,'product_sales',sp.product_sales,'platform_margin',sp.platform_margin,
  'payout_status',sp.payout_status,'payment_method',sp.payment_method,'payment_reference',sp.payment_reference,
  'cod_ledger_id',sp.cod_ledger_id,'admin_received_amount',sp.admin_received_amount,'admin_paid_amount',sp.admin_paid_amount,
  'paid_by',sp.paid_by,'paid_at',sp.paid_at,'created_at',sp.created_at,'shop_confirmed_at',sp.shop_confirmed_at,
  'shop_confirmed_by',sp.shop_confirmed_by,'shop_received_amount',sp.shop_received_amount,
  'shop_received_method',sp.shop_received_method,'shop_received_reference',sp.shop_received_reference,
  'shop_receipt_status',sp.shop_receipt_status,'shop_dispute_note',sp.shop_dispute_note,
  'shop_dispute_resolution',sp.shop_dispute_resolution,'shop_dispute_resolved_at',sp.shop_dispute_resolved_at
 ) order by case sp.payout_status when 'pending' then 0 else 1 end,sp.created_at desc),'[]'::jsonb)
 into v_rows from public.shop_payouts sp join public.shops s on s.id=sp.shop_id left join public.profiles p on p.id=s.owner_id;
 return v_rows;
end;
$function$


CREATE OR REPLACE FUNCTION public.admin_get_finance_summary()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_received numeric(14,2); v_partner_paid numeric(14,2); v_shop_paid numeric(14,2);
 v_partner_pending numeric(14,2); v_shop_pending numeric(14,2); v_shop_unconfirmed numeric(14,2);
 v_shop_disputed numeric(14,2); v_shop_confirmed numeric(14,2);
begin
 if not public.is_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 select coalesce(sum(amount_remitted),0) into v_received from public.cod_ledger where verification_status='verified';
 select coalesce(sum(amount),0) into v_partner_paid from public.partner_payouts where payout_status='paid';
 select coalesce(sum(amount),0) into v_shop_paid from public.shop_payouts where payout_status='paid';
 select coalesce(sum(amount),0) into v_partner_pending from public.partner_payouts where payout_status in ('pending','approved');
 select coalesce(sum(amount),0) into v_shop_pending from public.shop_payouts where payout_status='pending';
 select coalesce(sum(amount),0) into v_shop_unconfirmed from public.shop_payouts where payout_status='paid' and shop_receipt_status='awaiting_shop_confirmation';
 select coalesce(sum(amount),0) into v_shop_disputed from public.shop_payouts where shop_receipt_status='disputed';
 select coalesce(sum(amount),0) into v_shop_confirmed from public.shop_payouts where shop_receipt_status in ('confirmed','resolved');
 return jsonb_build_object('verified_cod_received_all_time',v_received,'partner_paid_all_time',v_partner_paid,
  'shop_paid_all_time',v_shop_paid,'partner_pending_all_time',v_partner_pending,'shop_pending_all_time',v_shop_pending,
  'admin_cash_on_hand_estimate',v_received-v_partner_paid-v_shop_paid,'total_unpaid_partner_liability',v_partner_pending,
  'total_unpaid_shop_liability',v_shop_pending,'shop_receipt_unconfirmed_all_time',v_shop_unconfirmed,
  'shop_receipt_disputed_all_time',v_shop_disputed,'shop_receipt_confirmed_all_time',v_shop_confirmed);
end;
$function$

revoke execute on function public.admin_mark_shop_payout_paid(uuid,text,text) from public,anon; grant execute on function public.admin_mark_shop_payout_paid(uuid,text,text) to authenticated;
revoke execute on function public.admin_get_shop_payouts() from public,anon; grant execute on function public.admin_get_shop_payouts() to authenticated;
revoke execute on function public.admin_get_finance_summary() from public,anon; grant execute on function public.admin_get_finance_summary() to authenticated;