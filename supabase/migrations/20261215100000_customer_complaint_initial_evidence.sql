CREATE OR REPLACE FUNCTION public.customer_list_own_complaints(p_limit integer DEFAULT 50)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE
 v_uid uuid := auth.uid();
 v_role text;
 v_account_status text;
 v_result jsonb;
BEGIN
 IF v_uid IS NULL THEN
  RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501';
 END IF;
 SELECT app_role, account_status INTO v_role, v_account_status
 FROM public.profiles WHERE id = v_uid;
 IF v_account_status IS DISTINCT FROM 'active' OR v_role IS DISTINCT FROM 'customer' THEN
  RAISE EXCEPTION 'Active customer account required' USING ERRCODE='42501';
 END IF;
 SELECT COALESCE(
  jsonb_agg(
   jsonb_build_object(
    'id', q.id,
    'complaint_type', q.complaint_type,
    'description', q.description,
    'evidence_urls', q.evidence_urls,
    'status', q.status,
    'admin_decision', q.admin_decision,
    'created_at', q.created_at,
    'messages', q.messages
   ) ORDER BY q.created_at DESC
  ), '[]'::jsonb
 ) INTO v_result
 FROM (
  SELECT c.id,c.complaint_type,c.description,c.evidence_urls,c.status,c.admin_decision,c.created_at,
   COALESCE((
    SELECT jsonb_agg(
     jsonb_build_object(
      'sender_role',m.sender_role,
      'message',m.message,
      'image_paths',m.image_paths,
      'created_at',m.created_at
     ) ORDER BY m.created_at
    )
    FROM public.complaint_messages m WHERE m.complaint_id=c.id
   ),'[]'::jsonb) messages
  FROM public.complaints c
  WHERE c.raised_by=v_uid
  ORDER BY c.created_at DESC
  LIMIT LEAST(GREATEST(COALESCE(p_limit,50),1),100)
 ) q;
 RETURN v_result;
END
$function$;