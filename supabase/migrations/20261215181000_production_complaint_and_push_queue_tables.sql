-- Production: add missing workflow support tables without touching live business records.
BEGIN;

CREATE TABLE IF NOT EXISTS public.complaint_messages (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  complaint_id uuid NOT NULL REFERENCES public.complaints(id) ON DELETE CASCADE,
  sender_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE RESTRICT,
  sender_role text NOT NULL CHECK (sender_role IN ('customer','shop_manager','admin')),
  message text NOT NULL CHECK (length(btrim(message)) BETWEEN 1 AND 3000),
  created_at timestamptz NOT NULL DEFAULT now(),
  image_paths text[] NOT NULL DEFAULT '{}'
);
CREATE INDEX IF NOT EXISTS complaint_messages_complaint_created_idx ON public.complaint_messages(complaint_id,created_at);
ALTER TABLE public.complaint_messages ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.complaint_messages FROM PUBLIC,anon,authenticated;

CREATE TABLE IF NOT EXISTS public.customer_push_tokens (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  customer_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,
  fcm_token text NOT NULL,device_label text,
  created_at timestamptz NOT NULL DEFAULT now(),updated_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE(customer_id,fcm_token)
);
ALTER TABLE public.customer_push_tokens ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.customer_push_tokens FROM PUBLIC,anon;
GRANT SELECT,INSERT,UPDATE,DELETE ON public.customer_push_tokens TO authenticated;
DROP POLICY IF EXISTS customer_push_tokens_active_account_access ON public.customer_push_tokens;
CREATE POLICY customer_push_tokens_active_account_access ON public.customer_push_tokens FOR ALL TO authenticated
USING(customer_id=(SELECT auth.uid()) AND EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=(SELECT auth.uid()) AND p.app_role IN ('customer','delivery_partner','shop_manager','admin') AND p.account_status='active'))
WITH CHECK(customer_id=(SELECT auth.uid()) AND EXISTS(SELECT 1 FROM public.profiles p WHERE p.id=(SELECT auth.uid()) AND p.app_role IN ('customer','delivery_partner','shop_manager','admin') AND p.account_status='active'));

CREATE TABLE IF NOT EXISTS public.order_status_push_events (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
 customer_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,order_status text NOT NULL,title text NOT NULL,body text NOT NULL,
 delivery_status text NOT NULL DEFAULT 'pending' CHECK(delivery_status IN ('pending','sending','sent','failed')),
 attempt_count integer NOT NULL DEFAULT 0,last_error text,created_at timestamptz NOT NULL DEFAULT now(),sent_at timestamptz,
 UNIQUE(order_id,order_status)
);
CREATE INDEX IF NOT EXISTS order_status_push_events_pending_idx ON public.order_status_push_events(delivery_status,created_at) WHERE delivery_status IN ('pending','failed');
ALTER TABLE public.order_status_push_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.order_status_push_events FROM PUBLIC,anon,authenticated;
GRANT ALL ON public.order_status_push_events TO service_role;

CREATE TABLE IF NOT EXISTS public.delivery_partner_push_events (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
 partner_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,event_type text NOT NULL CHECK(event_type IN ('new_offer','assigned')),
 title text NOT NULL,body text NOT NULL,delivery_status text NOT NULL DEFAULT 'pending' CHECK(delivery_status IN ('pending','sending','sent','failed')),
 attempt_count integer NOT NULL DEFAULT 0,last_error text,created_at timestamptz NOT NULL DEFAULT now(),sent_at timestamptz,
 UNIQUE(order_id,partner_id,event_type)
);
ALTER TABLE public.delivery_partner_push_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.delivery_partner_push_events FROM PUBLIC,anon,authenticated;
GRANT ALL ON public.delivery_partner_push_events TO service_role;

CREATE TABLE IF NOT EXISTS public.order_workflow_push_events (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),order_id uuid NOT NULL REFERENCES public.orders(id) ON DELETE CASCADE,
 recipient_id uuid NOT NULL REFERENCES public.profiles(id) ON DELETE CASCADE,recipient_role text NOT NULL CHECK(recipient_role IN ('admin','shop_manager')),
 event_key text NOT NULL,title text NOT NULL,body text NOT NULL,delivery_status text NOT NULL DEFAULT 'pending' CHECK(delivery_status IN ('pending','sending','sent','failed')),
 attempt_count integer NOT NULL DEFAULT 0,last_error text,created_at timestamptz NOT NULL DEFAULT now(),sent_at timestamptz,
 UNIQUE(order_id,recipient_id,event_key)
);
CREATE INDEX IF NOT EXISTS idx_order_workflow_push_pending ON public.order_workflow_push_events(created_at) WHERE delivery_status IN ('pending','failed');
ALTER TABLE public.order_workflow_push_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.order_workflow_push_events FROM PUBLIC,anon,authenticated;
GRANT ALL ON public.order_workflow_push_events TO service_role;

COMMIT;