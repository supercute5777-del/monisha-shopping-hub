drop policy if exists msh_stg_delivery_partner_profiles_admin_read on public.delivery_partner_profiles;
drop policy if exists msh_partner_read_own_profile on public.delivery_partner_profiles;

create policy msh_partner_read_own_profile
on public.delivery_partner_profiles
for select
to authenticated
using (
  user_id = (select auth.uid())
  or (select public.is_admin())
);