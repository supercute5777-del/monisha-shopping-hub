alter table public.shop_payouts
  add column if not exists cod_ledger_id uuid references public.cod_ledger(id),
  add column if not exists admin_received_amount numeric(12,2);
create unique index if not exists shop_payouts_cod_ledger_uidx on public.shop_payouts(cod_ledger_id) where cod_ledger_id is not null;
create or replace function public.admin_get_shop_payouts()
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare v_rows jsonb;
begin
 if not public.is_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 update public.orders o set payment_status='paid'
 from public.cod_ledger cl
 where cl.order_id=o.id and o.order_status='delivered' and o.payment_method='cod'
 and cl.verification_status='verified'
 and coalesce(cl.amount_collected,0)>=coalesce(cl.amount_due,0)
 and coalesce(cl.amount_remitted,0)>=coalesce(cl.amount_due,0)
 and o.payment_status is distinct from 'paid';
 insert into public.shop_payouts(shop_id,order_id,cod_ledger_id,admin_received_amount,amount,product_sales,platform_margin)
 select o.shop_id,o.id,cl.id,cl.amount_remitted,
 sum(oi.quantity*oi.unit_cost_snapshot),sum(oi.quantity*oi.unit_price),
 sum(oi.quantity*(oi.unit_price-oi.unit_cost_snapshot))
 from public.orders o join public.order_items oi on oi.order_id=o.id
 join public.cod_ledger cl on cl.order_id=o.id
 where o.order_status='delivered' and o.payment_method='cod' and o.payment_status='paid'
 and o.shop_id is not null and cl.verification_status='verified'
 and coalesce(cl.amount_collected,0)>=coalesce(cl.amount_due,0)
 and coalesce(cl.amount_remitted,0)>=coalesce(cl.amount_due,0)
 group by o.id,o.shop_id,cl.id,cl.amount_remitted
 having count(*)=count(oi.unit_cost_snapshot)
 on conflict(order_id) do nothing;
 select coalesce(jsonb_agg(jsonb_build_object(
 'id',sp.id,'shop_id',sp.shop_id,'shop_name',s.shop_name,'owner_name',p.full_name,
 'owner_phone',coalesce(p.phone,s.phone),'order_id',sp.order_id,'amount',sp.amount,
 'product_sales',sp.product_sales,'platform_margin',sp.platform_margin,
 'payout_status',sp.payout_status,'payment_method',sp.payment_method,
 'payment_reference',sp.payment_reference,'cod_ledger_id',sp.cod_ledger_id,
 'admin_received_amount',sp.admin_received_amount,'created_at',sp.created_at,'paid_at',sp.paid_at
 ) order by case sp.payout_status when 'pending' then 0 else 1 end,sp.created_at desc),'[]'::jsonb)
 into v_rows from public.shop_payouts sp join public.shops s on s.id=sp.shop_id
 left join public.profiles p on p.id=s.owner_id;
 return v_rows;
end; $function$;
create or replace function public.admin_mark_shop_payout_paid(p_payout_id uuid,p_payment_method text,p_payment_reference text default null)
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare v_payout public.shop_payouts%rowtype;
begin
 if not public.is_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 if p_payment_method not in ('cash','upi','bank_transfer') then raise exception 'Invalid payment method' using errcode='22023'; end if;
 if p_payment_method<>'cash' and nullif(btrim(p_payment_reference),'') is null then raise exception 'Payment reference is required' using errcode='22023'; end if;
 select * into v_payout from public.shop_payouts where id=p_payout_id for update;
 if not found then raise exception 'Shop payout record not found' using errcode='P0002'; end if;
 if v_payout.payout_status='paid' then return jsonb_build_object('success',true,'already_paid',true,'payout_id',p_payout_id); end if;
 if not exists(select 1 from public.orders o join public.cod_ledger cl on cl.id=v_payout.cod_ledger_id and cl.order_id=o.id
 where o.id=v_payout.order_id and o.order_status='delivered' and o.payment_method='cod' and o.payment_status='paid'
 and cl.verification_status='verified' and coalesce(cl.amount_collected,0)>=coalesce(cl.amount_due,0)
 and coalesce(cl.amount_remitted,0)>=coalesce(cl.amount_due,0)) then
 raise exception 'Admin must receive and verify the full COD remittance before shop payout' using errcode='22023'; end if;
 update public.shop_payouts set payout_status='paid',payment_method=p_payment_method,
 payment_reference=coalesce(nullif(btrim(p_payment_reference),''),case when p_payment_method='cash' then 'Cash handover' end),
 paid_by=auth.uid(),paid_at=now() where id=p_payout_id;
 return jsonb_build_object('success',true,'payout_id',p_payout_id,'status','paid');
end; $function$;
revoke all on function public.admin_get_shop_payouts() from public,anon;
revoke all on function public.admin_mark_shop_payout_paid(uuid,text,text) from public,anon;
grant execute on function public.admin_get_shop_payouts() to authenticated;
grant execute on function public.admin_mark_shop_payout_paid(uuid,text,text) to authenticated;