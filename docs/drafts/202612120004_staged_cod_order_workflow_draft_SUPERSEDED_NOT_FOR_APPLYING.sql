-- ARCHIVED DRAFT. DO NOT APPLY.
-- Superseded by supabase/migrations/202612120005_cod_two_party_location_workflow.sql

-- Monisha Shopping Hub: staged COD order approval workflow
-- TARGET: feature/supabase-admin-approval ONLY.
-- STATUS: REVIEW DRAFT. NOT APPLIED TO SUPABASE.
--
-- Workflow:
-- 1) Customer submits one-shop COD order with mandatory GPS coordinates.
-- 2) Order is created as processing; inventory is NOT decremented yet.
-- 3) Shop manager records Available / Not Available.
-- 4) Admin records Confirm / Cancel and sets a delivery fee based on map distance.
-- 5) Customer is notified only after BOTH decisions are recorded. Both must approve;
--    if either cancels / marks unavailable, the order is cancelled.
-- 6) Exactly one final customer message is queued after both decisions (SMS provider integration is separate).
--
-- Existing orders.delivery_latitude / delivery_longitude already exist.
-- Existing order_status CHECK is expanded to include processing.
-- Existing COD demo draft with a fixed INR 30 fee is intentionally NOT reused.
-- No existing order rows are rewritten by this migration.

BEGIN;

ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS customer_name_snapshot text,
  ADD COLUMN IF NOT EXISTS customer_phone_snapshot text,
  ADD COLUMN IF NOT EXISTS delivery_landmark text,
  ADD COLUMN IF NOT EXISTS workflow_status text NOT NULL DEFAULT 'legacy',
  ADD COLUMN IF NOT EXISTS merchant_availability text,
  ADD COLUMN IF NOT EXISTS admin_decision text,
  ADD COLUMN IF NOT EXISTS admin_decided_by uuid,
  ADD COLUMN IF NOT EXISTS delivery_fee_set_at timestamptz,
  ADD COLUMN IF NOT EXISTS workflow_completed_at timestamptz;

ALTER TABLE public.orders
  DROP CONSTRAINT IF EXISTS orders_order_status_check;

ALTER TABLE public.orders
  ADD CONSTRAINT orders_order_status_check
  CHECK (order_status = ANY (ARRAY[
    'placed','processing','accepted','packed','picked_up',
    'out_for_delivery','delivered','cancelled','refunded'
  ]));

ALTER TABLE public.orders
  ADD CONSTRAINT orders_workflow_status_check
  CHECK (workflow_status = ANY (ARRAY[
    'legacy','processing','confirmed','cancelled'
  ]));

ALTER TABLE public.orders
  ADD CONSTRAINT orders_merchant_availability_check
  CHECK (merchant_availability IS NULL OR merchant_availability IN ('available','unavailable'));

ALTER TABLE public.orders
  ADD CONSTRAINT orders_admin_decision_check
  CHECK (admin_decision IS NULL OR admin_decision IN ('confirm','cancel'));

-- A private outbox guarantees one final customer message per order.
CREATE TABLE IF NOT EXISTS public.order_customer_message_outbox (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL UNIQUE REFERENCES public.orders(id) ON DELETE CASCADE,
  customer_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  phone text NOT NULL,
  message_body text NOT NULL,
  delivery_status text NOT NULL DEFAULT 'queued'
    CHECK (delivery_status IN ('queued','sent','failed')),
  provider_reference text,
  created_at timestamptz NOT NULL DEFAULT now(),
  sent_at timestamptz
);

ALTER TABLE public.order_customer_message_outbox ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.order_customer_message_outbox FROM PUBLIC, anon, authenticated;

-- Customer creates a pending COD request. No stock is decremented at this stage.
CREATE OR REPLACE FUNCTION public.create_cod_order_request(
  p_items jsonb,
  p_customer_name text,
  p_customer_phone text,
  p_delivery_address text,
  p_delivery_latitude double precision,
  p_delivery_longitude double precision,
  p_delivery_landmark text DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_customer_id uuid := auth.uid();
  v_shop_id uuid;
  v_order_id uuid;
  v_subtotal numeric(12,2) := 0;
  v_item jsonb;
  v_product_id uuid;
  v_quantity integer;
  v_product record;
  v_count integer := 0;
BEGIN
  IF v_customer_id IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = v_customer_id
      AND p.app_role = 'customer'
      AND p.account_status = 'active'
  ) THEN
    RAISE EXCEPTION 'Active customer account required' USING ERRCODE = '42501';
  END IF;

  IF p_customer_name IS NULL OR length(btrim(p_customer_name)) NOT BETWEEN 2 AND 120
     OR p_customer_phone IS NULL OR btrim(p_customer_phone) !~ '^[0-9+() -]{8,20}$'
     OR p_delivery_address IS NULL OR length(btrim(p_delivery_address)) NOT BETWEEN 8 AND 1000
     OR p_delivery_latitude IS NULL OR p_delivery_latitude NOT BETWEEN -90 AND 90
     OR p_delivery_longitude IS NULL OR p_delivery_longitude NOT BETWEEN -180 AND 180
     OR (p_delivery_landmark IS NOT NULL AND length(p_delivery_landmark) > 300) THEN
    RAISE EXCEPTION 'Valid customer details, address and GPS location are required'
      USING ERRCODE = '22023';
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items) <> 'array'
     OR jsonb_array_length(p_items) NOT BETWEEN 1 AND 50 THEN
    RAISE EXCEPTION 'Cart must contain between 1 and 50 items' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_items) AS x(item)
    GROUP BY (x.item->>'product_id')
    HAVING count(*) > 1
  ) THEN
    RAISE EXCEPTION 'Duplicate product lines are not allowed' USING ERRCODE = '22023';
  END IF;

  FOR v_item IN
    SELECT value FROM jsonb_array_elements(p_items)
    ORDER BY (value->>'product_id')::uuid
  LOOP
    v_count := v_count + 1;
    IF coalesce(v_item->>'product_id','') = '' THEN
      RAISE EXCEPTION 'Product ID is required' USING ERRCODE = '22023';
    END IF;
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::integer;
    IF v_quantity IS NULL OR v_quantity NOT BETWEEN 1 AND 99 THEN
      RAISE EXCEPTION 'Invalid product quantity' USING ERRCODE = '22023';
    END IF;

    SELECT p.id,p.shop_id,p.name,p.selling_price,p.stock_quantity,
           p.approval_status,s.approval_status AS shop_status
      INTO v_product
    FROM public.products p
    JOIN public.shops s ON s.id = p.shop_id
    WHERE p.id = v_product_id
    FOR UPDATE OF p;

    IF NOT FOUND OR v_product.approval_status <> 'approved'
       OR v_product.shop_status <> 'approved' THEN
      RAISE EXCEPTION 'Product is unavailable' USING ERRCODE = 'P0002';
    END IF;
    IF v_product.stock_quantity < v_quantity THEN
      RAISE EXCEPTION 'Insufficient stock for %',v_product.name USING ERRCODE = '22023';
    END IF;
    IF v_shop_id IS NULL THEN
      v_shop_id := v_product.shop_id;
    ELSIF v_shop_id <> v_product.shop_id THEN
      RAISE EXCEPTION 'Please place separate orders for different shops' USING ERRCODE = '22023';
    END IF;
    v_subtotal := v_subtotal + v_product.selling_price * v_quantity;
  END LOOP;

  INSERT INTO public.orders(
    customer_id,shop_id,order_status,payment_method,payment_status,
    subtotal,delivery_fee,total_amount,delivery_address,
    delivery_latitude,delivery_longitude,customer_name_snapshot,
    customer_phone_snapshot,delivery_landmark,workflow_status
  ) VALUES (
    v_customer_id,v_shop_id,'processing','cod','pending',
    v_subtotal,0,v_subtotal,btrim(p_delivery_address),
    p_delivery_latitude,p_delivery_longitude,btrim(p_customer_name),
    btrim(p_customer_phone),nullif(btrim(coalesce(p_delivery_landmark,'')),''),'processing'
  )
  RETURNING id INTO v_order_id;

  FOR v_item IN SELECT value FROM jsonb_array_elements(p_items)
  LOOP
    v_product_id := (v_item->>'product_id')::uuid;
    v_quantity := (v_item->>'quantity')::integer;
    SELECT p.id,p.name,p.selling_price INTO v_product
    FROM public.products p WHERE p.id=v_product_id;
    INSERT INTO public.order_items(order_id,product_id,product_name_snapshot,quantity,unit_price)
    VALUES(v_order_id,v_product_id,v_product.name,v_quantity,v_product.selling_price);
  END LOOP;

  RETURN jsonb_build_object('success',true,'order_id',v_order_id,
    'shop_id',v_shop_id,'subtotal',v_subtotal,'workflow_status','processing',
    'delivery_fee_pending',true);
END;
$function$;

-- Shop manager can only decide availability for their own shop's pending order.
CREATE OR REPLACE FUNCTION public.manager_decide_order_availability(
  p_order_id uuid,
  p_decision text
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user uuid := auth.uid();
  v_order public.orders%ROWTYPE;
  v_shop_owner uuid;
  v_final_status text;
  v_message text;
BEGIN
  IF v_user IS NULL OR p_decision NOT IN ('available','unavailable') THEN
    RAISE EXCEPTION 'Valid manager decision required' USING ERRCODE = '22023';
  END IF;

  SELECT o.* INTO v_order
  FROM public.orders o
  WHERE o.id=p_order_id
  FOR UPDATE;

  IF NOT FOUND OR v_order.workflow_status <> 'processing' THEN
    RAISE EXCEPTION 'Processing order not found' USING ERRCODE = 'P0002';
  END IF;

  SELECT s.owner_id INTO v_shop_owner
  FROM public.shops s WHERE s.id=v_order.shop_id AND s.approval_status='approved';

  IF v_shop_owner IS DISTINCT FROM v_user THEN
    RAISE EXCEPTION 'Shop manager permission required' USING ERRCODE = '42501';
  END IF;

  IF v_order.merchant_availability IS NOT NULL THEN
    RAISE EXCEPTION 'Shop availability decision already recorded' USING ERRCODE = '23505';
  END IF;

  -- Wait for BOTH the merchant and Admin to decide before notifying the customer.
  v_final_status := CASE
    WHEN v_order.admin_decision IS NULL THEN 'processing'
    WHEN p_decision='unavailable' OR v_order.admin_decision='cancel' THEN 'cancelled'
    WHEN p_decision='available' AND v_order.admin_decision='confirm'
      AND v_order.delivery_fee_set_at IS NOT NULL THEN 'confirmed'
    ELSE 'processing'
  END;

  UPDATE public.orders
  SET merchant_availability=p_decision,
      workflow_status=v_final_status,
      order_status=CASE WHEN v_final_status='confirmed' THEN 'accepted'
                        WHEN v_final_status='cancelled' THEN 'cancelled'
                        ELSE 'processing' END,
      total_amount=CASE WHEN v_final_status='confirmed' THEN subtotal+delivery_fee ELSE subtotal END,
      workflow_completed_at=CASE WHEN v_final_status IN ('confirmed','cancelled') THEN now() ELSE workflow_completed_at END,
      updated_at=now()
  WHERE id=p_order_id;

  IF v_final_status='cancelled' THEN
    v_message := 'দুঃখিত, আপনার অর্ডারটি বাতিল করা হয়েছে।';
  ELSIF v_final_status='confirmed' THEN
    v_message := 'আপনার অর্ডার Confirm হয়েছে। COD-তে মোট দিতে হবে ₹'
      || to_char(v_order.subtotal+v_order.delivery_fee,'FM999999990.00') || '।';
  ELSE
    v_message := NULL;
  END IF;

  IF v_message IS NOT NULL THEN
    INSERT INTO public.order_customer_message_outbox(order_id,customer_id,phone,message_body)
    VALUES(v_order.id,v_order.customer_id,v_order.customer_phone_snapshot,v_message)
    ON CONFLICT(order_id) DO NOTHING;
  END IF;

  RETURN jsonb_build_object('success',true,'merchant_availability',p_decision,
    'workflow_status',v_final_status);
END;
$function$;

-- Admin confirms/cancels and sets the per-order delivery fee.
CREATE OR REPLACE FUNCTION public.admin_decide_cod_order(
  p_order_id uuid,
  p_decision text,
  p_delivery_fee numeric DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_user uuid := auth.uid();
  v_order public.orders%ROWTYPE;
  v_final_status text;
  v_message text;
BEGIN
  IF v_user IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Admin permission required' USING ERRCODE = '42501';
  END IF;
  IF p_decision NOT IN ('confirm','cancel') THEN
    RAISE EXCEPTION 'Decision must be confirm or cancel' USING ERRCODE = '22023';
  END IF;
  IF p_decision='confirm' AND (p_delivery_fee IS NULL OR p_delivery_fee < 0 OR p_delivery_fee > 100000) THEN
    RAISE EXCEPTION 'A valid delivery fee is required to confirm' USING ERRCODE = '22023';
  END IF;

  SELECT o.* INTO v_order FROM public.orders o WHERE o.id=p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.workflow_status <> 'processing' THEN
    RAISE EXCEPTION 'Processing order not found' USING ERRCODE = 'P0002';
  END IF;
  IF v_order.admin_decision IS NOT NULL THEN
    RAISE EXCEPTION 'Admin decision already recorded' USING ERRCODE = '23505';
  END IF;

  -- Admin decision alone is not final; wait until the shop has also responded.
  v_final_status := CASE
    WHEN v_order.merchant_availability IS NULL THEN 'processing'
    WHEN p_decision='cancel' OR v_order.merchant_availability='unavailable' THEN 'cancelled'
    WHEN p_decision='confirm' AND v_order.merchant_availability='available' THEN 'confirmed'
    ELSE 'processing'
  END;

  UPDATE public.orders
  SET admin_decision=p_decision,
      admin_decided_by=v_user,
      delivery_fee=CASE WHEN p_decision='confirm' THEN p_delivery_fee ELSE delivery_fee END,
      delivery_fee_set_at=CASE WHEN p_decision='confirm' THEN now() ELSE delivery_fee_set_at END,
      workflow_status=v_final_status,
      order_status=CASE WHEN v_final_status='confirmed' THEN 'accepted'
                        WHEN v_final_status='cancelled' THEN 'cancelled'
                        ELSE 'processing' END,
      total_amount=CASE WHEN v_final_status='confirmed' THEN subtotal+p_delivery_fee ELSE subtotal END,
      workflow_completed_at=CASE WHEN v_final_status IN ('confirmed','cancelled') THEN now() ELSE workflow_completed_at END,
      updated_at=now()
  WHERE id=p_order_id;

  IF v_final_status='cancelled' THEN
    v_message := 'দুঃখিত, আপনার অর্ডারটি বাতিল করা হয়েছে।';
  ELSIF v_final_status='confirmed' THEN
    v_message := 'আপনার অর্ডার Confirm হয়েছে। COD-তে মোট দিতে হবে ₹'
      || to_char(v_order.subtotal+p_delivery_fee,'FM999999990.00') || '।';
  ELSE
    v_message := NULL;
  END IF;

  IF v_message IS NOT NULL THEN
    INSERT INTO public.order_customer_message_outbox(order_id,customer_id,phone,message_body)
    VALUES(v_order.id,v_order.customer_id,v_order.customer_phone_snapshot,v_message)
    ON CONFLICT(order_id) DO NOTHING;
  END IF;

  RETURN jsonb_build_object('success',true,'workflow_status',v_final_status,
    'merchant_availability',v_order.merchant_availability,
    'admin_decision',p_decision,'delivery_fee',CASE WHEN p_decision='confirm' THEN p_delivery_fee ELSE NULL END,
    'total_amount',CASE WHEN v_final_status='confirmed' THEN v_order.subtotal+p_delivery_fee ELSE NULL END);
END;
$function$;

-- Functions are callable only by signed-in users; each function enforces role/ownership.
REVOKE ALL ON FUNCTION public.create_cod_order_request(jsonb,text,text,text,double precision,double precision,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.create_cod_order_request(jsonb,text,text,text,double precision,double precision,text) TO authenticated;
REVOKE ALL ON FUNCTION public.manager_decide_order_availability(uuid,text) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.manager_decide_order_availability(uuid,text) TO authenticated;
REVOKE ALL ON FUNCTION public.admin_decide_cod_order(uuid,text,numeric) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.admin_decide_cod_order(uuid,text,numeric) TO authenticated;

-- Disable direct order creation/update so clients must use the guarded RPCs.
REVOKE INSERT, UPDATE ON public.orders FROM authenticated;
REVOKE INSERT, UPDATE ON public.order_items FROM authenticated;

COMMIT;

-- IMPORTANT NEXT STEPS BEFORE APPLYING:
-- 1) Review the live column grants / all order policies again.
-- 2) Ensure authenticated SELECT remains available through orders_read_related
--    and order_items_read_related.
-- 3) Add a trusted SMS sender for order_customer_message_outbox; no SMS is sent
--    by this SQL alone. The unique order_id ensures one final message only.
-- 4) Update customer, manager and admin frontends to call these RPCs.
-- 5) Test with disposable accounts/orders before production.
