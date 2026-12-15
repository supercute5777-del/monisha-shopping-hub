-- Production OTP attempt counters. RLS is enabled with no client policies; trusted server functions only.
BEGIN;
CREATE TABLE IF NOT EXISTS public.delivery_otp_attempts (
  order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
  partner_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  failed_attempts integer NOT NULL DEFAULT 0 CHECK(failed_attempts >= 0),
  locked_until timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY(order_id,partner_id)
);
ALTER TABLE public.delivery_otp_attempts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.delivery_otp_attempts FROM PUBLIC,anon,authenticated;
GRANT ALL ON public.delivery_otp_attempts TO service_role;

CREATE TABLE IF NOT EXISTS public.shop_delivery_otp_attempts (
  order_id uuid PRIMARY KEY REFERENCES public.orders(id) ON DELETE CASCADE,
  failed_attempts integer NOT NULL DEFAULT 0 CHECK(failed_attempts >= 0 AND failed_attempts <= 5),
  locked_until timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now()
);
ALTER TABLE public.shop_delivery_otp_attempts ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.shop_delivery_otp_attempts FROM PUBLIC,anon,authenticated;
GRANT ALL ON public.shop_delivery_otp_attempts TO service_role;
COMMIT;