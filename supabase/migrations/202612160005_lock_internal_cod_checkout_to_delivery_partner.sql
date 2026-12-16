-- This function is an internal implementation detail. Customers must use
-- create_cod_order_with_location(), which hard-codes delivery_partner.
-- Reject shop self-delivery even if a future caller accidentally supplies it.
CREATE OR REPLACE FUNCTION public.create_cod_order_with_delivery_method(p_items jsonb, p_customer_name text, p_customer_phone text, p_delivery_address text, p_delivery_latitude double precision, p_delivery_longitude double precision, p_delivery_landmark text, p_delivery_method text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_customer uuid := auth.uid();
  v_shop uuid;
  v_order uuid;
  v_subtotal numeric(12,2) := 0;
  v_item jsonb;
  v_product record;
  v_product_id uuid;
  v_qty integer;
begin
  if v_customer is null or not exists (
    select 1 from public.profiles p
    where p.id=v_customer and p.app_role='customer' and p.account_status='active'
  ) then
    raise exception 'Active customer account required' using errcode='42501';
  end if;

  if p_delivery_method <> 'delivery_partner' then
    raise exception 'Invalid delivery method' using errcode='22023';
  end if;

  if length(btrim(coalesce(p_customer_name,''))) not between 2 and 120
     or btrim(coalesce(p_customer_phone,'')) !~ '^[0-9+() -]{8,20}$'
     or length(btrim(coalesce(p_delivery_address,''))) not between 8 and 1000
     or ((p_delivery_latitude is null) <> (p_delivery_longitude is null))
     or (p_delivery_latitude is not null and
         (p_delivery_latitude not between -90 and 90 or p_delivery_longitude not between -180 and 180)) then
    raise exception 'Customer details, address and GPS location are required' using errcode='22023';
  end if;

  if p_items is null or jsonb_typeof(p_items)<>'array'
     or jsonb_array_length(p_items) not between 1 and 50 then
    raise exception 'Cart must contain 1 to 50 items' using errcode='22023';
  end if;

  if exists (
    select normalized.product_id
    from (
      select (x.item->>'product_id')::uuid as product_id
      from jsonb_array_elements(p_items) as x(item)
    ) as normalized
    group by normalized.product_id
    having count(*) > 1
  ) then
    raise exception 'Duplicate product lines are not allowed';
  end if;

  for v_item in
    select value from jsonb_array_elements(p_items)
    order by (value->>'product_id')::uuid
  loop
    v_product_id := (v_item->>'product_id')::uuid;
    v_qty := (v_item->>'quantity')::integer;

    if v_qty not between 1 and 99 then
      raise exception 'Invalid quantity' using errcode='22023';
    end if;

    select p.id,p.shop_id,p.name,p.cost_price,p.selling_price,p.stock_quantity,
           p.approval_status,s.approval_status as shop_status
      into v_product
    from public.products p
    join public.shops s on s.id=p.shop_id
    where p.id=v_product_id
    for update of p;

    if not found or v_product.approval_status<>'approved'
       or v_product.shop_status<>'approved' then
      raise exception 'Product is unavailable' using errcode='P0002';
    end if;

    if v_product.cost_price is null or v_product.cost_price<0
       or v_product.cost_price>v_product.selling_price then
      raise exception 'Product purchase cost is missing or invalid; shop/admin settlement cannot be calculated' using errcode='22023';
    end if;

    if v_product.stock_quantity<v_qty then
      raise exception 'Insufficient stock for %',v_product.name;
    end if;

    if v_shop is null then
      v_shop:=v_product.shop_id;
    elsif v_shop<>v_product.shop_id then
      raise exception 'Please order from one shop at a time';
    end if;

    v_subtotal:=v_subtotal+(v_product.selling_price*v_qty);
  end loop;

  insert into public.orders(
    customer_id,shop_id,order_status,payment_method,payment_status,
    subtotal,delivery_fee,total_amount,delivery_address,delivery_latitude,delivery_longitude,
    customer_name_snapshot,customer_phone_snapshot,delivery_landmark,
    customer_confirmation_status,delivery_method
  ) values (
    v_customer,v_shop,'accepted','cod','pending',
    v_subtotal,50,v_subtotal+50,btrim(p_delivery_address),p_delivery_latitude,p_delivery_longitude,
    btrim(p_customer_name),btrim(p_customer_phone),
    nullif(btrim(coalesce(p_delivery_landmark,'')),''),
    'confirmed',p_delivery_method
  ) returning id into v_order;

  for v_item in select value from jsonb_array_elements(p_items)
  loop
    v_product_id:=(v_item->>'product_id')::uuid;
    v_qty:=(v_item->>'quantity')::integer;

    update public.products p
       set stock_quantity=p.stock_quantity-v_qty,updated_at=now()
     where p.id=v_product_id and p.stock_quantity>=v_qty
     returning p.id,p.name,p.cost_price,p.selling_price into v_product;

    if not found then
      raise exception 'Insufficient stock while finalizing order';
    end if;

    insert into public.order_items(
      order_id,product_id,product_name_snapshot,quantity,unit_price,unit_cost_snapshot
    ) values (
      v_order,v_product.id,v_product.name,v_qty,v_product.selling_price,v_product.cost_price
    );
  end loop;

  insert into public.delivery_events(order_id,actor_id,event_type,note)
  values(
    v_order,v_customer,'order_confirmed',
    'Customer placed COD order; fixed ₹50 delivery fee; purchase cost snapshot recorded; delivery method='||p_delivery_method
  );

  return jsonb_build_object(
    'success',true,'order_id',v_order,'status','accepted',
    'delivery_method',p_delivery_method,
    'subtotal',v_subtotal,'delivery_fee',50,'total_amount',v_subtotal+50
  );
end;
$function$;

REVOKE ALL ON FUNCTION public.create_cod_order_with_delivery_method(
  jsonb,text,text,text,double precision,double precision,text,text
) FROM PUBLIC, anon, authenticated;
