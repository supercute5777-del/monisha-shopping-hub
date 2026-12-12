-- Monisha Shopping Hub: Guest Views security hardening (DRAFT ONLY)
-- Branch: feature/supabase-admin-approval
-- STATUS: NOT APPLIED to Supabase.
--
-- Purpose:
--   Make the two public guest catalogue views use invoker permissions/RLS,
--   while preserving their existing output columns and approved-status filters.
--
-- Evidence used:
--   - public_guest_shops selects id, shop_name, description, address, opening_hours
--     from shops where approval_status = 'approved'.
--   - public_guest_products selects id, shop_id, name, description, category,
--     image_urls, selling_price, stock_quantity, quality_declaration
--     from products joined to shops, with both approval statuses = 'approved'.
--   - Existing anon grants were observed on the two views, not on base tables.
--   - shops/products have RLS enabled. Existing authenticated policies remain unchanged.
--
-- IMPORTANT:
--   Review the full draft and run the preflight checks first.
--   Apply only in Supabase SQL Editor as a trusted database administrator.
--   Do not expose service_role keys. This migration grants anon column-level SELECT,
--   never table-wide SELECT. RLS policies restrict anon to approved catalogue rows.
--
-- PRE-FLIGHT (run separately; all must return expected rows/results):
--   1) Confirm the two views still have the exact definitions described above.
--   2) Confirm anon has no existing SELECT grant on base shops/products columns
--      (otherwise the rollback REVOKE below may remove an existing grant).
--   3) Confirm there are no existing anon/public SELECT or ALL policies on
--      shops/products. Latest policy audit found six policies, all authenticated.
--   4) Confirm authenticated retains the necessary SELECT grants and policies.
--
-- This file contains a transaction and does not create or modify any business data.

BEGIN;

-- 1) Give anon only the columns needed by the existing views, their join,
--    and their approval filters. No broad table-level SELECT is granted.
GRANT SELECT (
  id,
  shop_name,
  description,
  address,
  opening_hours,
  approval_status
) ON TABLE public.shops TO anon;

GRANT SELECT (
  id,
  shop_id,
  name,
  description,
  category,
  image_urls,
  selling_price,
  stock_quantity,
  quality_declaration,
  approval_status
) ON TABLE public.products TO anon;

-- 2) Restrict anon at row level to approved shops only.
--    Preflight found no anon/public SELECT/ALL policy on shops. CREATE will fail
--    safely rather than silently replacing any unexpected same-name policy.
CREATE POLICY guest_anon_read_approved_shops
ON public.shops
FOR SELECT
TO anon
USING (approval_status = 'approved');

-- 3) Restrict anon to approved products that belong to an approved shop.
--    The subquery is itself subject to the anon SELECT policy on shops.
--    Preflight found no anon/public SELECT/ALL policy on products.
CREATE POLICY guest_anon_read_approved_products
ON public.products
FOR SELECT
TO anon
USING (
  approval_status = 'approved'
  AND EXISTS (
    SELECT 1
    FROM public.shops AS s
    WHERE s.id = products.shop_id
      AND s.approval_status = 'approved'
  )
);

-- 4) Keep the existing SQL definitions and exposed columns intact.
--    Only change execution security: use the caller's permissions and RLS.
ALTER VIEW public.public_guest_shops
  SET (security_barrier = true, security_invoker = true);

ALTER VIEW public.public_guest_products
  SET (security_barrier = true, security_invoker = true);

COMMIT;

-- POST-APPLY VERIFICATION (run separately; read-only):
-- A) Confirm both views have security_invoker=true and security_barrier=true.
-- SELECT c.relname, c.reloptions
-- FROM pg_class c
-- JOIN pg_namespace n ON n.oid = c.relnamespace
-- WHERE n.nspname = 'public'
--   AND c.relname IN ('public_guest_shops','public_guest_products');
--
-- B) Confirm anon can read the views and sees only approved rows.
-- BEGIN READ ONLY;
-- SET LOCAL ROLE anon;
-- SELECT 'shops' AS view_name, count(*) AS visible_rows
-- FROM public.public_guest_shops
-- UNION ALL
-- SELECT 'products', count(*)
-- FROM public.public_guest_products;
-- ROLLBACK;
--
-- C) Confirm anon cannot directly read unexposed base-table columns:
--    Attempt only after applying in a controlled SQL Editor session.
--    SELECT phone FROM public.shops LIMIT 0; -- expected permission denied
--
-- ROLLBACK PLAN (manual, only if the migration must be reverted):
-- BEGIN;
-- DROP POLICY IF EXISTS guest_anon_read_approved_products ON public.products;
-- DROP POLICY IF EXISTS guest_anon_read_approved_shops ON public.shops;
-- REVOKE SELECT (
--   id, shop_name, description, address, opening_hours, approval_status
-- ) ON TABLE public.shops FROM anon;
-- REVOKE SELECT (
--   id, shop_id, name, description, category, image_urls, selling_price,
--   stock_quantity, quality_declaration, approval_status
-- ) ON TABLE public.products FROM anon;
-- ALTER VIEW public.public_guest_shops
--   SET (security_barrier = true, security_invoker = false);
-- ALTER VIEW public.public_guest_products
--   SET (security_barrier = true, security_invoker = false);
-- COMMIT;
--
-- NOTE: Rollback assumes the pre-flight check confirmed anon had no prior
-- column-level SELECT grants on these base-table columns.
