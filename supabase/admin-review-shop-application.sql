-- Monisha Shopping Hub: secure Admin review RPC for shop applications
-- Review-only: this changes application_status and review metadata.
-- It does NOT create a shop row or a shop-manager Auth account.
-- Run once in Supabase SQL Editor after reviewing the function.

CREATE OR REPLACE FUNCTION public.admin_review_shop_application(
  p_application_id uuid,
  p_decision text,
  p_admin_note text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Admin access required'
      USING ERRCODE = '42501';
  END IF;

  IF p_decision NOT IN ('approved', 'rejected') THEN
    RAISE EXCEPTION 'Decision must be approved or rejected'
      USING ERRCODE = '22023';
  END IF;

  UPDATE public.shop_applications
  SET application_status = p_decision,
      admin_note = NULLIF(btrim(p_admin_note), ''),
      reviewed_by = auth.uid(),
      reviewed_at = now(),
      updated_at = now()
  WHERE id = p_application_id
    AND application_status = 'pending';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Application not found or is no longer pending'
      USING ERRCODE = 'P0002';
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_review_shop_application(uuid, text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_review_shop_application(uuid, text, text) FROM anon;
GRANT EXECUTE ON FUNCTION public.admin_review_shop_application(uuid, text, text) TO authenticated;
