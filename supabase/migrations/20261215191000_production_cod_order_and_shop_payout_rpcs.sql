CREATE OR REPLACE FUNCTION public.create_cod_order_with_location(p_items jsonb, p_customer_name text, p_customer_phone text, p_delivery_address text, p_delivery_latitude double precision, p_delivery_longitude double precision, p_delivery_landmark text DEFAULT NULL::text)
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

CREATE OR REPLACE FUNCTION public.finalize_cod_order_decisions(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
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
UPDATE public.products p
SET stock_quantity = p.stock_quantity + reserved.quantity,
    updated_at = now()
FROM (
  SELECT oi.product_id, sum(oi.quantity)::integer AS quantity
  FROM public.order_items oi
  WHERE oi.order_id = p_order_id
    AND oi.product_id IS NOT NULL
  GROUP BY oi.product_id
) reserved
WHERE p.id = reserved.product_id;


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
UPDATE public.products p
SET stock_quantity = p.stock_quantity + reserved.quantity,
    updated_at = now()
FROM (
  SELECT oi.product_id, sum(oi.quantity)::integer AS quantity
  FROM public.order_items oi
  WHERE oi.order_id = p_order_id
    AND oi.product_id IS NOT NULL
  GROUP BY oi.product_id
) reserved
WHERE p.id = reserved.product_id;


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
                                                                                                                                                                                                                                                                                                                                                                                                                                                     -- Stock is already reserved by create_cod_order_with_location. Do not decrement it again.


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

CREATE OR REPLACE FUNCTION public.admin_decide_cod_order(p_order_id uuid, p_decision text, p_delivery_fee numeric DEFAULT NULL::numeric)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_actor uuid:=auth.uid();
BEGIN
  IF v_actor IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Admin permission required' USING ERRCODE='42501';
  END IF;
  IF p_decision IS NULL OR p_decision NOT IN ('confirm','cancel') THEN
    RAISE EXCEPTION 'Invalid Admin decision' USING ERRCODE='22023';
  END IF;
  IF p_decision='confirm' AND p_delivery_fee IS DISTINCT FROM 50::numeric THEN
    RAISE EXCEPTION 'Delivery fee is fixed at ₹50' USING ERRCODE='22023';
  END IF;

  UPDATE public.orders
  SET admin_order_decision=p_decision,
      admin_decided_at=now(),
      delivery_fee=CASE WHEN p_decision='confirm' THEN 50 ELSE delivery_fee END,
      total_amount=CASE WHEN p_decision='confirm' THEN subtotal+50 ELSE total_amount END,
      delivery_fee_set_by=CASE WHEN p_decision='confirm' THEN v_actor ELSE delivery_fee_set_by END,
      delivery_fee_set_at=CASE WHEN p_decision='confirm' THEN now() ELSE delivery_fee_set_at END
  WHERE id=p_order_id
    AND admin_order_decision IS NULL
    AND customer_confirmation_status='pending';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order not found, already decided or closed';
  END IF;

  RETURN public.finalize_cod_order_decisions(p_order_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.shop_decide_cod_order(p_order_id uuid, p_decision text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_actor uuid:=auth.uid();
  v_shop uuid;
  v_role text;
BEGIN
  IF v_actor IS NULL OR p_decision IS NULL OR p_decision NOT IN ('available','unavailable') THEN
    RAISE EXCEPTION 'Invalid request' USING ERRCODE='22023';
  END IF;
  SELECT p.app_role INTO v_role
    FROM public.profiles p
   WHERE p.id=v_actor AND p.account_status='active';
  IF v_role IS DISTINCT FROM 'shop_manager' THEN
    RAISE EXCEPTION 'Shop manager permission required' USING ERRCODE='42501';
  END IF;
  SELECT o.shop_id INTO v_shop FROM public.orders o WHERE o.id=p_order_id FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS(
    SELECT 1 FROM public.shops s
     WHERE s.id=v_shop AND s.owner_id=v_actor AND s.approval_status='approved'
  ) THEN
    RAISE EXCEPTION 'Order not found or this shop is suspended' USING ERRCODE='42501';
  END IF;
  UPDATE public.orders
     SET shop_availability_decision=p_decision,shop_decided_at=now()
   WHERE id=p_order_id
     AND shop_availability_decision IS NULL
     AND customer_confirmation_status='pending';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shop decision already submitted or order closed';
  END IF;
  RETURN public.finalize_cod_order_decisions(p_order_id);
END;
$function$;

CREATE OR REPLACE FUNCTION public.admin_confirm_cod_cash_received(p_ledger_id uuid, p_amount numeric, p_reference text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_l public.cod_ledger%rowtype; v_order public.orders%rowtype;
begin
 if not public.is_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 select * into v_l from public.cod_ledger where id=p_ledger_id for update;
 if not found then raise exception 'COD ledger record not found' using errcode='P0002'; end if;
 select * into v_order from public.orders where id=v_l.order_id for update;
 if not found then raise exception 'Related order not found' using errcode='P0002'; end if;
 if v_order.payment_method<>'cod' or v_order.order_status<>'delivered' then
   raise exception 'Only delivered COD orders can be reconciled' using errcode='22023';
 end if;
 if v_l.collected_at is null or v_l.amount_collected<>v_l.amount_due then
   raise exception 'Shop or delivery partner has not confirmed full COD collection' using errcode='22023';
 end if;
 if p_amount is null or p_amount<>v_l.amount_due then
   raise exception 'Received cash must exactly match COD due' using errcode='22023';
 end if;
 if v_l.verification_status='verified' then
   return jsonb_build_object('success',true,'already_verified',true,'payment_status',v_order.payment_status);
 end if;
 update public.cod_ledger set amount_remitted=p_amount,
   remittance_reference=coalesce(nullif(btrim(p_reference),''),'Cash received by Admin'),
   remitted_at=now(),verified_by=auth.uid(),verification_status='verified'
 where id=p_ledger_id;
 update public.orders set payment_status='paid',updated_at=now() where id=v_l.order_id;
 insert into public.delivery_events(order_id,actor_id,event_type,note)
 values(v_l.order_id,auth.uid(),'cod_cash_remitted','Admin verified full COD cash received; order payment marked paid');
 return jsonb_build_object('success',true,'status','verified','payment_status','paid');
end;
$function$;

CREATE OR REPLACE FUNCTION public.shop_confirm_cod_cash_collected(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid:=auth.uid();
  v_order public.orders%rowtype;
  v_ledger public.cod_ledger%rowtype;
begin
  if v_actor is null or not exists (
    select 1 from public.profiles p
    where p.id=v_actor and p.app_role='shop_manager' and p.account_status='active'
  ) then raise exception 'Active shop manager required' using errcode='42501'; end if;
  select * into v_order from public.orders where id=p_order_id for update;
  if not found or not exists (
    select 1 from public.shops s
    where s.id=v_order.shop_id and s.owner_id=v_actor and s.approval_status='approved'
  ) then raise exception 'Order not found for this approved shop' using errcode='42501'; end if;
  if v_order.order_status<>'delivered' or v_order.payment_method<>'cod'
     or v_order.delivery_method<>'shop_self_delivery' then
    raise exception 'Only delivered shop COD orders can be collected' using errcode='22023';
  end if;
  select * into v_ledger from public.cod_ledger where order_id=p_order_id for update;
  if not found then
    insert into public.cod_ledger(order_id,partner_id,amount_due,amount_collected,amount_remitted,verification_status,collector_type,collector_id,collected_at)
    values(p_order_id,null,v_order.total_amount,v_order.total_amount,0,'pending','shop',v_order.shop_id,now())
    returning * into v_ledger;
  else
    if v_ledger.collector_type not in ('shop',null) then
      raise exception 'COD ledger collector is not shop' using errcode='22023';
    end if;
    if v_ledger.collected_at is not null and v_ledger.amount_collected=v_ledger.amount_due then
      return jsonb_build_object('success',true,'already_collected',true,'amount_collected',v_ledger.amount_collected,'status','awaiting_admin_remittance');
    end if;
    update public.cod_ledger
    set partner_id=null,collector_type='shop',collector_id=v_order.shop_id,
        amount_collected=amount_due,collected_at=now()
    where id=v_ledger.id returning * into v_ledger;
  end if;
  insert into public.delivery_events(order_id,actor_id,event_type,note)
  values(p_order_id,v_actor,'cod_cash_collected','Shop manager confirmed full COD cash collected from customer');
  return jsonb_build_object('success',true,'amount_collected',v_ledger.amount_collected,'status','awaiting_admin_remittance');
end;
$function$;

CREATE OR REPLACE FUNCTION public.partner_confirm_cod_cash_collected(p_ledger_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_uid uuid:=auth.uid(); v_l public.cod_ledger%ROWTYPE;
BEGIN
 IF v_uid IS NULL OR NOT EXISTS(SELECT 1 FROM public.profiles WHERE id=v_uid AND app_role='delivery_partner' AND account_status='active') THEN RAISE EXCEPTION 'Active delivery partner required' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_l FROM public.cod_ledger WHERE id=p_ledger_id AND partner_id=v_uid FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'COD ledger record not found' USING ERRCODE='P0002'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.orders WHERE id=v_l.order_id AND order_status='delivered' AND payment_method='cod') THEN RAISE EXCEPTION 'Order must be delivered COD' USING ERRCODE='22023'; END IF;
 IF v_l.amount_collected=v_l.amount_due AND v_l.collected_at IS NOT NULL THEN RETURN jsonb_build_object('success',true,'already_collected',true); END IF;
 UPDATE public.cod_ledger SET amount_collected=amount_due,collected_at=now() WHERE id=p_ledger_id;
 INSERT INTO public.delivery_events(order_id,actor_id,event_type,note) VALUES(v_l.order_id,v_uid,'cod_cash_collected','Delivery partner confirmed full COD cash collected');
 RETURN jsonb_build_object('success',true,'amount_collected',v_l.amount_due);
END $function$;

CREATE OR REPLACE FUNCTION public.admin_get_shop_payouts()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_rows jsonb;
begin
 if not public.is_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 update public.orders o set payment_status='paid'
 from public.cod_ledger cl
 where cl.order_id=o.id and o.order_status='delivered' and o.payment_method='cod'
  and cl.verification_status='verified'
  and coalesce(cl.amount_collected,0)>=coalesce(cl.amount_due,0)
  and coalesce(cl.amount_remitted,0)>=coalesce(cl.amount_due,0)
  and o.payment_status is distinct from 'paid';
 insert into public.shop_payouts(shop_id,order_id,cod_ledger_id,admin_received_amount,amount,product_sales,platform_margin)
 select o.shop_id,o.id,cl.id,cl.amount_remitted,
  sum(oi.quantity*oi.unit_cost_snapshot),sum(oi.quantity*oi.unit_price),
  sum(oi.quantity*(oi.unit_price-oi.unit_cost_snapshot))
 from public.orders o join public.order_items oi on oi.order_id=o.id
 join public.cod_ledger cl on cl.order_id=o.id
 where o.order_status='delivered' and o.payment_method='cod' and o.payment_status='paid'
  and o.shop_id is not null and cl.verification_status='verified'
  and coalesce(cl.amount_collected,0)>=coalesce(cl.amount_due,0)
  and coalesce(cl.amount_remitted,0)>=coalesce(cl.amount_due,0)
 group by o.id,o.shop_id,cl.id,cl.amount_remitted
 having count(*)=count(oi.unit_cost_snapshot)
 on conflict(order_id) do nothing;
 select coalesce(jsonb_agg(jsonb_build_object(
  'id',sp.id,'shop_id',sp.shop_id,'shop_name',s.shop_name,
  'owner_name',p.full_name,'owner_phone',coalesce(p.phone,s.phone),
  'order_id',sp.order_id,'amount',sp.amount,'product_sales',sp.product_sales,
  'platform_margin',sp.platform_margin,'payout_status',sp.payout_status,
  'payment_method',sp.payment_method,'payment_reference',sp.payment_reference,
  'cod_ledger_id',sp.cod_ledger_id,'admin_received_amount',sp.admin_received_amount,
  'created_at',sp.created_at,'paid_at',sp.paid_at,
  'shop_confirmed_at',sp.shop_confirmed_at
 ) order by case sp.payout_status when 'pending' then 0 else 1 end,sp.created_at desc),'[]'::jsonb)
 into v_rows from public.shop_payouts sp join public.shops s on s.id=sp.shop_id
 left join public.profiles p on p.id=s.owner_id;
 return v_rows;
end; $function$;

CREATE OR REPLACE FUNCTION public.admin_mark_shop_payout_paid(p_payout_id uuid, p_payment_method text, p_payment_reference text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_payout public.shop_payouts%rowtype;
begin
 if not public.is_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 if p_payment_method not in ('cash','upi','bank_transfer') then raise exception 'Invalid payment method' using errcode='22023'; end if;
 select * into v_payout from public.shop_payouts where id=p_payout_id for update;
 if not found then raise exception 'Shop payout record not found' using errcode='P0002'; end if;
 if v_payout.payout_status='paid' then return jsonb_build_object('success',true,'already_paid',true,'payout_id',p_payout_id); end if;
 if not exists(select 1 from public.orders o join public.cod_ledger cl on cl.id=v_payout.cod_ledger_id and cl.order_id=o.id
  where o.id=v_payout.order_id and o.order_status='delivered' and o.payment_method='cod' and o.payment_status='paid'
  and cl.verification_status='verified' and coalesce(cl.amount_collected,0)>=coalesce(cl.amount_due,0)
  and coalesce(cl.amount_remitted,0)>=coalesce(cl.amount_due,0)) then
  raise exception 'Admin must receive and verify full COD before shop payout' using errcode='22023';
 end if;
 update public.shop_payouts set payout_status='paid',payment_method=p_payment_method,
  payment_reference=coalesce(nullif(btrim(p_payment_reference),''),case p_payment_method when 'cash' then 'Cash payment confirmed by Admin' when 'upi' then 'UPI payment confirmed by Admin' else 'Bank transfer confirmed by Admin' end),
  paid_by=auth.uid(),paid_at=now() where id=p_payout_id;
 return jsonb_build_object('success',true,'payout_id',p_payout_id,'status','paid');
end; $function$;

CREATE OR REPLACE FUNCTION public.manager_confirm_shop_payout_received(p_payout_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_shop_id uuid; v_confirmed timestamptz;
begin
 select s.id into v_shop_id from public.shops s join public.profiles p on p.id=s.owner_id
 where s.owner_id=auth.uid() and s.approval_status='approved' and p.app_role='shop_manager'
 and p.account_status='active' limit 1;
 if v_shop_id is null then raise exception 'Approved active shop manager access required' using errcode='42501'; end if;
 update public.shop_payouts set shop_confirmed_at=coalesce(shop_confirmed_at,now()),shop_confirmed_by=coalesce(shop_confirmed_by,auth.uid())
 where id=p_payout_id and shop_id=v_shop_id and payout_status='paid' returning shop_confirmed_at into v_confirmed;
 if v_confirmed is null then
  update public.shop_legacy_payouts set shop_confirmed_at=coalesce(shop_confirmed_at,now()),shop_confirmed_by=coalesce(shop_confirmed_by,auth.uid())
  where id=p_payout_id and shop_id=v_shop_id and payout_status='paid' returning shop_confirmed_at into v_confirmed;
 end if;
 if v_confirmed is null then raise exception 'Paid payout not found for your shop' using errcode='P0002'; end if;
 return jsonb_build_object('success',true,'shop_confirmed_at',v_confirmed);
end; $function$;

CREATE OR REPLACE FUNCTION public.manager_get_shop_payouts()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_shop_id uuid; v_rows jsonb;
begin
 select s.id into v_shop_id from public.shops s
 join public.profiles p on p.id=s.owner_id
 where s.owner_id=auth.uid() and s.approval_status='approved'
  and p.app_role='shop_manager' and p.account_status='active' limit 1;
 if v_shop_id is null then raise exception 'Approved active shop manager access required' using errcode='42501'; end if;
 select coalesce(jsonb_agg(x.item order by x.created_at desc),'[]'::jsonb) into v_rows
 from (
  select jsonb_build_object('id',sp.id,'order_id',sp.order_id,'amount',sp.amount,'product_sales',sp.product_sales,
   'platform_margin',sp.platform_margin,'payout_status',sp.payout_status,'payment_method',sp.payment_method,
   'payment_reference',sp.payment_reference,'paid_at',sp.paid_at,'shop_confirmed_at',sp.shop_confirmed_at,
   'record_type','standard','reason',null) item,sp.created_at
  from public.shop_payouts sp where sp.shop_id=v_shop_id
  union all
  select jsonb_build_object('id',lp.id,'order_id',lp.order_id,'amount',lp.amount,'product_sales',null,
   'platform_margin',null,'payout_status',lp.payout_status,'payment_method',lp.payment_method,
   'payment_reference',lp.payment_reference,'paid_at',lp.paid_at,'shop_confirmed_at',lp.shop_confirmed_at,
   'record_type','manual_legacy','reason',lp.reason) item,lp.created_at
  from public.shop_legacy_payouts lp where lp.shop_id=v_shop_id
 ) x;
 return v_rows;
end; $function$;

revoke all on function public.create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text) from public,anon; grant execute on function public.create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text) to authenticated;
revoke all on function public.finalize_cod_order_decisions(uuid) from public,anon,authenticated;
revoke all on function public.admin_decide_cod_order(uuid,text,numeric) from public,anon; grant execute on function public.admin_decide_cod_order(uuid,text,numeric) to authenticated;
revoke all on function public.shop_decide_cod_order(uuid,text) from public,anon; grant execute on function public.shop_decide_cod_order(uuid,text) to authenticated;
revoke all on function public.admin_confirm_cod_cash_received(uuid,numeric,text) from public,anon; grant execute on function public.admin_confirm_cod_cash_received(uuid,numeric,text) to authenticated;
revoke all on function public.shop_confirm_cod_cash_collected(uuid) from public,anon; grant execute on function public.shop_confirm_cod_cash_collected(uuid) to authenticated;
revoke all on function public.partner_confirm_cod_cash_collected(uuid) from public,anon; grant execute on function public.partner_confirm_cod_cash_collected(uuid) to authenticated;
revoke all on function public.admin_get_shop_payouts() from public,anon; grant execute on function public.admin_get_shop_payouts() to authenticated;
revoke all on function public.admin_mark_shop_payout_paid(uuid,text,text) from public,anon; grant execute on function public.admin_mark_shop_payout_paid(uuid,text,text) to authenticated;
revoke all on function public.manager_confirm_shop_payout_received(uuid) from public,anon; grant execute on function public.manager_confirm_shop_payout_received(uuid) to authenticated;
revoke all on function public.manager_get_shop_payouts() from public,anon; grant execute on function public.manager_get_shop_payouts() to authenticated;
