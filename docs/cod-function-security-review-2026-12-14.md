# COD function and duplicate-decision security review — 2026-12-14

Branch: `feature/supabase-admin-approval`
Migration reviewed: `supabase/migrations/202612120005_cod_two_party_location_workflow.sql`
Edge Function reviewed: `supabase/functions/decide-cod-order/index.ts`

## Scope and evidence

Reviewed the user's Production read-only exports dated 2026-12-14:
- RLS policies for `orders` and `order_items`.
- Table and column grants for `authenticated`.
- Previously supplied live table schemas and constraints.
Also statically inspected the current customer/manager/admin frontend callsites, migration SQL, and Edge Function source on this branch.

No Production SQL was executed. No Edge Function was deployed. This is not a live database or staging execution test.

## Confirmed live access controls

- `orders` has customer INSERT and related-party SELECT policies.
- `order_items` has customer INSERT and related-party SELECT policies.
- `orders_update_related_admin` allows admin, assigned delivery partner, or owning shop manager in its USING and WITH CHECK expressions.
- The latest privilege export shows authenticated table-level INSERT/SELECT on `orders`, but no table-level UPDATE.
- It shows authenticated table-level INSERT/SELECT/UPDATE on `order_items`, plus column-level grants.
- The migration revokes direct authenticated INSERT on both order tables and revokes UPDATE on `order_items`; it does not revoke orders UPDATE because no table-level UPDATE grant was present in the latest export.
- The migration retains the existing related-party SELECT policies.

## Function security review

### `create_cod_order_with_location`
- SECURITY DEFINER with an empty search_path.
- Uses `auth.uid()` and requires an active customer profile.
- Validates customer details, GPS ranges, cart size, duplicate product IDs, quantity bounds, approved product/shop, stock availability, and single-shop checkout.
- Creates a processing/pending COD order and its item snapshots.
- Direct order table INSERT is intended to be available only through this RPC after migration.
- Existing RLS insert policies only permit the old `placed` flow; because the RPC is SECURITY DEFINER and RLS is not FORCE-enabled in the supplied audit, normal table-owner bypass is expected. Confirm function owner and FORCE RLS status on staging.

### `shop_decide_cod_order`
- SECURITY DEFINER with empty search_path.
- Requires authenticated active shop_manager role.
- Derives the manager's shop from the order and checks `shops.owner_id = auth.uid()`.
- Updates only when the shop decision is still NULL and customer confirmation remains pending.
- A second submission cannot overwrite the first decision; it raises an exception.

### `admin_decide_cod_order`
- SECURITY DEFINER with empty search_path.
- Requires `public.is_admin()`.
- Validates confirm/cancel and requires a bounded nonnegative delivery fee for confirmation.
- Updates only when the Admin decision is still NULL and customer confirmation remains pending.
- A second submission cannot overwrite the first decision; it raises an exception.

### `finalize_cod_order_decisions`
- SECURITY DEFINER with empty search_path and no EXECUTE grant to PUBLIC, anon, or authenticated.
- Called internally by the two guarded decision RPCs.
- Waits until both decisions exist.
- On cancellation/unavailability, marks the order cancelled and inserts one outbox row.
- On dual approval, waits for Admin delivery fee, revalidates products/shops, locks stock rows, checks stock, decrements stock once, marks accepted/confirmed, and inserts one outbox row.
- Early return when confirmation status is no longer pending prevents a repeated finalization from decrementing stock again.
- Outbox UNIQUE(order_id) plus ON CONFLICT DO NOTHING prevents duplicate outbox rows.

## Edge Function review

- Validates the caller's JWT using `auth.getUser(accessToken)`.
- Uses caller JWT for manager/admin RPCs, preserving database-side authorization.
- Uses service role only for private push tables and FCM dispatch.
- Does not trust the caller's actor label as authorization; the SQL RPCs re-check the actual role and ownership.
- Duplicate manager/Admin decision submissions are rejected by the SQL RPCs.
- Push retry is admin-only through `is_admin()` and does not alter order decisions.

## Findings / limitations

1. **No duplicate decision overwrite found in static review.** Both decision RPCs condition their UPDATE on the decision being NULL and pending confirmation. The second call raises an error.
2. **Stock decrement is guarded against repeated finalization.** The confirmation status is changed from pending before the function returns; later calls exit before stock updates.
3. **Orders UPDATE RLS policy is broader than COD decision logic, but current authenticated table grants show no UPDATE privilege on orders.** RLS policy alone does not grant SQL privileges. Do not add an orders UPDATE grant.
4. **order_items UPDATE is currently granted to authenticated.** The checked frontend has no direct order_items UPDATE callsite; migration revokes this grant to prevent line-item tampering.
5. **Push delivery is at-least-once, not mathematically exactly-once.** If FCM accepts a message but the subsequent database write marking it sent fails, a later retry can send a duplicate. The per-device ledger prevents normal repeat sends after a successful recorded send, but cannot atomically commit with FCM.
6. **SECURITY DEFINER ownership and FORCE RLS remain staging checks.** Confirm the new functions are owned by a trusted database role and the relevant tables are not FORCE ROW LEVEL SECURITY in a way that breaks the intended RPC behavior.
7. **Status transition compatibility remains a staging gate.** The migration adds `processing` while preserving the existing statuses, but actual delivery workflow updates must be tested after applying it.
8. **No staging execution evidence exists in this review.** New signup, checkout, both decision orders, cancellations, insufficient stock, stock decrement, repeat submissions, delivery status updates, and notification behavior remain untested.

## Decision

- Static source review: **no duplicate decision overwrite or repeated stock-decrement path identified**.
- Production go-live: **NO-GO until staging migration and end-to-end tests pass**.
- Do not apply this migration to Production based only on static review or CSV exports.
