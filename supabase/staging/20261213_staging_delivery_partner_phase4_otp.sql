-- MONISHA SHOPPING HUB — STAGING DELIVERY PARTNER PHASE 4 (SECURE COD OTP)
-- Staging only. Apply only after Phase 1, 2, 3 and COD workflow migrations
-- have been reviewed/applied on the Staging project. Never run on Production.
-- Customer requests a fresh 6-digit OTP for their own confirmed COD order.
-- Only the assigned verified partner can complete delivery with that OTP.
-- Completion and pending partner payout are atomic and idempotent.

BEGIN;

-- One partner payout row per completed order (legacy NULL order_id rows remain allowed).
CREATE UNIQUE INDEX IF NOT EXISTS partner_payouts_order_id_unique
  ON public.partner_payouts(order_id) WHERE order_id IS NOT NULL;

CREATE OR REPLACE FUNCTION public.customer_issue_delivery_otp(p_order_id uuid)
RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%ROWTYPE;
  v_otp text;
BEGIN
  IF v_uid IS NULL THEN
    RAISE EXCEPTION 'Customer sign-in required' USING ERRCODE='42501';
  END IF;

  SELECT * INTO v_order
  FROM public.orders
  WHERE id=p_order_id AND customer_id=v_uid
  FOR UPDATE;

  IF NOT FOUND OR v_order.payment_method <> 'cod'
     OR v_order.customer_confirmation_status IS DISTINCT FROM 'confirmed'
     OR v_order.order_status NOT IN ('accepted','packed','picked_up','out_for_delivery') THEN
    RAISE EXCEPTION 'OTP is available only for your confirmed active COD order' USING ERRCODE='42501';
  END IF;

  -- 6 digits from PostgreSQL cryptographic random bytes; never return the hash.
  v_otp := lpad(
    (((('x' || encode(gen_random_bytes(4),'hex'))::bit(32))::bigint % 1000000)::text),
    6,'0'
  );
  UPDATE public.orders
  SET delivery_otp_hash=crypt(v_otp,gen_salt('bf')),
      updated_at=now()
  WHERE id=p_order_id;

  INSERT INTO public.delivery_events(order_id,actor_id,event_type,note)
  VALUES(p_order_id,v_uid,'customer_otp_issued','Customer requested a delivery verification code');

  RETURN jsonb_build_object('success',true,'order_id',p_order_id,'delivery_otp',v_otp);
END
$fn$;

CREATE OR REPLACE FUNCTION public.delivery_partner_complete_with_otp(
  p_order_id uuid,
  p_otp text
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER
SET search_path = ''
AS $fn$
DECLARE
  v_uid uuid := auth.uid();
  v_order public.orders%ROWTYPE;
  v_payout_id uuid;
BEGIN
  IF v_uid IS NULL OR p_otp IS NULL OR p_otp !~ '^[0-9]{6}$' THEN
    RAISE EXCEPTION 'A valid six-digit OTP is required' USING ERRCODE='22023';
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.delivery_partner_profiles d
    JOIN public.profiles p ON p.id=d.user_id
    WHERE d.user_id=v_uid AND d.approved=true
      AND d.identity_verification_status='verified'
      AND p.app_role='delivery_partner' AND p.account_status='active'
  ) THEN
    RAISE EXCEPTION 'Verified delivery partner required' USING ERRCODE='42501';
  END IF;

  SELECT * INTO v_order
  FROM public.orders
  WHERE id=p_order_id AND assigned_partner_id=v_uid
  FOR UPDATE;

  IF NOT FOUND OR v_order.payment_method <> 'cod'
     OR v_order.order_status <> 'out_for_delivery'
     OR v_order.delivery_otp_hash IS NULL
     OR crypt(p_otp,v_order.delivery_otp_hash) IS DISTINCT FROM v_order.delivery_otp_hash THEN
    RAISE EXCEPTION 'OTP invalid or order is not eligible for completion' USING ERRCODE='42501';
  END IF;

  UPDATE public.orders
  SET order_status='delivered',delivery_otp_hash=NULL,updated_at=now()
  WHERE id=p_order_id;

  INSERT INTO public.partner_payouts(partner_id,order_id,amount,payout_status)
  VALUES(v_uid,p_order_id,coalesce(v_order.delivery_fee,0),'pending')
  ON CONFLICT (order_id) WHERE order_id IS NOT NULL DO NOTHING
  RETURNING id INTO v_payout_id;

  INSERT INTO public.delivery_events(order_id,actor_id,event_type,note)
  VALUES(p_order_id,v_uid,'delivered','Customer OTP verified; delivery completed');

  RETURN jsonb_build_object('success',true,'order_id',p_order_id,
    'status','delivered','payout_created',v_payout_id IS NOT NULL);
END
$fn$;

REVOKE ALL ON FUNCTION public.customer_issue_delivery_otp(uuid) FROM PUBLIC,anon,authenticated;
REVOKE ALL ON FUNCTION public.delivery_partner_complete_with_otp(uuid,text) FROM PUBLIC,anon,authenticated;
GRANT EXECUTE ON FUNCTION public.customer_issue_delivery_otp(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.delivery_partner_complete_with_otp(uuid,text) TO authenticated;

COMMIT;
