-- Monisha Shopping Hub: restrict Manager product-image uploads/deletes to own shop.
-- TARGET: Supabase project only after confirming the project ID.
-- This migration does NOT change bucket visibility, existing files, or public read access.
--
-- Expected object key format: <shop_uuid>/<random-file-name>.<extension>
-- Frontend manager upload and replacement flows use this format.
-- Managers may INSERT and DELETE only inside the folder for a shop they own.
-- No UPDATE policy is added because image replacement uploads new object keys.
--
-- IMPORTANT:
-- 1) Run the read-only preflight in docs/manager-product-image-storage-audit.sql first.
-- 2) Confirm bucket_id is exactly 'product-images', shops.owner_id and shops.id exist,
--    and profiles.id/app_role/account_status match the live schema.
-- 3) This adds a permissive policy scoped to ownership AND a restrictive guard.
--    The restrictive guard also blocks any pre-existing broad authenticated policy.
-- 4) It does not grant Storage API privileges or alter public bucket reads.
-- 5) Apply only once to the intended Supabase project.

BEGIN;

DROP POLICY IF EXISTS manager_insert_own_shop_product_images ON storage.objects;
CREATE POLICY manager_insert_own_shop_product_images
ON storage.objects
AS PERMISSIVE
FOR INSERT
TO authenticated
WITH CHECK (
  bucket_id = 'product-images'
  AND EXISTS (
    SELECT 1
    FROM public.shops s
    JOIN public.profiles p ON p.id = auth.uid()
    WHERE s.id::text = (storage.foldername(name))[1]
      AND s.owner_id = auth.uid()
      AND s.approval_status = 'approved'
      AND p.app_role = 'shop_manager'
      AND p.account_status = 'active'
  )
);

DROP POLICY IF EXISTS manager_delete_own_shop_product_images ON storage.objects;
CREATE POLICY manager_delete_own_shop_product_images
ON storage.objects
AS PERMISSIVE
FOR DELETE
TO authenticated
USING (
  bucket_id = 'product-images'
  AND EXISTS (
    SELECT 1
    FROM public.shops s
    JOIN public.profiles p ON p.id = auth.uid()
    WHERE s.id::text = (storage.foldername(name))[1]
      AND s.owner_id = auth.uid()
      AND s.approval_status = 'approved'
      AND p.app_role = 'shop_manager'
      AND p.account_status = 'active'
  )
);

-- Restrictive guards ensure any other permissive authenticated INSERT/DELETE
-- policy cannot broaden access beyond the same own-shop condition.
DROP POLICY IF EXISTS manager_guard_own_shop_product_images_insert ON storage.objects;
CREATE POLICY manager_guard_own_shop_product_images_insert
ON storage.objects
AS RESTRICTIVE
FOR INSERT
TO authenticated
WITH CHECK (
  bucket_id = 'product-images'
  AND EXISTS (
    SELECT 1
    FROM public.shops s
    JOIN public.profiles p ON p.id = auth.uid()
    WHERE s.id::text = (storage.foldername(name))[1]
      AND s.owner_id = auth.uid()
      AND s.approval_status = 'approved'
      AND p.app_role = 'shop_manager'
      AND p.account_status = 'active'
  )
);

DROP POLICY IF EXISTS manager_guard_own_shop_product_images_delete ON storage.objects;
CREATE POLICY manager_guard_own_shop_product_images_delete
ON storage.objects
AS RESTRICTIVE
FOR DELETE
TO authenticated
USING (
  bucket_id = 'product-images'
  AND EXISTS (
    SELECT 1
    FROM public.shops s
    JOIN public.profiles p ON p.id = auth.uid()
    WHERE s.id::text = (storage.foldername(name))[1]
      AND s.owner_id = auth.uid()
      AND s.approval_status = 'approved'
      AND p.app_role = 'shop_manager'
      AND p.account_status = 'active'
  )
);

COMMIT;

-- Read-only verification after applying:
SELECT schemaname, tablename, policyname, permissive, roles, cmd,
       qual AS using_expression, with_check
FROM pg_policies
WHERE schemaname = 'storage' AND tablename = 'objects'
  AND policyname LIKE 'manager_%own_shop_product_images%'
ORDER BY policyname;
