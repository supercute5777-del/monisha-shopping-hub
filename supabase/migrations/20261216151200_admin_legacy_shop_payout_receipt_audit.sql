CREATE OR REPLACE FUNCTION public.admin_get_legacy_shop_payout_candidates()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_result jsonb;
begin
 if not public.is_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 select coalesce(jsonb_agg(jsonb_build_object(
  'id',o.id,'shop_id',o.shop_id,'shop_name',s.shop_name,
  'subtotal',o.subtotal,'total_amount',o.total_amount,'created_at',o.created_at,
  'items',coalesce((select jsonb_agg(jsonb_build_object(
   'product_name_snapshot',oi.product_name_snapshot,'quantity',oi.quantity,
   'unit_price',oi.unit_price,'unit_cost_snapshot',oi.unit_cost_snapshot,
   'current_cost_price',pr.cost_price))
   from public.order_items oi left join public.products pr on pr.id=oi.product_id where oi.order_id=o.id),'[]'::jsonb),
  'calculated_shop_due',(select sum(oi.quantity*coalesce(oi.unit_cost_snapshot,pr.cost_price))
    from public.order_items oi left join public.products pr on pr.id=oi.product_id where oi.order_id=o.id),
  'calculation_complete',(select bool_and(coalesce(oi.unit_cost_snapshot,pr.cost_price) is not null)
    from public.order_items oi left join public.products pr on pr.id=oi.product_id where oi.order_id=o.id),
  'manual_payout_id',lp.id,'manual_amount',lp.amount,'manual_reason',lp.reason,
  'manual_status',lp.payout_status,'payment_method',lp.payment_method,
  'payment_reference',lp.payment_reference,'paid_at',lp.paid_at,
  'shop_confirmed_at',lp.shop_confirmed_at,'admin_paid_amount',lp.admin_paid_amount,'shop_received_amount',lp.shop_received_amount,'shop_received_method',lp.shop_received_method,'shop_received_reference',lp.shop_received_reference,'shop_receipt_status',lp.shop_receipt_status,'shop_dispute_note',lp.shop_dispute_note,'shop_dispute_resolution',lp.shop_dispute_resolution,'shop_dispute_resolved_at',lp.shop_dispute_resolved_at
 ) order by o.created_at desc),'[]'::jsonb)
 into v_result
 from public.orders o join public.shops s on s.id=o.shop_id
 join public.cod_ledger l on l.order_id=o.id
 left join public.shop_legacy_payouts lp on lp.order_id=o.id
 where o.order_status='delivered' and o.payment_method='cod' and o.payment_status='paid'
  and l.verification_status='verified'
  and coalesce(l.amount_collected,0)>=coalesce(l.amount_due,0)
  and coalesce(l.amount_remitted,0)>=coalesce(l.amount_due,0)
  and exists(select 1 from public.order_items oi where oi.order_id=o.id and oi.unit_cost_snapshot is null);
 return v_result;
end; $function$
;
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
 if found then return jsonb_build_object('success',true,'receipt_status','resolved','record_type','standard'); end if;
 update public.shop_legacy_payouts set shop_receipt_status='resolved',shop_dispute_resolution=v_resolution,
  shop_dispute_resolved_at=now(),shop_dispute_resolved_by=auth.uid()
 where id=p_payout_id and shop_receipt_status='disputed';
 if not found then raise exception 'Disputed payout not found' using errcode='P0002'; end if;
 return jsonb_build_object('success',true,'receipt_status','resolved','record_type','legacy');
end;
$function$;
revoke execute on function public.admin_get_legacy_shop_payout_candidates() from public,anon;
grant execute on function public.admin_get_legacy_shop_payout_candidates() to authenticated;
revoke execute on function public.admin_resolve_shop_payout_dispute(uuid,text) from public,anon;
grant execute on function public.admin_resolve_shop_payout_dispute(uuid,text) to authenticated;
