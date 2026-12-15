-- Monisha Shopping Hub — STAGING COD Push readiness audit
-- READ ONLY. Run only in Supabase project hagyetelvyadnuqtqxlr.
-- Does not create orders, modify rows, change permissions, or send notifications.

WITH required_objects(object_name, object_type) AS (
  VALUES
    ('orders','table'),
    ('order_items','table'),
    ('customer_push_tokens','table'),
    ('order_push_outbox','table'),
    ('order_push_deliveries','table')
),
object_check AS (
  SELECT
    object_name,
    object_type,
    CASE
      WHEN object_type = 'table'
        THEN to_regclass('public.' || object_name) IS NOT NULL
      ELSE false
    END AS exists_now
  FROM required_objects
),
required_functions(signature) AS (
  VALUES
    ('public.create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text)'),
    ('public.shop_decide_cod_order(uuid,text)'),
    ('public.admin_decide_cod_order(uuid,text,numeric)'),
    ('public.finalize_cod_order_decisions(uuid)')
),
function_check AS (
  SELECT
    signature,
    to_regprocedure(signature) IS NOT NULL AS exists_now,
    COALESCE((
      SELECT p.prosecdef
      FROM pg_proc p
      WHERE p.oid = to_regprocedure(required_functions.signature)
    ), false) AS security_definer
  FROM required_functions
),
required_columns(column_name) AS (
  VALUES
    ('customer_confirmation_status'),
    ('shop_availability_decision'),
    ('admin_order_decision'),
    ('delivery_fee_set_at')
),
column_check AS (
  SELECT
    r.column_name,
    EXISTS (
      SELECT 1
      FROM information_schema.columns c
      WHERE c.table_schema = 'public'
        AND c.table_name = 'orders'
        AND c.column_name = r.column_name
    ) AS exists_now
  FROM required_columns r
)
SELECT 'TABLE' AS check_type, object_name AS item,
       CASE WHEN exists_now THEN 'PASS' ELSE 'MISSING' END AS result
FROM object_check
UNION ALL
SELECT 'FUNCTION', signature,
       CASE WHEN NOT exists_now THEN 'MISSING'
            WHEN NOT security_definer THEN 'NOT_SECURITY_DEFINER'
            ELSE 'PASS' END
FROM function_check
UNION ALL
SELECT 'ORDERS_COLUMN', column_name,
       CASE WHEN exists_now THEN 'PASS' ELSE 'MISSING' END
FROM column_check
ORDER BY check_type, item;
