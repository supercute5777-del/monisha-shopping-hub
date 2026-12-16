CREATE OR REPLACE FUNCTION public.admin_record_legacy_shop_payout(p_order_id uuid, p_payment_method text, p_payment_reference text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_order public.orders%rowtype; v_id uuid; v_amount numeric;
begin
 if auth.uid() is null or not public.is_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 if p_payment_method not in ('cash','upi','bank_transfer') then raise exception 'Invalid payment method' using errcode='22023'; end if;
 if p_payment_method<>'cash' and nullif(btrim(coalesce(p_payment_reference,'')),'') is null then raise exception 'UPI/Bank reference is required' using errcode='22023'; end if;
 select * into v_order from public.orders where id=p_order_id for update;
 if not found or v_order.order_status<>'delivered' or v_order.payment_method<>'cod' or v_order.payment_status<>'paid' then
  raise exception 'Only delivered and paid COD orders can be settled' using errcode='22023';
 end if;
 if not exists(select 1 from public.cod_ledger l where l.order_id=p_order_id and l.verification_status='verified'
  and l.amount_collected>=l.amount_due and l.amount_remitted>=l.amount_due) then
  raise exception 'Full COD must be verified by Admin first' using errcode='22023';
 end if;
 select sum(oi.quantity*coalesce(oi.unit_cost_snapshot,pr.cost_price)) into v_amount
 from public.order_items oi left join public.products pr on pr.id=oi.product_id where oi.order_id=p_order_id;
 if v_amount is null or exists(select 1 from public.order_items oi left join public.products pr on pr.id=oi.product_id
  where oi.order_id=p_order_id and coalesce(oi.unit_cost_snapshot,pr.cost_price) is null) then
  raise exception 'Product purchase cost is missing; cannot calculate shop payout' using errcode='22023';
 end if;
 insert into public.shop_legacy_payouts(order_id,shop_id,amount,reason,payout_status,payment_method,payment_reference,
  paid_at,paid_by,admin_paid_amount,shop_receipt_status)
 values(p_order_id,v_order.shop_id,v_amount,'Purchase cost × delivered quantity','paid',p_payment_method,
  coalesce(nullif(btrim(p_payment_reference),''),case p_payment_method when 'cash' then 'Cash payment recorded by Admin' end),
  now(),auth.uid(),v_amount,'awaiting_shop_confirmation')
 on conflict(order_id) do update set amount=excluded.amount,reason=excluded.reason,payout_status='paid',
  payment_method=excluded.payment_method,payment_reference=excluded.payment_reference,paid_at=now(),paid_by=auth.uid(),
  admin_paid_amount=excluded.admin_paid_amount,shop_receipt_status='awaiting_shop_confirmation',
  shop_received_amount=null,shop_received_method=null,shop_received_reference=null,shop_confirmed_at=null,
  shop_confirmed_by=null,shop_dispute_note=null,shop_dispute_resolved_at=null,shop_dispute_resolved_by=null,
  shop_dispute_resolution=null where public.shop_legacy_payouts.payout_status='pending'
 returning id into v_id;
 if v_id is null then raise exception 'Payout already exists and cannot be overwritten' using errcode='23505'; end if;
 return jsonb_build_object('success',true,'payout_id',v_id,'amount',v_amount,'status','paid',
  'receipt_status','awaiting_shop_confirmation');
end;
$function$

revoke execute on function public.admin_record_legacy_shop_payout(uuid,text,text) from public,anon; grant execute on function public.admin_record_legacy_shop_payout(uuid,text,text) to authenticated;