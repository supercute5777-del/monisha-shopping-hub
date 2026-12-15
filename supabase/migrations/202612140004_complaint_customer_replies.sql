-- Complaint conversation: customer replies when Admin requests more information.
BEGIN;
DO $guard$
BEGIN
  IF to_regclass('public.complaints') IS NULL OR to_regclass('public.profiles') IS NULL THEN
    RAISE EXCEPTION 'Required complaints/profiles tables are missing';
  END IF;
  IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='complaints' AND column_name='id')
     OR NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='complaints' AND column_name='raised_by')
     OR NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='complaints' AND column_name='status') THEN
    RAISE EXCEPTION 'Required complaint columns are missing';
  END IF;
END
$guard$;

CREATE TABLE IF NOT EXISTS public.complaint_messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  complaint_id uuid NOT NULL REFERENCES public.complaints(id) ON DELETE CASCADE,
  sender_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  sender_role text NOT NULL CHECK (sender_role IN ('customer','admin')),
  message text NOT NULL CHECK (length(btrim(message)) BETWEEN 1 AND 3000),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS complaint_messages_complaint_created_idx
  ON public.complaint_messages(complaint_id, created_at);

ALTER TABLE public.complaint_messages ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.complaint_messages FROM PUBLIC, anon, authenticated;

CREATE OR REPLACE FUNCTION public.customer_reply_to_complaint(
  p_complaint_id uuid,
  p_message text
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $fn$
DECLARE v_uid uuid := auth.uid(); v_role text; v_account_status text; v_status text; v_message_id uuid;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  SELECT app_role, account_status INTO v_role, v_account_status
  FROM public.profiles WHERE id=v_uid;
  IF v_account_status IS DISTINCT FROM 'active' OR v_role IS DISTINCT FROM 'customer' THEN
    RAISE EXCEPTION 'Active customer account required' USING ERRCODE='42501';
  END IF;
  IF nullif(btrim(p_message),'') IS NULL OR length(p_message)>3000 THEN
    RAISE EXCEPTION 'Reply must contain 1 to 3000 characters' USING ERRCODE='22023';
  END IF;
  SELECT status INTO v_status FROM public.complaints
  WHERE id=p_complaint_id AND raised_by=v_uid FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Complaint not found' USING ERRCODE='P0002'; END IF;
  IF v_status <> 'awaiting_response' THEN
    RAISE EXCEPTION 'Admin has not requested more information for this complaint' USING ERRCODE='22023';
  END IF;
  INSERT INTO public.complaint_messages(complaint_id,sender_id,sender_role,message)
  VALUES(p_complaint_id,v_uid,'customer',btrim(p_message))
  RETURNING id INTO v_message_id;
  RETURN jsonb_build_object('success',true,'message_id',v_message_id);
END
$fn$;

CREATE OR REPLACE FUNCTION public.customer_list_own_complaints(p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $fn$
DECLARE v_uid uuid := auth.uid(); v_role text; v_account_status text; v_result jsonb;
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  SELECT app_role,account_status INTO v_role,v_account_status FROM public.profiles WHERE id=v_uid;
  IF v_account_status IS DISTINCT FROM 'active' OR v_role IS DISTINCT FROM 'customer' THEN
    RAISE EXCEPTION 'Active customer account required' USING ERRCODE='42501';
  END IF;
  SELECT COALESCE(jsonb_agg(jsonb_build_object(
    'id',q.id,'complaint_type',q.complaint_type,'description',q.description,
    'status',q.status,'admin_decision',q.admin_decision,'created_at',q.created_at,
    'messages',q.messages
  ) ORDER BY q.created_at DESC),'[]'::jsonb)
  INTO v_result
  FROM (
    SELECT c.id,c.complaint_type,c.description,c.status,c.admin_decision,c.created_at,
      COALESCE((SELECT jsonb_agg(jsonb_build_object('sender_role',m.sender_role,'message',m.message,'created_at',m.created_at) ORDER BY m.created_at)
        FROM public.complaint_messages m WHERE m.complaint_id=c.id),'[]'::jsonb) AS messages
    FROM public.complaints c WHERE c.raised_by=v_uid
    ORDER BY c.created_at DESC LIMIT LEAST(GREATEST(COALESCE(p_limit,50),1),100)
  ) q;
  RETURN v_result;
END
$fn$;

CREATE OR REPLACE FUNCTION public.admin_list_complaints(p_limit integer DEFAULT 100)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $fn$
DECLARE v_rows jsonb;
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Admin access required' USING ERRCODE='42501';
  END IF;
  SELECT COALESCE(jsonb_agg(to_jsonb(q) ORDER BY q.created_at DESC),'[]'::jsonb)
  INTO v_rows FROM (
    SELECT c.id,c.raised_by,c.subject_role,c.order_id,c.shop_id,c.product_id,
      c.complaint_type,c.description,c.evidence_urls,c.status,c.admin_decision,
      c.resolved_by,c.created_at,c.updated_at,p.full_name AS reporter_name,p.phone AS reporter_phone,
      COALESCE((SELECT jsonb_agg(jsonb_build_object('sender_role',m.sender_role,'message',m.message,'created_at',m.created_at) ORDER BY m.created_at)
        FROM public.complaint_messages m WHERE m.complaint_id=c.id),'[]'::jsonb) AS messages
    FROM public.complaints c LEFT JOIN public.profiles p ON p.id=c.raised_by
    ORDER BY c.created_at DESC LIMIT GREATEST(1,LEAST(COALESCE(p_limit,100),200))
  ) q;
  RETURN v_rows;
END
$fn$;

REVOKE ALL ON FUNCTION public.customer_reply_to_complaint(uuid,text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.customer_list_own_complaints(integer) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.admin_list_complaints(integer) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.customer_reply_to_complaint(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.customer_list_own_complaints(integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_complaints(integer) TO authenticated;
COMMIT;
