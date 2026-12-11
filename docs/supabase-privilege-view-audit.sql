-- Monisha Shopping Hub: READ-ONLY privilege and guest-view security audit
-- Run in Supabase SQL Editor. No changes are made.

-- A) Table privileges
SELECT table_name, grantee, privilege_type
FROM information_schema.role_table_grants
WHERE table_schema = 'public'
  AND grantee IN ('anon','authenticated')
ORDER BY table_name, grantee, privilege_type;

-- B) Column-level privileges (important for protected fields)
SELECT table_name, column_name, grantee, privilege_type
FROM information_schema.role_column_grants
WHERE table_schema = 'public'
  AND grantee IN ('anon','authenticated')
ORDER BY table_name, column_name, grantee, privilege_type;

-- C) Guest views: owner, security options, definition, and base-table privileges
SELECT v.table_name, c.relowner::regrole AS view_owner,
       c.reloptions, v.view_definition
FROM information_schema.views v
JOIN pg_class c ON c.relname = v.table_name
JOIN pg_namespace n ON n.oid = c.relnamespace AND n.nspname = v.table_schema
WHERE v.table_schema = 'public'
  AND v.table_name IN ('public_guest_shops','public_guest_products')
ORDER BY v.table_name;

-- D) Function execution grants
SELECT p.oid::regprocedure AS function_signature,
       p.prosecdef AS security_definer,
       p.proconfig AS function_settings,
       p.proacl AS function_acl
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
ORDER BY p.proname, p.oid;