-- Never permit shop self-delivery at the packing step.
-- Legacy accepted COD orders are normalized to the delivery-partner workflow
-- only when the owning Shop Manager explicitly marks them packed. Existing
-- order rows are not modified by this migration.
CREATE OR REPLACE FUNCTION public.shop_mark_order_packed(p_order_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_actor uuid := auth.uid();
  v_shop uuid;
  v_status text;
  v_confirmation text;
BEGIN
  IF v_actor IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id=v_actor
      AND p.app_role='shop_manager'
      AND p.account_status='active'
  ) THEN
    RAISE EXCEPTION 'Active shop manager required' USING errcode='42501';
  END IF;

  SELECT o.shop_id,o.order_status,o.customer_confirmation_status
    INTO v_shop,v_status,v_confirmation
  FROM public.orders o
  WHERE o.id=p_order_id
  FOR UPDATE;

  IF NOT FOUND OR NOT EXISTS (
    SELECT 1 FROM public.shops s
    WHERE s.id=v_shop
      AND s.owner_id=v_actor
      AND s.approval_status='approved'
  ) THEN
    RAISE EXCEPTION 'Order not found for this approved shop' USING errcode='42501';
  END IF;

  IF v_status <> 'accepted' THEN
    RAISE EXCEPTION 'Only confirmed, unpacked orders can be marked packed' USING errcode='22023';
  END IF;

  IF v_confirmation <> 'confirmed' THEN
    RAISE EXCEPTION 'Only customer-confirmed COD orders can be packed' USING errcode='22023';
  END IF;

  UPDATE public.orders
  SET order_status='packed',
      delivery_method='delivery_partner',
      assigned_partner_id=NULL,
      updated_at=now()
  WHERE id=p_order_id;

  INSERT INTO public.delivery_events(order_id,actor_id,event_type,note)
  VALUES(
    p_order_id,
    v_actor,
    'packed',
    'Shop manager completed packing; order routed to eligible online delivery partners'
  );

  RETURN jsonb_build_object(
    'success',true,
    'order_id',p_order_id,
    'status','packed',
    'delivery_method','delivery_partner',
    'partner_offers_created',null
  );
END;
$function$;

REVOKE ALL ON FUNCTION public.shop_mark_order_packed(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.shop_mark_order_packed(uuid) TO authenticated;
