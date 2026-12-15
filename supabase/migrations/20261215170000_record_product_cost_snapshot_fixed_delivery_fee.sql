-- Record immutable product purchase-cost snapshots for correct shop/Admin settlement.
-- Keep the customer delivery charge fixed at ₹50 and preserve the COD order workflow.
CREATE OR REPLACE FUNCTION public.create_cod_order_with_location(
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
SET search_path TO ''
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
  ) THEN
    RAISE EXCEPTION 'Active customer account required' USING ERRCODE='42501';
  END IF;

  IF length(btrim(coalesce(p_customer_name,''))) NOT BETWEEN 2 AND 120
     OR btrim(coalesce(p_customer_phone,'')) !~ '^[0-9+() -]{8,20}$'
     OR length(btrim(coalesce(p_delivery_address,''))) NOT BETWEEN 8 AND 1000
     OR ((p_delivery_latitude IS NULL) <> (p_delivery_longitude IS NULL))
     OR (p_delivery_latitude IS NOT NULL AND
         (p_delivery_latitude NOT BETWEEN -90 AND 90 OR p_delivery_longitude NOT BETWEEN -180 AND 180)) THEN
    RAISE EXCEPTION 'Customer details, address and GPS location are required' USING ERRCODE='22023';
  END IF;

  IF p_items IS NULL OR jsonb_typeof(p_items)<>'array'
     OR jsonb_array_length(p_items) NOT BETWEEN 1 AND 50 THEN
    RAISE EXCEPTION 'Cart must contain 1 to 50 items' USING ERRCODE='22023';
  END IF;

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

    IF v_qty NOT BETWEEN 1 AND 99 THEN
      RAISE EXCEPTION 'Invalid quantity' USING ERRCODE='22023';
    END IF;

    SELECT p.id,p.shop_id,p.name,p.cost_price,p.selling_price,p.stock_quantity,
           p.approval_status,s.approval_status AS shop_status
    INTO v_product
    FROM public.products p
    JOIN public.shops s ON s.id=p.shop_id
    WHERE p.id=v_product_id
    FOR UPDATE OF p;

    IF NOT FOUND OR v_product.approval_status<>'approved'
       OR v_product.shop_status<>'approved' THEN
      RAISE EXCEPTION 'Product is unavailable' USING ERRCODE='P0002';
    END IF;

    IF v_product.cost_price IS NULL OR v_product.cost_price<0
       OR v_product.cost_price>v_product.selling_price THEN
      RAISE EXCEPTION 'Product purchase cost is missing or invalid; shop/admin settlement cannot be calculated' USING ERRCODE='22023';
    END IF;

    IF v_product.stock_quantity<v_qty THEN
      RAISE EXCEPTION 'Insufficient stock for %',v_product.name;
    END IF;

    IF v_shop IS NULL THEN
      v_shop:=v_product.shop_id;
    ELSIF v_shop<>v_product.shop_id THEN
      RAISE EXCEPTION 'Please order from one shop at a time';
    END IF;

    v_subtotal:=v_subtotal+(v_product.selling_price*v_qty);
  END LOOP;

  INSERT INTO public.orders(
    customer_id,shop_id,order_status,payment_method,payment_status,
    subtotal,delivery_fee,total_amount,delivery_address,delivery_latitude,delivery_longitude,
    customer_name_snapshot,customer_phone_snapshot,delivery_landmark,
    customer_confirmation_status,delivery_method
  ) VALUES (
    v_customer,v_shop,'accepted','cod','pending',
    v_subtotal,50,v_subtotal+50,btrim(p_delivery_address),p_delivery_latitude,p_delivery_longitude,
    btrim(p_customer_name),btrim(p_customer_phone),
    nullif(btrim(coalesce(p_delivery_landmark,'')),''),
    'confirmed','delivery_partner'
  ) RETURNING id INTO v_order;

  FOR v_item IN SELECT value FROM jsonb_array_elements(p_items)
  LOOP
    v_product_id:=(v_item->>'product_id')::uuid;
    v_qty:=(v_item->>'quantity')::integer;

    UPDATE public.products p
    SET stock_quantity=p.stock_quantity-v_qty,updated_at=now()
    WHERE p.id=v_product_id AND p.stock_quantity>=v_qty
    RETURNING p.id,p.name,p.cost_price,p.selling_price INTO v_product;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Insufficient stock while finalizing order';
    END IF;

    INSERT INTO public.order_items(
      order_id,product_id,product_name_snapshot,quantity,unit_price,unit_cost_snapshot
    ) VALUES (
      v_order,v_product.id,v_product.name,v_qty,v_product.selling_price,v_product.cost_price
    );
  END LOOP;

  INSERT INTO public.delivery_events(order_id,actor_id,event_type,note)
  VALUES(v_order,v_customer,'order_confirmed','Customer placed COD order; fixed ₹50 delivery fee; purchase cost snapshot recorded');

  RETURN jsonb_build_object(
    'success',true,'order_id',v_order,'status','accepted',
    'subtotal',v_subtotal,'delivery_fee',50,'total_amount',v_subtotal+50
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text) TO authenticated;