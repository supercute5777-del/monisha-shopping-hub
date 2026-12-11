-- Monisha Shopping Hub: focused guest catalogue contract inspection
-- READ ONLY. Run each SELECT separately in Supabase SQL Editor.
-- Purpose: collect exact columns and security properties for the existing guest views
-- before changing index.html. This script does not create, update, or delete anything.

-- 1) Exact output columns exposed by the two guest views
SELECT table_name, ordinal_position, column_name, data_type, udt_name, is_nullable
FROM information_schema.columns
WHERE table_schema = 'public'
  AND table_name IN ('public_guest_shops', 'public_guest_products')
ORDER BY table_name, ordinal_position;

-- 2) Exact view SQL, owner, options, and read grants
SELECT v.table_name,
       v.view_definition,
       c.relowner::regrole AS view_owner,
       c.reloptions,
       has_table_privilege('anon', format('%I.%I', v.table_schema, v.table_name), 'SELECT') AS anon_select,
       has_table_privilege('authenticated', format('%I.%I', v.table_schema, v.table_name), 'SELECT') AS authenticated_select
FROM information_schema.views v
JOIN pg_class c ON c.relname = v.table_name
JOIN pg_namespace n ON n.oid = c.relnamespace AND n.nspname = v.table_schema
WHERE v.table_schema = 'public'
  AND v.table_name IN ('public_guest_shops', 'public_guest_products')
ORDER BY v.table_name;

-- 3) Base tables referenced directly by those views
SELECT DISTINCT view_class.relname AS view_name,
       base_class.relname AS referenced_table
FROM pg_rewrite rw
JOIN pg_class view_class ON view_class.oid = rw.ev_class
JOIN pg_depend dep ON dep.objid = rw.oid
JOIN pg_class base_class ON base_class.oid = dep.refobjid
JOIN pg_namespace ns ON ns.oid = base_class.relnamespace
WHERE view_class.relnamespace = 'public'::regnamespace
  AND view_class.relname IN ('public_guest_shops', 'public_guest_products')
  AND base_class.oid <> view_class.oid
  AND ns.nspname = 'public'
ORDER BY view_class.relname, base_class.relname;

-- 4) RLS state and policies for the base tables discovered in query 3.
WITH guest_view_bases AS (
  SELECT DISTINCT base_class.oid AS base_oid
  FROM pg_rewrite rw
  JOIN pg_class view_class ON view_class.oid = rw.ev_class
  JOIN pg_depend dep ON dep.objid = rw.oid
  JOIN pg_class base_class ON base_class.oid = dep.refobjid
  JOIN pg_namespace ns ON ns.oid = base_class.relnamespace
  WHERE view_class.relnamespace = 'public'::regnamespace
    AND view_class.relname IN ('public_guest_shops', 'public_guest_products')
    AND base_class.oid <> view_class.oid
    AND ns.nspname = 'public'
)
SELECT c.relname AS table_name,
       c.relrowsecurity AS rls_enabled,
       c.relforcerowsecurity AS force_rls,
       p.policyname, p.roles, p.cmd, p.qual, p.with_check
FROM guest_view_bases b
JOIN pg_class c ON c.oid = b.base_oid
LEFT JOIN pg_policies p
  ON p.schemaname = 'public' AND p.tablename = c.relname
ORDER BY c.relname, p.policyname;

-- 5) Confirm only the expected public read grants exist on the guest views
SELECT table_name, grantee, privilege_type
FROM information_schema.role_table_grants
WHERE table_schema = 'public'
  AND table_name IN ('public_guest_shops', 'public_guest_products')
  AND grantee IN ('anon', 'authenticated')
ORDER BY table_name, grantee, privilege_type;
