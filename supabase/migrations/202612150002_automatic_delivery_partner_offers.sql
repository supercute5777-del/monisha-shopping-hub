-- Automatic Delivery Partner offers for every eligible COD order.
-- Applied to Staging only. Existing orders are not modified.
ALTER TABLE public.orders ALTER COLUMN delivery_method SET DEFAULT 'delivery_partner';

CREATE OR REPLACE FUNCTION public.auto_offer_delivery_partners_for_order()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF NEW.order_status <> 'packed'
     OR NEW.customer_confirmation_status <> 'confirmed'
     OR NEW.payment_method <> 'cod'
     OR NEW.assigned_partner_id IS NOT NULL THEN
    RETURN NEW;
  END IF;

  INSERT INTO public.partner_order_offers(order_id, partner_id, offered_fee)
  SELECT NEW.id, d.user_id, NEW.delivery_fee
  FROM public.delivery_partner_profiles d
  JOIN public.profiles p ON p.id = d.user_id
  WHERE d.approved = true AND d.identity_verification_status = 'verified'
    AND d.availability = 'online' AND p.app_role = 'delivery_partner'
    AND p.account_status = 'active'
  ON CONFLICT (order_id, partner_id) DO NOTHING;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_auto_offer_delivery_partners_for_order ON public.orders;
CREATE TRIGGER trg_auto_offer_delivery_partners_for_order
AFTER INSERT OR UPDATE OF order_status, customer_confirmation_status ON public.orders
FOR EACH ROW EXECUTE FUNCTION public.auto_offer_delivery_partners_for_order();

CREATE OR REPLACE FUNCTION public.auto_offer_packed_orders_to_online_partner()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF NEW.availability <> 'online' OR NEW.approved <> true
     OR NEW.identity_verification_status <> 'verified'
     OR NOT EXISTS (SELECT 1 FROM public.profiles p WHERE p.id=NEW.user_id
       AND p.app_role='delivery_partner' AND p.account_status='active') THEN
    RETURN NEW;
  END IF;

  INSERT INTO public.partner_order_offers(order_id, partner_id, offered_fee)
  SELECT o.id, NEW.user_id, o.delivery_fee
  FROM public.orders o
  WHERE o.order_status='packed' AND o.customer_confirmation_status='confirmed'
    AND o.payment_method='cod' AND o.assigned_partner_id IS NULL
  ON CONFLICT (order_id, partner_id) DO NOTHING;
  RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS trg_auto_offer_packed_orders_to_online_partner ON public.delivery_partner_profiles;
CREATE TRIGGER trg_auto_offer_packed_orders_to_online_partner
AFTER INSERT OR UPDATE OF availability, approved, identity_verification_status
ON public.delivery_partner_profiles
FOR EACH ROW EXECUTE FUNCTION public.auto_offer_packed_orders_to_online_partner();

CREATE OR REPLACE FUNCTION public.partner_respond_to_offer(p_offer_id uuid, p_response text)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = ''
AS $function$
DECLARE v_offer public.partner_order_offers%rowtype; v_order public.orders%rowtype;
BEGIN
  IF auth.uid() IS NULL THEN RAISE EXCEPTION 'Login required' USING errcode='42501'; END IF;
  IF p_response NOT IN ('accepted','declined') THEN RAISE EXCEPTION 'Invalid response' USING errcode='22023'; END IF;
  IF NOT EXISTS (SELECT 1 FROM public.profiles p JOIN public.delivery_partner_profiles d ON d.user_id=p.id
    WHERE p.id=auth.uid() AND p.app_role='delivery_partner' AND p.account_status='active'
      AND d.approved=true AND d.identity_verification_status='verified' AND d.availability='online') THEN
    RAISE EXCEPTION 'Verified delivery partner required' USING errcode='42501';
  END IF;
  SELECT * INTO v_offer FROM public.partner_order_offers
    WHERE id=p_offer_id AND partner_id=auth.uid() FOR UPDATE;
  IF NOT FOUND OR v_offer.response<>'offered' THEN
    RAISE EXCEPTION 'Offer is no longer available' USING errcode='P0002';
  END IF;
  SELECT * INTO v_order FROM public.orders WHERE id=v_offer.order_id FOR UPDATE;
  IF NOT FOUND OR v_order.assigned_partner_id IS NOT NULL OR v_order.payment_method<>'cod'
    OR v_order.order_status<>'packed' OR v_order.customer_confirmation_status<>'confirmed' THEN
    RAISE EXCEPTION 'Order is no longer eligible' USING errcode='22023';
  END IF;
  IF p_response='accepted' THEN
    UPDATE public.orders SET assigned_partner_id=auth.uid(), delivery_method='delivery_partner'
      WHERE id=v_order.id;
    UPDATE public.partner_order_offers SET response='withdrawn',responded_at=now()
      WHERE order_id=v_offer.order_id AND id<>p_offer_id AND response='offered';
  END IF;
  UPDATE public.partner_order_offers SET response=p_response,responded_at=now() WHERE id=p_offer_id;
  INSERT INTO public.delivery_events(order_id,actor_id,event_type,note)
    VALUES(v_offer.order_id,auth.uid(),'partner_offer_'||p_response,'Partner responded to delivery offer');
END;
$function$;

REVOKE ALL ON FUNCTION public.auto_offer_delivery_partners_for_order() FROM PUBLIC, anon, authenticated;
REVOKE ALL ON FUNCTION public.auto_offer_packed_orders_to_online_partner() FROM PUBLIC, anon, authenticated;
