-- MONISHA SHOPPING HUB — STAGING REMAINING READ-ONLY AUDIT
-- Target ONLY: Staging Supabase project hagyetelvyadnuqtqxlr.
-- READ ONLY: SELECT statements only. No schema, data, policy, or permission changes.
-- Run each SELECT separately in the Staging SQL Editor and export the results.
-- Do NOT run in Production.

-- RESULT 1: RLS status for all COD-related tables.
SELECT
  'RLS_TABLE_STATUS' AS section,
  n.nspname AS schema_name,
  c.relname AS table_name,
  c.relrowsecurity AS rls_enabled,
  c.relforcerowsecurity AS rls_forced
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'public'
  AND c.relkind IN ('r','p')
  AND c.relname IN (
    'orders','order_items','products','shops','profiles',
    'customer_push_tokens','order_push_outbox','order_push_deliveries'
  )
ORDER BY c.relname;

-- RESULT 2: Exact RLS policy modes and expressions.
SELECT
  'RLS_POLICY_MODE' AS section,
  schemaname,
  tablename,
  policyname,
  permissive,
  roles,
  cmd,
  qual AS using_expression,
  with_check AS check_expression
FROM pg_policies
WHERE schemaname = 'public'
  AND tablename IN (
    'orders','order_items','products','shops','profiles',
    'customer_push_tokens','order_push_outbox','order_push_deliveries'
  )
ORDER BY tablename, policyname;

-- RESULT 3: Effective EXECUTE permissions for COD RPCs.
SELECT
  'COD_RPC_EXECUTE' AS section,
  p.oid::regprocedure::text AS function_name,
  r.rolname AS role_name,
  has_function_privilege(r.oid, p.oid, 'EXECUTE') AS can_execute
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
CROSS JOIN pg_roles r
WHERE n.nspname = 'public'
  AND p.proname IN (
    'create_cod_order_with_location',
    'shop_decide_cod_order',
    'admin_decide_cod_order',
    'finalize_cod_order_decisions'
  )
  AND r.rolname IN ('anon','authenticated','service_role')
ORDER BY function_name, role_name;

-- RESULT 4: COD function owner and security configuration.
SELECT
  'COD_RPC_SECURITY' AS section,
  p.oid::regprocedure::text AS function_name,
  pg_get_userbyid(p.proowner) AS function_owner,
  CASE WHEN p.prosecdef THEN 'SECURITY DEFINER'
       ELSE 'SECURITY INVOKER' END AS security_mode,
  COALESCE(array_to_string(p.proconfig, ', '), '(default)') AS function_settings
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname IN (
    'create_cod_order_with_location',
    'shop_decide_cod_order',
    'admin_decide_cod_order',
    'finalize_cod_order_decisions'
  )
ORDER BY function_name;
