-- MONISHA SHOPPING HUB — STAGING COD ACCESS AUDIT
-- READ ONLY. Target ONLY Staging project hagyetelvyadnuqtqxlr.
-- Run after staging-cod-readiness-preflight.sql. This query makes no changes.

-- Result 1: effective table grants for client roles.
SELECT 'TABLE_GRANT' AS section,
       table_name AS object_name,
       grantee AS role_name,
       string_agg(privilege_type, ', ' ORDER BY privilege_type) AS details
FROM information_schema.role_table_grants
WHERE table_schema='public'
  AND grantee IN ('anon','authenticated')
  AND table_name IN (
    'orders','order_items','products','shops','profiles',
    'customer_push_tokens','order_push_outbox','order_push_deliveries'
  )
GROUP BY table_name, grantee
ORDER BY table_name, grantee;

-- Result 2: RLS policies on COD-related tables.
SELECT 'RLS_POLICY' AS section,
       tablename AS object_name,
       policyname AS role_name,
       'cmd='||cmd||'; roles='||array_to_string(roles, ',')||
       '; using='||COALESCE(qual,'')||
       '; check='||COALESCE(with_check,'') AS details
FROM pg_policies
WHERE schemaname='public'
  AND tablename IN (
    'orders','order_items','products','shops','profiles',
    'customer_push_tokens','order_push_outbox','order_push_deliveries'
  )
ORDER BY tablename, policyname;

-- Result 3: order status and payment constraints.
SELECT 'CHECK_CONSTRAINT' AS section,
       c.conrelid::regclass::text AS object_name,
       c.conname AS role_name,
       pg_get_constraintdef(c.oid) AS details
FROM pg_constraint c
WHERE c.contype='c'
  AND c.conrelid IN (
    'public.orders'::regclass,
    'public.order_items'::regclass,
    'public.products'::regclass,
    'public.shops'::regclass
  )
ORDER BY c.conrelid::regclass::text, c.conname;

-- Result 4: COD RPC security attributes and exact definitions.
SELECT 'COD_FUNCTION' AS section,
       p.oid::regprocedure::text AS object_name,
       CASE WHEN p.prosecdef THEN 'SECURITY DEFINER' ELSE 'SECURITY INVOKER' END AS role_name,
       'search_path='||COALESCE(array_to_string(p.proconfig, ','),'(default)')||
       E'\n'||pg_get_functiondef(p.oid) AS details
FROM pg_proc p
WHERE p.oid IN (
  to_regprocedure('public.create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text)'),
  to_regprocedure('public.shop_decide_cod_order(uuid,text)'),
  to_regprocedure('public.admin_decide_cod_order(uuid,text,numeric)'),
  to_regprocedure('public.finalize_cod_order_decisions(uuid)')
)
ORDER BY p.oid::regprocedure::text;
