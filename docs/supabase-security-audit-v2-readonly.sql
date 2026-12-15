-- Monisha Shopping Hub: targeted READ-ONLY security audit (v2)
-- Branch: feature/supabase-admin-approval
-- Run each SELECT separately in Supabase SQL Editor and export each result as CSV.
-- This file makes NO database changes. Never export secrets, passwords, JWTs or key values.

-- 1) RLS state for every public table (tables without RLS are high priority).
SELECT n.nspname AS schema_name, c.relname AS table_name,
       c.relrowsecurity AS rls_enabled, c.relforcerowsecurity AS force_rls
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND c.relkind IN ('r','p')
ORDER BY c.relname;

-- 2) All policies, including command and role scope.
SELECT schemaname, tablename, policyname, permissive, roles, cmd,
       qual AS using_expression, with_check
FROM pg_policies WHERE schemaname='public'
ORDER BY tablename, policyname;

-- 3) Table-level privileges. Review INSERT/UPDATE/DELETE/TRUNCATE/REFERENCES/TRIGGER.
SELECT table_name, grantee, privilege_type, is_grantable
FROM information_schema.role_table_grants
WHERE table_schema='public' AND grantee IN ('anon','authenticated','PUBLIC')
ORDER BY table_name, grantee, privilege_type;

-- 4) Column-level privileges. Critical for protected fields such as app_role, approval_status,
-- order_status, assigned_partner_id, payment_status, delivery_otp_hash, payout/COD fields.
SELECT table_name, column_name, grantee, privilege_type, is_grantable
FROM information_schema.role_column_grants
WHERE table_schema='public' AND grantee IN ('anon','authenticated','PUBLIC')
ORDER BY table_name, column_name, grantee, privilege_type;

-- 5) Effective privilege checks for each public table and role.
SELECT c.relname AS table_name, r.rolname AS role_name,
       has_table_privilege(r.rolname, c.oid, 'SELECT') AS can_select,
       has_table_privilege(r.rolname, c.oid, 'INSERT') AS can_insert,
       has_table_privilege(r.rolname, c.oid, 'UPDATE') AS can_update,
       has_table_privilege(r.rolname, c.oid, 'DELETE') AS can_delete,
       has_table_privilege(r.rolname, c.oid, 'TRUNCATE') AS can_truncate
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
CROSS JOIN pg_roles r
WHERE n.nspname='public' AND c.relkind IN ('r','p')
  AND r.rolname IN ('anon','authenticated')
ORDER BY c.relname, r.rolname;

-- 6) Public functions: SECURITY DEFINER, search_path and expanded EXECUTE grants.
SELECT p.oid::regprocedure AS function_signature,
       p.prosecdef AS security_definer, p.proconfig AS function_settings,
       coalesce(array_to_string(array_agg(DISTINCT
         CASE WHEN x.grantee=0 THEN 'PUBLIC' ELSE pg_get_userbyid(x.grantee) END
         || ':' || x.privilege_type), ', '), 'NO ACL ROW') AS execute_acl
FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
LEFT JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f', p.proowner))) x ON true
WHERE n.nspname='public'
GROUP BY p.oid, p.prosecdef, p.proconfig
ORDER BY p.proname, p.oid;

-- 7) Default privileges affecting future public tables/functions.
SELECT defaclrole::regrole AS grantor,
       coalesce(n.nspname, 'ALL SCHEMAS') AS schema_name,
       defaclobjtype AS object_type, defaclacl
FROM pg_default_acl d LEFT JOIN pg_namespace n ON n.oid=d.defaclnamespace
WHERE d.defaclnamespace=0 OR n.nspname='public'
ORDER BY grantor, schema_name, object_type;

-- 8) Guest view security options and definitions.
SELECT v.table_name, c.relowner::regrole AS view_owner, c.reloptions,
       has_table_privilege('anon', c.oid, 'SELECT') AS anon_select,
       has_table_privilege('authenticated', c.oid, 'SELECT') AS authenticated_select,
       v.view_definition
FROM information_schema.views v
JOIN pg_class c ON c.relname=v.table_name
JOIN pg_namespace n ON n.oid=c.relnamespace AND n.nspname=v.table_schema
WHERE v.table_schema='public'
  AND v.table_name IN ('public_guest_shops','public_guest_products')
ORDER BY v.table_name;

-- 9) Confirm COD RPC presence and ACL (empty result means function absent).
SELECT p.oid::regprocedure AS function_signature, p.prosecdef, p.proconfig, p.proacl
FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
WHERE n.nspname='public' AND p.proname='create_cod_order';