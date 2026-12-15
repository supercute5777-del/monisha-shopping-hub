CREATE OR REPLACE FUNCTION public.admin_list_complaints(p_limit integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
                                                                                                                     $function$;

CREATE OR REPLACE FUNCTION public.admin_list_product_image_change_requests(p_limit integer DEFAULT 100)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_result jsonb;
BEGIN
 IF auth.uid() IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'Admin access required' USING ERRCODE='42501'; END IF;
 SELECT COALESCE(jsonb_agg(to_jsonb(q) ORDER BY q.created_at DESC),'[]'::jsonb) INTO v_result
 FROM (
   SELECT r.id,r.product_id,r.shop_id,r.manager_id,r.old_image_urls,r.requested_image_urls,
          r.status,r.admin_note,r.created_at,p.name AS product_name,
          s.shop_name,pr.full_name AS manager_name
   FROM public.product_image_change_requests r
   JOIN public.products p ON p.id=r.product_id
   JOIN public.shops s ON s.id=r.shop_id
   LEFT JOIN public.profiles pr ON pr.id=r.manager_id
   WHERE r.status='pending'
   ORDER BY r.created_at DESC
   LIMIT GREATEST(1,LEAST(COALESCE(p_limit,100),200))
 ) q;
 RETURN v_result;
END
$function$;

CREATE OR REPLACE FUNCTION public.admin_reply_to_complaint(p_complaint_id uuid, p_message text, p_image_paths text[] DEFAULT '{}'::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_uid uuid:=auth.uid(); v_paths text[]:=COALESCE(p_image_paths,'{}'::text[]); v_id uuid;
BEGIN
 IF v_uid IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'Admin access required' USING ERRCODE='42501'; END IF;
 IF nullif(btrim(p_message),'') IS NULL OR length(p_message)>3000 THEN RAISE EXCEPTION 'Reply must contain 1 to 3000 characters' USING ERRCODE='22023'; END IF;
 IF cardinality(v_paths)>3 OR EXISTS(SELECT 1 FROM unnest(v_paths) p WHERE p !~ ('^'||v_uid::text||'/'||p_complaint_id::text||'/[A-Za-z0-9._-]+$')) THEN RAISE EXCEPTION 'Invalid reply photo paths' USING ERRCODE='22023'; END IF;
 IF cardinality(v_paths)>0 AND (SELECT count(*) FROM storage.objects o WHERE o.bucket_id='complaint-evidence' AND o.name=ANY(v_paths))<>cardinality(v_paths) THEN RAISE EXCEPTION 'Reply photos could not be verified' USING ERRCODE='22023'; END IF;
 PERFORM 1 FROM public.complaints WHERE id=p_complaint_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Complaint not found' USING ERRCODE='P0002'; END IF;
 INSERT INTO public.complaint_messages(complaint_id,sender_id,sender_role,message,image_paths) VALUES(p_complaint_id,v_uid,'admin',btrim(p_message),v_paths) RETURNING id INTO v_id;
 UPDATE public.complaints SET status=CASE WHEN status IN ('open','awaiting_response') THEN 'under_review' ELSE status END,updated_at=now() WHERE id=p_complaint_id;
 RETURN jsonb_build_object('success',true,'message_id',v_id,'photo_count',cardinality(v_paths));
END $function$;

CREATE OR REPLACE FUNCTION public.admin_review_complaint(p_complaint_id uuid, p_decision text, p_admin_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
                                                                                                                                                                                                                                       $function$;

CREATE OR REPLACE FUNCTION public.admin_review_product_image_change(p_request_id uuid, p_decision text, p_admin_note text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_uid uuid:=auth.uid(); v_req public.product_image_change_requests%rowtype;
BEGIN
 IF v_uid IS NULL OR NOT public.is_admin() THEN RAISE EXCEPTION 'Admin access required' USING ERRCODE='42501'; END IF;
 IF p_decision NOT IN ('approved','rejected') THEN RAISE EXCEPTION 'Decision must be approved or rejected' USING ERRCODE='22023'; END IF;
 IF p_admin_note IS NOT NULL AND length(p_admin_note)>1000 THEN RAISE EXCEPTION 'Admin note too long' USING ERRCODE='22023'; END IF;
 SELECT * INTO v_req FROM public.product_image_change_requests WHERE id=p_request_id AND status='pending' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Pending image request not found' USING ERRCODE='P0002'; END IF;
 IF p_decision='approved' THEN
   UPDATE public.products SET image_urls=v_req.requested_image_urls,updated_at=now()
   WHERE id=v_req.product_id AND shop_id=v_req.shop_id AND approval_status='approved';
   IF NOT FOUND THEN RAISE EXCEPTION 'Product is no longer approved; image change cannot be applied' USING ERRCODE='22023'; END IF;
 END IF;
 UPDATE public.product_image_change_requests
 SET status=p_decision,admin_note=NULLIF(btrim(COALESCE(p_admin_note,'')),''),
     reviewed_by=v_uid,reviewed_at=now(),updated_at=now()
 WHERE id=p_request_id;
 RETURN jsonb_build_object('success',true,'request_id',p_request_id,'status',p_decision);
END
$function$;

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

CREATE OR REPLACE FUNCTION public.customer_reply_to_complaint(p_complaint_id uuid, p_message text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
                                                                                        $function$;

CREATE OR REPLACE FUNCTION public.customer_reply_to_complaint(p_complaint_id uuid, p_message text, p_image_paths text[] DEFAULT '{}'::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
                                                                                            $function$;

CREATE OR REPLACE FUNCTION public.customer_submit_complaint(p_complaint_type text, p_description text, p_order_id uuid DEFAULT NULL::uuid, p_image_paths text[] DEFAULT '{}'::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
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
                                                                              $function$;

CREATE OR REPLACE FUNCTION public.manager_list_own_complaints(p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_uid uuid:=auth.uid(); v_result jsonb;
BEGIN
 IF v_uid IS NULL OR NOT EXISTS(SELECT 1 FROM public.profiles WHERE id=v_uid AND app_role='shop_manager' AND account_status='active') THEN RAISE EXCEPTION 'Active shop manager required' USING ERRCODE='42501'; END IF;
 SELECT COALESCE(jsonb_agg(jsonb_build_object('id',q.id,'shop_id',q.shop_id,'complaint_type',q.complaint_type,'description',q.description,'evidence_urls',q.evidence_urls,'status',q.status,'admin_decision',q.admin_decision,'created_at',q.created_at,'messages',q.messages) ORDER BY q.created_at DESC),'[]'::jsonb)
 INTO v_result FROM (
  SELECT c.id,c.shop_id,c.complaint_type,c.description,c.evidence_urls,c.status,c.admin_decision,c.created_at,
   COALESCE((SELECT jsonb_agg(jsonb_build_object('sender_role',m.sender_role,'message',m.message,'image_paths',m.image_paths,'created_at',m.created_at) ORDER BY m.created_at) FROM public.complaint_messages m WHERE m.complaint_id=c.id),'[]'::jsonb) messages
  FROM public.complaints c WHERE c.raised_by=v_uid AND c.subject_role='shop_manager'
  ORDER BY c.created_at DESC LIMIT LEAST(GREATEST(COALESCE(p_limit,50),1),100)
 ) q;
 RETURN v_result;
END $function$;

CREATE OR REPLACE FUNCTION public.manager_reply_to_complaint(p_complaint_id uuid, p_message text, p_image_paths text[] DEFAULT '{}'::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_uid uuid:=auth.uid(); v_status text; v_paths text[]:=COALESCE(p_image_paths,'{}'::text[]); v_id uuid;
BEGIN
 IF v_uid IS NULL OR NOT EXISTS(SELECT 1 FROM public.profiles WHERE id=v_uid AND app_role='shop_manager' AND account_status='active') THEN RAISE EXCEPTION 'Active shop manager required' USING ERRCODE='42501'; END IF;
 IF nullif(btrim(p_message),'') IS NULL OR length(p_message)>3000 THEN RAISE EXCEPTION 'Reply must contain 1 to 3000 characters' USING ERRCODE='22023'; END IF;
 IF cardinality(v_paths)>3 OR EXISTS(SELECT 1 FROM unnest(v_paths) p WHERE p !~ ('^'||v_uid::text||'/'||p_complaint_id::text||'/[A-Za-z0-9._-]+$')) THEN RAISE EXCEPTION 'Invalid reply photo paths' USING ERRCODE='22023'; END IF;
 IF cardinality(v_paths)>0 AND (SELECT count(*) FROM storage.objects o WHERE o.bucket_id='complaint-evidence' AND o.name=ANY(v_paths))<>cardinality(v_paths) THEN RAISE EXCEPTION 'Reply photos could not be verified' USING ERRCODE='22023'; END IF;
 SELECT status INTO v_status FROM public.complaints WHERE id=p_complaint_id AND raised_by=v_uid AND subject_role='shop_manager' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Complaint not found' USING ERRCODE='P0002'; END IF;
 IF v_status IN ('resolved','rejected') THEN RAISE EXCEPTION 'This complaint is closed' USING ERRCODE='22023'; END IF;
 INSERT INTO public.complaint_messages(complaint_id,sender_id,sender_role,message,image_paths) VALUES(p_complaint_id,v_uid,'shop_manager',btrim(p_message),v_paths) RETURNING id INTO v_id;
 UPDATE public.complaints SET status='open',updated_at=now() WHERE id=p_complaint_id;
 RETURN jsonb_build_object('success',true,'message_id',v_id,'photo_count',cardinality(v_paths));
END $function$;

CREATE OR REPLACE FUNCTION public.manager_request_product_image_change(p_product_id uuid, p_image_urls text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_uid uuid:=auth.uid(); v_shop_id uuid; v_old text[]; v_id uuid;
BEGIN
 IF v_uid IS NULL OR NOT EXISTS(
   SELECT 1 FROM public.profiles WHERE id=v_uid AND app_role='shop_manager' AND account_status='active'
 ) THEN RAISE EXCEPTION 'Active Shop Manager required' USING ERRCODE='42501'; END IF;
 IF p_image_urls IS NULL OR cardinality(p_image_urls)<1 OR cardinality(p_image_urls)>5 THEN
   RAISE EXCEPTION 'Select between 1 and 5 images' USING ERRCODE='22023';
 END IF;
 SELECT p.shop_id,p.image_urls INTO v_shop_id,v_old
 FROM public.products p JOIN public.shops s ON s.id=p.shop_id
 WHERE p.id=p_product_id AND p.approval_status='approved'
   AND s.owner_id=v_uid AND s.approval_status='approved'
 FOR UPDATE OF p;
 IF v_shop_id IS NULL THEN RAISE EXCEPTION 'Approved product in your own shop not found' USING ERRCODE='42501'; END IF;
 IF EXISTS(
   SELECT 1 FROM unnest(p_image_urls) u(url)
   WHERE u.url !~ ('^https://[^/]+/storage/v1/object/public/product-images/'||v_shop_id::text||'/')
 ) THEN RAISE EXCEPTION 'Invalid product image URL' USING ERRCODE='22023'; END IF;
 IF (SELECT count(*) FROM storage.objects o
     WHERE o.bucket_id='product-images'
       AND o.name=ANY(ARRAY(SELECT regexp_replace(x,'^.*/storage/v1/object/public/product-images/','','') FROM unnest(p_image_urls) x))
    ) <> cardinality(p_image_urls) THEN
   RAISE EXCEPTION 'One or more uploaded product images could not be verified' USING ERRCODE='22023';
 END IF;
 IF EXISTS(SELECT 1 FROM public.product_image_change_requests WHERE product_id=p_product_id AND status='pending') THEN
   RAISE EXCEPTION 'An image change request is already pending for this product' USING ERRCODE='23505';
 END IF;
 INSERT INTO public.product_image_change_requests(product_id,shop_id,manager_id,old_image_urls,requested_image_urls)
 VALUES(p_product_id,v_shop_id,v_uid,COALESCE(v_old,'{}'),p_image_urls) RETURNING id INTO v_id;
 RETURN jsonb_build_object('success',true,'request_id',v_id,'status','pending');
END
$function$;

CREATE OR REPLACE FUNCTION public.manager_submit_complaint(p_shop_id uuid, p_complaint_type text, p_description text, p_image_paths text[] DEFAULT '{}'::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'pg_temp'
AS $function$
DECLARE v_uid uuid:=auth.uid(); v_role text; v_account text; v_id uuid; v_paths text[]:=COALESCE(p_image_paths,'{}'::text[]);
BEGIN
 IF v_uid IS NULL THEN RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501'; END IF;
 SELECT app_role,account_status INTO v_role,v_account FROM public.profiles WHERE id=v_uid;
 IF v_role IS DISTINCT FROM 'shop_manager' OR v_account IS DISTINCT FROM 'active' THEN RAISE EXCEPTION 'Active shop manager required' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.shops WHERE id=p_shop_id AND owner_id=v_uid AND approval_status='approved') THEN RAISE EXCEPTION 'This shop is not assigned to your account' USING ERRCODE='42501'; END IF;
 IF nullif(btrim(p_complaint_type),'') IS NULL OR length(p_complaint_type)>100 OR nullif(btrim(p_description),'') IS NULL OR length(p_description)>5000 THEN RAISE EXCEPTION 'Complaint type and description are required' USING ERRCODE='22023'; END IF;
 IF cardinality(v_paths)>3 OR EXISTS(SELECT 1 FROM unnest(v_paths) p WHERE p !~ ('^'||v_uid::text||'/initial/[A-Za-z0-9._-]+$')) THEN RAISE EXCEPTION 'Invalid complaint photo paths' USING ERRCODE='22023'; END IF;
 IF cardinality(v_paths)>0 AND (SELECT count(*) FROM storage.objects o WHERE o.bucket_id='complaint-evidence' AND o.name=ANY(v_paths))<>cardinality(v_paths) THEN RAISE EXCEPTION 'Complaint photos could not be verified' USING ERRCODE='22023'; END IF;
 INSERT INTO public.complaints(raised_by,subject_role,shop_id,complaint_type,description)
 VALUES(v_uid,'shop_manager',p_shop_id,btrim(p_complaint_type),btrim(p_description)) RETURNING id INTO v_id;
 IF cardinality(v_paths)>0 THEN INSERT INTO public.complaint_messages(complaint_id,sender_id,sender_role,message,image_paths) VALUES(v_id,v_uid,'shop_manager','প্রাথমিক অভিযোগের সঙ্গে পাঠানো ছবি',v_paths); END IF;
 RETURN jsonb_build_object('success',true,'complaint_id',v_id,'status','open','photo_count',cardinality(v_paths));
END $function$;

CREATE OR REPLACE FUNCTION public.msh_can_read_complaint_evidence(p_object_name text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 SELECT auth.uid() IS NOT NULL AND EXISTS(
   SELECT 1
   FROM public.complaint_messages m
   JOIN public.complaints c ON c.id=m.complaint_id
   WHERE p_object_name=ANY(m.image_paths)
     AND c.raised_by=auth.uid()
     AND c.subject_role IN ('customer','shop_manager','delivery_partner')
 );
$function$;

REVOKE ALL ON FUNCTION public.admin_list_complaints(p_limit integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_complaints(p_limit integer) TO authenticated;
REVOKE ALL ON FUNCTION public.admin_list_product_image_change_requests(p_limit integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_list_product_image_change_requests(p_limit integer) TO authenticated;
REVOKE ALL ON FUNCTION public.admin_reply_to_complaint(p_complaint_id uuid, p_message text, p_image_paths text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_reply_to_complaint(p_complaint_id uuid, p_message text, p_image_paths text[]) TO authenticated;
REVOKE ALL ON FUNCTION public.admin_review_complaint(p_complaint_id uuid, p_decision text, p_admin_note text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_complaint(p_complaint_id uuid, p_decision text, p_admin_note text) TO authenticated;
REVOKE ALL ON FUNCTION public.admin_review_product_image_change(p_request_id uuid, p_decision text, p_admin_note text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_product_image_change(p_request_id uuid, p_decision text, p_admin_note text) TO authenticated;
REVOKE ALL ON FUNCTION public.customer_list_own_complaints(p_limit integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.customer_list_own_complaints(p_limit integer) TO authenticated;
REVOKE ALL ON FUNCTION public.customer_reply_to_complaint(p_complaint_id uuid, p_message text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.customer_reply_to_complaint(p_complaint_id uuid, p_message text) TO authenticated;
REVOKE ALL ON FUNCTION public.customer_reply_to_complaint(p_complaint_id uuid, p_message text, p_image_paths text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.customer_reply_to_complaint(p_complaint_id uuid, p_message text, p_image_paths text[]) TO authenticated;
REVOKE ALL ON FUNCTION public.customer_submit_complaint(p_complaint_type text, p_description text, p_order_id uuid, p_image_paths text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.customer_submit_complaint(p_complaint_type text, p_description text, p_order_id uuid, p_image_paths text[]) TO authenticated;
REVOKE ALL ON FUNCTION public.manager_list_own_complaints(p_limit integer) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.manager_list_own_complaints(p_limit integer) TO authenticated;
REVOKE ALL ON FUNCTION public.manager_reply_to_complaint(p_complaint_id uuid, p_message text, p_image_paths text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.manager_reply_to_complaint(p_complaint_id uuid, p_message text, p_image_paths text[]) TO authenticated;
REVOKE ALL ON FUNCTION public.manager_request_product_image_change(p_product_id uuid, p_image_urls text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.manager_request_product_image_change(p_product_id uuid, p_image_urls text[]) TO authenticated;
REVOKE ALL ON FUNCTION public.manager_submit_complaint(p_shop_id uuid, p_complaint_type text, p_description text, p_image_paths text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.manager_submit_complaint(p_shop_id uuid, p_complaint_type text, p_description text, p_image_paths text[]) TO authenticated;
REVOKE ALL ON FUNCTION public.msh_can_read_complaint_evidence(p_object_name text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.msh_can_read_complaint_evidence(p_object_name text) TO authenticated;
