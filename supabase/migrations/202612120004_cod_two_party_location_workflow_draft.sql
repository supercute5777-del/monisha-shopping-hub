-- Monisha Shopping Hub: COD two-party approval + customer GPS workflow
-- STATUS: DRAFT ONLY. NOT APPLIED TO SUPABASE.
-- Apply only after reviewing against the live schema and testing on a separate test project.
-- Business rules:
--   1) Customer submits GPS coordinates and address; order remains Processing.
--   2) Shop manager decides available / unavailable.
--   3) Admin decides confirm / cancel and sets the delivery fee manually.
--   4) Both decisions must exist before the customer receives the final proposal.
--   5) Customer accepts the displayed total or cancels.
--   6) Stock is decremented only after customer acceptance.
--   7) One SMS outbox record per order; actual SMS delivery requires a provider worker.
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
  ADD COLUMN IF NOT EXISTS customer_confirmation_status text NOT NULL DEFAULT 'pending',
  ADD COLUMN IF NOT EXISTS customer_confirmed_at timestamptz,
  ADD COLUMN IF NOT EXISTS delivery_fee_set_by uuid,
  ADD COLUMN IF NOT EXISTS delivery_fee_set_at timestamptz;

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
      CHECK (customer_confirmation_status IN ('pending','awaiting_customer','confirmed','cancelled','not_required'));
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS public.order_sms_outbox (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE RESTRICT,
  customer_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  phone text NOT NULL,
  message text NOT NULL,
  delivery_status text NOT NULL DEFAULT 'pending'
    CHECK (delivery_status IN ('pending','sent','failed')),
  created_at timestamptz NOT NULL DEFAULT now(),
  sent_at timestamptz,
  UNIQUE(order_id)
);

ALTER TABLE public.order_sms_outbox ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.order_sms_outbox FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE ON public.order_sms_outbox TO service_role;

CREATE OR REPLACE FUNCTION public.finalize_cod_order_decisions(p_order_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE v_order public.orders%ROWTYPE; v_phone text; v_message text;
BEGIN
  SELECT * INTO v_order FROM public.orders WHERE id=p_order_id FOR UPDATE;
  IF NOT FOUND OR v_order.shop_availability_decision IS NULL OR v_order.admin_order_decision IS NULL THEN
    RETURN jsonb_build_object('success',true,'status','processing');
  END IF;
  IF v_order.shop_availability_decision='unavailable' OR v_order.admin_order_decision='cancel' THEN
    UPDATE public.orders SET customer_confirmation_status='not_required',order_status='cancelled'
    WHERE id=p_order_id;
    SELECT customer_phone_snapshot INTO v_phone FROM public.orders WHERE id=p_order_id;
    v_message:='দুঃখিত, আপনার অর্ডার #'||p_order_id::text||' নিশ্চিত করা যায়নি এবং বাতিল করা হয়েছে।';
    INSERT INTO public.order_sms_outbox(order_id,customer_id,phone,message)
    VALUES(p_order_id,v_order.customer_id,v_phone,v_message)
    ON CONFLICT(order_id) DO NOTHING;
    RETURN jsonb_build_object('success',true,'status','cancelled','sms_queued',true);
  END IF;
  IF v_order.delivery_fee_set_at IS NULL THEN
    RETURN jsonb_build_object('success',true,'status','waiting_for_delivery_fee');
  END IF;
  UPDATE public.orders SET customer_confirmation_status='awaiting_customer'
  WHERE id=p_order_id;
  RETURN jsonb_build_object('success',true,'status','awaiting_customer','total_amount',v_order.subtotal+v_order.delivery_fee);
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
  IF EXISTS (SELECT 1 FROM jsonb_array_elements(p_items) x(item)
             GROUP BY x.item->>'product_id' HAVING count(*)>1) THEN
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
    v_customer,v_shop,'placed','cod','pending',v_subtotal,0,v_subtotal,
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
  IF v_actor IS NULL OR p_decision NOT IN ('available','unavailable') THEN
    RAISE EXCEPTION 'Invalid request' USING ERRCODE='22023';
  END IF;
  SELECT p.app_role INTO v_role FROM public.profiles p WHERE p.id=v_actor AND p.account_status='active';
  IF v_role<>'shop_manager' THEN RAISE EXCEPTION 'Shop manager permission required' USING ERRCODE='42501'; END IF;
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
  IF p_decision NOT IN ('confirm','cancel') THEN RAISE EXCEPTION 'Invalid Admin decision' USING ERRCODE='22023'; END IF;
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

CREATE OR REPLACE FUNCTION public.customer_decide_cod_order(p_order_id uuid,p_decision text)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE
  v_actor uuid:=auth.uid(); v_order public.orders%ROWTYPE; v_item record; v_phone text; v_message text;
BEGIN
  IF v_actor IS NULL OR p_decision NOT IN ('accept','cancel') THEN
    RAISE EXCEPTION 'Invalid customer decision' USING ERRCODE='22023';
  END IF;
  SELECT * INTO v_order FROM public.orders
  WHERE id=p_order_id AND customer_id=v_actor FOR UPDATE;
  IF NOT FOUND OR v_order.shop_availability_decision IS NULL OR v_order.admin_order_decision IS NULL
     OR v_order.shop_availability_decision<>'available'
     OR v_order.admin_order_decision<>'confirm'
     OR v_order.customer_confirmation_status<>'awaiting_customer' THEN
    RAISE EXCEPTION 'Order is not awaiting your confirmation' USING ERRCODE='42501';
  END IF;

  IF p_decision='cancel' THEN
    UPDATE public.orders SET customer_confirmation_status='cancelled',customer_confirmed_at=now(),order_status='cancelled'
    WHERE id=p_order_id;
    v_message:='আপনার অর্ডার #'||p_order_id::text||' বাতিল করা হয়েছে।';
  ELSE
    FOR v_item IN
      SELECT oi.product_id,oi.quantity,p.stock_quantity
      FROM public.order_items oi JOIN public.products p ON p.id=oi.product_id
      WHERE oi.order_id=p_order_id ORDER BY oi.product_id FOR UPDATE OF p
    LOOP
      IF v_item.stock_quantity<v_item.quantity THEN
        RAISE EXCEPTION 'এক বা একাধিক পণ্যের স্টক আর উপলব্ধ নেই।';
      END IF;
      UPDATE public.products SET stock_quantity=stock_quantity-v_item.quantity,updated_at=now()
      WHERE id=v_item.product_id;
    END LOOP;
    UPDATE public.orders SET customer_confirmation_status='confirmed',customer_confirmed_at=now(),order_status='accepted'
    WHERE id=p_order_id;
    v_message:='আপনার অর্ডার #'||p_order_id::text||' নিশ্চিত হয়েছে। মোট দিতে হবে ₹'||to_char(v_order.subtotal+v_order.delivery_fee,'FM999999990.00')||' (COD)।';
  END IF;

  SELECT customer_phone_snapshot INTO v_phone FROM public.orders WHERE id=p_order_id;
  INSERT INTO public.order_sms_outbox(order_id,customer_id,phone,message)
  VALUES(p_order_id,v_actor,v_phone,v_message)
  ON CONFLICT(order_id) DO NOTHING;

  RETURN jsonb_build_object('success',true,'decision',p_decision,'sms_queued',true);
END;
$function$;

REVOKE ALL ON FUNCTION public.finalize_cod_order_decisions(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.shop_decide_cod_order(uuid,text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.admin_decide_cod_order(uuid,text,numeric) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.customer_decide_cod_order(uuid,text) FROM PUBLIC,anon;
REVOKE ALL ON FUNCTION public.refresh_cod_order_decision_state(uuid) FROM PUBLIC,anon;
GRANT EXECUTE ON FUNCTION public.create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.shop_decide_cod_order(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_decide_cod_order(uuid,text,numeric) TO authenticated;
GRANT EXECUTE ON FUNCTION public.customer_decide_cod_order(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.refresh_cod_order_decision_state(uuid) TO authenticated;

COMMIT;

-- IMPORTANT REVIEW NOTES BEFORE APPLYING:
-- 1) Confirm live order_status CHECK constraint accepts 'accepted' and 'cancelled'.
-- 2) Confirm shops.owner_id and profiles.app_role/account_status names against live schema.
-- 3) This draft adds nullable customer_name_snapshot/customer_phone_snapshot/delivery_landmark columns.
-- 4) The outbox queues exactly one SMS row per order; a trusted server worker and SMS
--    provider are still required to actually send it. No SMS is sent by this SQL alone.
-- 5) This draft does not revoke old direct INSERT grants/policies. Do that only after
--    customer, manager and admin clients are migrated and tested.
-- 6) This is a working draft, not production-ready until reviewed and tested on staging.
