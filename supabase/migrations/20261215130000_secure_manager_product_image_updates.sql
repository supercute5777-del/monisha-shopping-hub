CREATE OR REPLACE FUNCTION public.msh_manager_change_approved_product_images(
  p_product_id uuid,
  p_image_urls text[]
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_shop_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Authentication required' USING ERRCODE='42501';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.profiles p
    WHERE p.id = auth.uid()
      AND p.app_role = 'shop_manager'
      AND p.account_status = 'active'
  ) THEN
    RAISE EXCEPTION 'Active shop manager access required' USING ERRCODE='42501';
  END IF;

  IF p_image_urls IS NULL OR cardinality(p_image_urls) < 1 OR cardinality(p_image_urls) > 5 THEN
    RAISE EXCEPTION 'Select between 1 and 5 product images' USING ERRCODE='22023';
  END IF;

  SELECT p.shop_id
    INTO v_shop_id
  FROM public.products p
  JOIN public.shops s ON s.id = p.shop_id
  WHERE p.id = p_product_id
    AND p.approval_status = 'approved'
    AND s.owner_id = auth.uid()
    AND s.approval_status = 'approved'
  FOR UPDATE OF p;

  IF v_shop_id IS NULL THEN
    RAISE EXCEPTION 'Only your own approved products can have images changed' USING ERRCODE='42501';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM unnest(p_image_urls) AS u(image_url)
    WHERE u.image_url !~ ('^https://[^/]+/storage/v1/object/public/product-images/' || v_shop_id::text || '/')
  ) THEN
    RAISE EXCEPTION 'Invalid product image URL' USING ERRCODE='22023';
  END IF;

  UPDATE public.products
  SET image_urls = p_image_urls,
      updated_at = now()
  WHERE id = p_product_id
    AND shop_id = v_shop_id
    AND approval_status = 'approved';
END;
$function$;

REVOKE ALL ON FUNCTION public.msh_manager_change_approved_product_images(uuid,text[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.msh_manager_change_approved_product_images(uuid,text[]) TO authenticated;