-- MONISHA SHOPPING HUB — STAGING DELIVERY PARTNER BACKEND PHASE 1
-- Target ONLY: Staging project hagyetelvyadnuqtqxlr (hagyetelvyadnuqtqxlr).
-- Apply only after the existing Phase 1 base schema is present.
-- Additive: creates guarded RPCs, narrowly scoped SELECT policies and grants.
-- Does not change Production, main branch, existing rows, order totals, stock or payouts.
-- This phase does NOT implement delivery completion/OTP; that must match the app's
-- trusted OTP generation and hashing flow before it can safely be enabled.

BEGIN;

DO $guard$
BEGIN
  IF to_regclass('public.profiles') IS NULL
     OR to_regclass('public.orders') IS NULL
     OR to_regclass('public.delivery_partner_profiles') IS NULL
     OR to_regclass('public.partner_order_offers') IS NULL
     OR to_regclass('public.delivery_events') IS NULL
     OR to_regclass('public.delivery_location_updates') IS NULL
     OR to_regclass('public.partner_payouts') IS NULL
     OR to_regprocedure('public.current_app_role()') IS NULL
     OR to_regprocedure('public.is_admin()') IS NULL THEN
    RAISE EXCEPTION 'Delivery Phase 1 aborted: expected Staging base schema is incomplete.';
  END IF;
END
$guard$;

-- RLS must remain enabled. No direct client write privileges are granted.
ALTER TABLE public.delivery_partner_profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.partner_order_offers ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.delivery_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.delivery_location_updates ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.partner_payouts ENABLE ROW LEVEL SECURITY;

-- Partner can read only own profile; Admin can review all applications.
DROP POLICY IF EXISTS msh_delivery_profile_read_self_admin ON public.delivery_partner_profiles;
CREATE POLICY msh_delivery_profile_read_self_admin
ON public.delivery_partner_profiles FOR SELECT TO authenticated
USING (user_id = (SELECT auth.uid()) OR public.is_admin());

-- A partner can read only their own offers; Admin can inspect all.
DROP POLICY IF EXISTS msh_delivery_offer_read_partner_admin ON public.partner_order_offers;
CREATE POLICY msh_delivery_offer_read_partner_admin
ON public.partner_order_offers FOR SELECT TO authenticated
USING (partner_id = (SELECT auth.uid()) OR public.is_admin());

-- Delivery events are visible to the assigned partner and Admin.
DROP POLICY IF EXISTS msh_delivery_event_read_partner_admin ON public.delivery_events;
CREATE POLICY msh_delivery_event_read_partner_admin
ON public.delivery_events FOR SELECT TO authenticated
USING (
  public.is_admin()
  OR actor_id = (SELECT auth.uid())
  OR EXISTS (
    SELECT 1 FROM public.orders o
    WHERE o.id = delivery_events.order_id
      AND o.assigned_partner_id = (SELECT auth.uid())
  )
);

-- GPS history is visible only to the assigned partner and Admin.
DROP POLICY IF EXISTS msh_delivery_location_read_partner_admin ON public.delivery_location_updates;
CREATE POLICY msh_delivery_location_read_partner_admin
ON public.delivery_location_updates FOR SELECT TO authenticated
USING (
  public.is_admin()
  OR partner_id = (SELECT auth.uid())
  OR EXISTS (
    SELECT 1 FROM public.orders o
    WHERE o.id = delivery_location_updates.order_id
      AND o.assigned_partner_id = (SELECT auth.uid())
  )
);

-- Partner can read only own payout records; Admin can inspect all.
DROP POLICY IF EXISTS msh_delivery_payout_read_partner_admin ON public.partner_payouts;
CREATE POLICY msh_delivery_payout_read_partner_admin
ON public.partner_payouts FOR SELECT TO authenticated
USING (partner_id = (SELECT auth.uid()) OR public.is_admin());

GRANT SELECT ON public.delivery_partner_profiles,
                public.partner_order_offers,
                public.delivery_events,
                public.delivery_location_updates,
                public.partner_payouts
TO authenticated;
GRANT SELECT ON public.cod_ledger TO authenticated;

-- No direct browser-side mutations of delivery or COD financial tables.
REVOKE INSERT, UPDATE, DELETE ON public.delivery_partner_profiles FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.partner_order_offers FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.delivery_events FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.delivery_location_updates FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.partner_payouts FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.cod_ledger FROM anon, authenticated;

-- Submit/update own application. Approval remains Admin-only.
CREATE OR REPLACE FUNCTION public.delivery_partner_submit_application(
  p_vehicle_type text,
  p_vehicle_registration text
) RETURNS public.delivery_partner_profiles
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE
  v_uid uuid := auth.uid();
  v_profile public.profiles%ROWTYPE;
  v_result public.delivery_partner_profiles%ROWTYPE;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  SELECT * INTO v_profile FROM public.profiles WHERE id=v_uid FOR UPDATE;
  IF NOT FOUND OR v_profile.account_status <> 'active' THEN
    RAISE EXCEPTION 'Active account required' USING ERRCODE='42501';
  END IF;
  IF v_profile.app_role NOT IN ('customer','delivery_partner') THEN
    RAISE EXCEPTION 'This account cannot apply as a delivery partner' USING ERRCODE='42501';
  END IF;
  IF length(trim(coalesce(p_vehicle_type,''))) NOT BETWEEN 2 AND 60
     OR length(trim(coalesce(p_vehicle_registration,''))) NOT BETWEEN 3 AND 30 THEN
    RAISE EXCEPTION 'Valid vehicle type and registration are required' USING ERRCODE='22023';
  END IF;
  INSERT INTO public.delivery_partner_profiles
    (user_id, vehicle_type, vehicle_registration, identity_verification_status, availability, approved)
  VALUES (v_uid, trim(p_vehicle_type), upper(trim(p_vehicle_registration)), 'pending', 'offline', false)
  ON CONFLICT (user_id) DO UPDATE
    SET vehicle_type=EXCLUDED.vehicle_type,
        vehicle_registration=EXCLUDED.vehicle_registration
    WHERE public.delivery_partner_profiles.approved=false
      AND public.delivery_partner_profiles.identity_verification_status <> 'verified'
  RETURNING * INTO v_result;
  IF NOT FOUND THEN RAISE EXCEPTION 'An approved partner profile cannot be replaced'; END IF;
  INSERT INTO public.delivery_events(order_id, actor_id, event_type, note)
  SELECT NULL, v_uid, 'application_submitted', 'Delivery partner application submitted';
  RETURN v_result;
END
$fn$;

-- Admin-only approval/rejection. Role is granted only after approval.
CREATE OR REPLACE FUNCTION public.admin_review_delivery_partner(
  p_partner_id uuid,
  p_decision text
) RETURNS public.delivery_partner_profiles
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE v_result public.delivery_partner_profiles%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Admin permission required' USING ERRCODE='42501';
  END IF;
  IF p_decision NOT IN ('approved','rejected') THEN
    RAISE EXCEPTION 'Decision must be approved or rejected' USING ERRCODE='22023';
  END IF;
  UPDATE public.delivery_partner_profiles
    SET approved=(p_decision='approved'),
        identity_verification_status=CASE WHEN p_decision='approved' THEN 'verified' ELSE 'rejected' END,
        availability='offline'
    WHERE user_id=p_partner_id
    RETURNING * INTO v_result;
  IF NOT FOUND THEN RAISE EXCEPTION 'Delivery partner application not found'; END IF;
  UPDATE public.profiles
    SET app_role=CASE WHEN p_decision='approved' THEN 'delivery_partner' ELSE 'customer' END
    WHERE id=p_partner_id AND account_status='active';
  RETURN v_result;
END
$fn$;

-- Partner controls own availability only after Admin approval.
CREATE OR REPLACE FUNCTION public.delivery_partner_set_availability(p_availability text)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR public.current_app_role() <> 'delivery_partner' THEN
    RAISE EXCEPTION 'Approved delivery partner required' USING ERRCODE='42501';
  END IF;
  IF p_availability NOT IN ('online','offline') THEN
    RAISE EXCEPTION 'Availability must be online or offline' USING ERRCODE='22023';
  END IF;
  UPDATE public.delivery_partner_profiles
    SET availability=p_availability
    WHERE user_id=v_uid AND approved=true AND identity_verification_status='verified';
  IF NOT FOUND THEN RAISE EXCEPTION 'Approved delivery partner profile not found' USING ERRCODE='42501'; END IF;
  RETURN p_availability;
END
$fn$;

-- Accept/decline a specific offer. Acceptance is atomic and only one partner wins.
CREATE OR REPLACE FUNCTION public.delivery_partner_respond_to_offer(
  p_offer_id uuid,
  p_response text
) RETURNS public.partner_order_offers
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE
  v_uid uuid := auth.uid();
  v_offer public.partner_order_offers%ROWTYPE;
  v_profile public.delivery_partner_profiles%ROWTYPE;
  v_result public.partner_order_offers%ROWTYPE;
BEGIN
  IF v_uid IS NULL OR public.current_app_role() <> 'delivery_partner' THEN
    RAISE EXCEPTION 'Approved delivery partner required' USING ERRCODE='42501';
  END IF;
  IF p_response NOT IN ('accepted','declined') THEN
    RAISE EXCEPTION 'Response must be accepted or declined' USING ERRCODE='22023';
  END IF;
  SELECT * INTO v_profile FROM public.delivery_partner_profiles
    WHERE user_id=v_uid AND approved=true AND availability='online'
    FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Partner must be approved and online' USING ERRCODE='42501'; END IF;
  SELECT * INTO v_offer FROM public.partner_order_offers
    WHERE id=p_offer_id AND partner_id=v_uid AND response='offered'
    FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Offer is unavailable' USING ERRCODE='P0002'; END IF;

  IF p_response='accepted' THEN
    UPDATE public.orders
      SET assigned_partner_id=v_uid, updated_at=now()
      WHERE id=v_offer.order_id AND assigned_partner_id IS NULL
        AND order_status IN ('placed','accepted','packed');
    IF NOT FOUND THEN RAISE EXCEPTION 'Order has already been assigned or is not eligible' USING ERRCODE='40001'; END IF;
  END IF;
  UPDATE public.partner_order_offers
    SET response=p_response, responded_at=now()
    WHERE id=p_offer_id
    RETURNING * INTO v_result;
  INSERT INTO public.delivery_events(order_id,actor_id,event_type,note)
  VALUES (v_offer.order_id,v_uid,'offer_'||p_response,'Partner responded to delivery offer');
  RETURN v_result;
END
$fn$;

-- GPS writes are accepted only for an order assigned to this verified partner
-- while that order is in the delivery phase.
CREATE OR REPLACE FUNCTION public.delivery_partner_record_location(
  p_order_id uuid,
  p_latitude double precision,
  p_longitude double precision
) RETURNS bigint
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE v_uid uuid := auth.uid(); v_id bigint;
BEGIN
  IF v_uid IS NULL OR public.current_app_role() <> 'delivery_partner' THEN
    RAISE EXCEPTION 'Approved delivery partner required' USING ERRCODE='42501';
  END IF;
  IF p_latitude IS NULL OR p_latitude NOT BETWEEN -90 AND 90
     OR p_longitude IS NULL OR p_longitude NOT BETWEEN -180 AND 180 THEN
    RAISE EXCEPTION 'Invalid GPS coordinates' USING ERRCODE='22023';
  END IF;
  INSERT INTO public.delivery_location_updates(order_id,partner_id,latitude,longitude)
  SELECT o.id,v_uid,p_latitude,p_longitude
  FROM public.orders o
  JOIN public.delivery_partner_profiles d ON d.user_id=v_uid AND d.approved=true
  WHERE o.id=p_order_id AND o.assigned_partner_id=v_uid
    AND o.order_status IN ('picked_up','out_for_delivery');
  IF NOT FOUND THEN RAISE EXCEPTION 'No active delivery assigned to this partner' USING ERRCODE='42501'; END IF;
  SELECT id INTO v_id FROM public.delivery_location_updates
    WHERE order_id=p_order_id AND partner_id=v_uid
    ORDER BY recorded_at DESC,id DESC LIMIT 1;
  RETURN v_id;
END
$fn$;

-- Lock down function execution, then grant only the intended client entry points.
REVOKE ALL ON FUNCTION public.delivery_partner_submit_application(text,text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.admin_review_delivery_partner(uuid,text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.delivery_partner_set_availability(text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.delivery_partner_respond_to_offer(uuid,text) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.delivery_partner_record_location(uuid,double precision,double precision) FROM PUBLIC, anon, authenticated;

GRANT EXECUTE ON FUNCTION public.delivery_partner_submit_application(text,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_review_delivery_partner(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_partner_set_availability(text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_partner_respond_to_offer(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_partner_record_location(uuid,double precision,double precision) TO authenticated;

COMMIT;

-- Read-only post-check.
SELECT 'DELIVERY_RLS_POLICIES' AS section, tablename, policyname, permissive, roles, cmd
FROM pg_policies
WHERE schemaname='public'
  AND tablename IN ('delivery_partner_profiles','partner_order_offers','delivery_events','delivery_location_updates','partner_payouts')
ORDER BY tablename,policyname;

SELECT 'DELIVERY_RPC_PRIVILEGES' AS section, routine_name, grantee, privilege_type
FROM information_schema.routine_privileges
WHERE specific_schema='public'
  AND routine_name IN (
    'delivery_partner_submit_application',
    'admin_review_delivery_partner',
    'delivery_partner_set_availability',
    'delivery_partner_respond_to_offer',
    'delivery_partner_record_location'
  )
ORDER BY routine_name,grantee;
