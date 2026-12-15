-- Optimize the production shops owner-insert policy without changing its authorization rules.
drop policy if exists shops_insert_owner on public.shops;
create policy shops_insert_owner
on public.shops
for insert
to authenticated
with check (
  owner_id = (select auth.uid())
  and current_app_role() = 'shop_manager'
);
