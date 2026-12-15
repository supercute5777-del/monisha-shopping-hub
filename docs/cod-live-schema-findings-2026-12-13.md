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



## Follow-up security exports reviewed after the initial audit

The user supplied additional read-only exports after the initial review:

### RLS policies
- `orders_insert_customer`: customer INSERT policy exists.
- `orders_read_related`: related customer/shop manager/delivery partner/admin read policy exists.
- `orders_update_related_admin`: update policy exists for the related operational roles/admin.
- `order_items_insert_customer`: customer INSERT policy exists.
- `order_items_read_related`: related-party read policy exists.
- `profiles_read_self_or_admin`: self/admin read policy exists.
- `profiles_update_self`: self-update policy exists.

### Table grants
- `authenticated` has INSERT and SELECT on `orders`.
- `authenticated` has INSERT, SELECT, and UPDATE on `order_items`.
- `authenticated` has INSERT, SELECT, and UPDATE on `profiles`.
- No `anon` grants were returned for these tables.
- The proposed migration removes authenticated INSERT on orders/order_items/profiles and UPDATE on order_items. Existing order UPDATE grants are intentionally not changed.

### Function and trigger review
- The live function export showed `admin_review_product`, `admin_review_shop_application`, `current_app_role`, `is_admin`, `msh_enforce_manager_product_update`, and `rls_auto_enable` as SECURITY DEFINER functions in the inspected result.
- `msh_enforce_manager_product_update` has a BEFORE UPDATE trigger on `public.products`.
- Event trigger `ensure_rls` is enabled and invokes `rls_auto_enable()`.
- The auth trigger export confirms `auth.users` AFTER INSERT invokes `public.handle_new_user()`. The function is SECURITY DEFINER with an empty search_path and inserts the customer profile.
- The function privilege listing included anon EXECUTE visibility for `msh_enforce_manager_product_update` and `rls_auto_enable`; these are trigger/event-trigger functions, and the listing alone does not establish that anon can invoke their trigger events directly. Do not change those grants without separate dependency review.

### Current go/no-go
- Static review supports the design of revoking direct authenticated INSERT from orders/order_items/profiles after the guarded RPCs are installed.
- Static review supports revoking authenticated UPDATE on order_items because the inspected customer/manager frontend has no direct order_items write callsite.
- **Still not approved for production:** there is no disposable staging project execution evidence. A new signup, guarded COD checkout, manager/admin decisions, cancellation, stock decrement, repeat-call idempotency, and existing delivery updates must be tested on staging first.
- No database migration has been applied. The checked-in COD migration remains a draft.
