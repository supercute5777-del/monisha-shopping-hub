-- Monisha Shopping Hub: READ-ONLY Supabase schema inspection
-- Run each SELECT separately in Supabase SQL Editor.
-- This file makes no changes. Do NOT export secrets, auth tokens, or service_role keys.

-- 1) Public tables, columns, types, defaults, nullability
SELECT table_name, ordinal_position, column_name, data_type, udt_name,
       is_nullable, column_default
FROM information_schema.columns
WHERE table_schema = 'public'
ORDER BY table_name, ordinal_position;

-- 2) Constraints and foreign keys
SELECT tc.table_name, tc.constraint_name, tc.constraint_type,
       kcu.column_name, ccu.table_name AS foreign_table_name,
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
ORDER BY tc.table_name, tc.constraint_name, kcu.ordinal_position;

-- 3) RLS enabled/forced and policies
SELECT n.nspname AS schema_name, c.relname AS table_name,
       c.relrowsecurity AS rls_enabled, c.relforcerowsecurity AS force_rls,
       p.policyname, p.permissive, p.roles, p.cmd,
       p.qual AS using_expression, p.with_check
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
LEFT JOIN pg_policies p ON p.schemaname = n.nspname AND p.tablename = c.relname
WHERE n.nspname = 'public' AND c.relkind IN ('r','p')
ORDER BY c.relname, p.policyname;

-- 4) Views: definitions, owner, security options and grants
SELECT v.table_name, v.view_definition,
       c.relowner::regrole AS view_owner,
       c.reloptions,
       has_table_privilege('anon', format('%I.%I', v.table_schema, v.table_name), 'SELECT') AS anon_select,
       has_table_privilege('authenticated', format('%I.%I', v.table_schema, v.table_name), 'SELECT') AS authenticated_select
FROM information_schema.views v
JOIN pg_class c ON c.relname = v.table_name
JOIN pg_namespace n ON n.oid = c.relnamespace AND n.nspname = v.table_schema
WHERE v.table_schema = 'public'
ORDER BY v.table_name;

-- 5) Functions and security configuration
SELECT p.oid::regprocedure AS function_signature,
       pg_get_function_result(p.oid) AS result_type,
       p.prosecdef AS security_definer,
       p.proconfig AS function_settings,
       p.proacl AS function_acl,
       pg_get_functiondef(p.oid) AS definition
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
ORDER BY p.proname, p.oid;

-- 6) Triggers on public tables
SELECT event_object_table AS table_name, trigger_name,
       event_manipulation, action_timing, action_orientation,
       action_statement
FROM information_schema.triggers
WHERE trigger_schema = 'public'
ORDER BY event_object_table, trigger_name;

-- 7) Table and column privileges for anon/authenticated
SELECT table_name, grantee, privilege_type
FROM information_schema.role_table_grants
WHERE table_schema = 'public'
  AND grantee IN ('anon','authenticated')
ORDER BY table_name, grantee, privilege_type;

SELECT table_name, column_name, grantee, privilege_type
FROM information_schema.role_column_grants
WHERE table_schema = 'public'
  AND grantee IN ('anon','authenticated')
ORDER BY table_name, column_name, grantee, privilege_type;
