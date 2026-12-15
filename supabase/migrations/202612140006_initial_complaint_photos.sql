-- Initial complaint submission with up to three private evidence photos.
BEGIN;
DO $guard$
BEGIN
 IF to_regclass('public.complaints') IS NULL OR to_regclass('public.complaint_messages') IS NULL
    OR to_regclass('storage.objects') IS NULL THEN
   RAISE EXCEPTION 'Complaint, message, or Storage objects table is missing';
 END IF;
 IF NOT EXISTS (SELECT 1 FROM information_schema.columns WHERE table_schema='public' AND table_name='complaint_messages' AND column_name='image_paths') THEN
   RAISE EXCEPTION 'Run the complaint reply photo migration first';
 END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public.customer_submit_complaint(
 p_complaint_type text,
 p_description text,
 p_order_id uuid DEFAULT NULL,
 p_image_paths text[] DEFAULT '{}'::text[]
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path=public,pg_temp
AS $fn$
DECLARE
 v_uid uuid:=auth.uid(); v_role text; v_account_status text; v_subject_role text;
 v_id uuid; v_paths text[]:=COALESCE(p_image_paths,'{}'::text[]);
BEGIN
 IF v_uid IS NULL THEN RAISE EXCEPTION 'Sign in required' USING ERRCODE='42501'; END IF;
 SELECT app_role,account_status INTO v_role,v_account_status FROM public.profiles WHERE id=v_uid;
 IF v_account_status IS DISTINCT FROM 'active' OR v_role IS NULL
    OR v_role NOT IN ('customer','delivery_partner','shopkeeper') THEN
   RAISE EXCEPTION 'Active account required' USING ERRCODE='42501';
 END IF;
 v_subject_role:=CASE WHEN v_role='shopkeeper' THEN 'shopkeeper' ELSE v_role END;
 IF nullif(btrim(p_complaint_type),'') IS NULL OR length(p_complaint_type)>100
    OR nullif(btrim(p_description),'') IS NULL OR length(p_description)>5000 THEN
   RAISE EXCEPTION 'Complaint type and description are required; description limit is 5000 characters' USING ERRCODE='22023';
 END IF;
 IF cardinality(v_paths)>3 THEN RAISE EXCEPTION 'Maximum 3 photos are allowed' USING ERRCODE='22023'; END IF;
 IF EXISTS (SELECT 1 FROM unnest(v_paths) p WHERE p !~ ('^'||v_uid::text||'/initial/[A-Za-z0-9._-]+$')) THEN
   RAISE EXCEPTION 'Invalid initial complaint photo path' USING ERRCODE='22023';
 END IF;
 IF cardinality(v_paths)>0 AND (
   SELECT count(*) FROM storage.objects o
   WHERE o.bucket_id='complaint-evidence' AND o.name=ANY(v_paths)
 )<>cardinality(v_paths) THEN
   RAISE EXCEPTION 'One or more complaint photos could not be verified' USING ERRCODE='22023';
 END IF;
 IF p_order_id IS NOT NULL AND NOT EXISTS (
   SELECT 1 FROM public.orders o WHERE o.id=p_order_id
    AND (o.customer_id=v_uid OR o.assigned_partner_id=v_uid)
 ) THEN RAISE EXCEPTION 'Order is not related to your account' USING ERRCODE='42501'; END IF;

 INSERT INTO public.complaints(raised_by,subject_role,order_id,complaint_type,description)
 VALUES(v_uid,v_subject_role,p_order_id,btrim(p_complaint_type),btrim(p_description))
 RETURNING id INTO v_id;

 IF cardinality(v_paths)>0 THEN
  INSERT INTO public.complaint_messages(complaint_id,sender_id,sender_role,message,image_paths)
  VALUES(v_id,v_uid,'customer','প্রাথমিক অভিযোগের সঙ্গে পাঠানো ছবি',v_paths);
 END IF;
 RETURN jsonb_build_object('success',true,'complaint_id',v_id,'status','open','photo_count',cardinality(v_paths));
END
$fn$;

REVOKE ALL ON FUNCTION public.customer_submit_complaint(text,text,uuid) FROM PUBLIC,anon,authenticated;
DROP FUNCTION IF EXISTS public.customer_submit_complaint(text,text,uuid);
REVOKE ALL ON FUNCTION public.customer_submit_complaint(text,text,uuid,text[]) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.customer_submit_complaint(text,text,uuid,text[]) TO authenticated;
COMMIT;
