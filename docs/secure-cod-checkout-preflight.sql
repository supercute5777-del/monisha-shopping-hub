-- Monisha Shopping Hub: secure COD checkout preflight (READ ONLY)
-- Branch: feature/supabase-admin-approval
-- Run in Supabase SQL Editor. This query makes NO database changes.
-- Do not export or share passwords, API keys, auth tokens, or service-role secrets.

-- 1) Confirm whether the proposed RPC already exists (avoid name/signature collision).
SELECT p.oid::regprocedure AS function_signature,
       p.prosecdef AS security_definer,
       p.proconfig AS function_settings,
       p.proacl AS function_acl
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
  AND p.proname = 'create_cod_order';

-- 2) Inspect every column referenced by the draft.
SELECT table_name, ordinal_position, column_name, data_type, udt_name,
       is_nullable, column_default
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name IN ('profiles','shops','products','orders','order_items')
ORDER BY table_name, ordinal_position;

-- 3) Inspect CHECK, UNIQUE, PRIMARY KEY, and FOREIGN KEY constraints
-- for the checkout tables; this reveals accepted statuses and required fields.
SELECT tc.table_name, tc.constraint_name, tc.constraint_type,
       kcu.column_name,
       ccu.table_name AS foreign_table_name,
       ccu.column_name AS foreign_column_name,
       cc.check_clause
FROM information_schema.table_constraints tc
LEFT JOIN information_schema.key_column_usage kcu
  ON tc.constraint_schema = kcu.constraint_schema
 AND tc.constraint_name = kcu.constraint_name
 AND tc.table_name = kcu.table_name
LEFT JOIN information_schema.constraint_column_usage ccu
  ON tc.constraint_schema = ccu.constraint_schema
 AND tc.constraint_name = ccu.constraint_name
LEFT JOIN information_schema.check_constraints cc
  ON tc.constraint_schema = cc.constraint_schema
 AND tc.constraint_name = cc.constraint_name
WHERE tc.table_schema = 'public'
  AND tc.table_name IN ('profiles','shops','products','orders','order_items')
ORDER BY tc.table_name, tc.constraint_name, kcu.ordinal_position;

-- 4) Inspect RLS policies for order creation and item insertion.
SELECT schemaname, tablename, policyname, permissive, roles, cmd,
       qual AS using_expression, with_check
FROM pg_policies
WHERE schemaname = 'public'
  AND tablename IN ('orders','order_items','products','shops','profiles')
ORDER BY tablename, policyname;

-- 5) Inspect authenticated privileges relevant to checkout.
SELECT table_name, grantee, privilege_type
FROM information_schema.role_table_grants
WHERE table_schema = 'public'
  AND table_name IN ('orders','order_items','products','profiles','shops')
  AND grantee IN ('anon','authenticated')
ORDER BY table_name, grantee, privilege_type;
