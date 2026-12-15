-- Allow an active Shop Manager to remove only product image objects
-- inside their own approved shop folder. This enables safe cleanup of
-- newly uploaded files when a product update fails.
BEGIN;

DROP POLICY IF EXISTS msh_stg_manager_delete_own_product_images
ON storage.objects;

CREATE POLICY msh_stg_manager_delete_own_product_images
ON storage.objects
FOR DELETE
TO authenticated
USING (
  bucket_id = 'product-images'
  AND (storage.foldername(name))[1] IN (
    SELECT s.id::text
    FROM public.shops s
    JOIN public.profiles p ON p.id = s.owner_id
    WHERE s.owner_id = (SELECT auth.uid())
      AND s.approval_status = 'approved'
      AND p.app_role = 'shop_manager'
      AND p.account_status = 'active'
  )
);

COMMIT;
