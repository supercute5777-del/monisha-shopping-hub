-- MONISHA SHOPPING HUB — STAGING DELIVERY OTP PHASE 4 PREFLIGHT
-- READ ONLY. Run ONLY in Staging project hagyetelvyadnuqtqxlr.
-- Run before supabase/staging/20261213_staging_delivery_partner_phase4_otp.sql.
-- This script does not create/alter objects or change rows.
--
-- RESULT 1: required objects, columns and crypto function schemas.
-- RESULT 2: run separately ONLY if public.partner_payouts is reported PRESENT.
-- Keeping the duplicate check separate means a missing table cannot break Result 1.

WITH required_objects AS (
  SELECT 'TABLE'::text AS kind, 'public.orders'::text AS object_name,
         to_regclass('public.orders') IS NOT NULL AS present
  UNION ALL SELECT 'TABLE','public.profiles',to_regclass('public.profiles') IS NOT NULL
  UNION ALL SELECT 'TABLE','public.delivery_partner_profiles',to_regclass('public.delivery_partner_profiles') IS NOT NULL
  UNION ALL SELECT 'TABLE','public.delivery_events',to_regclass('public.delivery_events') IS NOT NULL
  UNION ALL SELECT 'TABLE','public.partner_payouts',to_regclass('public.partner_payouts') IS NOT NULL
  UNION ALL SELECT 'FUNCTION','public.current_app_role()',to_regprocedure('public.current_app_role()') IS NOT NULL
  UNION ALL SELECT 'FUNCTION','public.is_admin()',to_regprocedure('public.is_admin()') IS NOT NULL
),
required_columns AS (
  SELECT 'orders' AS table_name, x.column_name
  FROM (VALUES
    ('id'),('customer_id'),('payment_method'),('customer_confirmation_status'),
    ('order_status'),('assigned_partner_id'),('delivery_otp_hash'),
    ('delivery_fee'),('updated_at')
  ) AS x(column_name)
  UNION ALL
  SELECT 'profiles',x.column_name FROM (VALUES
    ('id'),('app_role'),('account_status')
  ) AS x(column_name)
  UNION ALL
  SELECT 'delivery_partner_profiles',x.column_name FROM (VALUES
    ('user_id'),('approved'),('identity_verification_status')
  ) AS x(column_name)
  UNION ALL
  SELECT 'delivery_events',x.column_name FROM (VALUES
    ('order_id'),('actor_id'),('event_type'),('note')
  ) AS x(column_name)
  UNION ALL
  SELECT 'partner_payouts',x.column_name FROM (VALUES
    ('id'),('partner_id'),('order_id'),('amount'),('payout_status')
  ) AS x(column_name)
),
column_results AS (
  SELECT 'COLUMN'::text AS kind,
         'public.'||r.table_name||'.'||r.column_name AS object_name,
         EXISTS (
           SELECT 1 FROM information_schema.columns c
           WHERE c.table_schema='public'
             AND c.table_name=r.table_name
             AND c.column_name=r.column_name
         ) AS present
  FROM required_columns r
),
crypto_results AS (
  SELECT 'CRYPTO'::text AS kind,
         'pgcrypto extension schema'::text AS object_name,
         EXISTS (SELECT 1 FROM pg_extension WHERE extname='pgcrypto') AS present
  UNION ALL
  SELECT 'CRYPTO','gen_random_bytes(integer) schema: '||
         coalesce((SELECT string_agg(DISTINCT n.nspname, ', ' ORDER BY n.nspname)
                   FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                   WHERE p.proname='gen_random_bytes'
                     AND pg_get_function_identity_arguments(p.oid)='integer'),'NOT FOUND'),
         EXISTS (SELECT 1 FROM pg_proc p
                 WHERE p.proname='gen_random_bytes'
                   AND pg_get_function_identity_arguments(p.oid)='integer')
  UNION ALL
  SELECT 'CRYPTO','crypt(text,text) schema: '||
         coalesce((SELECT string_agg(DISTINCT n.nspname, ', ' ORDER BY n.nspname)
                   FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                   WHERE p.proname='crypt'
                     AND pg_get_function_identity_arguments(p.oid)='text, text'),'NOT FOUND'),
         EXISTS (SELECT 1 FROM pg_proc p
                 WHERE p.proname='crypt'
                   AND pg_get_function_identity_arguments(p.oid)='text, text')
  UNION ALL
  SELECT 'CRYPTO','gen_salt(text) schema: '||
         coalesce((SELECT string_agg(DISTINCT n.nspname, ', ' ORDER BY n.nspname)
                   FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
                   WHERE p.proname='gen_salt'
                     AND pg_get_function_identity_arguments(p.oid)='text'),'NOT FOUND'),
         EXISTS (SELECT 1 FROM pg_proc p
                 WHERE p.proname='gen_salt'
                   AND pg_get_function_identity_arguments(p.oid)='text')
)
SELECT kind, object_name,
       CASE WHEN present THEN 'PRESENT' ELSE 'MISSING' END AS status
FROM (
  SELECT * FROM required_objects
  UNION ALL SELECT * FROM column_results
  UNION ALL SELECT * FROM crypto_results
) checks
ORDER BY kind, object_name;

-- RESULT 2 — DUPLICATE PAYOUT CHECK
-- Run this query ONLY when Result 1 reports public.partner_payouts as PRESENT.
-- It is read-only. Any returned row blocks Phase 4 until duplicates are resolved.
SELECT order_id, count(*) AS payout_rows
FROM public.partner_payouts
WHERE order_id IS NOT NULL
GROUP BY order_id
HAVING count(*) > 1
ORDER BY count(*) DESC, order_id;
