-- Delivery Partner Admin read access and protected admin RPCs.
grant select on table public.delivery_partner_profiles to authenticated;

drop policy if exists msh_stg_delivery_partner_profiles_admin_read on public.delivery_partner_profiles;
create policy msh_stg_delivery_partner_profiles_admin_read
on public.delivery_partner_profiles
for select
to authenticated
using (public.is_admin());

create or replace function public.admin_review_delivery_partner(
  p_partner_id uuid,
  p_decision text
)
returns void
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_role text;
  v_status text;
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'শুধু Admin এই সিদ্ধান্ত নিতে পারবেন।' using errcode = '42501';
  end if;

  if p_decision not in ('approved','rejected') then
    raise exception 'অবৈধ সিদ্ধান্ত।' using errcode = '22023';
  end if;

  perform 1 from public.delivery_partner_profiles
  where user_id = p_partner_id
  for update;
  if not found then
    raise exception 'Delivery Partner আবেদন পাওয়া যায়নি।' using errcode = 'P0002';
  end if;

  select app_role, account_status into v_role, v_status
  from public.profiles
  where id = p_partner_id
  for update;

  if v_role is distinct from 'delivery_partner' or v_status is distinct from 'active' then
    raise exception 'এই অ্যাকাউন্টটি সক্রিয় Delivery Partner নয়।' using errcode = '22023';
  end if;

  update public.delivery_partner_profiles
  set approved = (p_decision = 'approved'),
      identity_verification_status = case
        when p_decision = 'approved' then 'verified'
        else 'rejected'
      end
  where user_id = p_partner_id;
end;
$$;

create or replace function public.admin_create_delivery_offer(
  p_order_id uuid,
  p_partner_id uuid,
  p_offered_fee numeric
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_order public.orders%rowtype;
  v_partner public.delivery_partner_profiles%rowtype;
  v_offer_id uuid;
begin
  if auth.uid() is null or not public.is_admin() then
    raise exception 'শুধু Admin Delivery Offer পাঠাতে পারবেন।' using errcode = '42501';
  end if;

  if p_order_id is null or p_partner_id is null
     or p_offered_fee is null or p_offered_fee < 0 or p_offered_fee > 100000 then
    raise exception 'Order, Partner এবং সঠিক Fee দিতে হবে।' using errcode = '22023';
  end if;

  select * into v_order
  from public.orders
  where id = p_order_id
  for update;

  if not found then
    raise exception 'COD Order পাওয়া যায়নি।' using errcode = 'P0002';
  end if;

  if v_order.payment_method <> 'cod'
     or v_order.order_status not in ('accepted','packed')
     or v_order.assigned_partner_id is not null
     or v_order.shop_availability_decision is distinct from 'available'
     or v_order.admin_order_decision is distinct from 'confirm'
     or v_order.customer_confirmation_status not in ('confirmed','not_required') then
    raise exception 'এই Order এখন Delivery Offer-এর জন্য eligible নয়।' using errcode = '22023';
  end if;

  select * into v_partner
  from public.delivery_partner_profiles
  where user_id = p_partner_id
  for update;

  if not found
     or not v_partner.approved
     or v_partner.identity_verification_status <> 'verified'
     or v_partner.availability <> 'online' then
    raise exception 'Partner অনুমোদিত ও Online নন।' using errcode = '22023';
  end if;

  if not exists (
    select 1 from public.profiles p
    where p.id = p_partner_id
      and p.app_role = 'delivery_partner'
      and p.account_status = 'active'
  ) then
    raise exception 'Partner অ্যাকাউন্ট সক্রিয় নয়।' using errcode = '22023';
  end if;

  insert into public.partner_order_offers(order_id, partner_id, offered_fee, response)
  values (p_order_id, p_partner_id, p_offered_fee, 'offered')
  returning id into v_offer_id;

  insert into public.delivery_events(order_id, actor_id, event_type, note)
  values (p_order_id, auth.uid(), 'partner_offer_sent',
          'Delivery offer ' || v_offer_id::text || ' sent to partner ' || p_partner_id::text);

  return v_offer_id;
end;
$$;

revoke all on function public.admin_review_delivery_partner(uuid,text) from public, anon;
revoke all on function public.admin_create_delivery_offer(uuid,uuid,numeric) from public, anon;
grant execute on function public.admin_review_delivery_partner(uuid,text) to authenticated;
grant execute on function public.admin_create_delivery_offer(uuid,uuid,numeric) to authenticated;
