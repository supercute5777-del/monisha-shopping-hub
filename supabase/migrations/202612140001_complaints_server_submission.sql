-- MONISHA SHOPPING HUB — COMPLAINTS SERVER SUBMISSION (STAGING-FIRST DRAFT)
-- Target: Staging Supabase hagyetelvyadnuqtqxlr only.
-- This file is source code only. It has NOT been applied to any database.
-- Guarded against schema mismatch; never run on Production.
-- Uses the existing complaints table contract from Monisha_Shopping_Hub_Core_Database.sql.

BEGIN;

DO $guard$
BEGIN
  IF to_regclass('public.complaints') IS NULL
     OR to_regclass('public.profiles') IS NULL
     OR to_regprocedure('public.is_admin()') IS NULL THEN
    RAISE EXCEPTION 'Complaint backend aborted: expected complaints/profiles tables or is_admin() are missing.';
  END IF;

  IF EXISTS (
    SELECT 1 FROM (VALUES
      ('complaints','id'),('complaints','raised_by'),
      ('complaints','subject_role'),('complaints','order_id'),
      ('complaints','complaint_type'),('complaints','description'),
      ('complaints','status'),('complaints','admin_decision'),
      ('complaints','resolved_by'),('complaints','created_at'),
      ('complaints','updated_at'),('profiles','id'),
      ('profiles','app_role'),('profiles','account_status')
    ) AS required(table_name,column_name)
    WHERE NOT EXISTS (
      SELECT 1 FROM information_schema.columns c
      WHERE c.table_schema='public'
        AND c.table_name=required.table_name
        AND c.column_name=required.column_name
    )
  ) THEN
    RAISE EXCEPTION 'Complaint backend aborted: one or more expected columns are missing; inspect live Staging schema first.';
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public.customer_submit_complaint(
  p_complaint_type text,
  p_description text,
  p_order_id uuid DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $fn$
DECLARE
  v_uid uuid := auth.uid();
  v_role text;
  v_subject_role text;
  v_status text;
  v_id uuid;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Sign in required' USING ERRCODE='42501';
  END IF;

  SELECT app_role, account_status INTO v_role, v_status
  FROM public.profiles WHERE id=v_uid;

  IF v_status IS DISTINCT FROM 'active'
     OR v_role IS NULL
     OR v_role NOT IN ('customer','delivery_partner','shopkeeper') THEN
    RAISE EXCEPTION 'Active customer, shopkeeper or delivery partner account required' USING ERRCODE='42501';
  END IF;
  -- Core schema's complaints.subject_role constraint uses shopkeeper (not shop_manager).
  v_subject_role := CASE WHEN v_role='shopkeeper' THEN 'shopkeeper' ELSE v_role END;

  IF nullif(btrim(p_complaint_type),'') IS NULL
     OR length(p_complaint_type)>100
     OR nullif(btrim(p_description),'') IS NULL
     OR length(p_description)>5000 THEN
    RAISE EXCEPTION 'Complaint type and description are required; description limit is 5000 characters' USING ERRCODE='22023';
  END IF;

  IF p_order_id IS NOT NULL AND NOT EXISTS (
    SELECT 1 FROM public.orders o
    WHERE o.id=p_order_id
      AND (o.customer_id=v_uid OR o.assigned_partner_id=v_uid)
  ) THEN
    RAISE EXCEPTION 'Order is not related to your account' USING ERRCODE='42501';
  END IF;

  INSERT INTO public.complaints(raised_by,subject_role,order_id,complaint_type,description)
  VALUES(v_uid,v_subject_role,p_order_id,btrim(p_complaint_type),btrim(p_description))
  RETURNING id INTO v_id;

  RETURN jsonb_build_object('success',true,'complaint_id',v_id,'status','open');
END
$fn$;

REVOKE ALL ON FUNCTION public.customer_submit_complaint(text,text,uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.customer_submit_complaint(text,text,uuid) TO authenticated;

COMMIT;

-- No direct table INSERT/UPDATE grants are changed here because the live Staging
-- privilege inventory must be reviewed first. Admin review UI and resolution RPC
-- are a separate phase; this migration only replaces local-only customer submission.
