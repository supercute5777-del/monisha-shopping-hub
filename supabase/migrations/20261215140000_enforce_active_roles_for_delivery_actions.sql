CREATE OR REPLACE FUNCTION public.delivery_partner_mark_out_for_delivery(p_order_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_order public.orders%ROWTYPE;
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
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

  SELECT * INTO v_order
  FROM public.orders
  WHERE id = p_order_id AND assigned_partner_id = auth.uid()
  FOR UPDATE;

  IF NOT FOUND OR v_order.order_status <> 'picked_up' THEN
    RAISE EXCEPTION 'Order must be picked up first' USING ERRCODE='22023';
  END IF;

  UPDATE public.orders
  SET order_status = 'out_for_delivery', updated_at = now()
  WHERE id = p_order_id;

  INSERT INTO public.delivery_events(order_id,actor_id,event_type,note)
  VALUES(p_order_id,auth.uid(),'out_for_delivery','Delivery partner started delivery');
END;
$function$;

CREATE OR REPLACE FUNCTION public.delivery_partner_record_location(
  p_order_id uuid,
  p_latitude double precision,
  p_longitude double precision
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_status text;
BEGIN
  IF auth.uid() IS NULL OR NOT EXISTS (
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

  IF p_latitude IS NULL OR p_longitude IS NULL
     OR p_latitude NOT BETWEEN -90 AND 90
     OR p_longitude NOT BETWEEN -180 AND 180 THEN
    RAISE EXCEPTION 'Invalid GPS coordinates' USING ERRCODE='22023';
  END IF;

  SELECT order_status INTO v_status
  FROM public.orders
  WHERE id = p_order_id AND assigned_partner_id = auth.uid();

  IF v_status IS DISTINCT FROM 'out_for_delivery' THEN
    RAISE EXCEPTION 'GPS can be shared only for your active delivery' USING ERRCODE='42501';
  END IF;

  INSERT INTO public.delivery_location_updates(order_id,partner_id,latitude,longitude)
  VALUES(p_order_id,auth.uid(),p_latitude,p_longitude);
END;
$function$;

CREATE OR REPLACE FUNCTION public.customer_issue_delivery_otp(p_order_id uuid)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%ROWTYPE;
  v_otp text;
BEGIN
  IF v_uid IS NULL OR NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = v_uid
      AND p.app_role = 'customer'
      AND p.account_status = 'active'
  ) THEN
    RAISE EXCEPTION 'Active customer sign-in required' USING ERRCODE='42501';
  END IF;

  SELECT * INTO v_order
  FROM public.orders
  WHERE id = p_order_id AND customer_id = v_uid
  FOR UPDATE;

  IF NOT FOUND
     OR v_order.payment_method <> 'cod'
     OR v_order.customer_confirmation_status IS DISTINCT FROM 'confirmed'
     OR v_order.order_status NOT IN ('accepted','packed','picked_up','out_for_delivery') THEN
    RAISE EXCEPTION 'OTP is available only for your confirmed active COD order' USING ERRCODE='42501';
  END IF;

  v_otp := lpad(
    (((('x' || encode(gen_random_bytes(4),'hex'))::bit(32))::bigint % 1000000)::text),
    6,'0'
  );

  UPDATE public.orders
  SET delivery_otp_hash = crypt(v_otp,gen_salt('bf')),
      updated_at = now()
  WHERE id = p_order_id;

  INSERT INTO public.delivery_events(order_id,actor_id,event_type,note)
  VALUES(p_order_id,v_uid,'customer_otp_issued','Customer requested a delivery verification code');

  RETURN jsonb_build_object('success',true,'order_id',p_order_id,'delivery_otp',v_otp);
END;
$function$;

REVOKE ALL ON FUNCTION public.delivery_partner_mark_out_for_delivery(uuid) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.delivery_partner_record_location(uuid,double precision,double precision) FROM PUBLIC, anon;
REVOKE ALL ON FUNCTION public.customer_issue_delivery_otp(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_partner_mark_out_for_delivery(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_partner_record_location(uuid,double precision,double precision) TO authenticated;
GRANT EXECUTE ON FUNCTION public.customer_issue_delivery_otp(uuid) TO authenticated;