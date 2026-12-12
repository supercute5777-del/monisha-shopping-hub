-- Monisha Shopping Hub: COD two-party approval + customer GPS workflow
-- STATUS: DRAFT ONLY. NOT APPLIED TO SUPABASE.
-- Apply only after reviewing against the live schema and testing on a separate test project.
-- Business rules:
--   1) Customer submits GPS coordinates and address; order remains Processing.
--   2) Shop manager decides available / unavailable.
--   3) Admin decides confirm / cancel and sets the delivery fee manually.
--   4) Both decisions must exist before the customer receives the final proposal.
--   5) Customer sees Confirmed/Cancelled only after both internal decisions.
--   6) Stock is decremented atomically only when both parties approve and Admin sets the fee.
--   7) One private push-notification outbox record per order; FCM delivery is handled by a trusted Edge Function.
-- No live rows are changed by saving this draft in GitHub.

BEGIN;

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS customer_name_snapshot text,
  ADD COLUMN IF NOT EXISTS customer_phone_snapshot text,
  ADD COLUMN IF NOT EXISTS delivery_landmark text,
  ADD COLUMN IF NOT EXISTS shop_availability_decision text,
  ADD COLUMN IF NOT EXISTS shop_decided_at timestamptz,
  ADD COLUMN IF NOT EXISTS admin_order_decision text,
  ADD COLUMN IF NOT EXISTS admin_decided_at timestamptz,
  ADD COLUMN IF NOT EXISTS customer_confirmed_at timestamptz,
  ADD COLUMN IF NOT EXISTS delivery_fee_set_by uuid,
  ADD COLUMN IF NOT EXISTS delivery_fee_set_at timestamptz;

-- Add this column only once. Backfill legacy orders only when the column is
-- first created; rerunning this migration must not change newly placed orders.
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND table_name='orders'
      AND column_name='customer_confirmation_status'
  ) THEN
    ALTER TABLE public.orders
      ADD COLUMN customer_confirmation_status text NOT NULL DEFAULT 'pending';
    UPDATE public.orders
      SET customer_confirmation_status='not_required';
  END IF;
END $$;

-- 'processing' is the visible initial state for this workflow; preserve all existing states.
ALTER TABLE public.orders DROP CONSTRAINT IF EXISTS orders_order_status_check;
ALTER TABLE public.orders ADD CONSTRAINT orders_order_status_check
  CHECK (order_status = ANY (ARRAY[
    'placed','processing','accepted','packed','picked_up',
    'out_for_delivery','delivered','cancelled','refunded'
  ]));

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='orders_shop_availability_decision_check' AND conrelid='public.orders'::regclass) THEN
    ALTER TABLE public.orders ADD CONSTRAINT orders_shop_availability_decision_check
      CHECK (shop_availability_decision IS NULL OR shop_availability_decision IN ('available','unavailable'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='orders_admin_order_decision_check' AND conrelid='public.orders'::regclass) THEN
    ALTER TABLE public.orders ADD CONSTRAINT orders_admin_order_decision_check
      CHECK (admin_order_decision IS NULL OR admin_order_decision IN ('confirm','cancel'));
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname='orders_customer_confirmation_status_check' AND conrelid='public.orders'::regclass) THEN
    ALTER TABLE public.orders ADD CONSTRAINT orders_customer_confirmation_status_check
      CHECK (customer_confirmation_status IN ('pending','confirmed','cancelled','not_required'));
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS public.order_push_outbox (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
  customer_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  title text NOT NULL,
  body text NOT NULL,
  delivery_status text NOT NULL DEFAULT 'pending'
    CHECK (delivery_status IN ('pending','sent','failed')),
  attempt_count integer NOT NULL DEFAULT 0,
  last_error text,
  created_at timestamptz NOT NULL DEFAULT now(),
  sent_at timestamptz,
  UNIQUE(order_id)
);

ALTER TABLE public.order_push_outbox ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.order_push_outbox FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.order_push_outbox TO service_role;

CREATE TABLE IF NOT EXISTS public.customer_push_tokens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  fcm_token text NOT NULL UNIQUE,
  device_label text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.customer_push_tokens ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.customer_push_tokens FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.customer_push_tokens TO authenticated;
DROP POLICY IF EXISTS customer_manages_own_push_tokens ON public.customer_push_tokens;
CREATE POLICY customer_manages_own_push_tokens ON public.customer_push_tokens
  FOR ALL TO authenticated
  USING (customer_id = (SELECT auth.uid()))
  WITH CHECK (customer_id = (SELECT auth.uid()));

-- Per-device delivery ledger: successful devices are never sent the same
-- order notification again when another device needs a retry.
CREATE TABLE IF NOT EXISTS public.order_push_deliveries (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  outbox_id uuid NOT NULL REFERENCES public.order_push_outbox(id) ON DELETE CASCADE,
  token_id uuid NOT NULL REFERENCES public.customer_push_tokens(id) ON DELETE CASCADE,
  delivery_status text NOT NULL DEFAULT 'pending'
    CHECK (delivery_status IN ('pending','sending','sent','failed')),
  attempt_count integer NOT NULL DEFAULT 0,
  last_error text,
  created_at timestamptz NOT NULL DEFAULT now(),
  claimed_at timestamptz,
  sent_at timestamptz,
  UNIQUE(outbox_id, token_id)
);
ALTER TABLE public.order_push_deliveries ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.order_push_deliveries FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.order_push_deliveries TO service_role;

CREATE OR REPLACE FUNCTION public.finalize_cod_order_decisions(p_order_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  v_order public.orders%ROWTYPE;
  v_item record;
  v_title text;
  v_body text;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id=p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.shop_availability_decision IS NULL OR v_order.admin_order_decision IS NULL THEN
    RETURN jsonb_build_object('success',true,'status','processing');
  END IF;
  IF v_order.customer_confirmation_status<>'pending' THEN
    RETURN jsonb_build_object('success',true,'status',v_order.customer_confirmation_status);
  END IF;

  IF v_order.shop_availability_decision='unavailable' OR v_order.admin_order_decision='cancel' THEN
    UPDATE public.orders SET customer_confirmation_status='cancelled',customer_confirmed_at=now(),order_status='cancelled'
    WHERE id=p_order_id;
    v_title:='অর্ডার বাতিল হয়েছে';
    v_body:='দুঃখিত, আপনার অর্ডার #'||left(p_order_id::text,8)||' নিশ্চিত করা যায়নি এবং বাতিল করা হয়েছে।';
    INSERT INTO public.order_push_outbox(order_id,customer_id,title,body)
    VALUES(p_order_id,v_order.customer_id,v_title,v_body)
    ON CONFLICT(order_id) DO NOTHING;
    RETURN jsonb_build_object('success',true,'status','cancelled','notification_queued',true);
  END IF;

  IF v_order.delivery_fee_set_at IS NULL THEN
    RETURN jsonb_build_object('success',true,'status','waiting_for_delivery_fee');
  END IF;

  -- Revalidate the cart at final confirmation: products/shops may have been
  -- suspended or removed after checkout. Never confirm an empty or broken order.
  IF NOT EXISTS (
       SELECT 1 FROM public.order_items oi WHERE oi.order_id=p_order_id
     )
     OR EXISTS (
       SELECT 1
       FROM public.order_items oi
       LEFT JOIN public.products p ON p.id=oi.product_id
       LEFT JOIN public.shops s ON s.id=p.shop_id
       WHERE oi.order_id=p_order_id
         AND (
           oi.product_id IS NULL
           OR p.id IS NULL
           OR p.approval_status IS DISTINCT FROM 'approved'
           OR s.approval_status IS DISTINCT FROM 'approved'
         )
     ) THEN
    UPDATE public.orders
    SET customer_confirmation_status='cancelled',
        customer_confirmed_at=now(),
        order_status='cancelled'
    WHERE id=p_order_id;
    v_title:='অর্ডার বাতিল হয়েছে';
    v_body:='দুঃখিত, পণ্য বা দোকানের অবস্থা পরিবর্তিত হওয়ায় আপনার অর্ডার #'||left(p_order_id::text,8)||' বাতিল করা হয়েছে।';
    INSERT INTO public.order_push_outbox(order_id,customer_id,title,body)
    VALUES(p_order_id,v_order.customer_id,v_title,v_body)
    ON CONFLICT(order_id) DO NOTHING;
    RETURN jsonb_build_object('success',true,'status','cancelled','reason','product_or_shop_unavailable','notification_queued',true);
  END IF;

  -- Both parties approved and Admin set the fee: confirm immediately.
  -- Lock stock rows in a stable order to prevent overselling/deadlocks.
  FOR v_item IN
    SELECT oi.product_id,oi.quantity,p.stock_quantity
    FROM public.order_items oi JOIN public.products p ON p.id=oi.product_id
    WHERE oi.order_id=p_order_id ORDER BY oi.product_id FOR UPDATE OF p
  LOOP
    IF v_item.stock_quantity<v_item.quantity THEN
      UPDATE public.orders SET customer_confirmation_status='cancelled',customer_confirmed_at=now(),order_status='cancelled'
      WHERE id=p_order_id;
      v_title:='অর্ডার বাতিল হয়েছে';
      v_body:='দুঃখিত, স্টক শেষ হওয়ায় আপনার অর্ডার #'||left(p_order_id::text,8)||' বাতিল করা হয়েছে।';
      INSERT INTO public.order_push_outbox(order_id,customer_id,title,body)
      VALUES(p_order_id,v_order.customer_id,v_title,v_body)
      ON CONFLICT(order_id) DO NOTHING;
      RETURN jsonb_build_object('success',true,'status','cancelled','reason','insufficient_stock','notification_queued',true);
    END IF;
  END LOOP;

  UPDATE public.products p
  SET stock_quantity=p.stock_quantity-x.quantity
  FROM public.order_items x
  WHERE x.order_id=p_order_id AND x.product_id=p.id;

  UPDATE public.orders SET customer_confirmation_status='confirmed',customer_confirmed_at=now(),order_status='accepted'
  WHERE id=p_order_id;
  v_title:='আপনার অর্ডার নিশ্চিত হয়েছে';
  v_body:='অর্ডার #'||left(p_order_id::text,8)||' নিশ্চিত হয়েছে। মোট দিতে হবে ₹'||to_char(v_order.subtotal+v_order.delivery_fee,'FM999999990.00')||' (COD)।';
  INSERT INTO public.order_push_outbox(order_id,customer_id,title,body)
  VALUES(p_order_id,v_order.customer_id,v_title,v_body)
  ON CONFLICT(order_id) DO NOTHING;
  RETURN jsonb_build_object('success',true,'status','confirmed','total_amount',v_order.subtotal+v_order.delivery_fee,'notification_queued',true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.create_cod_order_with_location(
  p_items jsonb,
  p_customer_name text,
  p_customer_phone text,
  p_delivery_address text,
  p_delivery_latitude double precision,
  p_delivery_longitude double precision,
  p_delivery_landmark text DEFAULT NULL
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  v_customer uuid := auth.uid();
  v_shop uuid;
  v_order uuid;
  v_subtotal numeric(12,2) := 0;
  v_item jsonb;
  v_product record;
  v_product_id uuid;
  v_qty integer;
BEGIN
  IF v_customer IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id=v_customer AND p.app_role='customer' AND p.account_status='active'
  ) THEN RAISE EXCEPTION 'Active customer account required' USING ERRCODE='42501'; END IF;

  IF length(btrim(coalesce(p_customer_name,''))) NOT BETWEEN 2 AND 120
     OR btrim(coalesce(p_customer_phone,'')) !~ '^[0-9+() -]{8,20}$'
     OR length(btrim(coalesce(p_delivery_address,''))) NOT BETWEEN 8 AND 1000
     OR p_delivery_latitude IS NULL OR p_delivery_longitude IS NULL
     OR p_delivery_latitude NOT BETWEEN -90 AND 90
     OR p_delivery_longitude NOT BETWEEN -180 AND 180 THEN
    RAISE EXCEPTION 'Customer details, address and GPS location are required' USING ERRCODE='22023';
  END IF;
  IF p_items IS NULL OR jsonb_typeof(p_items)<>'array'
     OR jsonb_array_length(p_items) NOT BETWEEN 1 AND 50 THEN
    RAISE EXCEPTION 'Cart must contain 1 to 50 items' USING ERRCODE='22023';
  END IF;
  -- Normalize UUIDs before duplicate detection so upper/lowercase variants
  -- cannot bypass the one-line-per-product rule and evade stock validation.
  IF EXISTS (
    SELECT normalized.product_id
    FROM (
      SELECT (x.item->>'product_id')::uuid AS product_id
      FROM jsonb_array_elements(p_items) AS x(item)
    ) AS normalized
    GROUP BY normalized.product_id
    HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'Duplicate product lines are not allowed' USING ERRCODE='22023';
  END IF;

  FOR v_item IN
    SELECT value FROM jsonb_array_elements(p_items)
    ORDER BY (value->>'product_id')::uuid
  LOOP
    v_product_id := (v_item->>'product_id')::uuid;
    v_qty := (v_item->>'quantity')::integer;
    IF v_qty NOT BETWEEN 1 AND 99 THEN RAISE EXCEPTION 'Invalid quantity' USING ERRCODE='22023'; END IF;

    SELECT p.id,p.shop_id,p.name,p.selling_price,p.stock_quantity,p.approval_status,s.approval_status AS shop_status
      INTO v_product
    FROM public.products p JOIN public.shops s ON s.id=p.shop_id
    WHERE p.id=v_product_id FOR UPDATE OF p;

    IF NOT FOUND OR v_product.approval_status<>'approved' OR v_product.shop_status<>'approved' THEN
      RAISE EXCEPTION 'Product is unavailable' USING ERRCODE='P0002';
    END IF;
    IF v_product.stock_quantity<v_qty THEN RAISE EXCEPTION 'Insufficient stock for %',v_product.name; END IF;
    IF v_shop IS NULL THEN v_shop:=v_product.shop_id;
    ELSIF v_shop<>v_product.shop_id THEN RAISE EXCEPTION 'Please order from one shop at a time'; END IF;
    v_subtotal:=v_subtotal+(v_product.selling_price*v_qty);
  END LOOP;

  INSERT INTO public.orders(
    customer_id,shop_id,order_status,payment_method,payment_status,
    subtotal,delivery_fee,total_amount,delivery_address,delivery_latitude,delivery_longitude,
    customer_name_snapshot,customer_phone_snapshot,delivery_landmark,
    customer_confirmation_status
  ) VALUES (
    v_customer,v_shop,'processing','cod','pending',v_subtotal,0,v_subtotal,
    btrim(p_delivery_address),p_delivery_latitude,p_delivery_longitude,
    btrim(p_customer_name),btrim(p_customer_phone),nullif(btrim(coalesce(p_delivery_landmark,'')),''),
    'pending'
  ) RETURNING id INTO v_order;

  FOR v_item IN SELECT value FROM jsonb_array_elements(p_items)
  LOOP
    v_product_id:=(v_item->>'product_id')::uuid;
    v_qty:=(v_item->>'quantity')::integer;
    SELECT p.id,p.name,p.selling_price INTO v_product
    FROM public.products p WHERE p.id=v_product_id;
    INSERT INTO public.order_items(order_id,product_id,product_name_snapshot,quantity,unit_price)
    VALUES(v_order,v_product.id,v_product.name,v_qty,v_product.selling_price);
  END LOOP;

  RETURN jsonb_build_object('success',true,'order_id',v_order,'status','processing','subtotal',v_subtotal,'delivery_fee_pending',true);
END;
$function$;

CREATE OR REPLACE FUNCTION public.shop_decide_cod_order(p_order_id uuid,p_decision text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE v_actor uuid:=auth.uid(); v_shop uuid; v_role text;
BEGIN
  IF v_actor IS NULL OR p_decision IS NULL OR p_decision NOT IN ('available','unavailable') THEN
    RAISE EXCEPTION 'Invalid request' USING ERRCODE='22023';
  END IF;
  SELECT p.app_role INTO v_role FROM public.profiles p WHERE p.id=v_actor AND p.account_status='active';
  IF v_role IS DISTINCT FROM 'shop_manager' THEN RAISE EXCEPTION 'Shop manager permission required' USING ERRCODE='42501'; END IF;
  SELECT o.shop_id INTO v_shop FROM public.orders o WHERE o.id=p_order_id FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM public.shops s WHERE s.id=v_shop AND s.owner_id=v_actor) THEN
    RAISE EXCEPTION 'Order not found for this shop' USING ERRCODE='42501';
  END IF;
  UPDATE public.orders SET shop_availability_decision=p_decision,shop_decided_at=now()
  WHERE id=p_order_id AND shop_availability_decision IS NULL
    AND customer_confirmation_status='pending';
  IF NOT FOUND THEN RAISE EXCEPTION 'Shop decision already submitted or order closed'; END IF;
  RETURN public.finalize_cod_order_decisions(p_order_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_decide_cod_order(
  p_order_id uuid,p_decision text,p_delivery_fee numeric DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE v_actor uuid:=auth.uid();
BEGIN
  IF v_actor IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Admin permission required' USING ERRCODE='42501';
  END IF;
  IF p_decision IS NULL OR p_decision NOT IN ('confirm','cancel') THEN RAISE EXCEPTION 'Invalid Admin decision' USING ERRCODE='22023'; END IF;
  IF p_decision='confirm' AND (p_delivery_fee IS NULL OR p_delivery_fee<0 OR p_delivery_fee>100000) THEN
    RAISE EXCEPTION 'A valid delivery fee is required' USING ERRCODE='22023';
  END IF;
  UPDATE public.orders
  SET admin_order_decision=p_decision,admin_decided_at=now(),
      delivery_fee=CASE WHEN p_decision='confirm' THEN p_delivery_fee ELSE delivery_fee END,
      total_amount=CASE WHEN p_decision='confirm' THEN subtotal+p_delivery_fee ELSE total_amount END,
      delivery_fee_set_by=CASE WHEN p_decision='confirm' THEN v_actor ELSE delivery_fee_set_by END,
      delivery_fee_set_at=CASE WHEN p_decision='confirm' THEN now() ELSE delivery_fee_set_at END
  WHERE id=p_order_id AND admin_order_decision IS NULL
    AND customer_confirmation_status='pending';
  IF NOT FOUND THEN RAISE EXCEPTION 'Order not found, already decided or closed'; END IF;
  RETURN public.finalize_cod_order_decisions(p_order_id);
END;
$function$;

REVOKE ALL ON FUNCTION public.finalize_cod_order_decisions(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.shop_decide_cod_order(uuid,text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.admin_decide_cod_order(uuid,text,numeric) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.shop_decide_cod_order(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_decide_cod_order(uuid,text,numeric) TO authenticated;

-- New customer clients use the guarded RPC; block direct INSERT bypasses.
-- UPDATE remains available for the existing delivery-status workflow.
REVOKE INSERT ON public.orders FROM authenticated;
REVOKE INSERT (
  id, customer_id, shop_id, assigned_partner_id, order_status,
  payment_method, payment_status, subtotal, delivery_fee, total_amount,
  delivery_address, delivery_latitude, delivery_longitude, delivery_otp_hash,
  created_at, updated_at, customer_name_snapshot, customer_phone_snapshot,
  delivery_landmark, shop_availability_decision, shop_decided_at,
  admin_order_decision, admin_decided_at, customer_confirmed_at,
  delivery_fee_set_by, delivery_fee_set_at, customer_confirmation_status
) ON public.orders FROM authenticated;

REVOKE INSERT ON public.order_items FROM authenticated;
REVOKE INSERT (
  id, order_id, product_id, product_name_snapshot, quantity, unit_price
) ON public.order_items FROM authenticated;
REVOKE UPDATE ON public.order_items FROM authenticated;
REVOKE UPDATE (
  id, order_id, product_id, product_name_snapshot, quantity, unit_price
) ON public.order_items FROM authenticated;

-- Profiles are created by the trusted auth trigger, not by client INSERTs.
REVOKE INSERT ON public.profiles FROM authenticated;
REVOKE INSERT (
  id, full_name, phone, app_role, account_status, created_at, updated_at
) ON public.profiles FROM authenticated;

COMMIT;

-- IMPORTANT REVIEW NOTES BEFORE APPLYING:
-- 1) Confirm live order_status CHECK constraint accepts 'accepted' and 'cancelled'.
-- 2) Confirm shops.owner_id and profiles.app_role/account_status names against live schema.
-- 3) This draft adds nullable customer_name_snapshot/customer_phone_snapshot/delivery_landmark columns.
-- 4) The push outbox queues exactly one notification per order; a trusted Edge Function and Firebase
--    service-account secrets are required for delivery. This SQL alone sends no push.
-- 5) Direct authenticated INSERT on orders/order_items is revoked; guarded RPCs create them.
--    Direct order_items UPDATE is also revoked; orders UPDATE grants remain unchanged.
-- 6) This is a working draft, not production-ready until reviewed and tested on staging.
