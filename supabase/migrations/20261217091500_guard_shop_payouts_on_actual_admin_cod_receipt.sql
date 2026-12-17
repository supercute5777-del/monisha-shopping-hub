create or replace function public.admin_get_shop_payouts()
returns jsonb language plpgsql security definer set search_path to ''
as $function$
declare v_rows jsonb;
begin
 if not public.is_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 update public.orders o set payment_status='paid' from public.cod_ledger cl
 where cl.order_id=o.id and o.order_status='delivered' and o.payment_method='cod'
 and cl.verification_status='verified' and cl.admin_received_at is not null and cl.admin_received_amount is not null
 and cl.admin_received_amount=cl.amount_due and cl.admin_received_amount=cl.amount_collected
 and cl.admin_received_amount=cl.amount_remitted and o.payment_status is distinct from 'paid';
 insert into public.shop_payouts(shop_id,order_id,cod_ledger_id,admin_received_amount,amount,product_sales,platform_margin)
 select o.shop_id,o.id,cl.id,cl.admin_received_amount,sum(oi.quantity*oi.unit_cost_snapshot),
 sum(oi.quantity*oi.unit_price),sum(oi.quantity*(oi.unit_price-oi.unit_cost_snapshot))
 from public.orders o join public.order_items oi on oi.order_id=o.id join public.cod_ledger cl on cl.order_id=o.id
 where o.order_status='delivered' and o.payment_method='cod' and o.payment_status='paid' and o.shop_id is not null
 and cl.verification_status='verified' and cl.admin_received_at is not null and cl.admin_received_amount is not null
 and cl.admin_received_amount=cl.amount_due and cl.admin_received_amount=cl.amount_collected
 and cl.admin_received_amount=cl.amount_remitted
 group by o.id,o.shop_id,cl.id,cl.admin_received_amount having count(*)=count(oi.unit_cost_snapshot)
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
end; $function$;