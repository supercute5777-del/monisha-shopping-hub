-- Monisha Shopping Hub: atomic claim of an approved shop by its verified applicant.
-- TARGET: feature/supabase-admin-approval ONLY.
-- This file is a migration draft. It is NOT applied to Supabase by this commit.
--
-- Call path:
--   authenticated client -> claim-approved-shop Edge Function
--   Edge Function validates caller JWT and Auth email_confirmed_at,
--   then calls this RPC with the verified user id/email using service_role.
-- Never expose service_role in browser code.
--
-- Existing admin_review_shop_application() is intentionally unchanged.
-- Existing customer signup trigger is intentionally unchanged.
-- No application is approved/rejected by this migration.

BEGIN;

-- A shop can be traced to exactly one approved application.
ALTER TABLE public.shops
  ADD COLUMN IF NOT EXISTS source_application_id uuid;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_constraint
    WHERE conname = 'shops_source_application_id_fkey'
      AND conrelid = 'public.shops'::regclass
  ) THEN
    ALTER TABLE public.shops
      ADD CONSTRAINT shops_source_application_id_fkey
      FOREIGN KEY (source_application_id)
      REFERENCES public.shop_applications(id)
      ON DELETE RESTRICT;
  END IF;
END
$$;

CREATE UNIQUE INDEX IF NOT EXISTS shops_source_application_id_uidx
  ON public.shops(source_application_id)
  WHERE source_application_id IS NOT NULL;

CREATE OR REPLACE FUNCTION public.claim_approved_shop_for_verified_user(
  p_user_id uuid,
  p_verified_email text
)
RETURNS TABLE (
  shop_id uuid,
  application_id uuid,
  shop_name text,
  already_claimed boolean
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_email text;
  v_match_count integer;
  v_application public.shop_applications%ROWTYPE;
  v_existing public.shops%ROWTYPE;
  v_profile_role text;
BEGIN
  IF p_user_id IS NULL OR p_verified_email IS NULL
     OR btrim(p_verified_email) = '' THEN
    RAISE EXCEPTION 'Verified user id and email are required'
      USING ERRCODE = '22023';
  END IF;

  v_email := lower(btrim(p_verified_email));

  -- Serialize claims by user so concurrent requests cannot create two shops.
  PERFORM pg_advisory_xact_lock(hashtextextended(p_user_id::text, 0));

  -- Only the trusted Edge Function (service_role) may call this RPC.
  IF coalesce(auth.role(), '') <> 'service_role' THEN
    RAISE EXCEPTION 'Trusted server execution required'
      USING ERRCODE = '42501';
  END IF;

  SELECT count(*)::integer
    INTO v_match_count
  FROM public.shop_applications a
  WHERE lower(btrim(a.email)) = v_email
    AND a.application_status = 'approved';

  IF v_match_count = 0 THEN
    RAISE EXCEPTION 'No approved application matches this verified email'
      USING ERRCODE = 'P0002';
  ELSIF v_match_count > 1 THEN
    RAISE EXCEPTION 'Multiple approved applications match this email; admin review required'
      USING ERRCODE = '21000';
  END IF;

  SELECT a.*
    INTO v_application
  FROM public.shop_applications a
  WHERE lower(btrim(a.email)) = v_email
    AND a.application_status = 'approved'
  FOR UPDATE;

  SELECT p.app_role
    INTO v_profile_role
  FROM public.profiles p
  WHERE p.id = p_user_id
    AND p.account_status = 'active'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Active user profile not found'
      USING ERRCODE = '42501';
  END IF;

  IF v_profile_role NOT IN ('customer', 'shop_manager') THEN
    RAISE EXCEPTION 'This account role cannot claim a shop'
      USING ERRCODE = '42501';
  END IF;

  -- Idempotent retry: return the same shop only to its original owner.
  SELECT s.*
    INTO v_existing
  FROM public.shops s
  WHERE s.source_application_id = v_application.id;

  IF FOUND THEN
    IF v_existing.owner_id <> p_user_id THEN
      RAISE EXCEPTION 'This application has already been claimed'
        USING ERRCODE = '42501';
    END IF;

    RETURN QUERY
      SELECT v_existing.id, v_application.id, v_existing.shop_name, true;
    RETURN;
  END IF;

  -- A user cannot claim a second, unrelated application through this flow.
  IF EXISTS (
    SELECT 1
    FROM public.shops s
    WHERE s.owner_id = p_user_id
  ) THEN
    RAISE EXCEPTION 'This account already owns a shop'
      USING ERRCODE = '23505';
  END IF;

  INSERT INTO public.shops (
    id,
    owner_id,
    shop_name,
    description,
    phone,
    address,
    latitude,
    longitude,
    opening_hours,
    approval_status,
    admin_note,
    source_application_id,
    created_at,
    updated_at
  )
  VALUES (
    gen_random_uuid(),
    p_user_id,
    v_application.shop_name,
    v_application.description,
    v_application.phone,
    v_application.address,
    v_application.latitude,
    v_application.longitude,
    v_application.opening_hours,
    'approved',
    v_application.admin_note,
    v_application.id,
    now(),
    now()
  )
  RETURNING * INTO v_existing;

  UPDATE public.profiles
     SET app_role = 'shop_manager',
         updated_at = now()
   WHERE id = p_user_id
     AND account_status = 'active';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Could not activate shop-manager role'
      USING ERRCODE = '42501';
  END IF;

  RETURN QUERY
    SELECT v_existing.id, v_application.id, v_existing.shop_name, false;
END;
$function$;

REVOKE ALL ON FUNCTION public.claim_approved_shop_for_verified_user(uuid, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.claim_approved_shop_for_verified_user(uuid, text) FROM anon;
REVOKE ALL ON FUNCTION public.claim_approved_shop_for_verified_user(uuid, text) FROM authenticated;
GRANT EXECUTE ON FUNCTION public.claim_approved_shop_for_verified_user(uuid, text) TO service_role;

COMMIT;

-- Read-only verification after applying this migration:
SELECT
  p.oid::regprocedure AS function_signature,
  p.prosecdef AS security_definer,
  has_function_privilege('anon', p.oid, 'EXECUTE') AS anon_can_execute,
  has_function_privilege('authenticated', p.oid, 'EXECUTE') AS authenticated_can_execute,
  has_function_privilege('service_role', p.oid, 'EXECUTE') AS service_role_can_execute
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname = 'claim_approved_shop_for_verified_user';

SELECT column_name, data_type, is_nullable
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name = 'shops'
  AND column_name = 'source_application_id';
