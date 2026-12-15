-- Monisha Shopping Hub: additive Manager product-image Storage guards.
-- This revision is intentionally NON-DESTRUCTIVE:
-- - Does not DROP or replace any existing policy.
-- - Does not change bucket visibility, bucket limits, or existing objects.
-- - Safe to re-run: each policy is created only when its name is absent.
--
-- Expected object key: <shop_uuid>/<random-file-name>.<extension>
-- Managers may upload/delete only in their own approved shop folder,
-- and only while their profile is an active shop_manager.
--
-- Preflight observed in the main project:
-- - product-images bucket exists and is public.
-- - shops.id/owner_id/approval_status and profiles.id/app_role/account_status exist.
-- - Existing INSERT policy checks bucket + shop ownership + approval,
--   but does not check profile role/status.
-- - No DELETE policy was present in the audit result.
--
-- IMPORTANT:
-- Existing policies are preserved. The restrictive INSERT guard narrows
-- authenticated INSERT access even when another permissive policy allows it.
-- DELETE receives both a scoped permissive policy and a restrictive guard.
-- The policy predicates query public.shops and public.profiles; they must be
-- readable to the caller under the existing table RLS policies for these checks
-- to evaluate true. If upload/delete fails after applying, inspect those RLS
-- policies rather than weakening Storage access.

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage'
      AND tablename = 'objects'
      AND policyname = 'msh_manager_guard_own_shop_product_images_insert'
  ) THEN
    CREATE POLICY msh_manager_guard_own_shop_product_images_insert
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
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage'
      AND tablename = 'objects'
      AND policyname = 'msh_manager_insert_own_shop_product_images'
  ) THEN
    CREATE POLICY msh_manager_insert_own_shop_product_images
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
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage'
      AND tablename = 'objects'
      AND policyname = 'msh_manager_delete_own_shop_product_images'
  ) THEN
    CREATE POLICY msh_manager_delete_own_shop_product_images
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
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'storage'
      AND tablename = 'objects'
      AND policyname = 'msh_manager_guard_own_shop_product_images_delete'
  ) THEN
    CREATE POLICY msh_manager_guard_own_shop_product_images_delete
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
  END IF;
END
$$;

-- Read-only verification: shows the new policies after successful execution.
SELECT schemaname, tablename, policyname, permissive, roles, cmd,
       qual AS using_expression, with_check
FROM pg_policies
WHERE schemaname = 'storage'
  AND tablename = 'objects'
  AND policyname LIKE 'msh_manager_%own_shop_product_images%'
ORDER BY policyname;
