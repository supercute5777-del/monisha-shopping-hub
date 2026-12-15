-- MONISHA SHOPPING HUB — STAGING DELIVERY PARTNER PHASE 2
-- Adds guarded pickup and out-for-delivery transitions.
-- Staging only. Does not complete orders or handle OTP/payouts.

BEGIN;

DO $guard$
BEGIN
  IF to_regclass('public.orders') IS NULL
     OR to_regclass('public.delivery_partner_profiles') IS NULL
     OR to_regclass('public.delivery_events') IS NULL
     OR to_regprocedure('public.current_app_role()') IS NULL THEN
    RAISE EXCEPTION 'Delivery Phase 2 aborted: required Staging schema is missing.';
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public.delivery_partner_start_pickup(p_order_id uuid)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR public.current_app_role() <> 'delivery_partner' THEN
    RAISE EXCEPTION 'Approved delivery partner required' USING ERRCODE='42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.delivery_partner_profiles d
    WHERE d.user_id=v_uid AND d.approved=true
      AND d.identity_verification_status='verified'
  ) THEN
    RAISE EXCEPTION 'Verified delivery partner required' USING ERRCODE='42501';
  END IF;
  UPDATE public.orders
    SET order_status='picked_up', updated_at=now()
    WHERE id=p_order_id AND assigned_partner_id=v_uid
      AND order_status='packed';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Only a packed order assigned to you can be picked up' USING ERRCODE='42501';
  END IF;
  INSERT INTO public.delivery_events(order_id,actor_id,event_type,note)
  VALUES(p_order_id,v_uid,'picked_up','Partner confirmed pickup');
  RETURN 'picked_up';
END
$fn$;

CREATE OR REPLACE FUNCTION public.delivery_partner_mark_out_for_delivery(p_order_id uuid)
RETURNS text
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE v_uid uuid := auth.uid();
BEGIN
  IF v_uid IS NULL OR public.current_app_role() <> 'delivery_partner' THEN
    RAISE EXCEPTION 'Approved delivery partner required' USING ERRCODE='42501';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.delivery_partner_profiles d
    WHERE d.user_id=v_uid AND d.approved=true
      AND d.identity_verification_status='verified'
  ) THEN
    RAISE EXCEPTION 'Verified delivery partner required' USING ERRCODE='42501';
  END IF;
  UPDATE public.orders
    SET order_status='out_for_delivery', updated_at=now()
    WHERE id=p_order_id AND assigned_partner_id=v_uid
      AND order_status='picked_up';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order must be picked up by you before going out for delivery' USING ERRCODE='42501';
  END IF;
  INSERT INTO public.delivery_events(order_id,actor_id,event_type,note)
  VALUES(p_order_id,v_uid,'out_for_delivery','Partner started customer delivery');
  RETURN 'out_for_delivery';
END
$fn$;

REVOKE ALL ON FUNCTION public.delivery_partner_start_pickup(uuid) FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.delivery_partner_mark_out_for_delivery(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_partner_start_pickup(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_partner_mark_out_for_delivery(uuid) TO authenticated;

COMMIT;

-- Read-only verification of function privileges.
SELECT routine_name, grantee, privilege_type
FROM information_schema.routine_privileges
WHERE specific_schema='public'
  AND routine_name IN ('delivery_partner_start_pickup','delivery_partner_mark_out_for_delivery')
ORDER BY routine_name,grantee;
