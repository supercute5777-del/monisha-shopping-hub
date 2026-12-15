-- Monisha Shopping Hub: READ-ONLY RLS policy audit
-- Run this query in Supabase SQL Editor. It does not change anything.
SELECT
  schemaname,
  tablename,
  policyname,
  permissive,
  roles,
  cmd,
  qual AS using_expression,
  with_check
FROM pg_policies
WHERE schemaname = 'public'
ORDER BY tablename, policyname;