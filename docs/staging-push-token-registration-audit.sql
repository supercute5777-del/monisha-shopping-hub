-- Monisha Shopping Hub — STAGING push-token registration audit
-- READ ONLY. Run only in Supabase project hagyetelvyadnuqtqxlr.
-- Does not expose FCM tokens, customer IDs, or personal data.
-- Does not modify rows, permissions, orders, or send notifications.

WITH token_stats AS (
  SELECT
    count(*)::bigint AS registered_device_count,
    count(DISTINCT customer_id)::bigint AS customer_count,
    max(updated_at) AS most_recent_token_update
  FROM public.customer_push_tokens
),
table_security AS (
  SELECT
    c.relrowsecurity AS rls_enabled,
    c.relforcerowsecurity AS force_rls_enabled
  FROM pg_class c
  JOIN pg_namespace n ON n.oid = c.relnamespace
  WHERE n.nspname = 'public'
    AND c.relname = 'customer_push_tokens'
),
policy_stats AS (
  SELECT count(*)::bigint AS policy_count
  FROM pg_policies
  WHERE schemaname = 'public'
    AND tablename = 'customer_push_tokens'
),
privilege_stats AS (
  SELECT
    has_table_privilege('authenticated', 'public.customer_push_tokens', 'SELECT') AS authenticated_select,
    has_table_privilege('authenticated', 'public.customer_push_tokens', 'INSERT') AS authenticated_insert,
    has_table_privilege('authenticated', 'public.customer_push_tokens', 'DELETE') AS authenticated_delete,
    has_table_privilege('anon', 'public.customer_push_tokens', 'SELECT') AS anon_select
)
SELECT
  t.registered_device_count,
  t.customer_count,
  t.most_recent_token_update,
  s.rls_enabled,
  s.force_rls_enabled,
  p.policy_count,
  v.authenticated_select,
  v.authenticated_insert,
  v.authenticated_delete,
  v.anon_select
FROM token_stats t
CROSS JOIN table_security s
CROSS JOIN policy_stats p
CROSS JOIN privilege_stats v;
