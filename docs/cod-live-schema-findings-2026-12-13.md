# COD live-schema review — 2026-12-13

Target: `feature/supabase-admin-approval` only.
Source: user's exported Supabase read-only schema/security CSVs dated 2026-12-13.
No Supabase database changes were made.

## Confirmed live schema
- `orders.order_status` is text, NOT NULL, default `placed`.
- Existing `orders_order_status_check` permits exactly: `placed`, `accepted`, `packed`, `picked_up`, `out_for_delivery`, `delivered`, `cancelled`, `refunded`. It does NOT permit `processing`.
- `payment_method` permits `cod` and `online`; `payment_status` permits `pending`, `paid`, `failed`, `refunded`.
- Required order/customer/shop/payment/subtotal/delivery/address/GPS fields exist. New snapshot/decision/confirmation fields are absent, as expected before this draft migration.
- `order_items` has the expected columns; `product_id` is nullable and has an FK to products.
- `profiles.app_role` permits customer, shop_manager, delivery_partner, admin; `account_status` permits active, pending, suspended, disabled.
- `shops.owner_id`, `shops.approval_status`, `products.approval_status`, `selling_price`, and `stock_quantity` exist.
- Product/shop approval constraints permit pending, approved, rejected, suspended.
- User's earlier aggregate report: 1 admin + 1 shop_manager active profile, 1 approved shop, 2 approved + 2 pending products, zero orphan product/shop or order-item/product links.
- No order rows/status/payment values were returned by the user's aggregate report.

## Current security findings
- RLS is enabled on orders, order_items, products, profiles, shops (FORCE RLS is false).
- Authenticated currently has table-level INSERT on orders, order_items, and profiles.
- Existing customer INSERT policies on orders/order_items permit direct inserts under their conditions. These are bypass routes the guarded-RPC migration intends to close.
- Live `is_admin()` is SECURITY DEFINER, has empty search_path, executable by authenticated and not anon.
- No COD workflow RPCs appeared in the live export.
- The auth trigger export confirms `auth.users` has trigger `on_auth_user_created`, invoking `public.handle_new_user()` after INSERT.
- `handle_new_user()` is SECURITY DEFINER with `search_path TO ''`; it inserts a `profiles` row using the new auth user ID, defaulting role to `customer` and status to `active`, and uses `ON CONFLICT (id) DO NOTHING`. This supports the migration's plan to revoke direct authenticated INSERT on profiles, because profile creation is performed by the trusted trigger. Signup must still be tested on staging.
- The live trigger output does not verify all other signup paths or the actual function owner; retain a staging signup test before production.

## Required safeguards before production
1. Preserve every existing order status above and add `processing`; do not narrow the existing accepted set.
2. Keep the guarded COD RPC path and revoke direct authenticated INSERT on orders/order_items only after verifying RPC ownership/security and all client insert callsites.
3. The verified SECURITY DEFINER auth trigger supports revoking authenticated profile INSERT, but test a new signup on a disposable staging project first.
4. Verify manager ownership and admin checks against live function definitions.
5. Test signup, customer checkout, manager/admin decisions, cancellation, stock decrement, and existing delivery status updates on staging.
6. Do not apply the draft to production based solely on these CSVs.

## Verified auth profile trigger
The user's read-only export returned:
- Trigger: `on_auth_user_created`
- Definition: AFTER INSERT ON `auth.users`, EXECUTE FUNCTION `handle_new_user()`
- Function: `public.handle_new_user()`
- `security_definer = true`
- `function_settings = ["search_path=\\""]`
- Function inserts `(id, full_name, app_role, account_status)` into `public.profiles`, with values `(new.id, coalesce(new.raw_user_meta_data->>'full_name',''), 'customer', 'active')`, and `ON CONFLICT (id) DO NOTHING`.

