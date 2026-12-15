CREATE OR REPLACE FUNCTION public.partner_set_availability(p_availability text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Login required' USING ERRCODE='42501';
  END IF;

  IF p_availability NOT IN ('online','offline') THEN
    RAISE EXCEPTION 'Invalid availability' USING ERRCODE='22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1
    FROM public.profiles p
    JOIN public.delivery_partner_profiles d ON d.user_id = p.id
    WHERE p.id = auth.uid()
      AND p.app_role = 'delivery_partner'
      AND p.account_status = 'active'
      AND d.approved = true
      AND d.identity_verification_status = 'verified'
  ) THEN
    RAISE EXCEPTION 'Verified active delivery partner required' USING ERRCODE='42501';
  END IF;

  UPDATE public.delivery_partner_profiles
  SET availability = p_availability
  WHERE user_id = auth.uid()
    AND approved = true
    AND identity_verification_status = 'verified';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Partner approval is pending' USING ERRCODE='42501';
  END IF;

  IF p_availability = 'online' THEN
    INSERT INTO public.partner_order_offers(order_id, partner_id, offered_fee, response)
    SELECT o.id, auth.uid(), o.delivery_fee, 'offered'
    FROM public.orders o
    WHERE o.payment_method = 'cod'
      AND o.order_status = 'packed'
      AND o.customer_confirmation_status = 'confirmed'
      AND o.assigned_partner_id IS NULL
      AND o.delivery_fee IS NOT NULL
      AND o.delivery_fee >= 0
    ON CONFLICT (order_id, partner_id) DO NOTHING;
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION public.partner_set_availability(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.partner_set_availability(text) FROM anon;
GRANT EXECUTE ON FUNCTION public.partner_set_availability(text) TO authenticated;
