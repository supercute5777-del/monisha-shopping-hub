-- Monisha Shopping Hub — COD staging post-migration verification
-- READ ONLY: this script performs catalog checks and raises an exception on failure.
-- Run ONLY after applying 202612120005_cod_two_party_location_workflow.sql
-- to the disposable staging project. It does not create orders or modify rows.

DO $verify$
DECLARE
  v_missing text[];
  v_statuses text[];
  v_bad_count integer;
BEGIN
  SELECT array_agg(required.column_name ORDER BY required.column_name)
    INTO v_missing
  FROM (VALUES
    ('customer_name_snapshot'),
    ('customer_phone_snapshot'),
    ('delivery_landmark'),
    ('shop_availability_decision'),
    ('shop_decided_at'),
    ('admin_order_decision'),
    ('admin_decided_at'),
    ('customer_confirmed_at'),
    ('delivery_fee_set_by'),
    ('delivery_fee_set_at'),
    ('customer_confirmation_status')
  ) AS required(column_name)
  LEFT JOIN information_schema.columns c
    ON c.table_schema='public'
   AND c.table_name='orders'
   AND c.column_name=required.column_name
  WHERE c.column_name IS NULL;

  IF v_missing IS NOT NULL THEN
    RAISE EXCEPTION 'Missing orders columns: %', array_to_string(v_missing, ', ');
  END IF;

  SELECT array_agg(s ORDER BY s)
    INTO v_statuses
  FROM unnest(ARRAY[
    'placed','processing','accepted','packed','picked_up',
    'out_for_delivery','delivered','cancelled','refunded'
  ]) AS expected(s)
  WHERE NOT EXISTS (
    SELECT 1
    FROM pg_constraint c
    WHERE c.conrelid='public.orders'::regclass
      AND c.conname='orders_order_status_check'
      AND pg_get_constraintdef(c.oid) ILIKE '%' || quote_literal(expected.s) || '%'
  );

  IF v_statuses IS NOT NULL THEN
    RAISE EXCEPTION 'Order status constraint is missing expected values: %', array_to_string(v_statuses, ', ');
  END IF;

  SELECT count(*) INTO v_bad_count
  FROM (VALUES
    ('finalize_cod_order_decisions(uuid)'::regprocedure),
    ('create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text)'::regprocedure),
    ('shop_decide_cod_order(uuid,text)'::regprocedure),
    ('admin_decide_cod_order(uuid,text,numeric)'::regprocedure)
  ) AS f(signature)
  WHERE NOT (
    SELECT p.prosecdef
    FROM pg_proc p
    WHERE p.oid=f.signature
  );

  IF v_bad_count > 0 THEN
    RAISE EXCEPTION 'One or more COD functions are not SECURITY DEFINER';
  END IF;

  IF has_function_privilege('anon',
    'finalize_cod_order_decisions(uuid)'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION 'anon can execute internal finalizer';
  END IF;

  IF has_function_privilege('authenticated',
    'finalize_cod_order_decisions(uuid)'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION 'authenticated can execute internal finalizer directly';
  END IF;

  IF NOT has_function_privilege('authenticated',
    'create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text)'::regprocedure, 'EXECUTE')
     OR NOT has_function_privilege('authenticated',
    'shop_decide_cod_order(uuid,text)'::regprocedure, 'EXECUTE')
     OR NOT has_function_privilege('authenticated',
    'admin_decide_cod_order(uuid,text,numeric)'::regprocedure, 'EXECUTE') THEN
    RAISE EXCEPTION 'Authenticated is missing EXECUTE on one or more public COD RPCs';
  END IF;

  IF has_table_privilege('authenticated','public.orders','INSERT')
     OR has_table_privilege('authenticated','public.order_items','INSERT')
     OR has_table_privilege('authenticated','public.profiles','INSERT') THEN
    RAISE EXCEPTION 'Authenticated still has direct INSERT privilege on orders/order_items/profiles';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_class c
    JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='public' AND c.relname='order_push_outbox' AND c.relkind='r'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_class c
    JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='public' AND c.relname='customer_push_tokens' AND c.relkind='r'
  ) OR NOT EXISTS (
    SELECT 1 FROM pg_class c
    JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='public' AND c.relname='order_push_deliveries' AND c.relkind='r'
  ) THEN
    RAISE EXCEPTION 'One or more push notification tables are missing';
  END IF;

  RAISE NOTICE 'PASS: COD migration structural and privilege checks passed. This is not an end-to-end workflow test.';
END
$verify$;

-- Human-readable summary for export:
SELECT 'orders columns' AS check_name, count(*)::text AS result
FROM information_schema.columns
WHERE table_schema='public' AND table_name='orders'
  AND column_name IN (
    'customer_name_snapshot','customer_phone_snapshot','delivery_landmark',
    'shop_availability_decision','shop_decided_at','admin_order_decision',
    'admin_decided_at','customer_confirmed_at','delivery_fee_set_by',
    'delivery_fee_set_at','customer_confirmation_status'
  )
UNION ALL
SELECT 'COD functions SECURITY DEFINER', count(*)::text
FROM pg_proc
WHERE oid IN (
  'public.finalize_cod_order_decisions(uuid)'::regprocedure,
  'public.create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text)'::regprocedure,
  'public.shop_decide_cod_order(uuid,text)'::regprocedure,
  'public.admin_decide_cod_order(uuid,text,numeric)'::regprocedure
) AND prosecdef
UNION ALL
SELECT 'authenticated direct INSERT grants (must be 0)', count(*)::text
FROM (VALUES
  ('public.orders'::regclass),
  ('public.order_items'::regclass),
  ('public.profiles'::regclass)
) AS t(table_oid)
WHERE has_table_privilege('authenticated', t.table_oid, 'INSERT');
