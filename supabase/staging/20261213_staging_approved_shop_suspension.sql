-- MONISHA SHOPPING HUB — STAGING APPROVED SHOP SUSPENSION
-- Target ONLY: Staging project hagyetelvyadnuqtqxlr.
-- Apply after base schema, COD workflow migration, and COD access Phase 2.
-- Reversible suspension: never deletes shop data or historical orders.

BEGIN;

DO $guard$
BEGIN
  IF to_regclass('public.shops') IS NULL
     OR to_regclass('public.products') IS NULL
     OR to_regprocedure('public.is_admin()') IS NULL
     OR to_regprocedure('public.finalize_cod_order_decisions(uuid)') IS NULL THEN
    RAISE EXCEPTION 'Shop suspension migration aborted: required Staging schema/functions are missing.';
  END IF;
END
$guard$;

CREATE OR REPLACE FUNCTION public.admin_set_shop_approval_status(
  p_shop_id uuid,
  p_status text,
  p_admin_note text DEFAULT NULL
)
RETURNS TABLE(id uuid, approval_status text, admin_note text)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
  IF auth.uid() IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Admin permission required' USING ERRCODE='42501';
  END IF;
  IF p_status NOT IN ('approved','suspended') THEN
    RAISE EXCEPTION 'Only approved or suspended status is allowed' USING ERRCODE='22023';
  END IF;

  RETURN QUERY
  UPDATE public.shops AS s
     SET approval_status=p_status,
         admin_note=CASE WHEN p_admin_note IS NULL THEN s.admin_note ELSE NULLIF(btrim(p_admin_note),'') END,
         updated_at=now()
   WHERE s.id=p_shop_id
     AND s.approval_status IN ('approved','suspended')
  RETURNING s.id,s.approval_status,s.admin_note;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Approved shop not found or status cannot be changed' USING ERRCODE='P0002';
  END IF;
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_set_shop_approval_status(uuid,text,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_set_shop_approval_status(uuid,text,text) TO authenticated, service_role;

-- A suspended shop's products are no longer visible to its manager through
-- the normal authenticated catalogue/product read policy.
DROP POLICY IF EXISTS msh_stg_auth_products_read ON public.products;
CREATE POLICY msh_stg_auth_products_read ON public.products
  FOR SELECT TO authenticated USING (
    (approval_status='approved' AND EXISTS (
      SELECT 1 FROM public.shops s WHERE s.id=products.shop_id AND s.approval_status='approved'
    ))
    OR EXISTS (
      SELECT 1 FROM public.shops s
      WHERE s.id=products.shop_id AND s.owner_id=(SELECT auth.uid()) AND s.approval_status='approved'
    )
    OR public.is_admin()
  );

-- A suspended shop manager cannot submit availability decisions on COD orders.
CREATE OR REPLACE FUNCTION public.shop_decide_cod_order(p_order_id uuid,p_decision text)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_actor uuid:=auth.uid();
  v_shop uuid;
  v_role text;
BEGIN
  IF v_actor IS NULL OR p_decision IS NULL OR p_decision NOT IN ('available','unavailable') THEN
    RAISE EXCEPTION 'Invalid request' USING ERRCODE='22023';
  END IF;
  SELECT p.app_role INTO v_role
    FROM public.profiles p
   WHERE p.id=v_actor AND p.account_status='active';
  IF v_role IS DISTINCT FROM 'shop_manager' THEN
    RAISE EXCEPTION 'Shop manager permission required' USING ERRCODE='42501';
  END IF;
  SELECT o.shop_id INTO v_shop FROM public.orders o WHERE o.id=p_order_id FOR UPDATE;
  IF NOT FOUND OR NOT EXISTS(
    SELECT 1 FROM public.shops s
     WHERE s.id=v_shop AND s.owner_id=v_actor AND s.approval_status='approved'
  ) THEN
    RAISE EXCEPTION 'Order not found or this shop is suspended' USING ERRCODE='42501';
  END IF;
  UPDATE public.orders
     SET shop_availability_decision=p_decision,shop_decided_at=now()
   WHERE id=p_order_id
     AND shop_availability_decision IS NULL
     AND customer_confirmation_status='pending';
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Shop decision already submitted or order closed';
  END IF;
  RETURN public.finalize_cod_order_decisions(p_order_id);
END;
$function$;

REVOKE ALL ON FUNCTION public.shop_decide_cod_order(uuid,text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.shop_decide_cod_order(uuid,text) TO authenticated;

COMMIT;
