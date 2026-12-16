alter table public.shop_legacy_payouts add column if not exists admin_paid_amount numeric(12,2),add column if not exists shop_received_amount numeric(12,2),add column if not exists shop_received_method text,add column if not exists shop_received_reference text,add column if not exists shop_receipt_status text not null default 'awaiting_admin_payment',add column if not exists shop_dispute_note text,add column if not exists shop_dispute_resolved_at timestamptz,add column if not exists shop_dispute_resolved_by uuid references public.profiles(id),add column if not exists shop_dispute_resolution text;
update public.shop_legacy_payouts set admin_paid_amount=coalesce(admin_paid_amount,amount),shop_receipt_status=case when shop_confirmed_at is not null then 'confirmed' when payout_status='paid' then 'awaiting_shop_confirmation' else 'awaiting_admin_payment' end where admin_paid_amount is null or shop_receipt_status='awaiting_admin_payment';
drop function if exists public.manager_confirm_shop_payout_received(uuid);
CREATE OR REPLACE FUNCTION public.manager_confirm_shop_payout_received(p_payout_id uuid, p_received_amount numeric, p_received_method text, p_received_reference text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_shop_id uuid; v_payout public.shop_payouts%rowtype; v_legacy public.shop_legacy_payouts%rowtype;
 v_ref text:=nullif(btrim(coalesce(p_received_reference,'')),''); v_match boolean; v_status text; v_is_legacy boolean:=false;
 v_expected numeric;
begin
 if auth.uid() is null then raise exception 'Authentication required' using errcode='42501'; end if;
 select s.id into v_shop_id from public.shops s join public.profiles p on p.id=s.owner_id
 where s.owner_id=auth.uid() and s.approval_status='approved' and p.app_role='shop_manager' and p.account_status='active' limit 1;
 if v_shop_id is null then raise exception 'Approved active shop manager access required' using errcode='42501'; end if;
 if p_received_amount is null or p_received_amount<0 then raise exception 'Enter actual amount received' using errcode='22023'; end if;
 if p_received_method not in ('cash','upi','bank_transfer') then raise exception 'Select actual receipt method' using errcode='22023'; end if;
 if p_received_method<>'cash' and v_ref is null then raise exception 'UPI/Bank reference is required' using errcode='22023'; end if;

 select * into v_payout from public.shop_payouts where id=p_payout_id and shop_id=v_shop_id for update;
 if found then
  if v_payout.payout_status<>'paid' then raise exception 'Admin has not marked this payout paid' using errcode='22023'; end if;
  if v_payout.shop_receipt_status in ('confirmed','resolved') then return jsonb_build_object('success',true,'already_recorded',true,'receipt_status',v_payout.shop_receipt_status); end if;
  if v_payout.shop_receipt_status='disputed' then raise exception 'Receipt is disputed; contact Admin' using errcode='22023'; end if;
  v_expected:=coalesce(v_payout.admin_paid_amount,v_payout.amount);
  v_match:=p_received_amount=v_expected and p_received_amount=v_payout.amount and p_received_method=v_payout.payment_method;
  v_status:=case when v_match then 'confirmed' else 'disputed' end;
  update public.shop_payouts set shop_received_amount=p_received_amount,shop_received_method=p_received_method,
   shop_received_reference=v_ref,shop_confirmed_at=now(),shop_confirmed_by=auth.uid(),shop_receipt_status=v_status,
   shop_dispute_note=case when v_match then null else 'Admin paid ₹'||v_expected::text||' via '||
    coalesce(v_payout.payment_method,'unknown')||'; Manager reports ₹'||p_received_amount::text||' via '||
    p_received_method||'; shop due ₹'||v_payout.amount::text end
  where id=p_payout_id;
  return jsonb_build_object('success',true,'receipt_status',v_status,'admin_paid_amount',v_expected,'shop_received_amount',p_received_amount,'amounts_match',v_match);
 end if;

 select * into v_legacy from public.shop_legacy_payouts where id=p_payout_id and shop_id=v_shop_id for update;
 if not found then raise exception 'Payout record not found for your shop' using errcode='P0002'; end if;
 v_is_legacy:=true;
 if v_legacy.payout_status<>'paid' then raise exception 'Admin has not marked this legacy payout paid' using errcode='22023'; end if;
 if v_legacy.shop_receipt_status in ('confirmed','resolved') then return jsonb_build_object('success',true,'already_recorded',true,'receipt_status',v_legacy.shop_receipt_status); end if;
 if v_legacy.shop_receipt_status='disputed' then raise exception 'Receipt is disputed; contact Admin' using errcode='22023'; end if;
 v_expected:=coalesce(v_legacy.admin_paid_amount,v_legacy.amount);
 v_match:=p_received_amount=v_expected and p_received_amount=v_legacy.amount and p_received_method=v_legacy.payment_method;
 v_status:=case when v_match then 'confirmed' else 'disputed' end;
 update public.shop_legacy_payouts set shop_received_amount=p_received_amount,shop_received_method=p_received_method,
  shop_received_reference=v_ref,shop_confirmed_at=now(),shop_confirmed_by=auth.uid(),shop_receipt_status=v_status,
  shop_dispute_note=case when v_match then null else 'Admin paid ₹'||v_expected::text||' via '||
   coalesce(v_legacy.payment_method,'unknown')||'; Manager reports ₹'||p_received_amount::text||' via '||
   p_received_method||'; shop due ₹'||v_legacy.amount::text end
 where id=p_payout_id;
 return jsonb_build_object('success',true,'receipt_status',v_status,'admin_paid_amount',v_expected,'shop_received_amount',p_received_amount,'amounts_match',v_match);
end;
$function$


CREATE OR REPLACE FUNCTION public.manager_get_shop_payouts()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_shop_id uuid; v_rows jsonb;
begin
 select s.id into v_shop_id from public.shops s join public.profiles p on p.id=s.owner_id
 where s.owner_id=auth.uid() and s.approval_status='approved' and p.app_role='shop_manager' and p.account_status='active' limit 1;
 if v_shop_id is null then raise exception 'Approved active shop manager access required' using errcode='42501'; end if;
 select coalesce(jsonb_agg(x.item order by x.created_at desc),'[]'::jsonb) into v_rows
 from (
  select jsonb_build_object('id',sp.id,'order_id',sp.order_id,'amount',sp.amount,'product_sales',sp.product_sales,
   'platform_margin',sp.platform_margin,'payout_status',sp.payout_status,'payment_method',sp.payment_method,
   'payment_reference',sp.payment_reference,'admin_paid_amount',sp.admin_paid_amount,'paid_at',sp.paid_at,
   'shop_confirmed_at',sp.shop_confirmed_at,'shop_received_amount',sp.shop_received_amount,
   'shop_received_method',sp.shop_received_method,'shop_received_reference',sp.shop_received_reference,
   'shop_receipt_status',sp.shop_receipt_status,'shop_dispute_note',sp.shop_dispute_note,
   'shop_dispute_resolution',sp.shop_dispute_resolution,'shop_dispute_resolved_at',sp.shop_dispute_resolved_at,
   'record_type','standard','reason',null) item,sp.created_at from public.shop_payouts sp where sp.shop_id=v_shop_id
  union all
  select jsonb_build_object('id',lp.id,'order_id',lp.order_id,'amount',lp.amount,'product_sales',null,'platform_margin',null,
   'payout_status',lp.payout_status,'payment_method',lp.payment_method,'payment_reference',lp.payment_reference,
   'admin_paid_amount',lp.admin_paid_amount,'paid_at',lp.paid_at,'shop_confirmed_at',lp.shop_confirmed_at,
   'shop_received_amount',lp.shop_received_amount,'shop_received_method',lp.shop_received_method,
   'shop_received_reference',lp.shop_received_reference,'shop_receipt_status',lp.shop_receipt_status,
   'shop_dispute_note',lp.shop_dispute_note,'shop_dispute_resolution',lp.shop_dispute_resolution,
   'shop_dispute_resolved_at',lp.shop_dispute_resolved_at,'record_type','manual_legacy','reason',lp.reason) item,lp.created_at
  from public.shop_legacy_payouts lp where lp.shop_id=v_shop_id
 ) x;
 return v_rows;
end;
$function$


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


CREATE OR REPLACE FUNCTION public.admin_resolve_shop_payout_dispute(p_payout_id uuid, p_resolution text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_resolution text:=nullif(btrim(coalesce(p_resolution,'')),'');
begin
 if auth.uid() is null or not public.is_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 if v_resolution is null or length(v_resolution)<8 then raise exception 'Write a clear resolution note' using errcode='22023'; end if;
 update public.shop_payouts set shop_receipt_status='resolved',shop_dispute_resolution=v_resolution,
  shop_dispute_resolved_at=now(),shop_dispute_resolved_by=auth.uid()
 where id=p_payout_id and shop_receipt_status='disputed';
 if not found then raise exception 'Disputed payout not found' using errcode='P0002'; end if;
 return jsonb_build_object('success',true,'receipt_status','resolved');
end;
$function$

revoke execute on function public.manager_confirm_shop_payout_received(uuid,numeric,text,text) from public,anon; grant execute on function public.manager_confirm_shop_payout_received(uuid,numeric,text,text) to authenticated;
revoke execute on function public.manager_get_shop_payouts() from public,anon; grant execute on function public.manager_get_shop_payouts() to authenticated;
revoke execute on function public.admin_mark_shop_payout_paid(uuid,text,text) from public,anon; grant execute on function public.admin_mark_shop_payout_paid(uuid,text,text) to authenticated;
revoke execute on function public.admin_resolve_shop_payout_dispute(uuid,text) from public,anon; grant execute on function public.admin_resolve_shop_payout_dispute(uuid,text) to authenticated;