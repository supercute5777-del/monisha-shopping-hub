-- Monisha Shopping Hub: secure Admin review RPC
-- Run once in Supabase SQL Editor. This migration only enables approve/reject
-- of existing shop_applications. It does NOT create manager accounts or shops.
-- Requires the existing public.is_admin() helper and the documented table columns.

BEGIN;

CREATE OR REPLACE FUNCTION public.admin_review_shop_application(
  p_application_id uuid,
  p_decision text,
  p_admin_note text DEFAULT NULL
)
RETURNS TABLE (
  id uuid,
  application_status text,
  reviewed_by uuid,
  reviewed_at timestamptz
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_actor uuid := auth.uid();
BEGIN
  IF v_actor IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE = '42501';
  END IF;

  IF NOT public.is_admin() THEN
    RAISE EXCEPTION 'Admin permission required' USING ERRCODE = '42501';
  END IF;

  IF p_decision NOT IN ('approved', 'rejected') THEN
    RAISE EXCEPTION 'Decision must be approved or rejected' USING ERRCODE = '22023';
  END IF;

  RETURN QUERY
  UPDATE public.shop_applications AS a
     SET application_status = p_decision,
         admin_note = NULLIF(btrim(p_admin_note), ''),
         reviewed_by = v_actor,
         reviewed_at = now(),
         updated_at = now()
   WHERE a.id = p_application_id
     AND a.application_status = 'pending'
  RETURNING a.id, a.application_status, a.reviewed_by, a.reviewed_at;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Pending application not found or already reviewed'
      USING ERRCODE = 'P0002';
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_review_shop_application(uuid, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_review_shop_application(uuid, text, text) FROM anon;
GRANT EXECUTE ON FUNCTION public.admin_review_shop_application(uuid, text, text) TO authenticated;

COMMIT;

-- Read-only verification after running:
SELECT p.oid::regprocedure AS function_signature,
       p.prosecdef AS security_definer,
       p.proconfig AS function_settings,
       has_function_privilege('anon', p.oid, 'EXECUTE') AS anon_can_execute,
       has_function_privilege('authenticated', p.oid, 'EXECUTE') AS authenticated_can_execute
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname = 'admin_review_shop_application';
