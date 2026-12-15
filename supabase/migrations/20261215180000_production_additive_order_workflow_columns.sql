-- Additive production compatibility upgrade; preserves all existing order, payout and ledger rows.
ALTER TABLE public.orders
  ADD COLUMN IF NOT EXISTS customer_name_snapshot text,
  ADD COLUMN IF NOT EXISTS customer_phone_snapshot text,
  ADD COLUMN IF NOT EXISTS delivery_landmark text,
  ADD COLUMN IF NOT EXISTS shop_availability_decision text,
  ADD COLUMN IF NOT EXISTS shop_decided_at timestamptz,
  ADD COLUMN IF NOT EXISTS admin_order_decision text,
  ADD COLUMN IF NOT EXISTS admin_decided_at timestamptz,
  ADD COLUMN IF NOT EXISTS customer_confirmed_at timestamptz,
  ADD COLUMN IF NOT EXISTS delivery_fee_set_by uuid,
  ADD COLUMN IF NOT EXISTS delivery_fee_set_at timestamptz,
  ADD COLUMN IF NOT EXISTS customer_confirmation_status text NOT NULL DEFAULT 'pending',
  ADD COLUMN IF NOT EXISTS delivery_method text NOT NULL DEFAULT 'delivery_partner';

ALTER TABLE public.order_items
  ADD COLUMN IF NOT EXISTS unit_cost_snapshot numeric;

ALTER TABLE public.delivery_partner_profiles
  ADD COLUMN IF NOT EXISTS preferred_delivery_area text;

ALTER TABLE public.partner_payouts
  ADD COLUMN IF NOT EXISTS payment_method text NOT NULL DEFAULT 'bank_transfer';

CREATE INDEX IF NOT EXISTS idx_orders_customer_confirmation_status
  ON public.orders (customer_confirmation_status);
CREATE INDEX IF NOT EXISTS idx_orders_shop_availability_decision
  ON public.orders (shop_availability_decision);
