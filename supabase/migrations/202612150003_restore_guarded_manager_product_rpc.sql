BEGIN;

DROP POLICY IF EXISTS msh_stg_manager_update_own_products ON public.products;
REVOKE UPDATE (name, description, category, image_urls, cost_price,
               selling_price, stock_quantity, approval_status)
ON TABLE public.products FROM authenticated;

ALTER FUNCTION public.manager_update_product(
  uuid, text, text, text, numeric, numeric, integer, text[]
) SET search_path = '';

REVOKE ALL ON FUNCTION public.manager_update_product(
  uuid, text, text, text, numeric, numeric, integer, text[]
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.manager_update_product(
  uuid, text, text, text, numeric, numeric, integer, text[]
) TO authenticated;

COMMIT;