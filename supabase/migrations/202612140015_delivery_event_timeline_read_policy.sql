-- Allow each order participant to read its delivery timeline; no write access is granted here.
BEGIN;
DROP POLICY IF EXISTS msh_delivery_events_read_participants ON public.delivery_events;
CREATE POLICY msh_delivery_events_read_participants
ON public.delivery_events
FOR SELECT TO authenticated
USING (
  public.is_admin()
  OR EXISTS (
    SELECT 1 FROM public.orders o
    WHERE o.id=delivery_events.order_id
      AND (
        o.customer_id=(SELECT auth.uid())
        OR o.assigned_partner_id=(SELECT auth.uid())
        OR EXISTS (SELECT 1 FROM public.shops s WHERE s.id=o.shop_id AND s.owner_id=(SELECT auth.uid()))
      )
  )
);
GRANT SELECT ON public.delivery_events TO authenticated;
COMMIT;
