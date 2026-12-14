-- Keep delivery offers aligned with partner availability.
-- Staging was updated first; apply to Production only after full verification.
CREATE OR REPLACE FUNCTION public.shop_mark_order_packed(p_order_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
DECLARE
  v_actor uuid := auth.uid();
  v_shop uuid;
  v_order_status text;
  v_offers integer := 0;
BEGIN
  IF v_actor IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id=v_actor AND p.app_role='shop_manager' AND p.account_status='active'
  ) THEN RAISE EXCEPTION 'Active shop manager required' USING ERRCODE='42501'; END IF;
  SELECT o.shop_id,o.order_status INTO v_shop,v_order_status
  FROM public.orders o WHERE o.id=p_order_id FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS (
    SELECT 1 FROM public.shops s
    WHERE s.id=v_shop AND s.owner_id=v_actor AND s.approval_status='approved'
  ) THEN RAISE EXCEPTION 'Order not found for this approved shop' USING ERRCODE='42501'; END IF;
  IF v_order_status <> 'accepted' THEN
    RAISE EXCEPTION 'Only confirmed orders can be marked packed' USING ERRCODE='22023';
  END IF;
  UPDATE public.orders SET order_status='packed',updated_at=now() WHERE id=p_order_id;
  INSERT INTO public.delivery_events(order_id,actor_id,event_type,note)
  VALUES(p_order_id,v_actor,'packed','Shop manager marked order packed');
  INSERT INTO public.partner_order_offers(order_id,partner_id,offered_fee,response)
  SELECT p_order_id,d.user_id,50,'offered'
  FROM public.delivery_partner_profiles d
  JOIN public.profiles p ON p.id=d.user_id
  WHERE p.app_role='delivery_partner' AND p.account_status='active'
    AND d.approved=true AND d.identity_verification_status='verified'
    AND d.availability='online'
  ON CONFLICT (order_id,partner_id) DO NOTHING;
  GET DIAGNOSTICS v_offers = ROW_COUNT;
  RETURN jsonb_build_object('success',true,'order_id',p_order_id,'status','packed','offers_created',v_offers);
END;
$$;

CREATE OR REPLACE FUNCTION public.partner_set_availability(p_availability text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $$
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Login required' USING ERRCODE='42501'; END IF;
  IF p_availability NOT IN ('online','offline') THEN RAISE EXCEPTION 'Invalid availability' USING ERRCODE='22023'; END IF;
  IF NOT EXISTS (
    SELECT 1 FROM public.profiles
    WHERE id=auth.uid() AND app_role='delivery_partner' AND account_status='active'
  ) THEN RAISE EXCEPTION 'Active delivery partner account required' USING ERRCODE='42501'; END IF;
  UPDATE public.delivery_partner_profiles SET availability=p_availability
  WHERE user_id=auth.uid() AND approved=true AND identity_verification_status='verified';
  IF NOT FOUND THEN RAISE EXCEPTION 'Partner approval is pending' USING ERRCODE='42501'; END IF;
  IF p_availability='online' THEN
    INSERT INTO public.partner_order_offers(order_id,partner_id,offered_fee,response)
    SELECT o.id,auth.uid(),50,'offered'
    FROM public.orders o
    WHERE o.payment_method='cod' AND o.order_status='packed'
      AND o.customer_confirmation_status='confirmed'
      AND o.assigned_partner_id IS NULL
    ON CONFLICT (order_id,partner_id) DO NOTHING;
  END IF;
END;
$$;
