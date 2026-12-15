CREATE OR REPLACE FUNCTION public.admin_get_cod_remittances()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_rows jsonb;
begin
 if not public.is_admin() then
   raise exception 'Admin access required' using errcode='42501';
 end if;
 select coalesce(jsonb_agg(jsonb_build_object(
   'id',l.id,'order_id',l.order_id,'partner_id',l.partner_id,
   'collector_type',coalesce(l.collector_type,case when l.partner_id is not null then 'partner' else 'shop' end),
   'collector_name',case when l.collector_type='shop' or l.partner_id is null then s.shop_name else p.full_name end,
   'collector_phone',case when l.collector_type='shop' or l.partner_id is null then coalesce(p_shop.phone,s.phone) else p.phone end,
   'shop_name',s.shop_name,
   'amount_due',l.amount_due,'amount_collected',l.amount_collected,'amount_remitted',l.amount_remitted,
   'remittance_reference',l.remittance_reference,'verification_status',l.verification_status,
   'collected_at',l.collected_at,'remitted_at',l.remitted_at,'partner_name',p.full_name,
   'partner_phone',p.phone,'delivery_address',o.delivery_address
 ) order by l.created_at desc),'[]'::jsonb)
 into v_rows
 from public.cod_ledger l
 join public.orders o on o.id=l.order_id
 left join public.profiles p on p.id=l.partner_id
 left join public.shops s on s.id=o.shop_id
 left join public.profiles p_shop on p_shop.id=s.owner_id;
 return v_rows;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_get_finance_summary()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_result jsonb;
  v_received numeric(14,2);
  v_partner_paid numeric(14,2);
  v_shop_paid numeric(14,2);
  v_partner_pending numeric(14,2);
  v_shop_pending numeric(14,2);
begin
  if not public.is_admin() then
    raise exception 'Admin access required' using errcode='42501';
  end if;

  select coalesce(sum(amount_remitted),0) into v_received
  from public.cod_ledger
  where verification_status='verified';

  select coalesce(sum(amount),0) into v_partner_paid
  from public.partner_payouts where payout_status='paid';

  select coalesce(sum(amount),0) into v_shop_paid
  from public.shop_payouts where payout_status='paid';

  select coalesce(sum(amount),0) into v_partner_pending
  from public.partner_payouts where payout_status in ('pending','approved');

  select coalesce(sum(amount),0) into v_shop_pending
  from public.shop_payouts where payout_status='pending';

  v_result := jsonb_build_object(
    'verified_cod_received_all_time',v_received,
    'partner_paid_all_time',v_partner_paid,
    'shop_paid_all_time',v_shop_paid,
    'partner_pending_all_time',v_partner_pending,
    'shop_pending_all_time',v_shop_pending,
    'admin_cash_on_hand_estimate',v_received-v_partner_paid-v_shop_paid,
    'total_unpaid_partner_liability',v_partner_pending,
    'total_unpaid_shop_liability',v_shop_pending
  );
  return v_result;
end;
$function$
;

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
  'shop_confirmed_at',lp.shop_confirmed_at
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

CREATE OR REPLACE FUNCTION public.admin_get_partner_payouts()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_rows jsonb;
BEGIN
 IF NOT public.is_admin() THEN RAISE EXCEPTION 'Admin access required' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',pp.id,'order_id',pp.order_id,'partner_id',pp.partner_id,'amount',pp.amount,'payout_status',pp.payout_status,'payment_method',pp.payment_method,'payment_reference',pp.payment_reference,'paid_at',pp.paid_at,'created_at',pp.created_at,'partner_name',p.full_name,'partner_phone',p.phone,'order_status',o.order_status,'delivery_address',o.delivery_address) ORDER BY CASE pp.payout_status WHEN 'pending' THEN 0 WHEN 'approved' THEN 1 ELSE 2 END,pp.created_at DESC),'[]'::jsonb)
 INTO v_rows FROM public.partner_payouts pp JOIN public.profiles p ON p.id=pp.partner_id JOIN public.orders o ON o.id=pp.order_id;
 RETURN v_rows;
END $function$
;

CREATE OR REPLACE FUNCTION public.admin_mark_partner_payout_paid(p_payout_id uuid, p_payment_method text, p_payment_reference text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_payout public.partner_payouts%ROWTYPE;
BEGIN
 IF NOT public.is_admin() THEN RAISE EXCEPTION 'Admin access required' USING ERRCODE='42501'; END IF;
 IF p_payment_method NOT IN ('cash','upi','bank_transfer') THEN RAISE EXCEPTION 'Invalid payment method' USING ERRCODE='22023'; END IF;
 IF p_payment_method<>'cash' AND nullif(btrim(p_payment_reference),'') IS NULL THEN RAISE EXCEPTION 'Payment reference is required' USING ERRCODE='22023'; END IF;
 SELECT * INTO v_payout FROM public.partner_payouts WHERE id=p_payout_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Payout record not found' USING ERRCODE='P0002'; END IF;
 IF v_payout.payout_status='paid' THEN RETURN jsonb_build_object('success',true,'already_paid',true,'payout_id',p_payout_id); END IF;
 IF v_payout.payout_status NOT IN ('pending','approved') THEN RAISE EXCEPTION 'Only pending or approved payout can be marked paid' USING ERRCODE='22023'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.orders WHERE id=v_payout.order_id AND order_status='delivered') THEN RAISE EXCEPTION 'Order must be delivered before payout' USING ERRCODE='22023'; END IF;
 UPDATE public.partner_payouts SET payout_status='paid',payment_method=p_payment_method,
  payment_reference=coalesce(nullif(btrim(p_payment_reference),''),case when p_payment_method='cash' then 'Cash handover' end),
  approved_by=auth.uid(),paid_at=now() WHERE id=p_payout_id;
 RETURN jsonb_build_object('success',true,'payout_id',p_payout_id,'status','paid','payment_method',p_payment_method);
END $function$
;

CREATE OR REPLACE FUNCTION public.admin_record_legacy_shop_payout(p_order_id uuid, p_payment_method text, p_payment_reference text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_order public.orders%rowtype; v_id uuid; v_amount numeric;
begin
 if not public.is_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 if p_payment_method not in ('cash','upi','bank_transfer') then raise exception 'Invalid payment method' using errcode='22023'; end if;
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
 insert into public.shop_legacy_payouts(order_id,shop_id,amount,reason,payout_status,payment_method,payment_reference,paid_at,paid_by)
 values(p_order_id,v_order.shop_id,v_amount,'Purchase cost × delivered quantity','paid',p_payment_method,
  coalesce(nullif(btrim(p_payment_reference),''),case p_payment_method when 'cash' then 'Cash payment confirmed by Admin' when 'upi' then 'UPI payment confirmed by Admin' else 'Bank transfer confirmed by Admin' end),now(),auth.uid())
 on conflict(order_id) do update set amount=excluded.amount,reason=excluded.reason,payout_status='paid',
  payment_method=excluded.payment_method,payment_reference=excluded.payment_reference,paid_at=now(),paid_by=auth.uid()
 where public.shop_legacy_payouts.payout_status='pending'
 returning id into v_id;
 if v_id is null then raise exception 'Payout already exists and cannot be overwritten' using errcode='23505'; end if;
 return jsonb_build_object('success',true,'payout_id',v_id,'amount',v_amount,'status','paid');
end; $function$
;

CREATE OR REPLACE FUNCTION public.admin_review_delivery_partner(p_partner_id uuid, p_decision text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_role text;
  v_status text;
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'শুধু Admin এই সিদ্ধান্ত নিতে পারবেন।' using errcode = '42501';
  end if;

  if p_decision not in ('approved','rejected') then
    raise exception 'অবৈধ সিদ্ধান্ত।' using errcode = '22023';
  end if;

  perform 1 from public.delivery_partner_profiles
  where user_id = p_partner_id
  for update;
  if not found then
    raise exception 'Delivery Partner আবেদন পাওয়া যায়নি।' using errcode = 'P0002';
  end if;

  select app_role, account_status into v_role, v_status
  from public.profiles
  where id = p_partner_id
  for update;

  if v_role is distinct from 'delivery_partner' or v_status is distinct from 'active' then
    raise exception 'এই অ্যাকাউন্টটি সক্রিয় Delivery Partner নয়।' using errcode = '22023';
  end if;

  update public.delivery_partner_profiles
  set approved = (p_decision = 'approved'),
      identity_verification_status = case
        when p_decision = 'approved' then 'verified'
        else 'rejected'
      end
  where user_id = p_partner_id;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.admin_set_shop_approval_status(p_shop_id uuid, p_status text, p_admin_note text DEFAULT NULL::text)
 RETURNS TABLE(id uuid, approval_status text, admin_note text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Admin permission required' USING ERRCODE='42501';
  END IF;
  IF p_status NOT IN ('approved','suspended') THEN
    RAISE EXCEPTION 'Only approved or suspended status is allowed' USING ERRCODE='22023';
  END IF;

  RETURN QUERY
  UPDATE public.shops AS s
     SET approval_status=p_status,
         admin_note=CASE WHEN p_admin_note IS NULL THEN s.admin_note ELSE NULLIF(btrim(p_admin_note),'') END,
         updated_at=now()
   WHERE s.id=p_shop_id
     AND s.approval_status IN ('approved','suspended')
  RETURNING s.id,s.approval_status,s.admin_note;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Approved shop not found or status cannot be changed' USING ERRCODE='P0002';
  END IF;
END;
$function$
;

REVOKE ALL ON FUNCTION public.admin_get_cod_remittances() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_cod_remittances() TO authenticated;

REVOKE ALL ON FUNCTION public.admin_get_finance_summary() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_finance_summary() TO authenticated;

REVOKE ALL ON FUNCTION public.admin_get_legacy_shop_payout_candidates() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_legacy_shop_payout_candidates() TO authenticated;

REVOKE ALL ON FUNCTION public.admin_get_partner_payouts() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_get_partner_payouts() TO authenticated;

REVOKE ALL ON FUNCTION public.admin_mark_partner_payout_paid(p_payout_id uuid, p_payment_method text, p_payment_reference text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_mark_partner_payout_paid(p_payout_id uuid, p_payment_method text, p_payment_reference text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_record_legacy_shop_payout(p_order_id uuid, p_payment_method text, p_payment_reference text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_record_legacy_shop_payout(p_order_id uuid, p_payment_method text, p_payment_reference text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_review_delivery_partner(p_partner_id uuid, p_decision text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_delivery_partner(p_partner_id uuid, p_decision text) TO authenticated;

REVOKE ALL ON FUNCTION public.admin_set_shop_approval_status(p_shop_id uuid, p_status text, p_admin_note text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_shop_approval_status(p_shop_id uuid, p_status text, p_admin_note text) TO authenticated;