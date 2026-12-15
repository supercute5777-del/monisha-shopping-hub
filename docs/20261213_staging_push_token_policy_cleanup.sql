-- MONISHA SHOPPING HUB — STAGING PUSH TOKEN POLICY CLEANUP
-- Target ONLY: Staging Supabase project hagyetelvyadnuqtqxlr.
-- TYPE: Database policy change (NOT read-only).
-- PURPOSE: Remove the redundant broad policy on customer_push_tokens.
--
-- Evidence from supplied Staging RLS_POLICY CSV:
--   customer_manages_own_push_tokens checks ownership only.
--   customer_push_tokens_active_customer_guard additionally requires
--   profiles.app_role='customer' and profiles.account_status='active'.
-- PostgreSQL permissive policies combine with OR; the broad policy can
-- bypass the active-customer condition when both policies are permissive.
--
-- SAFETY: Staging only. No token rows, orders, stock, or accounts are changed.
-- Refuses to run unless RLS and the expected guard policy are present.
-- Does not touch Production or main.

BEGIN;

DO $guard$
DECLARE
  v_rls_enabled boolean;
  v_guard_exists boolean;
  v_broad_exists boolean;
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
      'ABORTED: RLS is not enabled on public.customer_push_tokens. No policy was changed.';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'customer_push_tokens'
      AND policyname = 'customer_push_tokens_active_customer_guard'
      AND cmd = 'ALL'
      AND roles @> ARRAY['authenticated']::name[]
      AND qual ILIKE '%account_status%'
      AND qual ILIKE '%app_role%'
      AND with_check ILIKE '%account_status%'
      AND with_check ILIKE '%app_role%'
  ) INTO v_guard_exists;

  IF NOT v_guard_exists THEN
    RAISE EXCEPTION
      'ABORTED: expected active-customer guard policy is missing or does not match. No policy was changed.';
  END IF;

  SELECT EXISTS (
    SELECT 1 FROM pg_policies
    WHERE schemaname = 'public'
      AND tablename = 'customer_push_tokens'
      AND policyname = 'customer_manages_own_push_tokens'
  ) INTO v_broad_exists;

  IF v_broad_exists THEN
    EXECUTE 'DROP POLICY customer_manages_own_push_tokens ON public.customer_push_tokens';
  END IF;
END
$guard$;

COMMIT;

SELECT
  'PUSH_TOKEN_POLICY_POSTCHECK' AS section,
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
