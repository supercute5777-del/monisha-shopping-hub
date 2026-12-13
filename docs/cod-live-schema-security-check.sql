-- Monisha Shopping Hub: final live-schema/security preflight
-- READ ONLY. SELECT statements only; no data/schema/policy/grant changes.
-- Run only in the PRIMARY monisha-shopping-hub Supabase project.
-- Share result rows only. Never share passwords, tokens, API keys, or secrets.

WITH expected(table_name,column_name) AS (
 VALUES
 ('orders','id'),('orders','customer_id'),('orders','shop_id'),('orders','order_status'),
 ('orders','payment_method'),('orders','payment_status'),('orders','subtotal'),
 ('orders','delivery_fee'),('orders','total_amount'),('orders','delivery_address'),
 ('orders','delivery_latitude'),('orders','delivery_longitude'),
 ('orders','customer_name_snapshot'),('orders','customer_phone_snapshot'),
 ('orders','delivery_landmark'),('orders','shop_availability_decision'),
 ('orders','shop_decided_at'),('orders','admin_order_decision'),('orders','admin_decided_at'),
 ('orders','customer_confirmed_at'),('orders','delivery_fee_set_by'),('orders','delivery_fee_set_at'),
 ('orders','customer_confirmation_status'),
 ('order_items','id'),('order_items','order_id'),('order_items','product_id'),
 ('order_items','product_name_snapshot'),('order_items','quantity'),('order_items','unit_price'),
 ('profiles','id'),('profiles','app_role'),('profiles','account_status'),
 ('shops','id'),('shops','owner_id'),('shops','approval_status'),
 ('products','id'),('products','shop_id'),('products','approval_status'),
 ('products','selling_price'),('products','stock_quantity')
),
report AS (
 SELECT 'COLUMN'::text section,e.table_name||'.'||e.column_name object_name,
 jsonb_build_object('exists',c.column_name IS NOT NULL,'data_type',c.data_type,
 'udt_name',c.udt_name,'nullable',c.is_nullable,'default',c.column_default) details
 FROM expected e LEFT JOIN information_schema.columns c
 ON c.table_schema='public' AND c.table_name=e.table_name AND c.column_name=e.column_name

 UNION ALL
 SELECT 'CONSTRAINT',cl.relname||'.'||co.conname,
 jsonb_build_object('type',co.contype,'definition',pg_get_constraintdef(co.oid,true),
 'validated',co.convalidated)
 FROM pg_constraint co JOIN pg_class cl ON cl.oid=co.conrelid
 JOIN pg_namespace ns ON ns.oid=cl.relnamespace
 WHERE ns.nspname='public' AND cl.relname IN ('orders','order_items','profiles','shops','products')

 UNION ALL
 SELECT 'RLS',cl.relname,
 jsonb_build_object('rls_enabled',cl.relrowsecurity,'force_rls',cl.relforcerowsecurity)
 FROM pg_class cl JOIN pg_namespace ns ON ns.oid=cl.relnamespace
 WHERE ns.nspname='public' AND cl.relname IN ('orders','order_items','profiles','shops','products')
 AND cl.relkind IN ('r','p')

 UNION ALL
 SELECT 'POLICY',tablename||'.'||policyname,
 jsonb_build_object('command',cmd,'roles',roles,'permissive',permissive,
 'using',qual,'with_check',with_check)
 FROM pg_policies WHERE schemaname='public'
 AND tablename IN ('orders','order_items','profiles','shops','products')

 UNION ALL
 SELECT 'TABLE GRANT',table_name||'.'||grantee,
 jsonb_build_object('privilege',privilege_type,'grantable',is_grantable)
 FROM information_schema.role_table_grants
 WHERE table_schema='public' AND table_name IN ('orders','order_items','profiles','shops','products')
 AND grantee IN ('anon','authenticated','service_role')

 UNION ALL
 SELECT 'FUNCTION',p.oid::regprocedure::text,
 jsonb_build_object('security_definer',p.prosecdef,'search_path_config',p.proconfig,
 'authenticated_can_execute',has_function_privilege('authenticated',p.oid,'EXECUTE'),
 'anon_can_execute',has_function_privilege('anon',p.oid,'EXECUTE'),
 'service_role_can_execute',has_function_privilege('service_role',p.oid,'EXECUTE'),
 'acl',p.proacl)
 FROM pg_proc p JOIN pg_namespace ns ON ns.oid=p.pronamespace
 WHERE ns.nspname='public' AND p.proname IN
 ('create_cod_order_with_location','shop_decide_cod_order',
  'admin_decide_cod_order','finalize_cod_order_decisions','is_admin')
)
SELECT section,object_name,details FROM report ORDER BY section,object_name;
