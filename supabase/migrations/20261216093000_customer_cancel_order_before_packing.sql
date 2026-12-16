create or replace function public.customer_cancel_order(p_order_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_actor uuid := auth.uid();
  v_order public.orders%rowtype;
begin
  if v_actor is null or not exists (
    select 1
    from public.profiles p
    where p.id = v_actor
      and p.app_role = 'customer'
      and p.account_status = 'active'
  ) then
    raise exception 'Active customer account required' using errcode = '42501';
  end if;

  select *
    into v_order
  from public.orders
  where id = p_order_id
  for update;

  if not found or v_order.customer_id <> v_actor then
    raise exception 'Order not found for this customer' using errcode = '42501';
  end if;

  if v_order.order_status not in ('placed', 'processing', 'accepted') then
    raise exception 'পণ্য প্যাকিং শুরু হয়ে গেলে অর্ডার বাতিল করা যাবে না।' using errcode = '22023';
  end if;

  if v_order.payment_status = 'paid' then
    raise exception 'পরিশোধিত অর্ডার বাতিলের জন্য Admin-এর সহায়তা প্রয়োজন।' using errcode = '22023';
  end if;

  update public.products p
     set stock_quantity = p.stock_quantity + cancelled.quantity,
         updated_at = now()
    from (
      select oi.product_id, sum(oi.quantity)::integer as quantity
      from public.order_items oi
      where oi.order_id = p_order_id
        and oi.product_id is not null
      group by oi.product_id
    ) cancelled
   where p.id = cancelled.product_id;

  update public.orders
     set order_status = 'cancelled',
         customer_confirmation_status = 'cancelled',
         updated_at = now()
   where id = p_order_id;

  insert into public.delivery_events(order_id, actor_id, event_type, note)
  values (p_order_id, v_actor, 'customer_cancelled',
          'Customer cancelled the order before packing');

  return jsonb_build_object(
    'success', true,
    'order_id', p_order_id,
    'status', 'cancelled'
  );
end;
$function$;

revoke all on function public.customer_cancel_order(uuid) from public;
grant execute on function public.customer_cancel_order(uuid) to authenticated;
