-- Admin-only Delivery Partner payout review and payment recording.
-- Apply to Staging first; do not run on Production until verified.
CREATE OR REPLACE FUNCTION public.admin_get_partner_payouts()
RETURNS jsonb
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $$
DECLARE v_rows jsonb;
BEGIN
 IF NOT public.is_admin() THEN RAISE EXCEPTION 'Admin access required' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object(
  'id',pp.id,'order_id',pp.order_id,'partner_id',pp.partner_id,'amount',pp.amount,
  'payout_status',pp.payout_status,'payment_reference',pp.payment_reference,
  'paid_at',pp.paid_at,'created_at',pp.created_at,
  'partner_name',p.full_name,'partner_phone',p.phone,
  'order_status',o.order_status,'delivery_address',o.delivery_address
 ) ORDER BY CASE pp.payout_status WHEN 'pending' THEN 0 WHEN 'approved' THEN 1 ELSE 2 END,pp.created_at DESC),'[]'::jsonb)
 INTO v_rows
 FROM public.partner_payouts pp
 JOIN public.profiles p ON p.id=pp.partner_id
 JOIN public.orders o ON o.id=pp.order_id;
 RETURN v_rows;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_mark_partner_payout_paid(p_payout_id uuid,p_payment_reference text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
DECLARE v_payout public.partner_payouts%ROWTYPE;
BEGIN
 IF NOT public.is_admin() THEN RAISE EXCEPTION 'Admin access required' USING ERRCODE='42501'; END IF;
 IF nullif(btrim(p_payment_reference),'') IS NULL THEN
  RAISE EXCEPTION 'Payment reference is required' USING ERRCODE='22023';
 END IF;
 SELECT * INTO v_payout FROM public.partner_payouts WHERE id=p_payout_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Payout record not found' USING ERRCODE='P0002'; END IF;
 IF v_payout.payout_status='paid' THEN
  RETURN jsonb_build_object('success',true,'already_paid',true,'payout_id',p_payout_id);
 END IF;
 IF v_payout.payout_status NOT IN ('pending','approved') THEN
  RAISE EXCEPTION 'Only pending or approved payout can be marked paid' USING ERRCODE='22023';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM public.orders WHERE id=v_payout.order_id AND order_status='delivered') THEN
  RAISE EXCEPTION 'Order must be delivered before payout' USING ERRCODE='22023';
 END IF;
 UPDATE public.partner_payouts
 SET payout_status='paid',payment_reference=btrim(p_payment_reference),
     approved_by=auth.uid(),paid_at=now()
 WHERE id=p_payout_id;
 RETURN jsonb_build_object('success',true,'payout_id',p_payout_id,'status','paid');
END;
$$;

REVOKE ALL ON FUNCTION public.admin_get_partner_payouts() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_mark_partner_payout_paid(uuid,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_get_partner_payouts() TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_mark_partner_payout_paid(uuid,text) TO authenticated;
