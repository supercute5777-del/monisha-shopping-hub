CREATE OR REPLACE FUNCTION public.admin_create_delivery_offer(p_order_id uuid, p_partner_id uuid, p_offered_fee numeric)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'Admin access required' using errcode='42501';
  end if;
  raise exception 'New orders use shop self-delivery; partner offers are disabled.' using errcode='22023';
end;
$function$
;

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
$function$
;

CREATE OR REPLACE FUNCTION public.delivery_partner_complete_with_otp(p_order_id uuid, p_otp text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
                                                                                                                                                                                                                                                                                                                                                                           DECLARE
                                                                                                                                                                                                                                                                                                                                                                               v_uid uuid := auth.uid();
                                                                                                                                                                                                                                                                                                                                                                                   v_order public.orders%ROWTYPE;
                                                                                                                                                                                                                                                                                                                                                                                       v_failed_attempts integer;
                                                                                                                                                                                                                                                                                                                                                                                           v_locked_until timestamptz;
                                                                                                                                                                                                                                                                                                                                                                                               v_payout_id uuid;
                                                                                                                                                                                                                                                                                                                                                                                               BEGIN
                                                                                                                                                                                                                                                                                                                                                                                                   IF v_uid IS NULL THEN
                                                                                                                                                                                                                                                                                                                                                                                                           RAISE EXCEPTION 'Sign-in required' USING ERRCODE = '42501';
                                                                                                                                                                                                                                                                                                                                                                                                               END IF;

                                                                                                                                                                                                                                                                                                                                                                                                                   IF p_otp IS NULL OR p_otp !~ '^[0-9]{6}$' THEN
                                                                                                                                                                                                                                                                                                                                                                                                                           RETURN jsonb_build_object(
                                                                                                                                                                                                                                                                                                                                                                                                                                       'success', false,
                                                                                                                                                                                                                                                                                                                                                                                                                                                   'locked', false,
                                                                                                                                                                                                                                                                                                                                                                                                                                                               'attempts_remaining', NULL,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                           'message', 'Enter a valid six-digit OTP.'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   );
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       END IF;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           IF NOT EXISTS (
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   SELECT 1
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           FROM public.delivery_partner_profiles d
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   JOIN public.profiles p ON p.id = d.user_id
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           WHERE d.user_id = v_uid
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     AND d.approved = true
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               AND d.identity_verification_status = 'verified'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         AND p.app_role = 'delivery_partner'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   AND p.account_status = 'active'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       ) THEN
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               RAISE EXCEPTION 'Verified delivery partner required' USING ERRCODE = '42501';
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   END IF;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       SELECT *
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           INTO v_order
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               FROM public.orders
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   WHERE id = p_order_id
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         AND assigned_partner_id = v_uid
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             FOR UPDATE;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 IF NOT FOUND
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        OR v_order.payment_method <> 'cod'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               OR v_order.order_status <> 'out_for_delivery'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      OR v_order.delivery_otp_hash IS NULL THEN
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              RAISE EXCEPTION 'Order is not eligible for OTP completion' USING ERRCODE = '42501';
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  END IF;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      INSERT INTO public.delivery_otp_attempts (order_id, partner_id)
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          VALUES (p_order_id, v_uid)
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              ON CONFLICT (order_id, partner_id) DO NOTHING;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  SELECT failed_attempts, locked_until
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      INTO v_failed_attempts, v_locked_until
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          FROM public.delivery_otp_attempts
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              WHERE order_id = p_order_id
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    AND partner_id = v_uid
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        FOR UPDATE;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            IF v_locked_until IS NOT NULL AND v_locked_until > now() THEN
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    RETURN jsonb_build_object(
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                'success', false,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            'locked', true,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        'locked_until', v_locked_until,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    'attempts_remaining', 0,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                'message', 'Too many incorrect OTP attempts. Try again after the lock expires.'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        );
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            END IF;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                IF v_locked_until IS NOT NULL AND v_locked_until <= now() THEN
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        UPDATE public.delivery_otp_attempts
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                SET failed_attempts = 0,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            locked_until = NULL,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        updated_at = now()
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                WHERE order_id = p_order_id
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          AND partner_id = v_uid;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  v_failed_attempts := 0;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      END IF;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          IF crypt(p_otp, v_order.delivery_otp_hash)
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 IS DISTINCT FROM v_order.delivery_otp_hash THEN
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         v_failed_attempts := coalesce(v_failed_attempts, 0) + 1;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 UPDATE public.delivery_otp_attempts
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         SET failed_attempts = v_failed_attempts,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     locked_until = CASE
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     WHEN v_failed_attempts >= 5 THEN now() + interval '15 minutes'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     ELSE NULL
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 END,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             updated_at = now()
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     WHERE order_id = p_order_id
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               AND partner_id = v_uid;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       RETURN jsonb_build_object(
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   'success', false,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               'locked', v_failed_attempts >= 5,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           'attempts_remaining', greatest(0, 5 - v_failed_attempts),
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       'message', CASE
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       WHEN v_failed_attempts >= 5
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           THEN 'Too many incorrect OTP attempts. Delivery verification is locked for 15 minutes.'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           ELSE 'Incorrect OTP. Please try again.'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       END
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               );
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   END IF;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       UPDATE public.orders
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           SET order_status = 'delivered',
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   delivery_otp_hash = NULL,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           updated_at = now()
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               WHERE id = p_order_id;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   INSERT INTO public.partner_payouts (partner_id, order_id, amount, payout_status)
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       VALUES (v_uid, p_order_id, coalesce(v_order.delivery_fee, 0), 'pending')
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           ON CONFLICT (order_id) WHERE order_id IS NOT NULL DO NOTHING
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               RETURNING id INTO v_payout_id;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   INSERT INTO public.delivery_events (order_id, actor_id, event_type, note)
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       VALUES (p_order_id, v_uid, 'delivered', 'Customer OTP verified; delivery completed');

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                           UPDATE public.delivery_otp_attempts
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               SET failed_attempts = 0,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                       locked_until = NULL,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                               updated_at = now()
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                   WHERE order_id = p_order_id
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                         AND partner_id = v_uid;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             RETURN jsonb_build_object(
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     'success', true,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             'order_id', p_order_id,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                     'status', 'delivered',
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                             'payout_created', v_payout_id IS NOT NULL
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 );
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 END
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                 $function$
;

CREATE OR REPLACE FUNCTION public.delivery_partner_get_dashboard()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_uid uuid:=auth.uid(); v_profile jsonb; v_offers jsonb; v_payouts jsonb; v_assigned jsonb;
begin
 if v_uid is null then raise exception 'Sign In required' using errcode='42501'; end if;
 if not exists(select 1 from public.profiles p where p.id=v_uid and p.app_role='delivery_partner' and p.account_status='active') then raise exception 'Active Delivery Partner account required' using errcode='42501'; end if;
 select to_jsonb(d) into v_profile from public.delivery_partner_profiles d where d.user_id=v_uid;
 select coalesce(jsonb_agg(jsonb_build_object(
  'id',o.id,'offer_id',o.id,'order_id',o.order_id,'offered_fee',o.offered_fee,'response',o.response,
  'offered_at',o.offered_at,'responded_at',o.responded_at,
  'items',coalesce((select jsonb_agg(jsonb_build_object('name',i.product_name_snapshot,'quantity',i.quantity) order by i.id) from public.order_items i where i.order_id=o.order_id),'[]'::jsonb)
 ) order by o.offered_at desc),'[]'::jsonb) into v_offers
 from public.partner_order_offers o where o.partner_id=v_uid and o.response='offered';
 select coalesce(jsonb_agg(jsonb_build_object(
  'id',p.id,'order_id',p.order_id,'amount',p.amount,'status',p.payout_status,'payout_status',p.payout_status,
  'payment_reference',p.payment_reference,'paid_at',p.paid_at,'created_at',p.created_at
 ) order by p.created_at desc),'[]'::jsonb) into v_payouts
 from public.partner_payouts p where p.partner_id=v_uid;
 select coalesce(jsonb_agg(jsonb_build_object(
  'order_id',o.id,'order_status',o.order_status,'delivery_address',o.delivery_address,
  'delivery_latitude',o.delivery_latitude,'delivery_longitude',o.delivery_longitude,
  'delivery_fee',o.delivery_fee,'customer_name',o.customer_name_snapshot,'customer_phone',o.customer_phone_snapshot,
  'items',coalesce((select jsonb_agg(jsonb_build_object('name',i.product_name_snapshot,'quantity',i.quantity) order by i.id) from public.order_items i where i.order_id=o.id),'[]'::jsonb)
 ) order by o.updated_at desc),'[]'::jsonb) into v_assigned
 from public.orders o where o.assigned_partner_id=v_uid and o.order_status in ('accepted','packed','picked_up','out_for_delivery');
 return jsonb_build_object('profile',v_profile,'offers',v_offers,'payouts',v_payouts,'assigned',v_assigned);
end $function$
;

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
$function$
;

CREATE OR REPLACE FUNCTION public.delivery_partner_record_location(p_order_id uuid, p_latitude double precision, p_longitude double precision)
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
$function$
;

CREATE OR REPLACE FUNCTION public.delivery_partner_start_pickup(p_order_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_order public.orders%rowtype;
begin
 if auth.uid() is null then raise exception 'Sign In required' using errcode='42501'; end if;
 if not exists(select 1 from public.profiles p join public.delivery_partner_profiles d on d.user_id=p.id where p.id=auth.uid() and p.app_role='delivery_partner' and p.account_status='active' and d.approved=true and d.identity_verification_status='verified') then raise exception 'Verified delivery partner required' using errcode='42501'; end if;
 select * into v_order from public.orders where id=p_order_id and assigned_partner_id=auth.uid() for update;
 if not found or v_order.order_status<>'packed' then raise exception 'Only assigned packed orders can be picked up' using errcode='22023'; end if;
 update public.orders set order_status='picked_up',updated_at=now() where id=p_order_id;
 insert into public.delivery_events(order_id,actor_id,event_type,note) values(p_order_id,auth.uid(),'picked_up','Delivery partner confirmed pickup');
end $function$
;

CREATE OR REPLACE FUNCTION public.delivery_partner_submit_application(p_full_name text, p_vehicle_type text, p_vehicle_registration text, p_preferred_delivery_area text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_role text; v_status text; v_existing boolean;
begin
 if auth.uid() is null then raise exception 'প্রথমে Sign In করুন।' using errcode='42501'; end if;
 if nullif(btrim(p_full_name),'') is null or length(btrim(p_full_name))>100 then raise exception 'আপনার পুরো নাম লিখুন।' using errcode='22023'; end if;
 if p_vehicle_type not in ('মোটরবাইক','সাইকেল','টোটো','মেশিনভ্যান','ভ্যান','অন্যান্য') then raise exception 'যানবাহনের ধরন নির্বাচন করুন।' using errcode='22023'; end if;
 if length(btrim(coalesce(p_vehicle_registration,'')))>30 then raise exception 'রেজিস্ট্রেশন নম্বর ৩০ অক্ষরের মধ্যে লিখুন।' using errcode='22023'; end if;
 if nullif(btrim(p_preferred_delivery_area),'') is null or length(btrim(p_preferred_delivery_area))>200 then raise exception 'আপনার পছন্দের ডেলিভারি এলাকা লিখুন।' using errcode='22023'; end if;
 select app_role,account_status into v_role,v_status from public.profiles where id=auth.uid() for update;
 if not found or v_status is distinct from 'active' then raise exception 'সক্রিয় অ্যাকাউন্ট প্রয়োজন।' using errcode='42501'; end if;
 if v_role not in ('customer','delivery_partner') then raise exception 'এই Role থেকে Delivery Partner আবেদন করা যাবে না।' using errcode='42501'; end if;
 select exists(select 1 from public.delivery_partner_profiles where user_id=auth.uid()) into v_existing;
 if v_existing then raise exception 'আপনার Delivery Partner আবেদন আগে থেকেই রয়েছে।' using errcode='23505'; end if;
 update public.profiles set full_name=btrim(p_full_name),updated_at=now() where id=auth.uid();
 insert into public.delivery_partner_profiles(user_id,vehicle_type,vehicle_registration,preferred_delivery_area,identity_verification_status,availability,approved)
 values(auth.uid(),p_vehicle_type,nullif(btrim(coalesce(p_vehicle_registration,'')),''),btrim(p_preferred_delivery_area),'pending','offline',false);
 update public.profiles set app_role='delivery_partner',updated_at=now() where id=auth.uid();
end $function$
;

CREATE OR REPLACE FUNCTION public.manager_get_28_day_sales()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_shop_id uuid;
  v_today date := (now() at time zone 'Asia/Kolkata')::date;
  v_start date;
  v_result jsonb;
begin
  if auth.uid() is null then
    raise exception 'Authentication required' using errcode='42501';
  end if;

  select s.id into v_shop_id
  from public.shops s
  join public.profiles p on p.id = s.owner_id
  where s.owner_id = auth.uid()
    and s.approval_status = 'approved'
    and p.app_role = 'shop_manager'
    and p.account_status = 'active'
  order by s.created_at desc
  limit 1;

  if v_shop_id is null then
    raise exception 'Approved active shop manager access required' using errcode='42501';
  end if;

  v_start := v_today - 27;

  with days as (
    select generate_series(v_start, v_today, interval '1 day')::date as day
  ),
  daily as (
    select (o.created_at at time zone 'Asia/Kolkata')::date as day,
           coalesce(sum(o.subtotal),0)::numeric(12,2) as sales,
           count(*)::integer as order_count
    from public.orders o
    where o.shop_id = v_shop_id
      and o.order_status = 'delivered'
      and o.payment_status = 'paid'
      and o.created_at >= (v_start::timestamp at time zone 'Asia/Kolkata')
      and o.created_at < ((v_today + 1)::timestamp at time zone 'Asia/Kolkata')
    group by 1
  )
  select jsonb_build_object(
    'start_date', v_start,
    'end_date', v_today,
    'total_sales', coalesce(sum(d.sales),0)::numeric(12,2),
    'order_count', coalesce(sum(d.order_count),0)::integer,
    'daily', coalesce(jsonb_agg(jsonb_build_object(
      'date', days.day,
      'sales', coalesce(d.sales,0),
      'order_count', coalesce(d.order_count,0)
    ) order by days.day), '[]'::jsonb)
  )
  into v_result
  from days
  left join daily d on d.day = days.day;

  return v_result;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.manager_update_product(p_product_id uuid, p_name text, p_description text, p_category text, p_cost_price numeric, p_selling_price numeric, p_stock_quantity integer, p_image_urls text[] DEFAULT NULL::text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_uid uuid := auth.uid();
  v_product public.products%rowtype;
begin
  if v_uid is null then raise exception 'Sign in required'; end if;
  if not exists (
    select 1 from public.profiles p
    where p.id = v_uid and p.app_role = 'shop_manager' and p.account_status = 'active'
  ) then raise exception 'Active Shop Manager account required'; end if;
  if p_product_id is null or length(trim(coalesce(p_name,''))) = 0 or length(trim(p_name)) > 160 then
    raise exception 'Valid product name is required';
  end if;
  if p_cost_price is null or p_cost_price <= 0 or p_selling_price is null or p_selling_price <= 0
     or p_stock_quantity is null or p_stock_quantity < 0 then
    raise exception 'Valid price and stock values are required';
  end if;
  if length(coalesce(p_description,'')) > 2000 or length(coalesce(p_category,'')) > 120 then
    raise exception 'Product description or category is too long';
  end if;

  update public.products pr
  set name = trim(p_name),
      description = nullif(trim(coalesce(p_description,'')), ''),
      category = nullif(trim(coalesce(p_category,'')), ''),
      cost_price = p_cost_price,
      selling_price = p_selling_price,
      stock_quantity = p_stock_quantity,
      image_urls = coalesce(p_image_urls, pr.image_urls),
      approval_status = 'pending',
      admin_note = null,
      updated_at = now()
  where pr.id = p_product_id
    and exists (
      select 1 from public.shops s
      where s.id = pr.shop_id and s.owner_id = v_uid and s.approval_status = 'approved'
    )
  returning * into v_product;

  if not found then raise exception 'Product not found or this shop is not yours'; end if;
  return jsonb_build_object('success', true, 'product_id', v_product.id, 'approval_status', v_product.approval_status);
end;
$function$
;

CREATE OR REPLACE FUNCTION public.msh_manager_update_product(p_product_id uuid, p_stock_quantity integer, p_edit_details boolean DEFAULT false, p_name text DEFAULT NULL::text, p_category text DEFAULT NULL::text, p_description text DEFAULT NULL::text, p_cost_price numeric DEFAULT NULL::numeric, p_selling_price numeric DEFAULT NULL::numeric)
 RETURNS SETOF products
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_shop_id uuid;
  v_status text;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if public.current_app_role() <> 'shop_manager' then
    raise exception 'Active shop manager access required';
  end if;
  if p_stock_quantity is null or p_stock_quantity < 0 then
    raise exception 'Stock quantity must be zero or greater';
  end if;
  select p.shop_id, p.approval_status into v_shop_id, v_status
  from public.products p
  join public.shops s on s.id = p.shop_id
  where p.id = p_product_id and s.owner_id = auth.uid()
    and s.approval_status = 'approved'
  for update of p;
  if v_shop_id is null then
    raise exception 'Product not found in your approved shop';
  end if;
  if v_status = 'approved' then
    if coalesce(p_edit_details, false) then
      raise exception 'Approved product details can only be changed by Admin review';
    end if;
    return query
      update public.products p
      set stock_quantity = p_stock_quantity, updated_at = now()
      where p.id = p_product_id and p.shop_id = v_shop_id
      returning p.*;
  elsif v_status = 'pending' then
    if not coalesce(p_edit_details, false) then
      raise exception 'Pending product details must be submitted together';
    end if;
    if nullif(btrim(p_name), '') is null
       or nullif(btrim(p_category), '') is null
       or p_cost_price is null or p_cost_price <= 0
       or p_selling_price is null or p_selling_price <= 0 then
      raise exception 'Invalid product details';
    end if;
    return query
      update public.products p
      set name = btrim(p_name), category = btrim(p_category),
          description = nullif(btrim(coalesce(p_description, '')), ''),
          cost_price = p_cost_price, selling_price = p_selling_price,
          stock_quantity = p_stock_quantity, updated_at = now()
      where p.id = p_product_id and p.shop_id = v_shop_id
        and p.approval_status = 'pending'
      returning p.*;
  else
    raise exception 'Only pending or approved products can be edited';
  end if;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.partner_get_cod_ledger()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE v_uid uuid:=auth.uid(); v_rows jsonb;
BEGIN
 IF v_uid IS NULL OR NOT EXISTS(SELECT 1 FROM public.profiles WHERE id=v_uid AND app_role='delivery_partner' AND account_status='active') THEN RAISE EXCEPTION 'Active delivery partner required' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',l.id,'order_id',l.order_id,'amount_due',l.amount_due,'amount_collected',l.amount_collected,'amount_remitted',l.amount_remitted,'verification_status',l.verification_status,'collected_at',l.collected_at,'remitted_at',l.remitted_at,'delivery_address',o.delivery_address) ORDER BY l.created_at DESC),'[]'::jsonb)
 INTO v_rows FROM public.cod_ledger l JOIN public.orders o ON o.id=l.order_id WHERE l.partner_id=v_uid;
 RETURN v_rows;
END $function$
;

CREATE OR REPLACE FUNCTION public.partner_respond_to_offer(p_offer_id uuid, p_response text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
  v_offer public.partner_order_offers%rowtype;
  v_order public.orders%rowtype;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Login required' USING errcode='42501';
  END IF;
  IF p_response NOT IN ('accepted','declined') THEN
    RAISE EXCEPTION 'Invalid response' USING errcode='22023';
  END IF;
  IF NOT EXISTS (
    SELECT 1
    FROM public.profiles p
    JOIN public.delivery_partner_profiles d ON d.user_id=p.id
    WHERE p.id=auth.uid()
      AND p.app_role='delivery_partner'
      AND p.account_status='active'
      AND d.approved=true
      AND d.identity_verification_status='verified'
      AND d.availability='online'
  ) THEN
    RAISE EXCEPTION 'Verified delivery partner required' USING errcode='42501';
  END IF;

  SELECT * INTO v_offer
  FROM public.partner_order_offers
  WHERE id=p_offer_id AND partner_id=auth.uid()
  FOR UPDATE;

  IF NOT FOUND OR v_offer.response<>'offered' THEN
    RAISE EXCEPTION 'Offer is no longer available' USING errcode='P0002';
  END IF;

  SELECT * INTO v_order
  FROM public.orders
  WHERE id=v_offer.order_id
  FOR UPDATE;

  IF NOT FOUND OR v_order.assigned_partner_id IS NOT NULL
     OR v_order.payment_method<>'cod'
     OR v_order.order_status<>'packed'
     OR v_order.customer_confirmation_status<>'confirmed' THEN
    RAISE EXCEPTION 'Order is no longer eligible' USING errcode='22023';
  END IF;

  IF p_response='accepted' THEN
    UPDATE public.orders
    SET assigned_partner_id=auth.uid(),
        delivery_method='delivery_partner'
    WHERE id=v_order.id;

    UPDATE public.partner_order_offers
    SET response='withdrawn', responded_at=now()
    WHERE order_id=v_offer.order_id
      AND id<>p_offer_id
      AND response='offered';
  END IF;

  UPDATE public.partner_order_offers
  SET response=p_response, responded_at=now()
  WHERE id=p_offer_id;

  INSERT INTO public.delivery_events(order_id,actor_id,event_type,note)
  VALUES(v_offer.order_id,auth.uid(),'partner_offer_'||p_response,'Partner responded to delivery offer');
END;
$function$
;

CREATE OR REPLACE FUNCTION public.partner_set_availability(p_availability text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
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
$function$
;

CREATE OR REPLACE FUNCTION public.shop_complete_order_with_otp(p_order_id uuid, p_otp text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'pg_temp'
AS $function$
declare
  v_actor uuid:=auth.uid();
  v_order public.orders%rowtype;
  v_attempts integer;
  v_locked_until timestamptz;
begin
  if v_actor is null or not exists (
    select 1 from public.profiles p
    where p.id=v_actor and p.app_role='shop_manager' and p.account_status='active'
  ) then
    raise exception 'Active shop manager required' using errcode='42501';
  end if;
  if p_otp is null or p_otp !~ '^[0-9]{6}$' then
    return jsonb_build_object('success',false,'message','সঠিক ৬ সংখ্যার OTP দিন।');
  end if;

  select * into v_order from public.orders where id=p_order_id for update;
  if not found or not exists (
    select 1 from public.shops s
    where s.id=v_order.shop_id and s.owner_id=v_actor and s.approval_status='approved'
  ) then
    raise exception 'Order not found for this approved shop' using errcode='42501';
  end if;
  if v_order.delivery_method <> 'shop_self_delivery'
     or v_order.order_status <> 'packed'
     or v_order.customer_confirmation_status not in ('confirmed','not_required') then
    raise exception 'শুধু Packed Shop Self-Delivery অর্ডার সম্পন্ন করা যাবে।' using errcode='22023';
  end if;

  insert into public.shop_delivery_otp_attempts(order_id)
  values(p_order_id) on conflict(order_id) do nothing;
  select failed_attempts,locked_until into v_attempts,v_locked_until
  from public.shop_delivery_otp_attempts where order_id=p_order_id for update;

  if v_locked_until is not null and v_locked_until > now() then
    return jsonb_build_object('success',false,'locked',true,'message','নিরাপত্তার জন্য OTP যাচাই সাময়িকভাবে বন্ধ আছে।');
  end if;

  if v_order.delivery_otp_hash is null or crypt(p_otp,v_order.delivery_otp_hash) <> v_order.delivery_otp_hash then
    update public.shop_delivery_otp_attempts
    set failed_attempts=case when locked_until is not null and locked_until<=now() then 1 else failed_attempts+1 end,
        locked_until=case when (case when locked_until is not null and locked_until<=now() then 1 else failed_attempts+1 end)>=5
          then now()+interval '15 minutes' else null end,
        updated_at=now()
    where order_id=p_order_id;
    return jsonb_build_object('success',false,'message','OTP সঠিক নয়।');
  end if;

  update public.orders
  set order_status='delivered',delivery_otp_hash=null,updated_at=now()
  where id=p_order_id;

  insert into public.delivery_events(order_id,actor_id,event_type,note)
  values(p_order_id,v_actor,'delivered','Shop manager completed shop self-delivery after customer OTP verification');

  delete from public.shop_delivery_otp_attempts where order_id=p_order_id;
  return jsonb_build_object('success',true,'order_id',p_order_id,'status','delivered');
end;
$function$
;

CREATE OR REPLACE FUNCTION public.shop_mark_order_packed(p_order_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  v_actor uuid := auth.uid();
  v_shop uuid;
  v_status text;
  v_method text;
  v_confirmation text;
  v_shop_decision text;
  v_admin_decision text;
begin
  if v_actor is null or not exists (
    select 1 from public.profiles p
    where p.id=v_actor and p.app_role='shop_manager' and p.account_status='active'
  ) then
    raise exception 'Active shop manager required' using errcode='42501';
  end if;

  select o.shop_id,o.order_status,o.delivery_method,
         o.customer_confirmation_status,o.shop_availability_decision,o.admin_order_decision
    into v_shop,v_status,v_method,v_confirmation,v_shop_decision,v_admin_decision
  from public.orders o where o.id=p_order_id for update;

  if not found or not exists (
    select 1 from public.shops s
    where s.id=v_shop and s.owner_id=v_actor and s.approval_status='approved'
  ) then
    raise exception 'Order not found for this approved shop' using errcode='42501';
  end if;

  if v_status <> 'accepted' then
    raise exception 'Only confirmed orders can be marked packed' using errcode='22023';
  end if;

  if v_confirmation not in ('confirmed','not_required')
     or v_shop_decision <> 'available'
     or (v_admin_decision is distinct from 'confirm') then
    raise exception 'Customer, shop and Admin confirmation must be complete before packing' using errcode='22023';
  end if;

  update public.orders
  set order_status='packed',
      delivery_method='delivery_partner',
      assigned_partner_id=null,
      updated_at=now()
  where id=p_order_id;

  insert into public.delivery_events(order_id,actor_id,event_type,note)
  values(p_order_id,v_actor,'packed','Shop packed order; delivery partner required');

  return jsonb_build_object('success',true,'order_id',p_order_id,'status','packed',
    'delivery_method','delivery_partner','partner_offers_created',null);
end;
$function$
;

REVOKE ALL ON FUNCTION public.admin_create_delivery_offer(p_order_id uuid, p_partner_id uuid, p_offered_fee numeric) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.admin_create_delivery_offer(p_order_id uuid, p_partner_id uuid, p_offered_fee numeric) FROM authenticated;

REVOKE ALL ON FUNCTION public.customer_issue_delivery_otp(p_order_id uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.customer_issue_delivery_otp(p_order_id uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.delivery_partner_complete_with_otp(p_order_id uuid, p_otp text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_partner_complete_with_otp(p_order_id uuid, p_otp text) TO authenticated;

REVOKE ALL ON FUNCTION public.delivery_partner_get_dashboard() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_partner_get_dashboard() TO authenticated;

REVOKE ALL ON FUNCTION public.delivery_partner_mark_out_for_delivery(p_order_id uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_partner_mark_out_for_delivery(p_order_id uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.delivery_partner_record_location(p_order_id uuid, p_latitude double precision, p_longitude double precision) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_partner_record_location(p_order_id uuid, p_latitude double precision, p_longitude double precision) TO authenticated;

REVOKE ALL ON FUNCTION public.delivery_partner_start_pickup(p_order_id uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_partner_start_pickup(p_order_id uuid) TO authenticated;

REVOKE ALL ON FUNCTION public.delivery_partner_submit_application(p_full_name text, p_vehicle_type text, p_vehicle_registration text, p_preferred_delivery_area text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.delivery_partner_submit_application(p_full_name text, p_vehicle_type text, p_vehicle_registration text, p_preferred_delivery_area text) TO authenticated;

REVOKE ALL ON FUNCTION public.manager_get_28_day_sales() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.manager_get_28_day_sales() TO authenticated;

REVOKE ALL ON FUNCTION public.manager_update_product(p_product_id uuid, p_name text, p_description text, p_category text, p_cost_price numeric, p_selling_price numeric, p_stock_quantity integer, p_image_urls text[]) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.manager_update_product(p_product_id uuid, p_name text, p_description text, p_category text, p_cost_price numeric, p_selling_price numeric, p_stock_quantity integer, p_image_urls text[]) TO authenticated;

REVOKE ALL ON FUNCTION public.msh_manager_update_product(p_product_id uuid, p_stock_quantity integer, p_edit_details boolean, p_name text, p_category text, p_description text, p_cost_price numeric, p_selling_price numeric) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.msh_manager_update_product(p_product_id uuid, p_stock_quantity integer, p_edit_details boolean, p_name text, p_category text, p_description text, p_cost_price numeric, p_selling_price numeric) TO authenticated;

REVOKE ALL ON FUNCTION public.partner_get_cod_ledger() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.partner_get_cod_ledger() TO authenticated;

REVOKE ALL ON FUNCTION public.partner_respond_to_offer(p_offer_id uuid, p_response text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.partner_respond_to_offer(p_offer_id uuid, p_response text) TO authenticated;

REVOKE ALL ON FUNCTION public.partner_set_availability(p_availability text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.partner_set_availability(p_availability text) TO authenticated;

REVOKE ALL ON FUNCTION public.shop_complete_order_with_otp(p_order_id uuid, p_otp text) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.shop_complete_order_with_otp(p_order_id uuid, p_otp text) FROM authenticated;

REVOKE ALL ON FUNCTION public.shop_mark_order_packed(p_order_id uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.shop_mark_order_packed(p_order_id uuid) TO authenticated;