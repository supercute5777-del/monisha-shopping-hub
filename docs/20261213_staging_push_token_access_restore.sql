-- MONISHA SHOPPING HUB — STAGING PUSH TOKEN ACCESS RESTORE
-- Target ONLY: Staging Supabase project hagyetelvyadnuqtqxlr.
-- TYPE: Additive RLS policy change. Does not alter or delete rows or existing policies.
--
-- Important: the supplied post-cleanup CSV shows that the surviving
-- customer_push_tokens_active_customer_guard is RESTRICTIVE, not PERMISSIVE.
-- A restrictive policy alone does not grant access: at least one matching
-- permissive policy is also required. This script adds a narrowly scoped
-- permissive policy with the SAME owner + active-customer conditions.
--
-- It preserves the restrictive guard and refuses to proceed if that guard
-- is missing or is not RESTRICTIVE. No Production changes.

BEGIN;

DO $guard$
DECLARE
  v_rls_enabled boolean;
  v_guard_ok boolean;
BEGIN
  SELECT c.relrowsecurity
    INTO v_rls_enabled
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public'
    AND c.relname = 'customer_push_tokens'
    AND c.relkind = 'r';

  IF v_rls_enabled IS DISTINCT FROM true THEN
    RAISE EXCEPTION
      'ABORTED: RLS is not enabled on public.customer_push_tokens.';
  END IF;

  SELECT EXISTS (
    SELECT 1
    FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'customer_push_tokens'
      AND policyname = 'customer_push_tokens_active_customer_guard'
      AND permissive = 'RESTRICTIVE'
      AND cmd = 'ALL'
      AND roles @> ARRAY['authenticated']::name[]
      AND qual ILIKE '%customer_id%'
      AND qual ILIKE '%account_status%'
      AND qual ILIKE '%app_role%'
      AND with_check ILIKE '%customer_id%'
      AND with_check ILIKE '%account_status%'
      AND with_check ILIKE '%app_role%'
  ) INTO v_guard_ok;

  IF NOT v_guard_ok THEN
    RAISE EXCEPTION
      'ABORTED: expected RESTRICTIVE active-customer guard is missing or does not match.';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'customer_push_tokens'
      AND policyname = 'customer_push_tokens_active_customer_access'
  ) THEN
    CREATE POLICY customer_push_tokens_active_customer_access
      ON public.customer_push_tokens
      AS PERMISSIVE
      FOR ALL
      TO authenticated
      USING (
        customer_id = (SELECT auth.uid())
        AND EXISTS (
          SELECT 1
          FROM public.profiles p
          WHERE p.id = (SELECT auth.uid())
            AND p.app_role = 'customer'
            AND p.account_status = 'active'
        )
      )
      WITH CHECK (
        customer_id = (SELECT auth.uid())
        AND EXISTS (
          SELECT 1
          FROM public.profiles p
          WHERE p.id = (SELECT auth.uid())
            AND p.app_role = 'customer'
            AND p.account_status = 'active'
        )
      );
  END IF;
END
$guard$;

COMMIT;

-- Read-only verification: expect BOTH policies below.
SELECT
  'PUSH_TOKEN_POLICY_FINAL_CHECK' AS section,
  tablename,
  policyname,
  permissive,
  roles,
  cmd,
  qual AS using_expression,
  with_check AS check_expression
FROM pg_policies
WHERE schemaname = 'public'
  AND tablename = 'customer_push_tokens'
ORDER BY policyname;
