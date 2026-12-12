-- Monisha Shopping Hub: complete column-level privilege inventory
-- READ ONLY. Run in Supabase SQL Editor. Does not change schema, data, grants, policies or functions.
-- Grouped output avoids the 100-row UI cap hiding later tables.
SELECT
  table_schema,
  table_name,
  grantee,
  privilege_type,
  is_grantable,
  count(*) AS granted_column_count,
  string_agg(column_name, ', ' ORDER BY column_name) AS granted_columns
FROM information_schema.column_privileges
WHERE table_schema = 'public'
  AND grantee IN ('anon', 'authenticated', 'PUBLIC')
GROUP BY table_schema, table_name, grantee, privilege_type, is_grantable
ORDER BY table_name, grantee, privilege_type;

-- Also list table owners and whether RLS is forced, for safe grant-remediation planning.
SELECT
  n.nspname AS schema_name,
  c.relname AS table_name,
  pg_get_userbyid(c.relowner) AS table_owner,
  c.relrowsecurity AS rls_enabled,
  c.relforcerowsecurity AS force_rls
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname = 'public'
  AND c.relkind IN ('r','p','v','m')
ORDER BY c.relname;
