-- MONISHA SHOPPING HUB — STAGING DELIVERY PARTNER PHASE 3
-- Admin creates offers; approved partners receive a server-filtered dashboard.
-- No customer data is exposed on an offer until it is accepted/assigned.

BEGIN;

-- Fail early instead of installing dashboard RPCs against an incomplete schema.
-- The dashboard reads customer snapshot fields added by the COD workflow migration.
DO $guard$
BEGIN
  IF to_regclass('public.orders') IS NULL
     OR to_regclass('public.delivery_partner_profiles') IS NULL
     OR to_regclass('public.partner_order_offers') IS NULL
     OR to_regclass('public.delivery_events') IS NULL
     OR to_regclass('public.order_items') IS NULL
     OR to_regclass('public.partner_payouts') IS NULL
     OR to_regprocedure('public.current_app_role()') IS NULL
     OR to_regprocedure('public.is_admin()') IS NULL
     OR NOT EXISTS (
       SELECT 1 FROM information_schema.columns
       WHERE table_schema='public' AND table_name='orders'
         AND column_name='customer_name_snapshot'
     )
     OR NOT EXISTS (
       SELECT 1 FROM information_schema.columns
       WHERE table_schema='public' AND table_name='orders'
         AND column_name='customer_phone_snapshot'
     )
     OR NOT EXISTS (
       SELECT 1 FROM information_schema.columns
       WHERE table_schema='public' AND table_name='orders'
         AND column_name='customer_confirmation_status'
     ) THEN
    RAISE EXCEPTION 'Delivery Phase 3 aborted: apply and verify the Staging COD workflow schema before installing the partner dashboard.';
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public.admin_create_delivery_offer(
  p_order_id uuid,
  p_partner_id uuid,
  p_offered_fee numeric
) RETURNS uuid
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE v_offer uuid;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Admin permission required' USING ERRCODE='42501';
  END IF;
  IF p_offered_fee IS NULL OR p_offered_fee < 0 OR p_offered_fee > 100000 THEN
    RAISE EXCEPTION 'Invalid delivery fee' USING ERRCODE='22023';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.delivery_partner_profiles d
    WHERE d.user_id=p_partner_id AND d.approved=true
      AND d.identity_verification_status='verified'
      AND d.availability='online'
  ) THEN
    RAISE EXCEPTION 'Partner must be verified and online' USING ERRCODE='22023';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.orders o
    WHERE o.id=p_order_id AND o.assigned_partner_id IS NULL
      AND o.order_status IN ('accepted','packed')
      AND o.payment_method='cod'
  ) THEN
    RAISE EXCEPTION 'Order is not eligible for delivery assignment' USING ERRCODE='22023';
  END IF;
  INSERT INTO public.partner_order_offers(order_id,partner_id,offered_fee,response)
  VALUES(p_order_id,p_partner_id,p_offered_fee,'offered')
  ON CONFLICT(order_id,partner_id) DO UPDATE
    SET offered_fee=EXCLUDED.offered_fee,response='offered',
        offered_at=now(),responded_at=NULL
    WHERE public.partner_order_offers.response IN ('declined','expired','withdrawn')
  RETURNING id INTO v_offer;
  IF v_offer IS NULL THEN RAISE EXCEPTION 'An active offer already exists for this partner and order'; END IF;
  INSERT INTO public.delivery_events(order_id,actor_id,event_type,note)
  VALUES(p_order_id,auth.uid(),'offer_created','Admin created a delivery offer');
  RETURN v_offer;
END
$fn$;

CREATE OR REPLACE FUNCTION public.delivery_partner_get_dashboard()
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE
  v_uid uuid:=auth.uid();
  v_profile public.delivery_partner_profiles%ROWTYPE;
  v_offers jsonb;
  v_assigned jsonb;
  v_earnings jsonb;
BEGIN
  IF v_uid IS NULL OR public.current_app_role()<>'delivery_partner' THEN
    RAISE EXCEPTION 'Approved delivery partner required' USING ERRCODE='42501';
  END IF;
  SELECT * INTO v_profile FROM public.delivery_partner_profiles
  WHERE user_id=v_uid AND approved=true AND identity_verification_status='verified';
  IF NOT FOUND THEN RAISE EXCEPTION 'Verified delivery partner profile not found' USING ERRCODE='42501'; END IF;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'offer_id',x.id,'order_id',x.order_id,'offered_fee',x.offered_fee,
    'order_status',o.order_status,
    'items',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'name',oi.product_name_snapshot,'quantity',oi.quantity
    )) FROM public.order_items oi WHERE oi.order_id=o.id),'[]'::jsonb)
  ) ORDER BY x.offered_at DESC),'[]'::jsonb)
  INTO v_offers
  FROM public.partner_order_offers x
  JOIN public.orders o ON o.id=x.order_id
  WHERE x.partner_id=v_uid AND x.response='offered'
    AND o.assigned_partner_id IS NULL;

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'order_id',o.id,'order_status',o.order_status,'delivery_address',o.delivery_address,
    'delivery_latitude',o.delivery_latitude,'delivery_longitude',o.delivery_longitude,
    'customer_name',o.customer_name_snapshot,'customer_phone',o.customer_phone_snapshot,
    'delivery_fee',o.delivery_fee,
    'items',coalesce((SELECT jsonb_agg(jsonb_build_object(
      'name',oi.product_name_snapshot,'quantity',oi.quantity
    )) FROM public.order_items oi WHERE oi.order_id=o.id),'[]'::jsonb)
  ) ORDER BY o.updated_at DESC),'[]'::jsonb)
  INTO v_assigned
  FROM public.orders o
  WHERE o.assigned_partner_id=v_uid AND o.order_status NOT IN ('delivered','cancelled','refunded');

  SELECT coalesce(jsonb_agg(jsonb_build_object(
    'order_id',p.order_id,'amount',p.amount,'status',p.payout_status,'paid_at',p.paid_at
  ) ORDER BY p.created_at DESC),'[]'::jsonb)
  INTO v_earnings
  FROM public.partner_payouts p WHERE p.partner_id=v_uid;

  RETURN jsonb_build_object(
    'profile',jsonb_build_object('user_id',v_profile.user_id,'vehicle_type',v_profile.vehicle_type,
      'vehicle_registration',v_profile.vehicle_registration,'availability',v_profile.availability),
    'offers',v_offers,'assigned',v_assigned,'payouts',v_earnings
  );
END
$fn$;

REVOKE ALL ON FUNCTION public.admin_create_delivery_offer(uuid,uuid,numeric) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.delivery_partner_get_dashboard() FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.admin_create_delivery_offer(uuid,uuid,numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_partner_get_dashboard() TO authenticated;

COMMIT;

SELECT routine_name,grantee,privilege_type
FROM information_schema.routine_privileges
WHERE specific_schema='public'
AND routine_name IN ('admin_create_delivery_offer','delivery_partner_get_dashboard')
ORDER BY routine_name,grantee;
