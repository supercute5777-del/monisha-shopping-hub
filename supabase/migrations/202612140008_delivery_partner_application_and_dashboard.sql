-- Delivery Partner application onboarding and secure dashboard reads (Staging)
create or replace function public.delivery_partner_submit_application(
 p_vehicle_type text,
 p_vehicle_registration text
) returns void
language plpgsql
security definer
set search_path=''
as $$
declare v_role text; v_status text; v_existing boolean;
begin
 if auth.uid() is null then raise exception 'প্রথমে Sign In করুন।' using errcode='42501'; end if;
 if nullif(btrim(p_vehicle_type),'') is null or length(btrim(p_vehicle_type))>40 then raise exception 'যানবাহনের ধরন সঠিকভাবে লিখুন।' using errcode='22023'; end if;
 if nullif(btrim(p_vehicle_registration),'') is null or length(btrim(p_vehicle_registration))>30 then raise exception 'যানবাহনের রেজিস্ট্রেশন/পরিচিতি লিখুন।' using errcode='22023'; end if;
 select app_role,account_status into v_role,v_status from public.profiles where id=auth.uid() for update;
 if not found or v_status is distinct from 'active' then raise exception 'সক্রিয় অ্যাকাউন্ট প্রয়োজন।' using errcode='42501'; end if;
 if v_role not in ('customer','delivery_partner') then raise exception 'এই Role থেকে Delivery Partner আবেদন করা যাবে না।' using errcode='42501'; end if;
 select exists(select 1 from public.delivery_partner_profiles where user_id=auth.uid()) into v_existing;
 if v_existing then raise exception 'আপনার Delivery Partner আবেদন আগে থেকেই রয়েছে।' using errcode='23505'; end if;
 insert into public.delivery_partner_profiles(user_id,vehicle_type,vehicle_registration,identity_verification_status,availability,approved)
 values(auth.uid(),btrim(p_vehicle_type),btrim(p_vehicle_registration),'pending','offline',false);
 update public.profiles set app_role='delivery_partner',updated_at=now() where id=auth.uid();
end $$;
revoke all on function public.delivery_partner_submit_application(text,text) from public,anon;
grant execute on function public.delivery_partner_submit_application(text,text) to authenticated;

create or replace function public.delivery_partner_get_dashboard()
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_uid uuid:=auth.uid(); v_profile jsonb; v_offers jsonb; v_payouts jsonb;
begin
 if v_uid is null then raise exception 'Sign In required' using errcode='42501'; end if;
 if not exists(select 1 from public.profiles p where p.id=v_uid and p.app_role='delivery_partner' and p.account_status='active') then raise exception 'Active Delivery Partner account required' using errcode='42501'; end if;
 select to_jsonb(d) into v_profile from public.delivery_partner_profiles d where d.user_id=v_uid;
 select coalesce(jsonb_agg(jsonb_build_object('id',o.id,'order_id',o.order_id,'offered_fee',o.offered_fee,'response',o.response,'offered_at',o.offered_at,'responded_at',o.responded_at) order by o.offered_at desc),'[]'::jsonb) into v_offers from public.partner_order_offers o where o.partner_id=v_uid;
 select coalesce(jsonb_agg(jsonb_build_object('id',p.id,'order_id',p.order_id,'amount',p.amount,'payout_status',p.payout_status,'payment_reference',p.payment_reference,'paid_at',p.paid_at,'created_at',p.created_at) order by p.created_at desc),'[]'::jsonb) into v_payouts from public.partner_payouts p where p.partner_id=v_uid;
 return jsonb_build_object('profile',v_profile,'offers',v_offers,'payouts',v_payouts);
end $$;
revoke all on function public.delivery_partner_get_dashboard() from public,anon;
grant execute on function public.delivery_partner_get_dashboard() to authenticated;
