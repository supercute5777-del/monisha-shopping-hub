# Customer App Backend Gap Audit

Branch reviewed: `feature/supabase-admin-approval`
File reviewed: `index.html`
Review date: 2026-12-11

## Executive finding

The customer-facing page is currently a front-end demo, not yet a production-connected shopping app. The page contains hard-coded sample products and shops, and its cart, orders, applications, customer/manager sessions, reviews, delivery partner records, COD ledger, and audit log are stored in browser `localStorage`. This means data is local to one browser/device and is not shared with the Supabase database or other users.

This audit is documentation only. It does not change the app code, database, Cloudflare settings, or the `main` branch.

## Evidence observed in index.html

- Product catalogue is declared as a fixed JavaScript array (`products`).
- Shop catalogue is declared as a fixed JavaScript array (`shops`).
- Shop product lists are declared in a fixed object (`shopProducts`).
- Customer and manager state is loaded from `localStorage` keys `msh_customer` and `msh_manager`.
- Cart and order state are loaded from `msh_cart` and `msh_orders`.
- Shop applications and pending products are loaded from `msh_apps` and `msh_pending_products`.
- Reviews, complaints, delivery partner state, partner earnings, COD ledger, and audit log are also stored in `localStorage`.
- The save routine writes these values back to browser storage.
- The visible product UI labels sample products as demo content.

## What this means

1. A customer using another phone/browser will not see the same cart or order history.
2. A shop manager cannot yet manage a shared live catalogue through a verified server-side role boundary.
3. Orders and COD records are not yet a shared, auditable server record.
4. Demo shops/products must not be represented as real approved businesses or live inventory.
5. Browser storage must not be treated as authentication, authorization, or an authoritative business database.

## Recommended implementation order

### A. Establish verified backend contracts first
- Confirm actual tables, columns, foreign keys, constraints, and RLS policies before writing client queries.
- Keep guest reads limited to approved/active shops and published/approved products.
- Keep customer writes limited to the authenticated customer's own cart/orders.
- Keep manager writes limited to the manager's approved shop.
- Keep admin-only actions behind an audited server-side function/RPC with strict role checks.
- Never put Supabase service-role secrets in browser code.

### B. Replace demo catalogue reads
- Load approved shops from a safe public view or narrowly scoped read API.
- Load approved products from a safe public view or narrowly scoped read API.
- Keep a clear loading, empty, and error state.
- Remove or clearly label hard-coded demo records after live reads are verified.

### C. Make cart and checkout durable
- Define whether guest cart is local-only until login, then merge into the authenticated customer's cart.
- Persist customer cart server-side after login.
- Create COD orders using a server-side transaction that validates price, stock, shop status, delivery address, and totals.
- Do not trust prices or totals sent by the browser.

### D. Add operational flows
- Shop manager product submission and admin product approval.
- Order status lifecycle and cancellation rules.
- Delivery partner onboarding, assignment, acceptance, delivery proof/status.
- COD collection and reconciliation ledger with server-side audit events.
- Complaint handling and customer support.

### E. Test before release
- Test guest browsing without login.
- Test cross-device login and cart/order persistence.
- Test that customers cannot read or modify another customer's records.
- Test that managers cannot access another shop's records.
- Test that non-admin users cannot approve shops/products or alter roles.
- Test COD totals and status transitions.
- Test mobile layouts, slow network, empty states, and recovery/error paths.

## Next safest development task

Do not wire the customer page directly to guessed table names. First capture the current live schema and RLS policy results for the product, shop, cart, and order tables. Then implement one verified read path (approved shops/products) before adding checkout writes.
## Update — guest catalogue integration added

After the read-only checks of the two existing guest views, the customer page (index.html) was updated on feature/supabase-admin-approval to fetch:
- public_guest_shops
- public_guest_products

The page uses the existing Supabase project URL and browser publishable key, sends read-only REST requests, maps product shop_id values to their shop, renders HTTPS product images, and displays loading/success/error status. On a read failure it clears the hard-coded sample catalogue instead of presenting sample inventory as real approved listings. Existing cart/order localStorage logic was not migrated by this change.

### Verification boundary

- The code is committed to the feature branch.
- Static source checks confirmed the two view names, product-to-shop mapping, HTTPS image rendering, error handling, and that the existing cart storage code remains.
- No browser runtime test or Cloudflare deployment test has yet been completed. Do not describe this as live/production verified until the test site is opened and the catalogue successfully loads.
- Cart, checkout, customer authentication, orders, reviews, manager tools, delivery workflows, and admin approval are still not made server-backed by this catalogue-only change.
