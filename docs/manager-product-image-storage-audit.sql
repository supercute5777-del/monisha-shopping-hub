-- Monisha Shopping Hub: READ-ONLY Storage audit for product image uploads.
-- Run each SELECT in Supabase SQL Editor. This file changes nothing.
-- Never share secret keys, JWTs, passwords or full auth tokens.

-- 1) Bucket existence and public-read setting.
SELECT id, name, public, file_size_limit, allowed_mime_types
FROM storage.buckets
WHERE id = 'product-images';

-- 2) Every policy on storage.objects (look for broad authenticated/PUBLIC INSERT/UPDATE/DELETE).
SELECT schemaname, tablename, policyname, permissive, roles, cmd,
       qual AS using_expression, with_check
FROM pg_policies
WHERE schemaname = 'storage' AND tablename = 'objects'
ORDER BY policyname;

-- 3) Confirm shop ownership/status and manager profile columns used by the proposed policy.
SELECT table_name, column_name, data_type
FROM information_schema.columns
WHERE table_schema = 'public'
  AND (
    (table_name = 'shops' AND column_name IN ('id','owner_id','approval_status'))
    OR
    (table_name = 'profiles' AND column_name IN ('id','app_role','account_status'))
  )
ORDER BY table_name, ordinal_position;

-- 4) Confirm Storage foldername helper exists.
SELECT to_regprocedure('storage.foldername(text)') AS foldername_function;
