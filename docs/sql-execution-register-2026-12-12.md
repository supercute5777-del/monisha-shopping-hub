# Monisha Shopping Hub — SQL Execution Register
Date: 2026-12-12
Repository: supercute5777-del/monisha-shopping-hub
Branch: feature/supabase-admin-approval

This register distinguishes database execution evidence from GitHub draft files and deployed Edge Functions. A CSV is a snapshot at its export time, not proof that a SQL migration ran unless it directly verifies the resulting database state.

## Verified / applied

| Item | Evidence | Status | Notes |
|---|---|---|---|
| Core database schema | Supabase schema CSV exports from 2026-12-12 (15:36–15:39) | Existing schema verified; original execution history not independently established from these CSVs | Current schema includes profiles, shops, products, orders, order_items and operational tables. |
| Shop application review RPC | Prior project handoff and admin review evidence | Applied evidence reported; execution CSV not recovered in this audit pass | RPC is admin-gated and updates pending application status; it does not create a shop row. |
| Approved-shop claim | Prior project handoff: function/migration evidence | Partially verified / do not rerun blindly | Existing function and source_application_id linkage reported. Recheck current function ACL and constraints before any reapplication. |
| Guest View Security | Supabase CSV exports 16:57:21–16:58:04 | **Applied and verified** | Both guest views have security_barrier=true and security_invoker=true; anon SELECT policies exist for approved shops/products; views query successfully; 0 rows because shops/products were empty. |
| Guest catalogue schema / policies | CSV exports 16:45–16:53 | Verified snapshot | Views select only approved products attached to approved shops. RLS is enabled on shops/products. |

## Guest View Security — detailed evidence

- Earlier snapshot 16:42:45: both views had security_barrier=true but security_invoker=false.
- Earlier view config snapshot 16:55:11 also showed security_invoker absent.
- Later snapshot 16:57:21: guest_anon_read_approved_shops and guest_anon_read_approved_products policies exist.
- Later snapshot 16:57:30: both guest views returned without permission errors and had 0 visible rows.
- Latest snapshot 16:58:04: both views have security_barrier=true and security_invoker=true.

Interpretation: the later snapshot confirms the final view options and policies; the earlier exports document the pre-fix state.

## Current checkout schema facts from Supabase exports

- profiles.app_role accepts customer, shop_manager, delivery_partner, admin; account_status accepts active, pending, suspended, disabled.
- orders includes customer_id, shop_id, assigned_partner_id, order_status, payment_method, payment_status, subtotal, delivery_fee, total_amount, delivery_address, delivery_latitude, delivery_longitude, nullable delivery_otp_hash, created_at, updated_at.
- orders.delivery_fee is NOT NULL with default 0; no evidence in these schema exports establishes a ₹30 production delivery-fee policy.
- order_items includes order_id, nullable product_id, product_name_snapshot, quantity, unit_price.
- products includes updated_at, approval_status, selling_price, stock_quantity.
- orders checks permit COD/online, payment status pending/paid/failed/refunded, and order states placed/accepted/packed/picked_up/out_for_delivery/delivered/cancelled/refunded.
- delivery_otp_hash is nullable, so it is not a blocker for an initial COD order insert.
- create_cod_order(...) was not present in the preflight function lookup result at the time of export (empty result set).

## Security finding — action required before production checkout

The Supabase privilege snapshots from 16:42:45 and 16:54:24 show authenticated still has table-level DELETE and INSERT on both shops and products (and SELECT). The 15:53:06 snapshot also shows broad authenticated table privileges across operational tables. These are snapshots and do not prove every privilege remains today, but the later 16:54:24 export confirms the shops/products DELETE and INSERT grants were still present at that point.

This conflicts with the intended secure workflow (shop/product mutations should be constrained to approved manager flows and server/admin approval). Do not assume RLS alone makes broad table grants harmless. Re-audit current grants and policies before production. Do not run a blanket revoke script without reviewing required customer/manager operations.

## COD checkout draft — NOT APPLIED

GitHub file: supabase/migrations/202612120003_secure_cod_checkout_draft.sql

The preflight CSVs establish that the draft's core referenced column names and types mostly match the inspected schema. The draft also correctly checks for an active customer profile, and customer is an allowed role. However:

1. The draft hardcodes delivery fee INR 30. Database schema only proves a non-null numeric fee with default 0; it does not prove the business policy. Confirm policy before using that value.
2. The draft creates nullable customer snapshot and landmark columns. These were not present in the inspected column export, so adding them is a schema change.
3. Existing direct INSERT/DELETE grants on shops/products are separate security issues and are not fixed by this checkout RPC.
4. The draft intentionally leaves direct order/order_item inserts untouched; before launch, customer checkout must use the RPC and direct client INSERT must be restricted only after frontend migration and tests.
5. No real order test has been run. Shops/products had zero rows in the inspected snapshot; no real order should be created as a test.
6. The draft uses a single-shop cart. Multi-shop carts must be split or rejected by UI.

Status: **Do not apply yet.** The next safe work is to reconcile the current grants/policies and decide the delivery-fee rule, then update the draft and wire the customer app to Supabase Auth + RPC.

## Legacy SQL scripts — DO NOT RERUN AS-IS

The older delivery/compliance scripts conflict with the live schema naming:
- live profile role column is app_role; legacy scripts refer to role / older role constraint naming.
- live orders use assigned_partner_id and order_status; legacy script uses delivery_partner_id and status.
- live delivery_location_updates uses partner_id; legacy script uses delivery_partner_id.
- live partner_payouts uses amount, payout_status, payment_reference; legacy compliance version defines incompatible payout columns.

These must be reconciled into a new migration, not rerun.

## Not independently confirmed in this audit pass

- Exact successful execution of the original Core Database SQL file.
- Complete post-hardening privilege state for all 16 operational tables.
- Current ACLs for all security-definer functions.
- Current live status of the approved-shop claim migration and edge function beyond prior handoff evidence.
- Full real-world guest approved-vs-pending filtering (no shops/products rows existed in the captured snapshot).

## Evidence files recovered from Library

- Supabase Snippet Untitled query - 2026-12-12T153606.819.csv — table columns.
- Supabase Snippet Untitled query - 2026-12-12T153709.588.csv — remaining columns.
- Supabase Snippet Untitled query - 2026-12-12T153822.329.csv and 153923.198.csv — constraints and foreign keys.
- Supabase Snippet Untitled query - 2026-12-12T155306.919.csv — table grants snapshot.
- Supabase Snippet Untitled query - 2026-12-12T164245.687.csv — guest view options before security_invoker fix.
- Supabase Snippet Untitled query - 2026-12-12T165632.453.csv — guest anon policies.
- Supabase Snippet Untitled query - 2026-12-12T165721.556.csv — guest view row counts.
- Supabase Snippet Untitled query - 2026-12-12T165804.404.csv — final guest view options.

## Latest read-only security audit — 2026-12-12 17:07–17:09

Evidence: eight newly uploaded Supabase CSV exports:
- 17:07:52 — RLS state (17 public tables).
- 17:08:08 — RLS policies (39 rows).
- 17:08:24 — table-level grants (65 rows).
- 17:08:43 — column-level grants (100 rows; export is capped/incomplete for a full inventory).
- 17:09:01 — effective table privileges (34 rows).
- 17:09:19 — security-definer function ACLs (7 rows).
- 17:09:36 — default privileges (6 rows).
- 17:09:55 — guest view settings (2 rows).
- The ninth function lookup returned “Success. No rows returned”; this is consistent with no matching create_cod_order function being found, not a migration success.

### Findings supported by these exports

1. RLS is enabled on all 17 listed public tables. FORCE RLS is false on all 17. This alone does not prove every operation is safe; table grants and policies must be considered together.
2. There are 39 policies. Policies are present for admin-only management and owner/participant access, but several tables have no DELETE policy. RLS therefore blocks authenticated DELETE on those tables despite the broad table-level DELETE grant.
3. Table-level grants show authenticated has broad INSERT/SELECT/UPDATE/DELETE on most operational tables. Specifically, shops and products have authenticated INSERT, SELECT, DELETE (no table-level UPDATE shown); profiles has INSERT, SELECT, DELETE; orders has INSERT, SELECT, DELETE (no UPDATE shown); order_items has INSERT, SELECT, DELETE (no UPDATE shown). Guest views have SELECT for anon and authenticated. shop_applications has SELECT for authenticated.
4. Effective privilege output confirms authenticated can_delete=true for all 16 base tables represented; can_insert=true for most, with shop_applications false; can_update=true on most except orders/products/profiles/shops; can_truncate=false throughout. These are SQL privilege checks, not proof that RLS permits a particular row operation.
5. Function ACL output lists seven SECURITY DEFINER functions. Six have restricted execute ACLs. rls_auto_enable() has PUBLIC:EXECUTE and search_path=pg_catalog; review whether this helper is still needed and whether PUBLIC execution is intentional before changing it.
6. Default-privilege export shows a supabase_admin grantor entry giving anon and authenticated broad default privileges on future public sequences, functions and tables. A separate postgres grantor entry shows anon/authenticated default table privileges Dxtm (TRUNCATE, REFERENCES, TRIGGER), and no default function/sequence grants. Do not change Supabase-managed defaults without confirming ownership and intended platform behavior.
7. Both guest views retain security_barrier=true and security_invoker=true, with anon/authenticated SELECT grants and the expected approved-only filters.
8. create_cod_order was not found by the final lookup; the COD migration remains NOT APPLIED.

### Remediation decision — no database mutation authorized or performed

Do NOT run blanket REVOKE statements yet. RLS policies and table grants must be reconciled table-by-table with the app's actual client operations. In particular, orders and order_items currently have customer INSERT policies; products and shops have owner INSERT policies; complaint and delivery tables have role-specific INSERT policies; admin management tables use ALL policies guarded by is_admin(). Removing INSERT/UPDATE broadly before the frontend is migrated could break existing flows. DELETE grants are broader than the visible policy set, but revocation should still be validated against actual app behavior and any service/admin workflow.

Safe next engineering task: create a least-privilege permission migration only after the column-grant export is complete (the current CSV has exactly 100 rows and may be truncated), the table owners/default-privilege owners are confirmed, and frontend mutations are mapped. Preserve Supabase Data API and do not alter main branch. No SQL in this audit pass changed database data, schema, grants, policies, or functions.


## Follow-up audit work — 2026-12-12

The 17:08:43 column-privilege CSV contains exactly 100 rows and covers only audit_logs, cod_ledger, complaint_responses, and complaints. It is therefore a partial export, not a complete column-grant inventory. No conclusions about column grants on the remaining tables should be drawn from it.

A grouped, read-only query was added at `docs/supabase-column-grants-complete-audit.sql`. It aggregates granted column names by table, grantee and privilege, and separately reports table owners/RLS flags. This is intended to avoid the SQL Editor's 100-row display/export cap. It has NOT been run yet.

No permission-remediation migration has been created or applied. The current grants/policies are not sufficiently mapped to frontend operations, and changing defaults owned by supabase_admin may be unsafe. Next prerequisite: run the grouped audit query and inspect the complete results before drafting narrowly scoped revokes. Preserve Data API and the feature branch only.


## RLS policy definition export — 2026-12-12 17:18:26

Source: uploaded CSV `Supabase Snippet Untitled query - 2026-12-12T171826.401.csv`, 39 rows, columns include policy name, permissive, roles, command, USING and WITH CHECK expressions.

Policy inventory confirms authenticated policies:
- Admin-gated ALL policies: cod_ledger, partner_order_offers, partner_payouts, role_policies.
- Customer INSERT policies: orders and order_items.
- Related-party SELECT policies: orders, order_items, complaints/responses, delivery events/location, COD ledger, partner offers/payouts.
- Shop owner INSERT/UPDATE policies: shops and products; read policies limit public/owner/admin visibility.
- Profile self UPDATE; delivery partner profile self INSERT and admin UPDATE; policy acceptance self INSERT.
- Complaint self INSERT and admin UPDATE.
- Delivery location INSERT is restricted to the assigned partner and order states picked_up/out_for_delivery.
- Delivery event INSERT checks actor_id=self; complaint response INSERT checks responder_id=self and involvement in the related complaint.
- Guest anon SELECT policies exist only for approved shop/product records.

No DELETE policy appears in this 39-row policy inventory. Thus the broad table-level DELETE grants seen in prior privilege exports are not paired with a permissive DELETE RLS policy in this snapshot; RLS should deny those row deletes for authenticated users, but unnecessary grants should still be reviewed and narrowed after checking all client/server workflows.

Important: the order INSERT policy checks customer_id=self; order_items INSERT policy is scoped through ownership of the parent order. Those policies do not by themselves enforce server-calculated prices, stock locking, COD-only payment, or atomic checkout. A secure checkout RPC and frontend migration are still needed.

No SQL changes were performed from this policy audit. This policy snapshot plus the table/column privilege snapshots are evidence for a future narrowly scoped permission migration, not authorization to apply blanket revokes.
