-- MONISHA SHOPPING HUB — SINGLE-RESULT SHOP SUSPENSION PREFLIGHT
-- READ ONLY. Run ONLY in Staging project hagyetelvyadnuqtqxlr.
-- One result set, suitable for CSV export. Makes no changes.

WITH checks AS (
  SELECT 'OBJECT'::text AS category,'public.shops'::text AS item,
         CASE WHEN to_regclass('public.shops') IS NOT NULL THEN 'PASS' ELSE 'MISSING' END AS status,
         'Required table'::text AS detail
  UNION ALL SELECT 'OBJECT','public.products',
         CASE WHEN to_regclass('public.products') IS NOT NULL THEN 'PASS' ELSE 'MISSING' END,
         'Required table'
  UNION ALL SELECT 'OBJECT','public.orders',
         CASE WHEN to_regclass('public.orders') IS NOT NULL THEN 'PASS' ELSE 'MISSING' END,
         'Required table'
  UNION ALL SELECT 'FUNCTION','public.is_admin()',
         CASE WHEN to_regprocedure('public.is_admin()') IS NOT NULL THEN 'PASS' ELSE 'MISSING' END,
         'Required admin authorization'
  UNION ALL SELECT 'FUNCTION','public.finalize_cod_order_decisions(uuid)',
         CASE WHEN to_regprocedure('public.finalize_cod_order_decisions(uuid)') IS NOT NULL THEN 'PASS' ELSE 'MISSING' END,
         'Required COD finalizer'
  UNION ALL SELECT 'FUNCTION','public.shop_decide_cod_order(uuid,text)',
         CASE WHEN to_regprocedure('public.shop_decide_cod_order(uuid,text)') IS NOT NULL THEN 'PASS' ELSE 'MISSING' END,
         'Required Manager COD RPC'
  UNION ALL SELECT 'FUNCTION','public.admin_set_shop_approval_status(uuid,text,text)',
         CASE WHEN to_regprocedure('public.admin_set_shop_approval_status(uuid,text,text)') IS NOT NULL THEN 'ALREADY EXISTS' ELSE 'NOT CREATED YET' END,
         'New Admin suspension RPC'
  UNION ALL SELECT 'CONSTRAINT','shops_approval_status_check',
         CASE WHEN EXISTS (
           SELECT 1 FROM pg_constraint
           WHERE conrelid=to_regclass('public.shops')
             AND conname='shops_approval_status_check'
             AND pg_get_constraintdef(oid) ILIKE '%suspended%'
         ) THEN 'PASS' ELSE 'MISSING OR DOES NOT ALLOW SUSPENDED' END,
         'Must permit approved and suspended states'
  UNION ALL SELECT 'RLS','public.shops',
         COALESCE((SELECT CASE WHEN relrowsecurity THEN 'ENABLED' ELSE 'DISABLED' END
                   FROM pg_class WHERE oid=to_regclass('public.shops')),'TABLE MISSING'),
         'Row level security'
  UNION ALL SELECT 'RLS','public.products',
         COALESCE((SELECT CASE WHEN relrowsecurity THEN 'ENABLED' ELSE 'DISABLED' END
                   FROM pg_class WHERE oid=to_regclass('public.products')),'TABLE MISSING'),
         'Row level security'
  UNION ALL SELECT 'POLICY','shops policies',
         CASE WHEN EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='shops')
              THEN 'PRESENT' ELSE 'MISSING' END,
         COALESCE((SELECT string_agg(policyname||' ['||cmd||']', '; ' ORDER BY policyname)
                   FROM pg_policies WHERE schemaname='public' AND tablename='shops'),'No policies')
  UNION ALL SELECT 'POLICY','products policies',
         CASE WHEN EXISTS(SELECT 1 FROM pg_policies WHERE schemaname='public' AND tablename='products')
              THEN 'PRESENT' ELSE 'MISSING' END,
         COALESCE((SELECT string_agg(policyname||' ['||cmd||']', '; ' ORDER BY policyname)
                   FROM pg_policies WHERE schemaname='public' AND tablename='products'),'No policies')
)
SELECT category,item,status,detail FROM checks ORDER BY category,item;
