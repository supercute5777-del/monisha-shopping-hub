BEGIN;

CREATE TABLE IF NOT EXISTS public.product_image_change_requests (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  product_id uuid NOT NULL REFERENCES public.products(id) ON DELETE CASCADE,
  shop_id uuid NOT NULL REFERENCES public.shops(id) ON DELETE CASCADE,
  manager_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE RESTRICT,
  old_image_urls text[] NOT NULL DEFAULT '{}',
  requested_image_urls text[] NOT NULL,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending','approved','rejected')),
  admin_note text,
  reviewed_by uuid REFERENCES auth.users(id),
  reviewed_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (cardinality(requested_image_urls) BETWEEN 1 AND 5)
);
CREATE UNIQUE INDEX IF NOT EXISTS product_image_change_one_pending_per_product
ON public.product_image_change_requests(product_id) WHERE status='pending';
CREATE INDEX IF NOT EXISTS product_image_change_requests_pending_created
ON public.product_image_change_requests(status,created_at DESC);

ALTER TABLE public.product_image_change_requests ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.product_image_change_requests FROM PUBLIC,anon,authenticated;

CREATE OR REPLACE FUNCTION public.manager_request_product_image_change(
  p_product_id uuid,
  p_image_urls text[]
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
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
$fn$;

CREATE OR REPLACE FUNCTION public.admin_list_product_image_change_requests(p_limit integer DEFAULT 100)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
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
$fn$;

CREATE OR REPLACE FUNCTION public.admin_review_product_image_change(
 p_request_id uuid,p_decision text,p_admin_note text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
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
$fn$;

REVOKE ALL ON FUNCTION public.manager_request_product_image_change(uuid,text[]) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.admin_list_product_image_change_requests(integer) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.admin_review_product_image_change(uuid,text,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.manager_request_product_image_change(uuid,text[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_list_product_image_change_requests(integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_review_product_image_change(uuid,text,text) TO authenticated;

CREATE OR REPLACE FUNCTION public.msh_manager_change_approved_product_images(uuid,text[])
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=''
AS $fn$
BEGIN
 RAISE EXCEPTION 'Direct image changes are disabled. Submit an Admin image approval request instead.' USING ERRCODE='42501';
END
$fn$;
REVOKE ALL ON FUNCTION public.msh_manager_change_approved_product_images(uuid,text[]) FROM PUBLIC,anon,authenticated;

DROP POLICY IF EXISTS msh_stg_complaint_message_participant_read ON storage.objects;
CREATE POLICY msh_stg_complaint_message_participant_read ON storage.objects
FOR SELECT TO authenticated
USING (
 bucket_id='complaint-evidence' AND EXISTS(
   SELECT 1 FROM public.complaint_messages m
   JOIN public.complaints c ON c.id=m.complaint_id
   WHERE o.name=ANY(m.image_paths)
     AND c.raised_by=auth.uid()
     AND c.subject_role IN ('customer','shop_manager','delivery_partner')
 )
);

COMMIT;
