-- MONISHA SHOPPING HUB — STAGING COD READINESS PREFLIGHT
-- READ ONLY. Run ONLY in Staging project hagyetelvyadnuqtqxlr.
-- This checks the live COD RPCs, columns and tables used by the current app.
-- It does not create, alter, insert, update, or delete anything.

WITH checks AS (
  SELECT 'RPC'::text AS category,
         'public.create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text)'::text AS item,
         CASE WHEN to_regprocedure('public.create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text)') IS NULL
              THEN 'MISSING'
              WHEN has_function_privilege('authenticated', to_regprocedure('public.create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text)'), 'EXECUTE')
              THEN 'PRESENT + EXECUTE'
              ELSE 'PRESENT BUT NO EXECUTE' END AS status,
         'Customer checkout RPC used by index.html'::text AS detail
  UNION ALL
  SELECT 'RPC','public.shop_decide_cod_order(uuid,text)',
         CASE WHEN to_regprocedure('public.shop_decide_cod_order(uuid,text)') IS NULL THEN 'MISSING'
              WHEN has_function_privilege('authenticated',to_regprocedure('public.shop_decide_cod_order(uuid,text)'),'EXECUTE') THEN 'PRESENT + EXECUTE'
              ELSE 'PRESENT BUT NO EXECUTE' END,
         'Manager decision RPC used by decide-cod-order Edge Function'
  UNION ALL
  SELECT 'RPC','public.admin_decide_cod_order(uuid,text,numeric)',
         CASE WHEN to_regprocedure('public.admin_decide_cod_order(uuid,text,numeric)') IS NULL THEN 'MISSING'
              WHEN has_function_privilege('authenticated',to_regprocedure('public.admin_decide_cod_order(uuid,text,numeric)'),'EXECUTE') THEN 'PRESENT + EXECUTE'
              ELSE 'PRESENT BUT NO EXECUTE' END,
         'Admin COD decision RPC used by decide-cod-order Edge Function'
  UNION ALL
  SELECT 'RPC','public.finalize_cod_order_decisions(uuid)',
         CASE WHEN to_regprocedure('public.finalize_cod_order_decisions(uuid)') IS NULL THEN 'MISSING'
              ELSE 'PRESENT' END,
         'Shared two-party COD finalizer'
  UNION ALL
  SELECT 'RPC','public.is_admin()',
         CASE WHEN to_regprocedure('public.is_admin()') IS NULL THEN 'MISSING'
              WHEN has_function_privilege('authenticated',to_regprocedure('public.is_admin()'),'EXECUTE') THEN 'PRESENT + EXECUTE'
              ELSE 'PRESENT BUT NO EXECUTE' END,
         'Admin authorization check'
  UNION ALL
  SELECT 'TABLE',t,
         CASE WHEN to_regclass('public.'||t) IS NULL THEN 'MISSING' ELSE 'PRESENT' END,
         'Required COD table'
  FROM (VALUES ('orders'),('order_items'),('products'),('shops'),('profiles'),
               ('order_push_outbox'),('customer_push_tokens'),('order_push_deliveries')) AS x(t)
  UNION ALL
  SELECT 'COLUMN',c.table_name||'.'||c.column_name,
         CASE WHEN EXISTS (
           SELECT 1 FROM information_schema.columns i
           WHERE i.table_schema='public' AND i.table_name=c.table_name AND i.column_name=c.column_name
         ) THEN 'PRESENT' ELSE 'MISSING' END,
         'Column required by COD UI / RPC'
  FROM (VALUES
    ('orders','customer_confirmation_status'),
    ('orders','shop_availability_decision'),
    ('orders','admin_order_decision'),
    ('orders','delivery_fee_set_at'),
    ('orders','delivery_latitude'),
    ('orders','delivery_longitude'),
    ('orders','delivery_landmark'),
    ('orders','customer_name_snapshot'),
    ('orders','customer_phone_snapshot'),
    ('orders','assigned_partner_id'),
    ('order_items','product_name_snapshot'),
    ('products','approval_status'),
    ('products','stock_quantity'),
    ('shops','owner_id'),
    ('shops','approval_status'),
    ('profiles','app_role'),
    ('profiles','account_status')
  ) AS c(table_name,column_name)
  UNION ALL
  SELECT 'RLS',t,
         COALESCE((SELECT CASE WHEN c.relrowsecurity THEN 'ENABLED' ELSE 'DISABLED' END
                   FROM pg_class c WHERE c.oid=to_regclass('public.'||t)),'TABLE MISSING'),
         'Row-level security'
  FROM (VALUES ('orders'),('order_items'),('products'),('shops'),('profiles')) AS x(t)
)
SELECT category,item,status,detail
FROM checks
ORDER BY category,item;
