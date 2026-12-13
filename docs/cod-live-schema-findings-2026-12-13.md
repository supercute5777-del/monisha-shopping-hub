# COD live-schema review — 2026-12-13

Target: `feature/supabase-admin-approval` only.
Source: user's exported Supabase read-only schema/security CSV dated 2026-12-13.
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
- The export does not include trigger definitions or the full body/security settings of the auth profile-creation trigger. It does NOT prove that revoking authenticated INSERT on profiles is safe for signup.

## Required safeguards before production
1. Preserve every existing order status above and add `processing`; do not narrow the existing accepted set.
2. Keep the guarded COD RPC path and revoke direct authenticated INSERT on orders/order_items only after verifying RPC ownership/security and all client insert callsites.
3. Do not revoke authenticated INSERT on profiles until the auth.users trigger is inspected and verified SECURITY DEFINER with a safe search_path; test signup on a disposable staging project.
4. Verify manager ownership and admin checks against live function definitions.
5. Test signup, customer checkout, manager/admin decisions, cancellation, stock decrement, and existing delivery status updates on staging.
6. Do not apply the draft to production based solely on this CSV.

## Immediate read-only query: auth profile trigger

```sql
SELECT
  t.tgname AS trigger_name,
  pg_get_triggerdef(t.oid, true) AS trigger_definition,
  p.oid::regprocedure AS function_signature,
  p.prosecdef AS security_definer,
  p.proconfig AS function_settings,
  pg_get_functiondef(p.oid) AS function_definition
FROM pg_trigger t
JOIN pg_class c ON c.oid = t.tgrelid
JOIN pg_namespace n ON n.oid = c.relnamespace
JOIN pg_proc p ON p.oid = t.tgfoid
WHERE n.nspname = 'auth'
  AND c.relname = 'users'
  AND NOT t.tgisinternal;
```

This query is read-only. Review it before changing profile INSERT privileges.
