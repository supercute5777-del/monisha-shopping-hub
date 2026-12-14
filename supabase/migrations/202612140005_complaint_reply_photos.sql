-- Private evidence photo upload for complaint replies (maximum 3 images per reply).
BEGIN;
ALTER TABLE public.complaint_messages
  ADD COLUMN IF NOT EXISTS image_paths text[] NOT NULL DEFAULT '{}';

INSERT INTO storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
VALUES ('complaint-evidence','complaint-evidence',false,5242880,ARRAY['image/jpeg','image/png','image/webp'])
ON CONFLICT (id) DO UPDATE SET
  public=false,
  file_size_limit=5242880,
  allowed_mime_types=ARRAY['image/jpeg','image/png','image/webp'];

DROP POLICY IF EXISTS complaint_evidence_customer_upload ON storage.objects;
CREATE POLICY complaint_evidence_customer_upload ON storage.objects
FOR INSERT TO authenticated
WITH CHECK (
  bucket_id='complaint-evidence'
  AND (storage.foldername(name))[1]=auth.uid()::text
);

DROP POLICY IF EXISTS complaint_evidence_owner_or_admin_read ON storage.objects;
CREATE POLICY complaint_evidence_owner_or_admin_read ON storage.objects
FOR SELECT TO authenticated
USING (
  bucket_id='complaint-evidence'
  AND (
    (storage.foldername(name))[1]=auth.uid()::text
    OR public.is_admin()
  )
);

CREATE OR REPLACE FUNCTION public.customer_reply_to_complaint(
  p_complaint_id uuid,
  p_message text,
  p_image_paths text[] DEFAULT '{}'::text[]
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $fn$
DECLARE v_uid uuid := auth.uid(); v_role text; v_account_status text; v_status text; v_message_id uuid; v_paths text[]:=COALESCE(p_image_paths,'{}'::text[]);
BEGIN
  IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
  SELECT app_role,account_status INTO v_role,v_account_status FROM public.profiles WHERE id=v_uid;
  IF v_account_status IS DISTINCT FROM 'active' OR v_role IS DISTINCT FROM 'customer' THEN
    RAISE EXCEPTION 'Active customer account required' USING ERRCODE='42501';
  END IF;
  IF nullif(btrim(p_message),'') IS NULL OR length(p_message)>3000 THEN
    RAISE EXCEPTION 'Reply must contain 1 to 3000 characters' USING ERRCODE='22023';
  END IF;
  IF cardinality(v_paths)>3 THEN RAISE EXCEPTION 'Maximum 3 photos are allowed' USING ERRCODE='22023'; END IF;
  IF EXISTS (
    SELECT 1 FROM unnest(v_paths) p
    WHERE p !~ ('^'||v_uid::text||'/'||p_complaint_id::text||'/[A-Za-z0-9._-]+$')
  ) THEN RAISE EXCEPTION 'Invalid complaint photo path' USING ERRCODE='22023'; END IF;
  SELECT status INTO v_status FROM public.complaints WHERE id=p_complaint_id AND raised_by=v_uid FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Complaint not found' USING ERRCODE='P0002'; END IF;
  IF v_status <> 'awaiting_response' THEN RAISE EXCEPTION 'Admin has not requested more information for this complaint' USING ERRCODE='22023'; END IF;
  IF cardinality(v_paths)>0 AND (
    SELECT count(*) FROM storage.objects o
    WHERE o.bucket_id='complaint-evidence' AND o.name=ANY(v_paths)
  )<>cardinality(v_paths) THEN RAISE EXCEPTION 'One or more uploaded photos could not be verified' USING ERRCODE='22023'; END IF;
  INSERT INTO public.complaint_messages(complaint_id,sender_id,sender_role,message,image_paths)
  VALUES(p_complaint_id,v_uid,'customer',btrim(p_message),v_paths)
  RETURNING id INTO v_message_id;
  RETURN jsonb_build_object('success',true,'message_id',v_message_id,'photo_count',cardinality(v_paths));
END
$fn$;

CREATE OR REPLACE FUNCTION public.customer_list_own_complaints(p_limit integer DEFAULT 50)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER
SET search_path = public, pg_temp
AS $fn$
DECLARE v_uid uuid:=auth.uid(); v_role text; v_account_status text; v_result jsonb;
BEGIN
 IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
 SELECT app_role,account_status INTO v_role,v_account_status FROM public.profiles WHERE id=v_uid;
 IF v_account_status IS DISTINCT FROM 'active' OR v_role IS DISTINCT FROM 'customer' THEN RAISE EXCEPTION 'Active customer account required' USING ERRCODE='42501'; END IF;
 SELECT COALESCE(jsonb_agg(jsonb_build_object('id',q.id,'complaint_type',q.complaint_type,'description',q.description,'status',q.status,'admin_decision',q.admin_decision,'created_at',q.created_at,'messages',q.messages) ORDER BY q.created_at DESC),'[]'::jsonb)
 INTO v_result FROM (
  SELECT c.id,c.complaint_type,c.description,c.status,c.admin_decision,c.created_at,
   COALESCE((SELECT jsonb_agg(jsonb_build_object('sender_role',m.sender_role,'message',m.message,'image_paths',m.image_paths,'created_at',m.created_at) ORDER BY m.created_at) FROM public.complaint_messages m WHERE m.complaint_id=c.id),'[]'::jsonb) messages
  FROM public.complaints c WHERE c.raised_by=v_uid ORDER BY c.created_at DESC LIMIT LEAST(GREATEST(COALESCE(p_limit,50),1),100)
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
 IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'Admin access required' USING ERRCODE='42501'; END IF;
 SELECT COALESCE(jsonb_agg(to_jsonb(q) ORDER BY q.created_at DESC),'[]'::jsonb) INTO v_rows FROM (
  SELECT c.id,c.raised_by,c.subject_role,c.order_id,c.shop_id,c.product_id,c.complaint_type,c.description,c.evidence_urls,c.status,c.admin_decision,c.resolved_by,c.created_at,c.updated_at,p.full_name reporter_name,p.phone reporter_phone,
   COALESCE((SELECT jsonb_agg(jsonb_build_object('sender_role',m.sender_role,'message',m.message,'image_paths',m.image_paths,'created_at',m.created_at) ORDER BY m.created_at) FROM public.complaint_messages m WHERE m.complaint_id=c.id),'[]'::jsonb) messages
  FROM public.complaints c LEFT JOIN public.profiles p ON p.id=c.raised_by ORDER BY c.created_at DESC LIMIT GREATEST(1,LEAST(COALESCE(p_limit,100),200))
 ) q;
 RETURN v_rows;
END
$fn$;
REVOKE ALL ON FUNCTION public.customer_reply_to_complaint(uuid,text,text[]) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.customer_reply_to_complaint(uuid,text,text[]) TO authenticated;
COMMIT;
