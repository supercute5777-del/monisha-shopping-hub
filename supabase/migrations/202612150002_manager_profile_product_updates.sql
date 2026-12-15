BEGIN;

GRANT UPDATE (full_name) ON TABLE public.profiles TO authenticated;
DROP POLICY IF EXISTS msh_stg_profiles_update_own_full_name ON public.profiles;
CREATE POLICY msh_stg_profiles_update_own_full_name
ON public.profiles
FOR UPDATE TO authenticated
USING (id = (SELECT auth.uid()))
WITH CHECK (id = (SELECT auth.uid()));

GRANT UPDATE (shop_name, description, phone, address, opening_hours)
ON TABLE public.shops TO authenticated;
DROP POLICY IF EXISTS msh_stg_manager_update_own_approved_shop ON public.shops;
CREATE POLICY msh_stg_manager_update_own_approved_shop
ON public.shops
FOR UPDATE TO authenticated
USING (
  owner_id = (SELECT auth.uid())
  AND approval_status = 'approved'
  AND EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = (SELECT auth.uid())
      AND p.app_role = 'shop_manager'
      AND p.account_status = 'active'
  )
)
WITH CHECK (
  owner_id = (SELECT auth.uid())
  AND approval_status = 'approved'
  AND EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = (SELECT auth.uid())
      AND p.app_role = 'shop_manager'
      AND p.account_status = 'active'
  )
);

GRANT UPDATE (name, description, category, image_urls, cost_price,
              selling_price, stock_quantity, approval_status)
ON TABLE public.products TO authenticated;
DROP POLICY IF EXISTS msh_stg_manager_update_own_products ON public.products;
CREATE POLICY msh_stg_manager_update_own_products
ON public.products
FOR UPDATE TO authenticated
USING (
  EXISTS (
    SELECT 1
    FROM public.shops s
    JOIN public.profiles p ON p.id = s.owner_id
    WHERE s.id = products.shop_id
      AND s.owner_id = (SELECT auth.uid())
      AND s.approval_status = 'approved'
      AND p.app_role = 'shop_manager'
      AND p.account_status = 'active'
  )
)
WITH CHECK (
  approval_status = 'pending'
  AND quality_declaration IS TRUE
  AND cost_price IS NOT NULL AND cost_price > 0
  AND selling_price > 0
  AND stock_quantity >= 0
  AND EXISTS (
    SELECT 1
    FROM public.shops s
    JOIN public.profiles p ON p.id = s.owner_id
    WHERE s.id = products.shop_id
      AND s.owner_id = (SELECT auth.uid())
      AND s.approval_status = 'approved'
      AND p.app_role = 'shop_manager'
      AND p.account_status = 'active'
  )
);

COMMIT;