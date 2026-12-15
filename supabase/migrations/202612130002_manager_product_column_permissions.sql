-- Monisha Shopping Hub: least-privilege Manager product updates.
-- Adds column-level UPDATE grants; does NOT grant table-wide UPDATE.
-- Managers may update editable product fields and stock for their own shop,
-- but cannot directly change approval_status, shop_id, or ownership.
-- Approved products: only stock and images may change. Image changes force
-- approval_status back to pending in a database trigger.

BEGIN;

GRANT UPDATE (
  name,
  category,
  description,
  cost_price,
  selling_price,
  stock_quantity,
  image_urls
) ON TABLE public.products TO authenticated;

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
  -- Admin actions retain their existing permissions and behavior.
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

  -- A manager cannot change protected identity or approval fields.
  IF NEW.id IS DISTINCT FROM OLD.id
     OR NEW.approval_status IS DISTINCT FROM OLD.approval_status
     OR NEW.shop_id IS DISTINCT FROM OLD.shop_id THEN
    RAISE EXCEPTION 'Managers cannot change product identity or approval status'
      USING ERRCODE = '42501';
  END IF;

  -- Once approved, product commercial details remain locked for managers.
  -- Stock and image_urls are the only manager-editable fields.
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

  -- Any manager image change automatically returns the product to pending.
  IF NEW.image_urls IS DISTINCT FROM OLD.image_urls THEN
    NEW.approval_status := 'pending';
  END IF;

  RETURN NEW;
END;
$function$;

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_trigger
    WHERE tgname = 'msh_enforce_manager_product_update'
      AND tgrelid = 'public.products'::regclass
      AND NOT tgisinternal
  ) THEN
    CREATE TRIGGER msh_enforce_manager_product_update
    BEFORE UPDATE ON public.products
    FOR EACH ROW
    EXECUTE FUNCTION public.msh_enforce_manager_product_update();
  END IF;
END
$$;

COMMIT;

-- Read-only verification of the column grants and trigger.
SELECT grantee, privilege_type, column_name
FROM information_schema.column_privileges
WHERE table_schema = 'public'
  AND table_name = 'products'
  AND grantee = 'authenticated'
  AND privilege_type = 'UPDATE'
ORDER BY column_name;

SELECT tgname, tgenabled
FROM pg_trigger
WHERE tgrelid = 'public.products'::regclass
  AND tgname = 'msh_enforce_manager_product_update'
  AND NOT tgisinternal;
