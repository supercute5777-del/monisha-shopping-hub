-- Remove legacy two-party order approval and manual Admin assignment entry points.
-- New workflow: customer placement confirms order, shop marks packed, partner accepts an offer.
BEGIN;
REVOKE ALL ON FUNCTION public.admin_decide_cod_order(uuid,text,numeric) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.shop_decide_cod_order(uuid,text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.finalize_cod_order_decisions(uuid) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.admin_create_delivery_offer(uuid,uuid,numeric) FROM PUBLIC, anon, authenticated, service_role;
COMMIT;
