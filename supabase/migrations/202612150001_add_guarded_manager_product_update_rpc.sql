create or replace function public.msh_manager_update_product(
  p_product_id uuid,
  p_stock_quantity integer,
  p_edit_details boolean default false,
  p_name text default null,
  p_category text default null,
  p_description text default null,
  p_cost_price numeric default null,
  p_selling_price numeric default null
)
returns setof public.products
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_shop_id uuid;
  v_status text;
begin
  if auth.uid() is null then
    raise exception 'Authentication required';
  end if;
  if public.current_app_role() <> 'shop_manager' then
    raise exception 'Active shop manager access required';
  end if;
  if p_stock_quantity is null or p_stock_quantity < 0 then
    raise exception 'Stock quantity must be zero or greater';
  end if;
  select p.shop_id, p.approval_status into v_shop_id, v_status
  from public.products p
  join public.shops s on s.id = p.shop_id
  where p.id = p_product_id and s.owner_id = auth.uid()
    and s.approval_status = 'approved'
  for update of p;
  if v_shop_id is null then
    raise exception 'Product not found in your approved shop';
  end if;
  if v_status = 'approved' then
    if coalesce(p_edit_details, false) then
      raise exception 'Approved product details can only be changed by Admin review';
    end if;
    return query
      update public.products p
      set stock_quantity = p_stock_quantity, updated_at = now()
      where p.id = p_product_id and p.shop_id = v_shop_id
      returning p.*;
  elsif v_status = 'pending' then
    if not coalesce(p_edit_details, false) then
      raise exception 'Pending product details must be submitted together';
    end if;
    if nullif(btrim(p_name), '') is null
       or nullif(btrim(p_category), '') is null
       or p_cost_price is null or p_cost_price <= 0
       or p_selling_price is null or p_selling_price <= 0 then
      raise exception 'Invalid product details';
    end if;
    return query
      update public.products p
      set name = btrim(p_name), category = btrim(p_category),
          description = nullif(btrim(coalesce(p_description, '')), ''),
          cost_price = p_cost_price, selling_price = p_selling_price,
          stock_quantity = p_stock_quantity, updated_at = now()
      where p.id = p_product_id and p.shop_id = v_shop_id
        and p.approval_status = 'pending'
      returning p.*;
  else
    raise exception 'Only pending or approved products can be edited';
  end if;
end;
$function$;

revoke all on function public.msh_manager_update_product(uuid, integer, boolean, text, text, text, numeric, numeric) from public;
revoke all on function public.msh_manager_update_product(uuid, integer, boolean, text, text, text, numeric, numeric) from anon;
grant execute on function public.msh_manager_update_product(uuid, integer, boolean, text, text, text, numeric, numeric) to authenticated;

comment on function public.msh_manager_update_product(uuid, integer, boolean, text, text, text, numeric, numeric)
is 'Manager-owned product update. Pending details may be edited; approved products permit stock-only updates. Requires active manager role and ownership of an approved shop.';