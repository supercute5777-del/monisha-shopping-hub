-- Manager-owned product edits must pass through this guarded RPC.
-- Any content change returns the product to Admin review.
create or replace function public.manager_update_product(
  p_product_id uuid,
  p_name text,
  p_description text,
  p_category text,
  p_cost_price numeric,
  p_selling_price numeric,
  p_stock_quantity integer,
  p_image_urls text[] default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_product public.products%rowtype;
begin
  if v_uid is null then raise exception 'Sign in required'; end if;
  if not exists (
    select 1 from public.profiles p
    where p.id = v_uid and p.app_role = 'shop_manager' and p.account_status = 'active'
  ) then raise exception 'Active Shop Manager account required'; end if;
  if p_product_id is null or length(trim(coalesce(p_name,''))) = 0 or length(trim(p_name)) > 160 then
    raise exception 'Valid product name is required';
  end if;
  if p_cost_price is null or p_cost_price <= 0 or p_selling_price is null or p_selling_price <= 0
     or p_stock_quantity is null or p_stock_quantity < 0 then
    raise exception 'Valid price and stock values are required';
  end if;
  if length(coalesce(p_description,'')) > 2000 or length(coalesce(p_category,'')) > 120 then
    raise exception 'Product description or category is too long';
  end if;
  update public.products pr
  set name = trim(p_name),
      description = nullif(trim(coalesce(p_description,'')), ''),
      category = nullif(trim(coalesce(p_category,'')), ''),
      cost_price = p_cost_price,
      selling_price = p_selling_price,
      stock_quantity = p_stock_quantity,
      image_urls = coalesce(p_image_urls, pr.image_urls),
      approval_status = 'pending',
      admin_note = null,
      updated_at = now()
  where pr.id = p_product_id
    and exists (
      select 1 from public.shops s
      where s.id = pr.shop_id and s.owner_id = v_uid and s.approval_status = 'approved'
    )
  returning * into v_product;
  if not found then raise exception 'Product not found or this shop is not yours'; end if;
  return jsonb_build_object('success', true, 'product_id', v_product.id, 'approval_status', v_product.approval_status);
end;
$$;
revoke all on function public.manager_update_product(uuid,text,text,text,numeric,numeric,integer,text[]) from public, anon;
grant execute on function public.manager_update_product(uuid,text,text,text,numeric,numeric,integer,text[]) to authenticated;
