-- Allow an active Shop Manager to replace images on their own products
-- without sending an already-approved product back to Admin review.
-- New product submissions remain subject to the existing Admin approval flow.

BEGIN;

CREATE OR REPLACE FUNCTION public.msh_enforce_manager_product_update()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
  v_role text;
  v_status text;
  v_owns_shop boolean;
BEGIN
  IF auth.uid() IS NULL OR public.is_admin() THEN
    RETURN NEW;
  END IF;

  SELECT p.app_role, p.account_status
    INTO v_role, v_status
  FROM public.profiles p
  WHERE p.id = auth.uid();

  SELECT EXISTS (
    SELECT 1
    FROM public.shops s
    WHERE s.id = OLD.shop_id
      AND s.owner_id = auth.uid()
      AND s.approval_status = 'approved'
  ) INTO v_owns_shop;

  IF v_role IS DISTINCT FROM 'shop_manager'
     OR v_status IS DISTINCT FROM 'active'
     OR NOT v_owns_shop
     OR NEW.shop_id IS DISTINCT FROM OLD.shop_id THEN
    RAISE EXCEPTION 'Active owner Shop Manager access required'
      USING ERRCODE = '42501';
  END IF;

  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.approval_status IS DISTINCT FROM OLD.approval_status
     OR NEW.shop_id IS DISTINCT FROM OLD.shop_id THEN
    RAISE EXCEPTION 'Managers cannot change product identity or approval status'
      USING ERRCODE = '42501';
  END IF;

  IF OLD.approval_status = 'approved' AND (
       NEW.name IS DISTINCT FROM OLD.name
    OR NEW.category IS DISTINCT FROM OLD.category
    OR NEW.description IS DISTINCT FROM OLD.description
    OR NEW.cost_price IS DISTINCT FROM OLD.cost_price
    OR NEW.selling_price IS DISTINCT FROM OLD.selling_price
  ) THEN
    RAISE EXCEPTION 'Approved product details require Admin review'
      USING ERRCODE = '42501';
  END IF;

  -- Intentionally do not modify approval_status when image_urls changes.
  -- Image replacement is a maintenance action, not a new product submission.
  RETURN NEW;
END;
$function$;

COMMIT;
