-- A manager may mark a customer-confirmed COD order packed without a second
-- Admin or Customer approval. Delivery partner offers are created only after
-- the order transitions to packed by the existing orders trigger.
create or replace function public.shop_mark_order_packed(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path to ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_shop uuid;
  v_status text;
  v_method text;
  v_confirmation text;
begin
  if v_actor is null or not exists (
    select 1 from public.profiles p
    where p.id=v_actor and p.app_role='shop_manager' and p.account_status='active'
  ) then
    raise exception 'Active shop manager required' using errcode='42501';
  end if;

  select o.shop_id,o.order_status,o.delivery_method,
         o.customer_confirmation_status
    into v_shop,v_status,v_method,v_confirmation
  from public.orders o where o.id=p_order_id for update;

  if not found or not exists (
    select 1 from public.shops s
    where s.id=v_shop and s.owner_id=v_actor and s.approval_status='approved'
  ) then
    raise exception 'Order not found for this approved shop' using errcode='42501';
  end if;

  if v_status <> 'accepted' then
    raise exception 'Only confirmed, unpacked orders can be marked packed' using errcode='22023';
  end if;

  if v_confirmation <> 'confirmed' or v_method <> 'delivery_partner' then
    raise exception 'Only customer-confirmed delivery-partner orders can be packed' using errcode='22023';
  end if;

  update public.orders
  set order_status='packed',
      assigned_partner_id=null,
      updated_at=now()
  where id=p_order_id;

  insert into public.delivery_events(order_id,actor_id,event_type,note)
  values(p_order_id,v_actor,'packed','Shop manager completed packing; eligible delivery partners can now receive offers');

  return jsonb_build_object('success',true,'order_id',p_order_id,'status','packed',
    'delivery_method','delivery_partner','partner_offers_created',null);
end;
$function$;

revoke all on function public.shop_mark_order_packed(uuid) from public, anon;
grant execute on function public.shop_mark_order_packed(uuid) to authenticated;
