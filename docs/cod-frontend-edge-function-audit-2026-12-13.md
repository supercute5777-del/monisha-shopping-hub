# COD workflow frontend and Edge Function audit — 2026-12-13

Branch reviewed: `feature/supabase-admin-approval`.
No production database or deployment changes were made.

## Frontend callsites checked

### Customer app (`index.html`)
- Checkout calls `/rest/v1/rpc/create_cod_order_with_location` and sends item list, customer name/phone, address, latitude/longitude, and optional landmark.
- Checkout checks the RPC response for an `order_id`.
- Customer order history reads `/rest/v1/orders` filtered by the signed-in customer's ID.
- Customer session setup reads `/rest/v1/profiles`; it does not insert or update profiles.
- No direct `/rest/v1/orders` INSERT call was found.
- No direct `/rest/v1/order_items` INSERT/UPDATE call was found.
- No direct `/rest/v1/profiles` INSERT call was found.

### Shop manager app (`index.html`)
- Manager order list reads `/rest/v1/orders` filtered by the manager's shop ID.
- Manager decision is sent to Edge Function `decide-cod-order` with actor `shop_manager`; the Edge Function calls `shop_decide_cod_order` using the caller JWT.
- No direct manager order INSERT or order_items write was found in the inspected customer/manager page.

### Admin app (`admin.html`)
- Admin COD order list reads `orders`.
- Admin decisions and push retry are sent to Edge Function `decide-cod-order`.
- The Edge Function uses the caller's JWT for `is_admin()` and `admin_decide_cod_order`; the service-role client is used only for the private push outbox, device ledger, and delivery dispatch.

## Security design alignment

- The current customer checkout callsite is aligned with revoking direct authenticated INSERT on `orders` and `order_items`, provided the RPC is installed and granted first.
- The verified `on_auth_user_created` trigger invokes `public.handle_new_user()`, which is SECURITY DEFINER with empty search_path and inserts the profile. This supports revoking direct authenticated INSERT on `profiles`; staging signup test remains mandatory.
- The manager decision RPC checks active `shop_manager` role and verifies `shops.owner_id = auth.uid()`; it does not trust a client-supplied shop ID.
- The admin decision RPC calls `public.is_admin()`.
- The Edge Function validates the caller's JWT with `auth.getUser(accessToken)` and retains the caller JWT for role-checking RPCs.
- The migration revokes public/anon execute on its new functions and grants authenticated execute only to the three public entry RPCs; the internal finalizer is not granted to authenticated.

## Important unresolved production gates

1. Apply the migration only on a disposable staging project first; no database tool is connected in this session.
2. Verify the exact live RLS SELECT policies still permit customer, manager, and admin order reads after migration.
3. Test an actual new signup after profile INSERT revoke.
4. Test customer COD checkout end-to-end; the new RPC and columns do not exist in the live schema export yet.
5. Test manager decision, admin decision, cancellation, insufficient stock, and stock decrement.
6. Test delivery status updates after the order status constraint changes.
7. Configure Firebase secrets privately in Supabase Edge Function settings and deploy the Edge Function before expecting push delivery.

## Important caveat
This review is based on the checked-in frontend/Edge Function source and the user's exported live schema CSV. It is a static source review, not a live Supabase execution, RLS simulation, Edge Function deployment, or end-to-end order test. Do not mark COD as production-ready yet.
