-- MONISHA SHOPPING HUB — ADMIN COMPLAINT REVIEW RPCs
-- Staging-first source migration. NOT APPLIED to any Supabase project.
-- Production must remain untouched until Staging validation passes.

BEGIN;

DO $guard$
BEGIN
  IF to_regclass('public.complaints') IS NULL
     OR to_regclass('public.profiles') IS NULL
     OR to_regprocedure('public.is_admin()') IS NULL THEN
    RAISE EXCEPTION 'Admin complaint review aborted: required table/function missing.';
  END IF;
  IF EXISTS (
    SELECT 1 FROM (VALUES
      ('complaints','id'),('complaints','raised_by'),('complaints','subject_role'),
      ('complaints','order_id'),('complaints','complaint_type'),('complaints','description'),
      ('complaints','status'),('complaints','admin_decision'),('complaints','resolved_by'),
      ('complaints','created_at'),('complaints','updated_at'),
      ('profiles','id'),('profiles','app_role'),('profiles','account_status')
    ) AS required(table_name,column_name)
    WHERE NOT EXISTS (
      SELECT 1 FROM information_schema.columns c
      WHERE c.table_schema='public' AND c.table_name=required.table_name
        AND c.column_name=required.column_name
    )
  ) THEN
    RAISE EXCEPTION 'Admin complaint review aborted: required columns missing.';
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public.admin_list_complaints(p_limit integer DEFAULT 100)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $fn$
DECLARE v_rows jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Admin access required' USING ERRCODE='42501';
  END IF;
  SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.created_at DESC),'[]'::jsonb)
  INTO v_rows
  FROM (
    SELECT c.id,c.raised_by,c.subject_role,c.order_id,c.shop_id,c.product_id,
           c.complaint_type,c.description,c.evidence_urls,c.status,
           c.admin_decision,c.resolved_by,c.created_at,c.updated_at,
           p.full_name AS reporter_name,p.phone AS reporter_phone
    FROM public.complaints c
    LEFT JOIN public.profiles p ON p.id=c.raised_by
    ORDER BY c.created_at DESC
    LIMIT greatest(1,least(coalesce(p_limit,100),200))
  ) q;
  RETURN v_rows;
END
$fn$;

CREATE OR REPLACE FUNCTION public.admin_review_complaint(
  p_complaint_id uuid,
  p_decision text,
  p_admin_note text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $fn$
DECLARE v_uid uuid := auth.uid(); v_status text;
BEGIN
  IF v_uid IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Admin access required' USING ERRCODE='42501';
  END IF;
  IF p_decision NOT IN ('under_review','resolved','rejected','awaiting_response') THEN
    RAISE EXCEPTION 'Invalid complaint decision' USING ERRCODE='22023';
  END IF;
  IF p_admin_note IS NOT NULL AND length(p_admin_note)>3000 THEN
    RAISE EXCEPTION 'Admin note is too long' USING ERRCODE='22023';
  END IF;

  UPDATE public.complaints
  SET status=p_decision,
      admin_decision=nullif(btrim(coalesce(p_admin_note,'')),''),
      resolved_by=CASE WHEN p_decision IN ('resolved','rejected') THEN v_uid ELSE resolved_by END,
      updated_at=now()
  WHERE id=p_complaint_id
  RETURNING status INTO v_status;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Complaint not found' USING ERRCODE='P0002';
  END IF;
  RETURN jsonb_build_object('success',true,'complaint_id',p_complaint_id,'status',v_status);
END
$fn$;

REVOKE ALL ON FUNCTION public.admin_list_complaints(integer) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.admin_review_complaint(uuid,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.admin_list_complaints(integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_review_complaint(uuid,text,text) TO authenticated;

COMMIT;
