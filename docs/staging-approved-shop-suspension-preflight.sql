-- MONISHA SHOPPING HUB — APPROVED SHOP SUSPENSION PREFLIGHT
-- READ ONLY. Run ONLY in Staging project hagyetelvyadnuqtqxlr.
-- This script makes no schema, policy, grant, or data changes.
-- It determines whether the shop-suspension migration prerequisites exist.

WITH required_objects(object_name, object_kind, present) AS (
  SELECT 'shops','table',to_regclass('public.shops') IS NOT NULL
  UNION ALL SELECT 'products','table',to_regclass('public.products') IS NOT NULL
  UNION ALL SELECT 'orders','table',to_regclass('public.orders') IS NOT NULL
  UNION ALL SELECT 'profiles','table',to_regclass('public.profiles') IS NOT NULL
  UNION ALL SELECT 'public_guest_shops','view',
    EXISTS(SELECT 1 FROM information_schema.views WHERE table_schema='public' AND table_name='public_guest_shops')
),
required_functions(signature, present) AS (
  SELECT 'public.is_admin()',to_regprocedure('public.is_admin()') IS NOT NULL
  UNION ALL SELECT 'public.finalize_cod_order_decisions(uuid)',
    to_regprocedure('public.finalize_cod_order_decisions(uuid)') IS NOT NULL
  UNION ALL SELECT 'public.shop_decide_cod_order(uuid,text)',
    to_regprocedure('public.shop_decide_cod_order(uuid,text)') IS NOT NULL
  UNION ALL SELECT 'public.admin_set_shop_approval_status(uuid,text,text)',
    to_regprocedure('public.admin_set_shop_approval_status(uuid,text,text)') IS NOT NULL
)
SELECT 'OBJECT' AS check_type,object_name AS item,
       CASE WHEN present THEN 'PASS' ELSE 'MISSING' END AS result,
       object_kind AS detail
FROM required_objects
UNION ALL
SELECT 'FUNCTION',signature,
       CASE WHEN present THEN 'PRESENT' ELSE 'MISSING' END,
       'Required function'
FROM required_functions
ORDER BY 1,2;

-- Verify the shop status values and relevant row-level security state.
SELECT 'shops approval_status constraint' AS check_name,
       COALESCE(pg_get_constraintdef(c.oid,true),'MISSING') AS result
FROM (SELECT to_regclass('public.shops') AS relid) x
LEFT JOIN pg_constraint c
  ON c.conrelid=x.relid AND c.conname='shops_approval_status_check'
UNION ALL
SELECT 'shops RLS enabled',
       COALESCE((SELECT relrowsecurity::text FROM pg_class WHERE oid=to_regclass('public.shops')),'TABLE MISSING')
UNION ALL
SELECT 'products RLS enabled',
       COALESCE((SELECT relrowsecurity::text FROM pg_class WHERE oid=to_regclass('public.products')),'TABLE MISSING');

-- Inspect existing policies that the migration will replace. Read-only.
SELECT schemaname,tablename,policyname,cmd,roles,qual,with_check
FROM pg_policies
WHERE schemaname='public' AND tablename IN ('shops','products')
ORDER BY tablename,policyname;

-- Confirm required COD functions are SECURITY DEFINER and have safe search_path config.
SELECT p.oid::regprocedure::text AS function_name,
       p.prosecdef AS security_definer,
       p.proconfig AS function_settings,
       has_function_privilege('authenticated',p.oid,'EXECUTE') AS authenticated_execute,
       has_function_privilege('anon',p.oid,'EXECUTE') AS anon_execute
FROM pg_proc p
WHERE p.oid IN (
  to_regprocedure('public.is_admin()'),
  to_regprocedure('public.finalize_cod_order_decisions(uuid)'),
  to_regprocedure('public.shop_decide_cod_order(uuid,text)')
)
ORDER BY 1;
