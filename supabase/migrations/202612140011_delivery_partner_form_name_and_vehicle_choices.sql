-- Add applicant name and supported vehicle choices to Delivery Partner onboarding.
create or replace function public.delivery_partner_submit_application(
 p_full_name text,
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
 if nullif(btrim(p_full_name),'') is null or length(btrim(p_full_name))>100 then raise exception 'আপনার নাম সঠিকভাবে লিখুন।' using errcode='22023'; end if;
 if p_vehicle_type not in ('মোটরবাইক','সাইকেল','টোটো','মেশিনভ্যান','ভ্যান','অন্যান্য') then raise exception 'যানবাহনের ধরন নির্বাচন করুন।' using errcode='22023'; end if;
 if nullif(btrim(p_vehicle_registration),'') is null or length(btrim(p_vehicle_registration))>30 then raise exception 'যানবাহনের রেজিস্ট্রেশন/পরিচিতি লিখুন।' using errcode='22023'; end if;
 select app_role,account_status into v_role,v_status from public.profiles where id=auth.uid() for update;
 if not found or v_status is distinct from 'active' then raise exception 'সক্রিয় অ্যাকাউন্ট প্রয়োজন।' using errcode='42501'; end if;
 if v_role not in ('customer','delivery_partner') then raise exception 'এই Role থেকে Delivery Partner আবেদন করা যাবে না।' using errcode='42501'; end if;
 select exists(select 1 from public.delivery_partner_profiles where user_id=auth.uid()) into v_existing;
 if v_existing then raise exception 'আপনার Delivery Partner আবেদন আগে থেকেই রয়েছে।' using errcode='23505'; end if;
 update public.profiles set full_name=btrim(p_full_name),updated_at=now() where id=auth.uid();
 insert into public.delivery_partner_profiles(user_id,vehicle_type,vehicle_registration,identity_verification_status,availability,approved)
 values(auth.uid(),p_vehicle_type,btrim(p_vehicle_registration),'pending','offline',false);
 update public.profiles set app_role='delivery_partner',updated_at=now() where id=auth.uid();
end $$;
revoke all on function public.delivery_partner_submit_application(text,text,text) from public,anon;
grant execute on function public.delivery_partner_submit_application(text,text,text) to authenticated;
drop function if exists public.delivery_partner_submit_application(text,text);
