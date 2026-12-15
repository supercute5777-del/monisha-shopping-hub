-- Allow active delivery partners as well as customers to register their own device push token.
-- Keep strict per-user ownership and active-profile checks.
drop policy if exists customer_push_tokens_active_customer_access on public.customer_push_tokens;
drop policy if exists customer_push_tokens_active_customer_guard on public.customer_push_tokens;

create policy customer_push_tokens_active_account_access
on public.customer_push_tokens
for all
to authenticated
using (
  customer_id = (select auth.uid())
  and exists (
    select 1
    from public.profiles p
    where p.id = (select auth.uid())
      and p.app_role in ('customer', 'delivery_partner')
      and p.account_status = 'active'
  )
)
with check (
  customer_id = (select auth.uid())
  and exists (
    select 1
    from public.profiles p
    where p.id = (select auth.uid())
      and p.app_role in ('customer', 'delivery_partner')
      and p.account_status = 'active'
  )
);
