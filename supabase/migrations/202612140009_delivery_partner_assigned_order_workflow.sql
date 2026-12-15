-- Delivery Partner assigned-order workflow and secure dashboard (Staging)
create or replace function public.partner_respond_to_offer(p_offer_id uuid,p_response text)
returns void language plpgsql security definer set search_path=''
as $$
declare v_offer public.partner_order_offers%rowtype; v_order public.orders%rowtype;
begin
 if auth.uid() is null then raise exception 'Login required' using errcode='42501'; end if;
 if p_response not in ('accepted','declined') then raise exception 'Invalid response' using errcode='22023'; end if;
 if not exists(select 1 from public.profiles p join public.delivery_partner_profiles d on d.user_id=p.id where p.id=auth.uid() and p.app_role='delivery_partner' and p.account_status='active' and d.approved=true and d.identity_verification_status='verified') then raise exception 'Verified delivery partner required' using errcode='42501'; end if;
 select * into v_offer from public.partner_order_offers where id=p_offer_id and partner_id=auth.uid() for update;
 if not found or v_offer.response<>'offered' then raise exception 'Offer is no longer available' using errcode='P0002'; end if;
 if p_response='accepted' then
  select * into v_order from public.orders where id=v_offer.order_id for update;
  if not found or v_order.assigned_partner_id is not null or v_order.payment_method<>'cod' or v_order.order_status not in ('accepted','packed') or v_order.shop_availability_decision is distinct from 'available' or v_order.admin_order_decision is distinct from 'confirm' or v_order.customer_confirmation_status not in ('confirmed','not_required') then raise exception 'Order is no longer eligible' using errcode='22023'; end if;
  update public.orders set assigned_partner_id=auth.uid() where id=v_order.id;
 end if;
 update public.partner_order_offers set response=p_response,responded_at=now() where id=p_offer_id;
 insert into public.delivery_events(order_id,actor_id,event_type,note) values(v_offer.order_id,auth.uid(),'partner_offer_'||p_response,'Partner responded to delivery offer');
end $$;
revoke all on function public.partner_respond_to_offer(uuid,text) from public,anon;
grant execute on function public.partner_respond_to_offer(uuid,text) to authenticated;

create or replace function public.delivery_partner_start_pickup(p_order_id uuid)
returns void language plpgsql security definer set search_path=''
as $$
declare v_order public.orders%rowtype;
begin
 if auth.uid() is null then raise exception 'Sign In required' using errcode='42501'; end if;
 if not exists(select 1 from public.profiles p join public.delivery_partner_profiles d on d.user_id=p.id where p.id=auth.uid() and p.app_role='delivery_partner' and p.account_status='active' and d.approved=true and d.identity_verification_status='verified') then raise exception 'Verified delivery partner required' using errcode='42501'; end if;
 select * into v_order from public.orders where id=p_order_id and assigned_partner_id=auth.uid() for update;
 if not found or v_order.order_status<>'packed' then raise exception 'Only assigned packed orders can be picked up' using errcode='22023'; end if;
 update public.orders set order_status='picked_up',updated_at=now() where id=p_order_id;
 insert into public.delivery_events(order_id,actor_id,event_type,note) values(p_order_id,auth.uid(),'picked_up','Delivery partner confirmed pickup');
end $$;
create or replace function public.delivery_partner_mark_out_for_delivery(p_order_id uuid)
returns void language plpgsql security definer set search_path=''
as $$
declare v_order public.orders%rowtype;
begin
 if auth.uid() is null then raise exception 'Sign In required' using errcode='42501'; end if;
 select * into v_order from public.orders where id=p_order_id and assigned_partner_id=auth.uid() for update;
 if not found or v_order.order_status<>'picked_up' then raise exception 'Order must be picked up first' using errcode='22023'; end if;
 update public.orders set order_status='out_for_delivery',updated_at=now() where id=p_order_id;
 insert into public.delivery_events(order_id,actor_id,event_type,note) values(p_order_id,auth.uid(),'out_for_delivery','Delivery partner started delivery');
end $$;
create or replace function public.delivery_partner_record_location(p_order_id uuid,p_latitude double precision,p_longitude double precision)
returns void language plpgsql security definer set search_path=''
as $$
declare v_status text;
begin
 if auth.uid() is null then raise exception 'Sign In required' using errcode='42501'; end if;
 if p_latitude is null or p_longitude is null or p_latitude not between -90 and 90 or p_longitude not between -180 and 180 then raise exception 'Invalid GPS coordinates' using errcode='22023'; end if;
 select order_status into v_status from public.orders where id=p_order_id and assigned_partner_id=auth.uid();
 if v_status is distinct from 'out_for_delivery' then raise exception 'GPS can be shared only for your active delivery' using errcode='42501'; end if;
 insert into public.delivery_location_updates(order_id,partner_id,latitude,longitude) values(p_order_id,auth.uid(),p_latitude,p_longitude);
end $$;
revoke all on function public.delivery_partner_start_pickup(uuid) from public,anon;
revoke all on function public.delivery_partner_mark_out_for_delivery(uuid) from public,anon;
revoke all on function public.delivery_partner_record_location(uuid,double precision,double precision) from public,anon;
grant execute on function public.delivery_partner_start_pickup(uuid) to authenticated;
grant execute on function public.delivery_partner_mark_out_for_delivery(uuid) to authenticated;
grant execute on function public.delivery_partner_record_location(uuid,double precision,double precision) to authenticated;

create or replace function public.delivery_partner_get_dashboard()
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_uid uuid:=auth.uid(); v_profile jsonb; v_offers jsonb; v_payouts jsonb; v_assigned jsonb;
begin
 if v_uid is null then raise exception 'Sign In required' using errcode='42501'; end if;
 if not exists(select 1 from public.profiles p where p.id=v_uid and p.app_role='delivery_partner' and p.account_status='active') then raise exception 'Active Delivery Partner account required' using errcode='42501'; end if;
 select to_jsonb(d) into v_profile from public.delivery_partner_profiles d where d.user_id=v_uid;
 select coalesce(jsonb_agg(jsonb_build_object('id',o.id,'order_id',o.order_id,'offered_fee',o.offered_fee,'response',o.response,'offered_at',o.offered_at,'responded_at',o.responded_at) order by o.offered_at desc),'[]'::jsonb) into v_offers from public.partner_order_offers o where o.partner_id=v_uid;
 select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'order_id',p.order_id,'amount',p.amount,'payout_status',p.payout_status,'payment_reference',p.payment_reference,'paid_at',p.paid_at,'created_at',p.created_at) order by p.created_at desc),'[]'::jsonb) into v_payouts from public.partner_payouts p where p.partner_id=v_uid;
 select coalesce(jsonb_agg(jsonb_build_object('order_id',o.id,'order_status',o.order_status,'delivery_address',o.delivery_address,'delivery_latitude',o.delivery_latitude,'delivery_longitude',o.delivery_longitude,'delivery_fee',o.delivery_fee,'customer_name',o.customer_name_snapshot,'customer_phone',o.customer_phone_snapshot,'items',coalesce((select jsonb_agg(jsonb_build_object('name',i.product_name_snapshot,'quantity',i.quantity) order by i.id) from public.order_items i where i.order_id=o.id),'[]'::jsonb)) order by o.updated_at desc),'[]'::jsonb) into v_assigned from public.orders o where o.assigned_partner_id=v_uid and o.order_status in ('accepted','packed','picked_up','out_for_delivery');
 return jsonb_build_object('profile',v_profile,'offers',v_offers,'payouts',v_payouts,'assigned',v_assigned);
end $$;
revoke all on function public.delivery_partner_get_dashboard() from public,anon;
grant execute on function public.delivery_partner_get_dashboard() to authenticated;
