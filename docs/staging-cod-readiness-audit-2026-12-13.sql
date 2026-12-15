-- Monisha Shopping Hub — Staging COD readiness audit (READ ONLY)
-- Run ONLY in project hagyetelvyadnuqtqxlr (Staging).
-- This query makes no changes and does not create test data.
-- It reports missing objects, function security, required grants, RLS, trigger and Admin profile.
WITH required_objects(name, kind) AS (
  VALUES
    ('profiles','table'),('shop_applications','table'),('shops','table'),
    ('products','table'),('orders','table'),('order_items','table'),
    ('public_guest_shops','view'),('public_guest_products','view'),
    ('order_push_outbox','table'),('customer_push_tokens','table'),
    ('order_push_deliveries','table')
),
object_status AS (
  SELECT r.name,r.kind,
    CASE WHEN r.kind='table'
      THEN to_regclass('public.'||r.name) IS NOT NULL
      ELSE EXISTS (SELECT 1 FROM information_schema.views v
        WHERE v.table_schema='public' AND v.table_name=r.name)
    END AS present
  FROM required_objects r
),
required_functions(signature) AS (
  VALUES
  ('public.current_app_role()'),
  ('public.is_admin()'),
  ('public.handle_new_user()'),
  ('public.admin_review_product(uuid,text,text)'),
  ('public.admin_review_shop_application(uuid,text,text)'),
  ('public.create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text)'),
  ('public.shop_decide_cod_order(uuid,text)'),
  ('public.admin_decide_cod_order(uuid,text,numeric)'),
  ('public.finalize_cod_order_decisions(uuid)')
),
function_status AS (
  SELECT signature,
    to_regprocedure(signature) IS NOT NULL AS present,
    COALESCE((SELECT p.prosecdef FROM pg_proc p WHERE p.oid=to_regprocedure(signature)),false) AS security_definer
  FROM required_functions
),
rls_status AS (
  SELECT c.relname, c.relrowsecurity
  FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
  WHERE n.nspname='public' AND c.relkind='r'
),
trigger_status AS (
  SELECT EXISTS (
    SELECT 1 FROM pg_trigger t
    JOIN pg_class c ON c.oid=t.tgrelid
    JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='auth' AND c.relname='users'
      AND t.tgname='on_auth_user_created' AND NOT t.tgisinternal
  ) AS present
),
admin_status AS (
  SELECT EXISTS (
    SELECT 1 FROM public.profiles p
    JOIN auth.users u ON u.id=p.id
    WHERE lower(u.email)=lower('supercute5777@gmail.com')
      AND p.app_role='admin' AND p.account_status='active'
  ) AS active_admin_profile
)
SELECT 'OBJECT' AS category, name AS item,
       CASE WHEN present THEN 'PASS' ELSE 'MISSING' END AS status,
       kind AS detail
FROM object_status
UNION ALL
SELECT 'FUNCTION', signature,
       CASE WHEN NOT present THEN 'MISSING'
            WHEN security_definer THEN 'PASS'
            ELSE 'NOT_SECURITY_DEFINER' END,
       'SECURITY DEFINER required'
FROM function_status
UNION ALL
SELECT 'RLS', relname,
       CASE WHEN relrowsecurity THEN 'ENABLED' ELSE 'DISABLED' END,
       'public base table'
FROM rls_status
UNION ALL
SELECT 'AUTH_TRIGGER','auth.users:on_auth_user_created',
       CASE WHEN present THEN 'PASS' ELSE 'MISSING' END,
       'profile bootstrap trigger'
FROM trigger_status
UNION ALL
SELECT 'ADMIN_PROFILE','Staging Admin',
       CASE WHEN active_admin_profile THEN 'PASS' ELSE 'MISSING_OR_INACTIVE' END,
       'admin email matched in auth.users and active admin profile'
FROM admin_status
ORDER BY 1,2;

-- Privilege checks: expected false for direct client INSERT on protected tables.
SELECT 'authenticated direct INSERT' AS check_name, table_name,
       has_table_privilege('authenticated','public.'||table_name,'INSERT') AS granted
FROM (VALUES ('orders'),('order_items'),('profiles')) t(table_name)
UNION ALL
SELECT 'authenticated guarded RPC EXECUTE', signature,
       has_function_privilege('authenticated',to_regprocedure(signature),'EXECUTE')
FROM (VALUES
 ('public.create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text)'),
 ('public.shop_decide_cod_order(uuid,text)'),
 ('public.admin_decide_cod_order(uuid,text,numeric)')
) f(signature);

-- Required order workflow columns.
SELECT column_name, data_type, is_nullable
FROM information_schema.columns
WHERE table_schema='public' AND table_name='orders'
  AND column_name IN (
    'customer_name_snapshot','customer_phone_snapshot','delivery_landmark',
    'shop_availability_decision','shop_decided_at','admin_order_decision',
    'admin_decided_at','customer_confirmed_at','delivery_fee_set_by',
    'delivery_fee_set_at','customer_confirmation_status'
  )
ORDER BY column_name;
