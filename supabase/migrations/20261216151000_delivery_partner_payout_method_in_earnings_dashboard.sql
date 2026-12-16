CREATE OR REPLACE FUNCTION public.delivery_partner_get_dashboard()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid:=auth.uid(); v_profile jsonb; v_offers jsonb; v_payouts jsonb; v_assigned jsonb; v_cod jsonb;
begin
 if v_uid is null then raise exception 'Sign In required' using errcode='42501'; end if;
 if not exists(select 1 from public.profiles p where p.id=v_uid and p.app_role='delivery_partner' and p.account_status='active') then
  raise exception 'Active Delivery Partner account required' using errcode='42501';
 end if;
 select to_jsonb(d) into v_profile from public.delivery_partner_profiles d where d.user_id=v_uid;
 select coalesce(jsonb_agg(jsonb_build_object(
  'id',o.id,'offer_id',o.id,'order_id',o.order_id,'offered_fee',o.offered_fee,'response',o.response,'offered_at',o.offered_at,
  'delivery_address',ord.delivery_address,'delivery_landmark',ord.delivery_landmark,
  'delivery_latitude',ord.delivery_latitude,'delivery_longitude',ord.delivery_longitude,
  'items',coalesce((select jsonb_agg(jsonb_build_object('name',i.product_name_snapshot,'quantity',i.quantity) order by i.id) from public.order_items i where i.order_id=o.order_id),'[]'::jsonb)
 ) order by o.offered_at desc),'[]'::jsonb) into v_offers
 from public.partner_order_offers o join public.orders ord on ord.id=o.order_id where o.partner_id=v_uid and o.response='offered';
 select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'order_id',p.order_id,'amount',p.amount,'status',p.payout_status,
  'payout_status',p.payout_status,'payment_method',p.payment_method,'payment_reference',p.payment_reference,'paid_at',p.paid_at,'created_at',p.created_at)
  order by p.created_at desc),'[]'::jsonb) into v_payouts from public.partner_payouts p where p.partner_id=v_uid;
 select coalesce(jsonb_agg(jsonb_build_object(
  'order_id',o.id,'order_status',o.order_status,'delivery_address',o.delivery_address,'delivery_landmark',o.delivery_landmark,
  'delivery_latitude',o.delivery_latitude,'delivery_longitude',o.delivery_longitude,'delivery_fee',o.delivery_fee,
  'customer_name',o.customer_name_snapshot,'customer_phone',o.customer_phone_snapshot,
  'items',coalesce((select jsonb_agg(jsonb_build_object('name',i.product_name_snapshot,'quantity',i.quantity) order by i.id) from public.order_items i where i.order_id=o.id),'[]'::jsonb)
 ) order by o.updated_at desc),'[]'::jsonb) into v_assigned
 from public.orders o where o.assigned_partner_id=v_uid and o.order_status in ('accepted','packed','picked_up','out_for_delivery','delivered');
 select coalesce(jsonb_agg(jsonb_build_object(
  'id',l.id,'order_id',l.order_id,'amount_due',l.amount_due,'amount_collected',l.amount_collected,
  'amount_remitted',l.amount_remitted,'verification_status',l.verification_status,'collected_at',l.collected_at,
  'remitted_at',l.remitted_at,'collection_method',l.collection_method,'collection_reference',l.collection_reference,
  'delivery_address',o.delivery_address,'delivery_landmark',o.delivery_landmark,'order_status',o.order_status
 ) order by l.created_at desc),'[]'::jsonb) into v_cod
 from public.cod_ledger l join public.orders o on o.id=l.order_id where l.partner_id=v_uid;
 return jsonb_build_object('profile',v_profile,'offers',v_offers,'payouts',v_payouts,'assigned',v_assigned,'cod_ledger',v_cod);
end $function$
;
revoke execute on function public.delivery_partner_get_dashboard() from public,anon;
grant execute on function public.delivery_partner_get_dashboard() to authenticated;
