-- Customer-facing complaint history. Read-only; each caller sees only their own complaints.
DO $$
BEGIN
  IF to_regclass('public.complaints') IS NULL OR to_regclass('public.profiles') IS NULL THEN
    RAISE EXCEPTION 'Required complaints/profiles tables are missing';
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='complaints'
      AND column_name IN ('id','raised_by','complaint_type','description','status','admin_decision','created_at')
    GROUP BY table_name HAVING count(*)=7
  ) THEN
    RAISE EXCEPTION 'Required complaints columns are missing';
  END IF;
END $$;

CREATE OR REPLACE FUNCTION public.customer_list_own_complaints(p_limit integer DEFAULT 50)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_role text;
  v_status text;
  v_result jsonb;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501';
  END IF;

  SELECT app_role, account_status INTO v_role, v_status
  FROM public.profiles WHERE id = v_uid;

  IF v_status IS DISTINCT FROM 'active'
     OR v_role IS NULL
     OR v_role NOT IN ('customer','shopkeeper','delivery_partner') THEN
    RAISE EXCEPTION 'Active account required' USING ERRCODE='42501';
  END IF;

  SELECT COALESCE(
    jsonb_agg(
      jsonb_build_object(
        'id', q.id,
        'complaint_type', q.complaint_type,
        'description', q.description,
        'status', q.status,
        'admin_decision', q.admin_decision,
        'created_at', q.created_at
      ) ORDER BY q.created_at DESC
    ),
    '[]'::jsonb
  )
  INTO v_result
  FROM (
    SELECT id, complaint_type, description, status, admin_decision, created_at
    FROM public.complaints
    WHERE raised_by = v_uid
    ORDER BY created_at DESC
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 50), 1), 100)
  ) q;

  RETURN v_result;
END;
$function$;

REVOKE ALL ON FUNCTION public.customer_list_own_complaints(integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.customer_list_own_complaints(integer) TO authenticated;
