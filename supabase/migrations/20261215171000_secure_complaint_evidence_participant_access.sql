BEGIN;
CREATE OR REPLACE FUNCTION public.msh_can_read_complaint_evidence(p_object_name text)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path=''
AS $fn$
 SELECT auth.uid() IS NOT NULL AND EXISTS(
   SELECT 1
   FROM public.complaint_messages m
   JOIN public.complaints c ON c.id=m.complaint_id
   WHERE p_object_name=ANY(m.image_paths)
     AND c.raised_by=auth.uid()
     AND c.subject_role IN ('customer','shop_manager','delivery_partner')
 );
$fn$;
REVOKE ALL ON FUNCTION public.msh_can_read_complaint_evidence(text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.msh_can_read_complaint_evidence(text) TO authenticated;
DROP POLICY IF EXISTS msh_stg_complaint_message_participant_read ON storage.objects;
CREATE POLICY msh_stg_complaint_message_participant_read ON storage.objects
FOR SELECT TO authenticated
USING (
 bucket_id='complaint-evidence'
 AND public.msh_can_read_complaint_evidence(name)
);
COMMIT;
