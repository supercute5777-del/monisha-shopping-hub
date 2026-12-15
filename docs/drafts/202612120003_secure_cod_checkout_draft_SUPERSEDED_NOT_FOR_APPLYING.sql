-- ARCHIVED DRAFT. DO NOT APPLY.
-- Superseded by supabase/migrations/202612120005_cod_two_party_location_workflow.sql

-- Monisha Shopping Hub: secure COD checkout RPC (DRAFT ONLY)
-- Branch: feature/supabase-admin-approval
-- STATUS: NOT APPLIED to Supabase.
--
-- Purpose:
--   Create one COD order for one approved shop using server-verified product
--   prices and stock. The browser must never submit trusted totals or delivery fee.
--
-- Design constraints from inspected live schema:
--   orders: customer_id, shop_id, order_status, payment_method, payment_status,
--           subtotal, delivery_fee, total_amount, delivery_address,
--           delivery_latitude, delivery_longitude, delivery_otp_hash.
--   order_items: order_id, product_id, product_name_snapshot, quantity, unit_price.
--   products: id, shop_id, name, selling_price, stock_quantity, approval_status.
--   shops: id, approval_status.
--   profiles: id, full_name, phone, app_role, account_status.
--
-- IMPORTANT:
--   - This is a draft; do not apply until reviewed and tested.
--   - One checkout call creates one order for one shop. Mixed-shop carts must be
--     split into separate orders by the client, or checkout must ask the customer
--     to select one shop at a time.
--   - Delivery fee is set to INR 30 on the server to match the current demo flow.
--     Confirm the real delivery-fee policy before applying to production.
--   - Delivery OTP hash is not generated here; secure delivery verification is
--     a separate task. Do not expose raw OTP or mark delivery complete client-side.
--   - This RPC decrements stock atomically while product rows are locked.
--   - Existing RLS policies remain in place; direct INSERT should later be revoked
--     from authenticated after client migration and tests are complete.
--
-- No data is changed by saving this draft in GitHub.

BEGIN;

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS customer_name_snapshot text,
  ADD COLUMN IF NOT EXISTS customer_phone_snapshot text,
  ADD COLUMN IF NOT EXISTS delivery_landmark text;

CREATE OR REPLACE FUNCTION public.create_cod_order(
  p_items jsonb,
  p_customer_name text,
  p_customer_phone text,
  p_delivery_address text,
  p_delivery_landmark text DEFAULT NULL,
  p_delivery_latitude double precision DEFAULT NULL,
  p_delivery_longitude double precision DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_customer_id uuid := auth.uid();
  v_shop_id uuid := NULL;
  v_order_id uuid;
  v_subtotal numeric(12,2) := 0;
  v_delivery_fee numeric(12,2) := 30;
  v_item jsonb;
  v_product_id uuid;
  v_quantity integer;
  v_product record;
  v_item_count integer := 0;
BEGIN
  IF v_customer_id IS NULL THEN
    RAISE EXCEPTION 'Sign in is required';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = v_customer_id
      AND p.app_role = 'customer'
      AND p.account_status = 'active'
  ) THEN
    RAISE EXCEPTION 'Active customer account required';
  END IF;

  IF p_customer_name IS NULL OR length(trim(p_customer_name)) < 2
     OR length(trim(p_customer_name)) > 120 THEN
    RAISE EXCEPTION 'Valid customer name is required';
  END IF;
  IF p_customer_phone IS NULL OR trim(p_customer_phone) !~ '^[0-9+() -]{8,20}$' THEN
    RAISE EXCEPTION 'Valid customer phone is required';
  END IF;
  IF p_delivery_address IS NULL OR length(trim(p_delivery_address)) < 8
     OR length(trim(p_delivery_address)) > 1000 THEN
    RAISE EXCEPTION 'Valid delivery address is required';
  END IF;
  IF p_delivery_landmark IS NOT NULL AND length(p_delivery_landmark) > 300 THEN
    RAISE EXCEPTION 'Delivery landmark is too long';
  END IF;
  IF p_delivery_latitude IS NOT NULL AND (p_delivery_latitude < -90 OR p_delivery_latitude > 90) THEN
    RAISE EXCEPTION 'Invalid delivery latitude';
  END IF;
  IF p_delivery_longitude IS NOT NULL AND (p_delivery_longitude < -180 OR p_delivery_longitude > 180) THEN
    RAISE EXCEPTION 'Invalid delivery longitude';
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array'
     OR jsonb_array_length(p_items) = 0 OR jsonb_array_length(p_items) > 50 THEN
    RAISE EXCEPTION 'Cart must contain between 1 and 50 items';
  END IF;

  IF EXISTS (
    SELECT 1
    FROM jsonb_array_elements(p_items) AS x(item)
    GROUP BY (x.item->>'product_id')
    HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'Duplicate product lines are not allowed';
  END IF;

  -- Validate and lock each product. Re-read authoritative prices from the DB.
  FOR v_item IN
    SELECT value FROM jsonb_array_elements(p_items)
    ORDER BY (value->>'product_id')::uuid
  LOOP
    v_item_count := v_item_count + 1;
    IF coalesce(v_item->>'product_id','') = '' THEN
      RAISE EXCEPTION 'Product ID is required';
    END IF;
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::integer;
    IF v_quantity IS NULL OR v_quantity < 1 OR v_quantity > 99 THEN
      RAISE EXCEPTION 'Invalid product quantity';
    END IF;

    SELECT p.id, p.shop_id, p.name, p.selling_price, p.stock_quantity,
           p.approval_status, s.approval_status AS shop_status
      INTO v_product
    FROM public.products p
    JOIN public.shops s ON s.id = p.shop_id
    WHERE p.id = v_product_id
    FOR UPDATE OF p;

    IF NOT FOUND
       OR v_product.approval_status <> 'approved'
       OR v_product.shop_status <> 'approved' THEN
      RAISE EXCEPTION 'Product is unavailable';
    END IF;
    IF v_product.stock_quantity < v_quantity THEN
      RAISE EXCEPTION 'Insufficient stock for product %', v_product.name;
    END IF;
    IF v_shop_id IS NULL THEN
      v_shop_id := v_product.shop_id;
    ELSIF v_shop_id <> v_product.shop_id THEN
      RAISE EXCEPTION 'Please checkout one shop at a time';
    END IF;

    v_subtotal := v_subtotal + (v_product.selling_price * v_quantity);
  END LOOP;

  INSERT INTO public.orders (
    customer_id, shop_id, order_status, payment_method, payment_status,
    subtotal, delivery_fee, total_amount, delivery_address,
    delivery_latitude, delivery_longitude,
    customer_name_snapshot, customer_phone_snapshot, delivery_landmark
  ) VALUES (
    v_customer_id, v_shop_id, 'placed', 'cod', 'pending',
    v_subtotal, v_delivery_fee, v_subtotal + v_delivery_fee,
    trim(p_delivery_address), p_delivery_latitude, p_delivery_longitude,
    trim(p_customer_name), trim(p_customer_phone), nullif(trim(coalesce(p_delivery_landmark,'')),'')
  )
  RETURNING id INTO v_order_id;

  -- Re-read locked rows and insert item snapshots; then decrement stock.
  FOR v_item IN SELECT value FROM jsonb_array_elements(p_items)
  LOOP
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::integer;

    SELECT p.id, p.name, p.selling_price, p.stock_quantity
      INTO v_product
    FROM public.products p
    WHERE p.id = v_product_id
    FOR UPDATE;

    INSERT INTO public.order_items (
      order_id, product_id, product_name_snapshot, quantity, unit_price
    ) VALUES (
      v_order_id, v_product.id, v_product.name, v_quantity, v_product.selling_price
    );

    UPDATE public.products
    SET stock_quantity = stock_quantity - v_quantity,
        updated_at = now()
    WHERE id = v_product_id;
  END LOOP;

  RETURN jsonb_build_object(
    'success', true,
    'order_id', v_order_id,
    'shop_id', v_shop_id,
    'subtotal', v_subtotal,
    'delivery_fee', v_delivery_fee,
    'total_amount', v_subtotal + v_delivery_fee,
    'payment_method', 'cod',
    'payment_status', 'pending'
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.create_cod_order(
  jsonb, text, text, text, text, double precision, double precision
) FROM PUBLIC, anon;

GRANT EXECUTE ON FUNCTION public.create_cod_order(
  jsonb, text, text, text, text, double precision, double precision
) TO authenticated;

COMMIT;

-- POST-APPLY VERIFICATION (read-only; run separately):
-- SELECT p.oid::regprocedure, p.prosecdef, p.proconfig, p.proacl
-- FROM pg_proc p
-- WHERE p.oid = 'public.create_cod_order(jsonb,text,text,text,text,double precision,double precision)'::regprocedure;
--
-- ROLLBACK / SECURITY NOTE:
-- This draft adds nullable order snapshot columns and one RPC. It does not revoke
-- existing direct INSERT privileges/policies because the current client still
-- uses local demo checkout. Revoke direct INSERT only after the app is migrated,
-- runtime tests pass, and a separate migration has been reviewed.
