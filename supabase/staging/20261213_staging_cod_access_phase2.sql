-- MONISHA SHOPPING HUB — STAGING COD ACCESS PHASE 2
-- Target ONLY: Monisha Shopping Hub Staging (hagyetelvyadnuqtqxlr).
-- Apply only AFTER Phase 1 base schema and COD workflow migration succeed.
-- This is a minimal COD-test access layer, NOT the complete production app security policy.
-- No direct client INSERT/UPDATE on orders, order_items, or profiles is granted.
BEGIN;

DO $guard$
BEGIN
  IF to_regclass('public.orders') IS NULL
     OR to_regclass('public.order_items') IS NULL
     OR to_regclass('public.products') IS NULL
     OR to_regclass('public.shops') IS NULL
     OR to_regclass('public.profiles') IS NULL
     OR to_regprocedure('public.create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text)') IS NULL
     OR to_regprocedure('public.shop_decide_cod_order(uuid,text)') IS NULL
     OR to_regprocedure('public.admin_decide_cod_order(uuid,text,numeric)') IS NULL THEN
    RAISE EXCEPTION 'COD Phase 2 aborted: base schema and COD RPC migration must be installed first.';
  END IF;
END
$guard$;

-- Read-only guest catalogue. Views are security_invoker, so underlying RLS applies.
DROP POLICY IF EXISTS msh_stg_anon_shops_read ON public.shops;
CREATE POLICY msh_stg_anon_shops_read ON public.shops
  FOR SELECT TO anon USING (approval_status='approved');
DROP POLICY IF EXISTS msh_stg_anon_products_read ON public.products;
CREATE POLICY msh_stg_anon_products_read ON public.products
  FOR SELECT TO anon USING (
    approval_status='approved' AND EXISTS (
      SELECT 1 FROM public.shops s
      WHERE s.id=products.shop_id AND s.approval_status='approved'
    )
  );

DROP POLICY IF EXISTS msh_stg_auth_shops_read ON public.shops;
CREATE POLICY msh_stg_auth_shops_read ON public.shops
  FOR SELECT TO authenticated USING (
    approval_status='approved' OR owner_id=(SELECT auth.uid()) OR public.is_admin()
  );
DROP POLICY IF EXISTS msh_stg_auth_products_read ON public.products;
CREATE POLICY msh_stg_auth_products_read ON public.products
  FOR SELECT TO authenticated USING (
    (approval_status='approved' AND EXISTS (
      SELECT 1 FROM public.shops s WHERE s.id=products.shop_id AND s.approval_status='approved'
    ))
    OR EXISTS (SELECT 1 FROM public.shops s WHERE s.id=products.shop_id AND s.owner_id=(SELECT auth.uid()))
    OR public.is_admin()
  );

-- User's own profile only; Admin may inspect profiles for test operations.
DROP POLICY IF EXISTS msh_stg_profiles_read_self_admin ON public.profiles;
CREATE POLICY msh_stg_profiles_read_self_admin ON public.profiles
  FOR SELECT TO authenticated USING (id=(SELECT auth.uid()) OR public.is_admin());

-- Orders are visible only to the customer, owning shop manager, assigned delivery partner, or Admin.
DROP POLICY IF EXISTS msh_stg_orders_read_participants ON public.orders;
CREATE POLICY msh_stg_orders_read_participants ON public.orders
  FOR SELECT TO authenticated USING (
    customer_id=(SELECT auth.uid())
    OR assigned_partner_id=(SELECT auth.uid())
    OR public.is_admin()
    OR EXISTS (
      SELECT 1 FROM public.shops s
      WHERE s.id=orders.shop_id AND s.owner_id=(SELECT auth.uid())
    )
  );

DROP POLICY IF EXISTS msh_stg_order_items_read_participants ON public.order_items;
CREATE POLICY msh_stg_order_items_read_participants ON public.order_items
  FOR SELECT TO authenticated USING (
    EXISTS (
      SELECT 1 FROM public.orders o
      WHERE o.id=order_items.order_id
        AND (
          o.customer_id=(SELECT auth.uid())
          OR o.assigned_partner_id=(SELECT auth.uid())
          OR public.is_admin()
          OR EXISTS (SELECT 1 FROM public.shops s WHERE s.id=o.shop_id AND s.owner_id=(SELECT auth.uid()))
        )
    )
  );

GRANT SELECT ON public.public_guest_shops, public.public_guest_products TO anon, authenticated;
GRANT SELECT ON public.shops, public.products TO anon, authenticated;
GRANT SELECT ON public.profiles, public.orders, public.order_items TO authenticated;

-- Only the guarded COD RPCs are exposed to authenticated clients.
GRANT EXECUTE ON FUNCTION public.create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.shop_decide_cod_order(uuid,text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_decide_cod_order(uuid,text,numeric) TO authenticated;

-- Explicitly keep direct write paths closed in this staging COD test phase.
REVOKE INSERT, UPDATE, DELETE ON public.orders FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.order_items FROM anon, authenticated;
REVOKE INSERT, UPDATE, DELETE ON public.profiles FROM anon, authenticated;

COMMIT;

-- Scope note:
-- This phase is for validating guest catalogue reads, COD checkout RPC, manager/admin
-- decision RPCs, and participant-scoped order reads. It does not yet enable all shop
-- management, product editing, delivery status transitions, complaints, or payouts.
-- Do not treat it as the complete app security deployment.
