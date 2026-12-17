# Monisha Shopping Hub — Persistent Project Handoff
Last updated: 2026-12-15 (Asia/Kolkata) — COD decision workflow audit

> **Purpose:** This file is the continuity record for future ChatGPT conversations. At the start of every new chat about this project, read this file first, then verify the live GitHub branch, latest commits, GitHub Actions and Staging Supabase state before continuing. Do not ask the user to repeat project history already recorded here. Update this file after every substantial work batch.

## 1. Mandatory operating rules
- User communicates in Bengali and has no coding experience. ChatGPT should do the coding/backend work; user uses Android Chrome only.
- Do substantial related work in batches. Do not send repetitive progress messages or ask for tiny tests after each change. Give one consolidated update after meaningful work.
- Do not claim a change is complete until verified.
- **Main branch development is explicitly authorized. Do not modify Production or deploy the Production Worker without separate explicit permission.**
- Work directly on GitHub branch `main` and Supabase Staging project. Production changes require separate explicit permission.
- Preserve existing app design/features and avoid destructive DB/schema changes.
- COD first; online payments later. Free services first.
- When the user says “করো”, continue the next unfinished project work from this handoff without asking them to restate it.

## 2. Project and infrastructure
- App: Monisha Shopping Hub, local multi-vendor e-commerce Android-first, Bengali + English.
- GitHub: https://github.com/supercute5777-del/monisha-shopping-hub
- Owner: `supercute5777-del`
- Current working branch: `main`. Feature branch is historical; do not continue it unless the user asks.
- Test Worker: `monisha-shopping-hub-test`
- Test URL: https://monisha-shopping-hub-test.supercute5777.workers.dev/
- Production Worker: `monisha-shopping-hub` — do not alter.
- Cloudflare deployment is linked through GitHub Actions. Wrangler config serves assets from `./public`; inspect workflow asset preparation before assuming which source files are published.
- Supabase Staging ref: `hagyetelvyadnuqtqxlr` (ACTIVE_HEALTHY).
- Supabase Production ref: `ssmmwvzmrxmpvteamhgo` (ACTIVE_HEALTHY).
- Old unused Supabase project: `ygjaagnbjapqrgrfgidf` (inactive).
- Admin email: `supercute5777@gmail.com`.
- Never put secrets, service-role keys, Firebase private keys, passwords, or Turnstile secret values in this file.

## 3. Current GitHub state — verify live before continuing
Historical branch: `feature/supabase-admin-approval`; current branch: `main`.

Recent commits:
- `0047369e148c65f12da88c7a98fb0a653271b037`: corrected customer COD order submission message so it does not falsely claim auto-confirmation or a fixed delivery fee.
- `2a84e2605f47a653d278ebe4bc3586ccb183a876`: attempted AVIF removal but introduced a malformed JS object literal; **this commit's validation failed**. It was subsequently corrected.
- `080eb61d0c98565761525319241022afce6a2ee1`: fixed malformed image extension mappings; accepted image types aligned to JPEG/PNG/WebP. Both validation and Test Worker deployment completed successfully:
  - Validation run `49499797853`: success.
  - Test deployment run `49499797840`: success.
- `f6f871f8318332d2f6f14c5d776ae962fa461e92`: added cleanup of uploaded product image if the legacy Manager product insert fails. At last check:
  - Validation run `49500046794`: in progress.
  - Test deployment run `49500046851`: in progress.
- `04782304806901e15cd8b4eeec712a4edd68ba76`: corrected customer order timeline fallback. If order status is `placed`, show “দোকান ও Admin-এর সিদ্ধান্তের অপেক্ষায়”; otherwise show “এখনও কোনো ট্র্যাকিং আপডেট নেই।” At last check deployment run `49500080068` was queued. Check whether a validation run was created and inspect both latest workflow outcomes.

**Important:** A successful deploy of the earlier commit does not mean the latest commit is deployed. Always query current branch head and latest Actions runs first.

## 3A. Latest COD decision workflow work (2026-12-15)
- Found that the Staging COD decision RPCs `shop_decide_cod_order(uuid,text)` and `admin_decide_cod_order(uuid,text,numeric)` were not executable by the `authenticated` role, although the authenticated `decide-cod-order` Edge Function calls them using the caller JWT. This would block legitimate decisions.
- Applied Staging migration `grant_guarded_cod_decision_rpcs` granting EXECUTE only on those two guarded SECURITY DEFINER functions to `authenticated`. Both functions validate caller identity and role internally. Confirmed:
  - authenticated EXECUTE: true for both decision RPCs.
  - anon EXECUTE: false for both.
  - `finalize_cod_order_decisions` remains not executable by authenticated or anon directly.
- Added matching repository migration: `supabase/migrations/202612150001_grant_guarded_cod_decision_rpcs.sql`.
- Connected Manager COD order cards to the authenticated `decide-cod-order` Edge Function. Manager can now choose “পণ্য আছে — গ্রহণ করুন” or “পণ্য নেই — বাতিল করুন” on a newly placed order; backend enforces shop ownership and manager role. Manager order query now fetches the decision fields.
- Connected Admin COD order cards to the existing Admin decision function. Admin can now Confirm (enter delivery fee) or Cancel a newly placed order; backend verifies Admin role.
- Latest frontend commits:
  - `e9fd2496874d875b56ab701c994a624aa976b461`: Manager COD decision UI and Edge Function call.
  - `a7a07580bdd4aa78ee36c5b500e581a74038912c`: Admin COD decision buttons and handlers.
  - `a912687929eca96b0b25847545eea57c5cd4fee7`: checked-in Staging grant migration SQL.
- Workflow run status at handoff update: validation and Test Worker deployment for Admin commit `a7a07580...` were still in progress; newer commits will have new runs. Recheck latest head and runs before reporting success.
- No live customer/shop decision was submitted; no real order was modified. Staging schema permission migration only; Production untouched.

## 4. Recent frontend changes
- Customer COD confirmation wording is truthful: order is submitted and awaits shop/Admin decision; final delivery fee/total are shown in order details.
- Product image uploads accept JPEG, PNG and WebP only (not AVIF), max 5 MB.
- Legacy Manager product upload now tracks uploaded image object path and attempts to delete the uploaded image if the product database insert fails, preventing orphaned Storage files.
- Customer order tracking no longer displays a misleading “অর্ডার কনফার্ম হয়েছে” fallback for a newly placed order.

## 5. App architecture and important files
- `index.html`: Customer app and Manager app code (large single-page HTML/JS).
- `admin.html`: Admin dashboard.
- `delivery.html`: Delivery Partner app.
- `production/public/index.html` and `production/public/admin.html`: older production snapshots; do not casually overwrite or assume they are deployed.
- `scripts/validate_html_scripts.py`: inline JS validation.
- Wrangler config: `wrangler.jsonc`, assets directory `./public`, binding `ASSETS`, `run_worker_first: true`.
- GitHub Actions:
  - `.github/workflows/validate.yml`
  - `.github/workflows/deploy-test-worker.yml`

## 6. Features and backend already present (Staging audit)
Staging project `hagyetelvyadnuqtqxlr`:
- 28 public tables audited; all had RLS enabled.
- Views `public_guest_products` and `public_guest_shops` use security barrier and security invoker; anonymous guest catalogue reads worked.
- Edge Functions active:
  - `submit-shop-application` v2 (verify_jwt=false)
  - `dispatch-delivery-partner-push` v2
  - `test-customer-push` v6
  - `claim-approved-shop` v3
  - `dispatch-order-status-push` v2
  - `dispatch-order-workflow-push` v1
  - `decide-cod-order` v5
- Storage buckets:
  - `complaint-evidence`: private, max 5 MB, JPEG/PNG/WebP.
  - `product-images`: public, max 5 MB, JPEG/PNG/WebP.
- Complaint photo storage is restricted to the authenticated user's folder; owner/admin read access. Product image uploads restricted to the active approved shop manager's own shop.
- Customer complaints support up to 3 photos, signed URL display, customer reply, and admin review.
- Customer complaint RPCs:
  - `customer_submit_complaint(p_complaint_type text,p_description text,p_order_id uuid default null,p_image_paths text[] default '{}')`
  - `customer_reply_to_complaint(p_complaint_id uuid,p_message text,p_image_paths text[] default '{}')` (plus older 2-arg overload)
  - `customer_list_own_complaints(p_limit integer default 50)`
- Admin complaint RPCs:
  - `admin_list_complaints(p_limit integer default 100)`
  - `admin_review_complaint(p_complaint_id uuid,p_decision text,p_admin_note text default null)`
  - Admin decisions accepted: `under_review`, `resolved`, `rejected`, `awaiting_response`.
- Order creation RPC: `create_cod_order_with_location(...)`; validates active customer, name/phone/address/coordinates, and reserves stock at creation.
- Manager 28-day sales RPC: `manager_get_28_day_sales()`; scopes to active approved manager's own shop.
- Other important RPCs include `shop_decide_cod_order`, `admin_decide_cod_order`, `finalize_cod_order_decisions`, `delivery_partner_complete_with_otp`, `shop_complete_order_with_otp`, `partner_confirm_cod_cash_collected`, finance/payout RPCs.
- Orders use column `order_status`, not `status`.
- `finalize_cod_order_decisions` must not decrement stock a second time; stock is reserved by order creation.
- The manager/admin COD decision RPCs are SECURITY DEFINER with internal role guards. Earlier direct authenticated EXECUTE grants were not found; do not blindly change grants. Inspect actual Edge Function/frontend call path first.
- Push workflow Edge Function authenticates caller, checks active profile and access to order, reads pending/failed workflow events, then sends Firebase FCM. Event rows alone do not prove notifications were delivered.

## 7. Existing UI flows and audit notes
### Customer app
- Customer auth/session stored in `msh_customer_auth`; customer order history reads live `orders` and `delivery_events`.
- `placeOrder` calls `create_cod_order_with_location`, supports single-shop cart, validates UUID product IDs, customer session and location.
- Customer complaints and photo uploads exist.
- Push token registration and notification status UI exist. Previous user reported notification permission flow hanging; continue investigating only with actual logs/code evidence.
- OTP for delivery is issued via `customer_issue_delivery_otp`.

### Manager app
- Backend Manager dashboard has product submission/list, order list/decision flow, payouts and 28-day earnings.
- Product approval pending until Admin approves.
- Manager profile/update options and older/local fallback manager flow coexist; inspect carefully before modifying.
- Manager earnings uses `manager_get_28_day_sales`.
- There are two product submission flows in `index.html`: a legacy form and newer backend form. The legacy form upload cleanup was just improved.

### Admin app
- `admin.html` has separate shop application and product approval areas, COD/orders, payouts/finance, complaints and delivery partner sections.
- Complaint list renders up to 150 items and signed photo URLs; review action updates complaint status.
- Finance/COD cash received and partner/shop payout functions exist.
- Admin dashboard uses RPCs such as `admin_get_finance_summary`, `admin_get_partner_payouts`, `admin_get_cod_remittances`, `admin_get_shop_payouts`, `admin_list_complaints`, `admin_review_complaint`.

### Delivery Partner app
- Dashboard, availability, offer accept/decline, pickup, out-for-delivery, location update, delivery OTP completion, COD ledger and cash collection confirmation flows exist.

## 8. Known outstanding work / risks
- Continue end-to-end audit of Manager COD decision calls and Admin COD decision calls; confirm the frontend/Edge Function path actually works with current grants and RPCs. Do not patch grants without evidence.
- Verify customer order history and status messages match the two-party decision workflow.
- Investigate push notifications end-to-end (token registration, event creation, dispatch, FCM result, delivery status). Existing event rows are not sufficient proof.
- Confirm manager product edit flow, profile/settings options, and all image upload paths work consistently.
- Verify complaint thread/photo UI and Admin signed-photo rendering across customer/Admin views.
- Inspect workflow `prepare public website assets` and ensure latest root files are what Test Worker publishes.
- Security Advisor previously warned leaked password protection disabled; review Auth setting but do not change production.
- SECURITY DEFINER authenticated execute warning affected many functions; do not indiscriminately revoke/change because internal role guards and app flows rely on them.
- Staging data snapshot at audit: 3 orders (two delivered/paid, one processing/pending), 2 complaints, 4 customer push tokens, zero `order_push_outbox` and `order_push_deliveries`; `shop_payouts` zero and `shop_legacy_payouts` two. Re-query before using as current facts.
- Earlier reports included SMS OTP not received and password reset email/link issues; investigate only when relevant to the active task.

## 9. Next session startup checklist (must do before asking user anything)
1. Read this file fully.
2. Query GitHub branch head for `main`; use Main for all ongoing code changes.
3. Fetch latest commits and GitHub Actions runs for latest commit(s); inspect job logs if any failed.
4. Confirm Test Worker deployment commit and whether latest commit is live.
5. Re-check Staging Supabase schema/function signatures and Edge Function versions only as needed for the next task.
6. Resume from the latest outstanding work on `main`; do not repeat completed audits. Do not repeat completed tasks.
7. After each meaningful batch, update this file with commit SHA, workflow status, Staging changes, verified results, and next steps.

## 10. User communication
- Give one concise Bengali update after a meaningful batch.
- Avoid narrating every tiny action.
- Do not ask the user to test until the related code work is complete and a consolidated test pass is ready.
- If a user test is truly needed, give one grouped checklist with exact links and steps.


## 11. COD + push audit follow-up (2026-12-15, latest verified)
- Verified live branch head is `21e70d4a437bb000a1d52a7a04f9579cdeff13cb`.
- For that exact commit, GitHub Actions:
  - Validation run `49500818672`: completed `success`.
  - Test Worker deployment run `49500818838`: completed `success`.
- Staging Edge Function `decide-cod-order` is ACTIVE, version 5, `verify_jwt=true`.
- Source review confirms:
  - Caller JWT is retained for the guarded shop/admin RPC call.
  - Shop actor accepts only `available` / `unavailable`; Admin actor accepts only `confirm` / `cancel`, and Admin confirmation requires a numeric delivery fee between 0 and 100000.
  - When the decision RPC creates an outbox record, the Edge Function reads customer devices, creates per-device delivery rows idempotently, and dispatches FCM. If the second party has not decided, it returns `waiting_for_second_decision`. If no device is registered, it returns `pending_no_registered_device`.
  - Admin-only `retry_push` path checks `is_admin()` and does not change order decisions.
- Re-read `finalize_cod_order_decisions(uuid)`: it waits until both shop and Admin decisions exist; cancels if shop marks unavailable or Admin cancels; waits for delivery fee if not set; revalidates order items/product/shop approval; otherwise sets customer confirmation to confirmed and order status to accepted. It queues a customer push notification for confirmed/cancelled outcomes. Stock is not decremented again.
- Current Staging read-only snapshot during this audit:
  - 3 orders total: 2 delivered with customer confirmation confirmed; 1 older order processing with Admin decision confirm but shop decision NULL and customer confirmation pending.
  - 4 customer push tokens registered.
  - 0 rows in `order_push_outbox`, 0 in `order_push_deliveries`, 19 `delivery_events`.
  - This is not an end-to-end success test: no fresh order with both decisions was available, and no real order was changed. Do not treat the older processing order as a safe test record or mutate it.
- No change was made to Staging data in this follow-up audit. Production and Main remain untouched.
- Next work: inspect customer order status rendering and Manager/Admin response handling against the actual RPC return shapes; review push token freshness and service worker display path. Then prepare one controlled end-to-end test using a newly created disposable Staging order and authorized test accounts, only when safe test identities/data are available. Do not use a real customer order.


## 12. Customer tracking + COD push dispatch audit (2026-12-15)
- Reviewed current customer order UI, Manager COD UI, Admin COD UI, firebase-messaging-sw.js, and push registration flow.
- Found customer order cards fetched customer_confirmation_status but not the shop/Admin decision columns. Therefore the customer could not see the two separate decisions even though Manager/Admin panels had them.
- Updated index.html to fetch shop_availability_decision and admin_order_decision, and show a Bengali decision summary on each customer order card:
  - Shop availability decision.
  - Admin confirmation/cancellation decision.
  - Final customer confirmation state.
  - Existing event timeline remains visible.
- Found Admin COD decision handler invoked decide-cod-order (which itself dispatches the queued final-decision push) and then separately invoked both dispatch-order-status-push and dispatch-order-workflow-push. This could send redundant or contradictory notifications for the same decision.
- Updated admin.html to rely on the authoritative decide-cod-order response and display its push state accurately (sent, waiting_for_second_decision, pending_no_registered_device, or queue pending) instead of launching two additional push dispatches.
- Reviewed the service worker: it correctly handles notification clicks, displays data-only background FCM messages, and avoids duplicate display when a notification payload exists. Frontend foreground listener uses showNotification for data-only messages. Push registration requests permission, registers the root service worker, obtains a token with the VAPID key, and upserts it per customer/device.
- No notification was sent and no live order/data was changed during this code audit.
- Commits:
  - 6369e1746f3373166d2eab7e0862f22d769bef2d: customer order tracking decision visibility.
  - db4f898276286c813fc6b1f62ff949ce2ff00ca6: avoid duplicate Admin COD push dispatch.
- Workflow status at handoff update:
  - Validation run 49501900029 for customer UI commit: success.
  - Test Worker deploy run 49501900031 for customer UI commit: in progress at last check.
  - Validation run 49501918547 for latest Admin commit: in progress.
  - Test Worker deploy run 49501918520 for latest Admin commit: in progress.
- Next: wait for latest validation/deploy, inspect final deployment; continue push token freshness/FCM error handling review and Manager/Admin status messages. Then run a safe controlled staging-only order test if authorized test identities and a disposable test product are available. Do not mutate existing customer orders.


## 13. COD pending-state recovery improvement (2026-12-15)
- Read live Staging definitions of shop_decide_cod_order and admin_decide_cod_order. Both only require customer_confirmation_status='pending' and their own decision column to be NULL; neither requires order_status='placed'.
- Found Manager and Admin buttons were displayed only when order_status='placed'. This hid the decision buttons for a pending order whose status was already processing, even though the backend still allowed the missing party to decide. The Staging snapshot contains exactly such a legacy/pending row (Admin confirm, shop decision NULL, customer confirmation pending); it was not changed.
- Updated Manager and Admin UI controls to show the missing party's decision button whenever customer_confirmation_status is pending and that party's decision is still NULL, matching the actual backend guard.
- Updated Customer order status label so a pending two-party confirmation is displayed as “দোকান ও Admin-এর সিদ্ধান্তের অপেক্ষায়” even if a legacy order_status value says processing; detailed separate decision states are also shown.
- Commit SHAs:
  - 89ed1061966c05362dd48c52ad7412c9bd65147a: customer pending status label + Manager action condition.
  - 92711c45eadfce9c7f363fddff05c1e9b2c1b396: Admin action condition.
- No order data was updated; this change only aligns frontend visibility with existing backend guards.
- Validate and deploy the latest branch head before asking for any test.


## 14. Push token cleanup and retry-safety improvement (2026-12-15)
- Audited live Staging and repository source for `dispatch-order-status-push` and `dispatch-order-workflow-push`.
- Found expired Firebase Web Push tokens were retained when FCM returned a structured `UNREGISTERED` token error. Both dispatchers could keep retrying those dead tokens.
- Updated both dispatchers to remove only the exact affected `customer_push_tokens` row, guarded by token row id, owning customer id, and exact FCM token. The code deletes only when FCM's structured error details explicitly contain `errorCode: UNREGISTERED`; it does not delete tokens for generic `INVALID_ARGUMENT` or transient errors.
- Changed event retry behavior when at least one device accepts a notification: mark the event sent (FCM accepted) and retain any partial-device error text, rather than marking the whole event failed and resending to devices that already accepted it. This prevents avoidable duplicate notifications on the next retry. It does not claim handset delivery; FCM acceptance is the recorded success boundary.
- Updated source files in GitHub:
  - `f247e023e647aa1e4fe11b89c37c9aa73c5e9d2d`: `dispatch-order-status-push`.
  - `278e9dd45b0d9557a5bd3ffae89a3d202b9eb89e`: `dispatch-order-workflow-push`.
- Deployed both to Staging only:
  - `dispatch-order-status-push` ACTIVE v3, verify_jwt=true.
  - `dispatch-order-workflow-push` ACTIVE v2, verify_jwt=true.
- Read-only post-deploy snapshot: 4 customer push token rows remain; 0 pending/failed status events; 0 pending/failed workflow events; 3 orders remain. No token was deleted, no push was sent, and no order/data was changed by this work.
- GitHub Actions for the two source commits: validation succeeded for both. Test Worker deployment runs were still in progress at the time of this note; recheck latest branch head and deployment before reporting the Test Worker as updated.
- Production Supabase and Production Worker were not changed.
- Next: continue review of COD push delivery records and FCM error classification in `decide-cod-order`, then Manager product editing/profile settings and complaint evidence UI. Do not create or mutate a live order for testing.


## 15. Manager product editing + COD invalid-token cleanup (2026-12-15)
- Added Staging migration `manager_update_product_guarded_rpc` and checked-in file `supabase/migrations/202612150002_manager_update_product_guarded_rpc.sql`.
- RPC `public.manager_update_product(uuid,text,text,text,numeric,numeric,integer,text[])`:
  - Requires authenticated active Shop Manager profile.
  - Requires the product to belong to a shop owned by the caller and still approved.
  - Validates name, description/category lengths, positive cost/selling prices, and non-negative stock.
  - Updates only product fields; if any product content changes, resets `approval_status='pending'` and clears the old Admin note so the changed product must be reviewed again.
  - Optional new image array; omitted/null preserves existing image URLs.
  - EXECUTE granted only to authenticated (and postgres owner); verified anon EXECUTE=false and authenticated EXECUTE=true.
- Added Manager product edit controls to `index.html`: edit name, category, cost, selling price, stock, description, optional new JPG/PNG/WebP image (5 MB max). New images are uploaded to the existing shop-scoped product-images path; if the RPC fails, the just-uploaded image is cleaned up. The editor explains that edited products return to Admin review.
- No existing product was edited or test-updated. Staging currently has 1 product row; it remains unchanged.
- Updated `decide-cod-order` to recognize only FCM structured `error.details[].errorCode === 'UNREGISTERED'`, delete only the exact token row guarded by delivery token id, customer id, and exact token, and record that the device notification was not delivered. Generic errors are not treated as invalid tokens.
- Deployed Staging `decide-cod-order` ACTIVE v6, verify_jwt=true.
- Relevant commits:
  - `54e6ee1619e72f05b5a5e13e6190ac4fa056f626e`: initial Manager product editor.
  - `1713882039b0960a51080c065da8155dd7859db3`: fixed editor status selector.
  - `32a490d0204e58ec67d76a223289776b1986d974`: COD FCM invalid-token handling.
  - `98dcefef2f34dd3ec423b12712da6b0a93e60aa5`: migration file.
- Latest commits trigger GitHub Validation and Test Worker deploy. Recheck latest branch head and both Actions before stating deployment is complete.
- Production Supabase and Production Worker remain unchanged. No live orders, product records, or push tokens were modified; no FCM push was sent.
- Next: review complaint photo evidence rendering and Admin/Manager complaint reply flow; inspect Admin complaint page and storage access policies. Then run grouped validation and one safe Manager product edit test only when a disposable Staging product is authorized/available. Do not use the sole existing product row for a test.


## 15. Manager product editing implementation (2026-12-15)
- Added Staging-only SECURITY DEFINER RPC `public.manager_update_product(uuid,text,text,text,numeric,numeric,integer,text[])`.
- RPC requires a signed-in active `shop_manager`, checks that the target product belongs to the caller's own approved shop, validates name/category/description/prices/stock, and updates only that product.
- Any edit sets `approval_status='pending'`, clears the previous Admin note, and updates timestamp so edited product content is not silently published without Admin reapproval.
- Execute permission revoked from PUBLIC and anon; granted only to authenticated. Staging migration `manager_update_product_guarded_rpc` applied successfully.
- Updated `index.html` Manager product list to show an Edit button and editor for name, category, cost/selling price, stock, description, and optional new image. New image upload is limited to JPEG/PNG/WebP <=5MB; on RPC failure the newly uploaded object is cleaned up.
- UI submits changes only through the guarded RPC, not direct table UPDATE.
- GitHub commit `54e6ee1619e72f05b5a5e13b2991ab25704c5477` contains the initial Manager product editor; subsequent fix and handoff commit are in the latest branch history.
- Latest verified branch head at time of this note: `9d50e168ce50d57836a143f00b10e121a87d50c8`.
- For that exact head: Validation run `49503119285` completed success; Test Worker deployment run `49503119035` completed success.
- Staging and Test Worker only. Production database, Production Worker, and Main branch remain unchanged. No existing product/order rows were modified as part of implementation.
- Next: inspect Admin complaint evidence display and Manager product edit authorization with a non-destructive role/policy audit; then review Manager profile settings and delivery partner/admin complaint workflows. Do not ask for a live product edit test until the rest of this related review is ready.


## Automatic Delivery Partner Offers (2026-12-15)
- User confirmed the required workflow: no shop self-delivery; system automatically offers each eligible packed COD order to online Delivery Partners.
- Staging migration applied: `202612150002_automatic_delivery_partner_offers.sql`.
  - New `orders.delivery_method` default is now `delivery_partner`; existing order rows were not changed.
  - On a confirmed COD order reaching `packed`, DB trigger creates idempotent `partner_order_offers` for all active, approved, identity-verified, online delivery partners; offered fee uses the order's existing delivery_fee.
  - When a partner switches online (or is approved/verified while online), trigger also offers existing packed, confirmed, unassigned COD orders.
  - First accepted partner is assigned under order row lock; remaining open offers are marked `withdrawn`. Partner acceptance sets `delivery_method='delivery_partner'`.
- Staging Edge Function `dispatch-delivery-partner-push` deployed v3. Authorization now permits the owning shop manager to dispatch queued offer notifications, as well as Admin or the assigned partner.
- Frontend branch commits:
  - `d5cdcad9c67d9c06d448909c8a6136f14681520d`: Manager can mark an accepted order packed regardless of old delivery_method; after packing, calls partner push dispatcher and reports automatic offers.
  - `38cfd2dc43d30fd69f8718b2135458a333dd0929`: customer order status line consistently identifies Delivery Partner.
- Validation and Test Worker deployment both succeeded for app commit `d5cdcad9c67d9c06d448909c8a6136f14681520d` (runs 49508284012 and 49508283936). Commit `38cfd2d...` was pushed after those runs; workflow runs for that follow-up commit were not returned at last check.
- Read-only Staging verification: delivery_method default is `delivery_partner`; both auto-offer triggers are enabled. No existing order rows were modified and no offer was manually generated during this work.
- Existing test order #9dadb383 (old `shop_self_delivery`) was deliberately left unchanged. It was already packed before this migration and will not be retroactively offered by the order-status trigger. Test the new flow with a fresh order or a fresh order packed after this change.
- Production DB, Production Worker, and Main branch unchanged.
- Remaining verification: check workflows for `38cfd2dc...`; confirm the latest Test Worker serves both app changes; perform one fresh end-to-end order test (customer -> shop/Admin decision -> Manager marks packed -> online partner sees offer -> first accept assigns -> others withdrawn -> pickup/delivery OTP -> COD ledger). Also consider admin UI manual-offer controls now obsolete; remove/replace them after end-to-end verification.

## Manager Panel assigned-partner display fix and complaint audit (2026-12-15)
- Commit `3fbb4e456fdbac2b9e2e2c8fc9083e055cf499f4` updates Manager COD order query to select `assigned_partner_id`, so the existing packed-order UI can show when a Delivery Partner has accepted. It also corrects the stale packing success message to say eligible online Delivery Partners receive offers.
- Both GitHub Actions for this exact commit completed successfully:
  - Validate app files: run `49509416447`, success.
  - Deploy Monisha Shopping Hub test Worker: run `49509416440`, success.
- Staging complaint audit (read-only):
  - Private Storage bucket `complaint-evidence` exists.
  - Storage policies allow authenticated owners to upload under their own UID folder and allow owner/Admin reads.
  - `complaints`, `complaint_messages`, and `complaint_responses` have RLS enabled. No direct table policies were found for these tables; current app access is through SECURITY DEFINER RPCs.
  - Admin list/review and customer list/submit/reply RPCs exist; EXECUTE is granted to authenticated and denied to anon. Each checks the relevant authenticated role in function logic.
  - Admin complaint UI displays initial evidence and message-thread images and can change status/add an Admin note.
  - Customer complaint UI supports up to 3 JPG/PNG/WebP photos (5 MB each), and customer replies only when status is `awaiting_response`.
  - Audit gap: Admin UI currently has no dedicated message-reply composer; it records an Admin note/status but does not insert a message into `complaint_messages`. Manager-specific complaint submission/list/reply UI was not found in the inspected Manager workspace. Do not claim those workflows are complete.
- No Staging data, Production DB, Production Worker, or Main branch was changed during this audit.
- Next: implement Admin-to-customer complaint message replies and decide whether Manager complaints should be enabled as a distinct Manager workspace feature; add secure RPCs and test only in Staging. Then run the grouped end-to-end complaint flow.

## Complaint messaging and Manager Support implementation (2026-12-15)
- Staging migration `admin_manager_complaint_messaging` applied; follow-up `fix_manager_complaint_role` corrected Manager role validation to the actual `shop_manager` role used by the verified shop-claim flow; `tighten_admin_complaint_reply_photos` restricted Admin reply uploads to the Admin's own UID / complaint UUID path.
- Added secure SECURITY DEFINER RPCs with explicit auth/role/shop ownership checks and authenticated-only EXECUTE:
  - `admin_reply_to_complaint`: Admin sends a message and optional up to 3 verified evidence images; message is added to complaint thread.
  - `manager_submit_complaint`: active `shop_manager`, own approved shop only; creates a complaint associated with that shop.
  - `manager_list_own_complaints`: returns only complaints raised by the signed-in Manager.
  - `manager_reply_to_complaint`: Manager can reply to own open complaint; closed complaints cannot be replied to.
- Updated `admin.html`: each complaint has an Admin reply composer with optional up to 3 JPG/PNG/WebP images (5 MB each); Admin messages appear in the existing thread. Admin UI identifies Shop Manager and Delivery Partner messages separately.
- Updated `index.html`: added Manager > অভিযোগ menu, complaint form, own complaint history, secure reply flow and private signed-image display. Images use private `complaint-evidence` bucket and UID-scoped paths; no public bucket access.
- Staging only. No complaint records or storage objects were created/changed during implementation. Production DB, Production Worker, and Main branch unchanged.
- App commit `97d2ca13e313192cee711c37e50b5e4df8f1426c` passed both workflows: Validate `49512145432` success; Test Worker deploy `49512145473` success. Follow-up Admin label-only UI commit is recorded separately.
- Pending: verify latest Admin label commit workflows; run authenticated end-to-end test using existing Admin and Manager accounts only when a safe test complaint can be created. User may need to submit one test complaint from Manager Panel to validate the real account's shop ownership mapping and Admin reply round-trip.


## Final delivery workflow cleanup (2026-12-15)
- Rechecked live Staging schema and current branch source against the user's confirmed rule: Shop Manager prepares and packs; all customer deliveries must be handled by Delivery Partners (no shop self-delivery).
- Confirmed Staging order default is `delivery_partner`; automatic offer triggers exist for (a) confirmed COD orders packed by the Manager and (b) eligible partners coming online. Partner acceptance is row-locked and assigns only one partner; remaining offers are withdrawn.
- Found obsolete Admin manual-offer controls still present in the UI even though `admin_create_delivery_offer` intentionally rejects manual offers. Removed the manual offer panel, loader, and event handler. Admin Delivery Partner tab now explains the automatic offer workflow instead.
- Found dormant Shop Manager self-delivery OTP and COD-collection handlers in the Manager page. They were not rendered (the current UI explicitly sets `isShopDelivery=false`), but removed the obsolete event handlers to prevent future accidental reactivation. Delivery Partner remains responsible for pickup, delivery OTP and COD cash collection.
- Commits: Admin cleanup `c212a7bd68603f1f047e10ce0c1b2b4f9d97b6d8`; Manager cleanup `6724c52801c84feaaedb1d301a71992c04597b12`.
- Staging only. No orders, payouts, complaints, customer data, partner assignments, or push tokens were changed. Production DB/Worker and Main branch were not changed.
- Re-run validation and Test Worker deployment for latest branch head before reporting deployment status.


## Consolidated remaining-work pass (2026-12-15)
- Revalidated the four Staging Auth users: 4 total, with 1 active Customer, 1 active Admin, 1 active Shop Manager, and 1 active Delivery Partner profile. This confirms role records only; password login and full browser-session workflows were not simulated.
- Confirmed private `complaint-evidence` bucket (5 MB limit, JPEG/PNG/WebP only) and public `product-images` bucket (5 MB limit, JPEG/PNG/WebP only). Complaint evidence upload/read policies are owner/Admin scoped; product image upload/read policies are Shop Manager/shop scoped.
- Confirmed automatic partner-offer triggers and row-locked first-accept assignment remain enabled. Confirmed 3 existing Staging orders are delivered, assigned to the same verified Partner, and marked paid; all 3 corresponding offers are accepted.
- Found one old Staging order still labelled `shop_self_delivery` from before the all-Partner rule. Updated only its `delivery_method` to `delivery_partner`; preserved its status, payment state, customer confirmation, and assignment (still unassigned). No offer was generated because it is not yet packed/confirmed.
- Queue snapshot: all 10 order-status push events are sent; 4 delivery-partner push events are sent; 24 workflow push events are sent and 1 shop-payout-paid notification remains pending for the active Shop Manager. The pending event has one registered device, but was not force-dispatched because doing so requires an authenticated session and would send a real push.
- Static source checks confirm Admin manual-offer controls and Manager shop-self-delivery handlers are removed. Admin now explains automatic offer dispatch; Manager can only prepare/pack. GitHub validation and Test Worker deployment both succeeded for app commit `6724c52801c84feaaedb1d301a71992c04597b12` and latest handoff head `31cc3234d37a77934665901a2dfca0913c5e61f2` (runs 49517754823/49517754790 and 49517782339/49517782345 respectively).
- Remaining external/manual prerequisites: Supabase Auth leaked-password protection remains disabled and cannot be toggled with the available project tools; the 50 authenticated-callable SECURITY DEFINER advisor warnings require deliberate function-by-function review rather than blanket revocation; the pending shop payout push needs a signed-in dispatch; full four-role browser login and end-to-end checkout/delivery require authenticated sessions. Do not mark these complete.
- Staging only. Production Supabase, Production Worker, and Main branch remain unchanged.


## Delivery offer dispatch correctness fixes (2026-12-15)
- Deeper SQL source review found `shop_mark_order_packed` still set `delivery_method='shop_self_delivery'` despite the UI cleanup. Replaced it in Staging with a guarded implementation that requires the order to be accepted, customer confirmation complete, Shop Manager decision = available, Admin decision = confirm, and the caller to own the approved shop. It now writes `delivery_method='delivery_partner'` and a Delivery Partner event.
- Revoked authenticated execution of obsolete `shop_complete_order_with_otp(uuid,text)` and `shop_confirm_cod_cash_collected(uuid)`; the shop cannot complete delivery or collect COD through legacy RPCs.
- Deeper Edge Function review found `dispatch-delivery-partner-push` authorized an owning Manager but its event loop filtered out all partners for non-Admin callers. Updated Staging Edge Function to v4: approved owning Shop Manager can dispatch the pending partner offers for their own order; assigned Partner can dispatch only their own event; Admin can dispatch all. Manager authorization now also checks the shop is approved. Expired FCM tokens are cleaned up.
- Deeper frontend review found Manager packing did not call the partner-push dispatcher. Added `mshDispatchDeliveryPartnerPush` after packing so the generated offers are actually sent to eligible online Partners.
- These were genuine workflow gaps discovered during the final pass. No actual order was packed, no new offer was created, and no real push was sent during this change.

- Final hardening follow-up: revoked `EXECUTE` on obsolete `admin_create_delivery_offer(uuid,uuid,numeric)` from PUBLIC/anon/authenticated, because Admin manual Partner assignment is no longer part of the product workflow. Automatic offers are the only supported assignment path.


## Final verification after delivery dispatch fixes (2026-12-15)
- GitHub app commit 2b09cc89303b65b42578814c3a3ca2eed40b2cc7 passed both checks: Validate run 49518679028 success; Test Worker deploy run 49518678980 success. This commit includes the Manager call to dispatch-delivery-partner-push after packing.
- Staging dispatch-delivery-partner-push is ACTIVE v4 with verify_jwt=true. Source re-read confirms only Admin, an approved owning Shop Manager, or the assigned Partner can dispatch; Manager may dispatch partner-offer events for their own shop order; a Partner can only dispatch their own event. Expired FCM token rows are removed only for structured FCM UNREGISTERED responses.
- Staging shop_mark_order_packed source re-read confirms it now enforces accepted status, customer confirmation, shop availability = available, Admin decision = confirm, active Manager role and ownership of an approved shop; it sets delivery_method='delivery_partner'. Authenticated EXECUTE is false for the two obsolete Shop self-delivery RPCs and for obsolete Admin manual-offer RPC admin_create_delivery_offer; packing RPC remains executable by authenticated.
- Staging table audit: 28/28 public tables have RLS enabled; no public SECURITY DEFINER function lacks a fixed search_path. Four direct-write table grants remain by design: authenticated self-owned push-token management and authenticated Manager pending-product INSERT. RLS policies scope both to the active caller/own approved shop. COD decision RPCs are authenticated-only; anon EXECUTE false.
- Supabase current issue scan: no critical issues; warnings remain for Auth leaked-password protection disabled and 47 authenticated-callable SECURITY DEFINER functions. The latter are required RPCs with internal role/ownership guards (and current_app_role/is_admin read helpers); do not revoke wholesale. Seventeen RLS-enabled tables intentionally have no direct policies and are accessed through guarded RPCs. Auth leaked-password protection requires a Dashboard Auth setting not exposed by available project tools.
- Workflow deployment asset preparation was inspected: it copies root index.html, admin.html, delivery.html, and firebase-messaging-sw.js into public/ before deploying, so the current root app files are what the Test Worker serves.
- No live order was created/packed, no partner offer was created, no real push was sent, and no complaint/product/user data was altered during this final verification. Existing Staging order count remains 4 with 0 shop_self_delivery rows. Production Supabase, Production Worker and Main remain untouched.
- Remaining true external/manual gates: enable leaked-password protection in Staging Auth settings; perform authenticated four-role browser and end-to-end test with a disposable order/product; dispatch the one pending shop-payout notification through a real signed-in Admin/Manager session; resolve any handset-side FCM delivery issues only after those tests. Do not mark these complete until observed.


## 2026-12-15 follow-up: deployment validation and delivery push feedback
- Extended `scripts/validate_html_scripts.py` to validate `manifest.json`, every declared manifest icon path, PWA manifest linkage in `index.html`, and JavaScript syntax in `firebase-messaging-sw.js`, in addition to inline JavaScript syntax in root HTML files.
- Validation commit: `578dfb8423b33c55a7d07d0a7167c62562a9aa7f`.
- GitHub Actions Validate app files run #556 succeeded. Test Worker deployment run #483 started for the same commit; check the run status before describing deployment as complete.
- Follow-up frontend fix: `mshDispatchDeliveryPartnerPush` now returns a structured success/failure result. After Manager marks an order packed, the UI distinguishes successful push dispatch from a queued/failed notification. The database-created Partner offers remain available in the Delivery Partner dashboard even if push dispatch is unavailable.
- Follow-up commit: `691bc0c77c8f263d85bb84c6effeebcfbcead677`.
- No production deployment, production DB migration, test order, or live notification was triggered by this follow-up.


## 2026-12-15 follow-up: Staging workflow verification
- Verified Test Worker deployment run #484 succeeded for commit `691bc0c77c8f263d85bb84c6effeebcfbcead677`; Validate run #557 succeeded.
- Staging DB checks confirmed the core customer/manager/admin/partner RPCs are executable by authenticated users only (anon EXECUTE false for the sampled order, complaint, and partner RPCs); the functions contain internal role/ownership checks. Do not bulk-revoke authenticated EXECUTE from SECURITY DEFINER functions.
- RLS policy review sampled orders, partner offers, partner profiles, customer push tokens, and products. Participant-only order reads, own-offer reads, own-partner-profile reads, active-account push-token scope, and pending-product manager insert checks were present.
- Automatic Delivery Partner offer triggers are installed on packed/confirmed order changes and partner eligibility/availability changes. Assignment and offer push queue triggers are also installed.
- Staging push queue snapshot: customer order-status events 10 sent; Delivery Partner events 4 sent; workflow events 24 sent and 1 pending. The remaining pending event is a Shop Manager payout notification. It has not been dispatched because the required authenticated Admin/Manager session is not available in this audit context.
- Staging Supabase Advisor currently reports no critical issue in the latest prior audit, but warnings remain: leaked-password protection disabled and 47 authenticated-callable SECURITY DEFINER functions. These require careful role/session-aware review; no broad privilege changes were made.
- Full four-role browser end-to-end tests remain outstanding because real user sessions are required. No test order, complaint, push, or payout was created/modified in this verification pass.


## 2026-12-15 follow-up: Manager earnings, payout and Admin 28-day report audit
- Re-read the current Test Branch frontend and Staging SQL definitions for the Manager 28-day report, Manager payout confirmation, Admin 28-day statistics, Partner payout marking, COD remittance and Shop payout generation.
- `manager_get_28_day_sales()` exists in Staging and matches the Manager UI payload: it returns exactly 28 India-local calendar days (today plus previous 27), totals only the owning approved active Manager's shop orders with `order_status='delivered'` and `payment_status='paid'`, and reports product subtotal rather than delivery fee. Its function body checks `auth.uid()`, active `shop_manager` role, approved shop ownership, and uses a fixed empty search_path.
- Manager UI calls `/rest/v1/rpc/manager_get_28_day_sales` with an empty JSON body and renders daily chart, count, total, daily average and average order value. The UI's explanatory text correctly distinguishes sales from net profit. No frontend/SQL payload mismatch found.
- Manager Shop payout UI calls `manager_get_shop_payouts()` and `manager_confirm_shop_payout_received(p_payout_id)`; the SQL scopes both to the currently authenticated owner of an approved shop and only permits receipt confirmation for a payout already marked paid. No mutation was performed.
- Admin Partner payout UI calls the three-argument `admin_mark_partner_payout_paid(p_payout_id,p_payment_method,p_payment_reference)`; the Staging signature exists and validates Admin role, payment method, reference for non-cash transfers, delivered order, and pending/approved payout state. An older two-argument overload also exists; current UI does not call that overload. Both signatures are authenticated-only (anon EXECUTE false). Keep the older overload under separate review; do not revoke without checking any legacy callers.
- Admin 28-day statistics currently query COD orders only and count delivered orders; the displayed sales sum uses `orders.total_amount` (which includes delivery fee), while Manager's report uses `orders.subtotal` (product sales only). This is a definition mismatch worth making explicit in the Admin UI before treating both reports as directly comparable. No code change made because changing the business meaning of Admin sales without owner confirmation could misstate figures.
- `admin_get_shop_payouts()` is a SECURITY DEFINER, VOLATILE function that does more than read: it updates qualifying delivered COD orders to `payment_status='paid'` after verified full COD remittance, then inserts missing shop payout rows when all item cost snapshots are present, and returns payout rows. It checks Admin role and uses a fixed search_path. This is an intentional settlement/reconciliation side effect in the current workflow, but its read-like name and invocation from Admin page load should be documented and reviewed before any refactor. No payout/order rows were changed by this audit.
- The 28-day Admin statistics call this reconciliation RPC as part of its parallel fetch, so loading the Admin statistics can trigger the above reconciliation for eligible orders. This was confirmed from source; no real Admin session was used to invoke it during this audit.
- No source-code change, SQL migration, test order, payout, complaint, push dispatch, or user-data modification was made in this audit pass. Staging only was inspected; Production and Main remain untouched.
- Next safe decision: confirm whether Admin's 28-day sales card should mean gross order total (including delivery fee) or product subtotal, and whether the settlement/reconciliation side effect should remain attached to the Admin page's payout/statistics read path. Do not silently change financial definitions or settlement timing.


## 2026-12-15 follow-up: Admin finance semantics and reporting window clarification
- Re-read the current Admin 28-day statistics markup and implementation. The Admin card is explicitly labelled “Delivered মোট বিক্রি”; its explanatory text explicitly defines this as delivered COD order total (product price + delivery charge), and explicitly says it is not net profit. The implementation sums `orders.total_amount`. Therefore the gross-vs-subtotal distinction is already disclosed in the UI; no owner decision is needed to interpret the current Admin card. Manager reporting intentionally uses `orders.subtotal` (product sales only), so the two role dashboards measure different things and should not be compared as identical metrics.
- Admin reporting window implementation is a rolling 28×24-hour timestamp (`Date.now() - 28*24*60*60*1000`) converted to ISO UTC. Manager reporting is 28 India-local calendar dates (today and previous 27). Both say “last 28 days”, but their boundary semantics differ near midnight and DST/offset boundaries. This is a reporting consistency issue, not a data-integrity failure. Do not silently change it without checking how the payout cards' paid_at/created_at filters should be aligned.
- Confirmed again that the three-argument `admin_mark_partner_payout_paid(uuid,text,text)` and the legacy two-argument `admin_mark_partner_payout_paid(uuid,text)` overload both exist in Staging. The current Admin UI uses the three-argument method and supports cash/UPI/bank transfer; the legacy overload requires a non-empty reference and remains Admin-guarded. No current UI caller was found for the legacy overload in the reviewed Admin source. Do not revoke it until all repository files and deployed callers have been checked.
- Confirmed `admin_get_shop_payouts()` is a SECURITY DEFINER function with fixed empty search_path and an Admin guard. It reconciles eligible delivered COD orders and creates missing shop payout rows before returning the list. This remains a deliberate but side-effecting “read” operation; Admin statistics also call it during page load. No Admin session was used to invoke it and no payout/order data was changed in this review.
- Current delivery-offer triggers are present on Orders (packed/confirmed COD order changes) and Delivery Partner profile eligibility/availability changes. Automatic offers are inserted only for active, approved, verified, online Partners, with unique order/partner conflict protection. Partner acceptance row-locks the order and prevents a second assignment; no mutation was performed during this source review.
- No code or SQL was changed in this follow-up. Production database, Production Worker and Main branch remain untouched.


## 2026-12-15 follow-up: Partner push source-of-truth drift fixed
- Four-role frontend/Edge Function review found a repository-vs-Staging mismatch in `supabase/functions/dispatch-delivery-partner-push/index.ts`: the checked-in source still had the earlier authorization logic (Admin or assigned Partner only), while the active Staging v4 function correctly also authorized an active Manager who owns the order's approved shop.
- The live Manager packing UI calls this dispatcher immediately after `shop_mark_order_packed`. If the older repository source had later been redeployed, Manager-triggered push dispatch would have been denied even though partner offers were created in the database.
- Replaced the repository Edge Function source with the exact active Staging v4 source, preserving its JWT verification, user-session validation, Admin / approved owning Manager / assigned Partner authorization, pending+failed event retry, FCM UNREGISTERED-only token cleanup, and event status handling.
- Source sync commit: `b2d8bd58779d2d12cd35ef760020b9e517fbe64b`. This commit changes only the repository source file; Staging's already-correct deployed function was not redeployed or changed.
- GitHub Validate workflow run #562 was observed in progress immediately after the commit. Confirm its final result before marking validation complete.
- No order, offer, push event, token, payout, or customer data was changed. Production and Main remain untouched.


## 2026-12-15 follow-up: Four-role backend/RPC/Edge Function consistency audit
- Re-audited Staging project `hagyetelvyadnuqtqxlr` read-only. All 27 public base tables currently have RLS enabled. This does not mean every table is forced-RLS; `relforcerowsecurity` is false on these tables, so SECURITY DEFINER functions and table-owner semantics still require function-level review.
- Confirmed key participant SELECT policies scope Orders and Order Items to customer, assigned Delivery Partner, Admin, or owning Shop; Partner Offers and Partner Payouts are scoped to the Partner; public anonymous reads of Shops/Products are limited to approved records; Manager Product INSERT requires an active `shop_manager`, approved own shop, pending approval, quality declaration, positive cost/selling prices and nonnegative stock.
- Reviewed public RPC privilege inventory for role-specific flows. All sampled customer/manager/admin/delivery/partner RPCs have anon EXECUTE=false and authenticated EXECUTE=true with SECURITY DEFINER; internal authorization checks remain essential. Legacy `admin_create_delivery_offer`, `shop_complete_order_with_otp`, and `shop_confirm_cod_cash_collected` are not executable by authenticated users. The legacy two-argument partner payout overload remains Admin-guarded and is not used by current UI.
- Compared Staging deployed Edge Function sources with repository sources. `decide-cod-order` v6, `dispatch-order-workflow-push` v2, `dispatch-order-status-push` v3, `dispatch-delivery-partner-push` v4, and `test-customer-push` v6 match byte-for-byte after the partner-push source sync. `claim-approved-shop` v3 contains the same logic as the repository source; the only observed difference is whitespace/indentation in the deployed copy, not behavior.
- GitHub Validate #563 and Test Worker Deploy #490 completed successfully for docs/source-sync head `7b252d6f299a0b7206e60bcd887f2ea0083c9449`.
- This audit was read-only. No auth session was impersonated, no notification dispatched, no order/payout/complaint data mutated, and no test order created. Production DB, Production Worker and Main branch remain untouched.
- Remaining acceptance gap: actual signed-in browser journeys for Customer, Manager, Admin and Delivery Partner still require the user to sign in on the test site; source/static/SQL audits do not substitute for those end-to-end tests.



## 2026-12-15 follow-up: Manager and Delivery Partner push registration
- Verified live feature branch head before this batch: `23270e4af68a14e12476c7efe0d4a955ae2011a7` (`Fix admin foreground push notifications`). For that exact commit, GitHub Actions validation run 565 and Test Worker deploy run 492 both completed successfully.
- Found that the Manager general Notification Settings flow registered the FCM token but did not explicitly attach the shared foreground listener after the user granted permission. The separate Manager payout-notification flow did attach it, so general order/partner notifications could behave differently depending on which control the Manager used.
- Fixed `index.html`: after Manager grants Notification permission and Firebase initializes, the Manager setup now calls `mshAttachForegroundPushListener()` before token acquisition/registration.
- Found that `delivery.html` had no Firebase Messaging library, no Delivery Partner FCM registration UI, and no foreground notification listener, despite the Staging `dispatch-delivery-partner-push` function sending events to `customer_push_tokens` rows keyed by the Partner's profile ID.
- Added Firebase Messaging scripts and the public Firebase Web config/VAPID key to the Test app's Delivery Partner page; added a Delivery Offer Notification panel, active-role verification, service-worker registration, FCM token acquisition, authenticated upsert into `customer_push_tokens`, current-device token status check, and foreground notification display with a Delivery page click target.
- The `customer_push_tokens` table has a unique index on `(customer_id,fcm_token)`; its RLS policy allows only the signed-in user's own token and only active customer, shop_manager, delivery_partner, or admin profiles. The Delivery Partner registration therefore uses the existing schema and policy; no SQL migration or new table is needed.
- Current Staging read-only snapshot: four registered devices, one each for admin, customer, delivery_partner, and shop_manager. Push events: delivery partner 4 sent; order status 10 sent; workflow 24 sent and 1 pending. The pending workflow event is the previously noted Shop Manager payout notification; it was not dispatched because no authenticated Manager/Admin browser session was available.
- Commit `74556327f25d98be540089c9ce0f5e555838fa4e`: attach Manager foreground listener after permission grant.
- Commit `cf9d1212a66bd5106b5d23bf8b8430855952419d`: add Delivery Partner push notification registration.
- For commit `cf9d1212...`, validation run `49525066411` completed successfully. Test Worker deployment run `49525066375`: all deploy job steps, including `Deploy test Worker`, reported success; the parent workflow run was still marked in_progress at last check. Recheck final run conclusion before stating deployment complete.
- No real push was sent, no partner offer/order was created, no token or business record was changed by this source-code audit. The new Partner token will only be registered when a signed-in, active Delivery Partner taps the new Notification button on the Test app.
- Main, Production Worker and Production Supabase remain untouched.
- Next: recheck the Test Worker deployment run conclusion and latest branch head; inspect actual Manager Profile/Shop Settings and Partner UI from a signed-in browser session when available; run four-role acceptance testing with a disposable Staging order and product only. Do not mutate existing real orders or the sole Staging product.


## 12. Main Branch takeover and current work (2026-12-15)
- User explicitly authorized moving all completed work to Main and continuing all future app development directly on `main`.
- PR #2 was merged successfully: https://github.com/supercute5777-del/monisha-shopping-hub/pull/2
- Main integration commit: `546f23765972a4242c57e8fba1d6587808c4a786` (parents: previous Main `77b017f...` and feature head `8049532...`). Feature work is integrated; previous Main commits are preserved.
- Main branch now owns ongoing development. Do not continue feature branch work unless the user specifically asks. Do not deploy Production without separate explicit deployment confirmation.
- Main validation workflow and Test Worker deployment workflow now trigger on pushes to `main` as well as existing branches.
- Workflow config commits: validation trigger `114fc96540aaf0f659c0c9a400534568aaf25f04`; test deploy trigger `5a36e9fe079dc15905a9ee771d217b01a6a41497`.
- Main validation and test deployment for `5a36e9f...` both completed successfully (runs 49525805376 and 49525805489).
- Main commit `5f0716c5ee0b1fd448a3b357198f4f6b40dc9432` fixes Admin COD display: no invented default ₹50 fee when delivery_fee is null, and no false “order confirmed” timeline fallback when there are no delivery events. Admin complaint reply upload now removes uploaded evidence files if the reply RPC fails.
- For `5f0716c...`, validation run 49526096966 and Test Worker deploy run 49526096786 were started; verify final status before claiming deployed.
- Latest verified work is on Main. Production Supabase and Production Worker were not changed.
- Updated operating rule: when user says “করো”, continue the next unfinished app work directly on `main`, preserving current design and avoiding repeated manual tests. Do not ask the user to repeat project history.
- Next work: continue review of Admin payout/finance and complaint flows, Manager profile/product edit ownership and failure handling, then delivery workflow and push flow. Make only evidence-based code fixes; run Main validation and Test Worker deployment after each meaningful batch. User has already completed prior app-level tests; request another consolidated test only if a newly changed feature genuinely needs live account interaction.


## 13. Main branch Manager/Admin fixes (2026-12-15, latest)
- Admin improvements on Main:
  - 5f0716c5ee0b1fd448a3b357198f4f6b40dc9432 removed the false confirmed-order timeline fallback and stopped inventing a ₹50 delivery fee when the saved fee is null.
  - Admin complaint reply uploads now clean up uploaded evidence files if the reply RPC fails.
  - b7ec339022e656ebee5bacdf0ff6e8e7da3abf4c added Transaction Reference fields to current and legacy Shop payout flows; UPI/Bank Transfer cannot be submitted through the UI without a reference. Cash note remains optional.
- Manager update audit correction: the Staging manager_update_product RPC already existed and had guarded owner/active-manager checks. An initial direct-PATCH approach was deliberately reverted to the guarded RPC; do not recreate a direct product UPDATE path.
- Staging migration manager_profile_and_product_updates applied (version 20261215111043): permits only a user's own profiles.full_name update and only approved active Shop Manager owners to update allowed shop detail columns. It does not grant changes to shop owner or approval status.
- Staging migration restore_guarded_manager_product_rpc applied (version 20261215111132): removed temporary direct product UPDATE policy/column grants, hardened manager_update_product with empty search_path, revoked PUBLIC/anon execution, and retained authenticated execution.
- Verified Staging privileges: authenticated can update profiles.full_name and shops.shop_name; authenticated cannot directly update products.name; guarded manager_update_product is executable by authenticated and not anon; function search_path is empty.
- Main frontend commit f7a53eb20cc7c6ecc1ea30ab6f03c64faa72eb61 updates Manager profile name in profiles as well as Auth user metadata and keeps product edits routed through the guarded RPC.
- Migration SQL files on Main: supabase/migrations/202612150002_manager_profile_product_updates.sql and supabase/migrations/202612150003_restore_guarded_manager_product_rpc.sql.
- Main commit f24d1f9b0c56f15a2c5f4abc907909f7bfafdda2 includes final frontend and migration files. Validation run 49526638286: success. Test Worker deployment run 49526638356: success. Worker deploy log confirms Test Worker updated at https://monisha-shopping-hub-test.supercute5777.workers.dev.
- No real orders, payouts, complaints, products, or customer/shop records were created or modified by these changes. Production Supabase and Production Worker untouched.
- Next: audit remaining Manager product image-change approval flow and Admin product review path, then complete delivery partner lifecycle and push end-to-end audit. Keep changes on Main; do not ask for user tests until a grouped acceptance pass is ready.


## 14. Manager product image and Admin product review audit (2026-12-15)
- Audited Main `index.html`, `admin.html`, and the Staging product-image functions and Storage policies.
- The current product-image behavior is intentional and matches the existing migration `202612130003_manager_image_changes_no_admin_approval.sql`: an active Manager may replace images on an already-approved product in their own approved shop without sending the product back to Admin review. Product detail changes continue through the guarded manager product RPC and return the product to `pending`; Admin can then approve/reject it through `admin_review_product`.
- Admin product review UI loads only `approval_status='pending'` products and calls the guarded `admin_review_product` RPC. The RPC verifies authenticated Admin role and only reviews pending products. Anon cannot execute either the Admin review RPC or the Manager image-update RPC; authenticated can execute them.
- Found a cleanup gap: the Manager product upload/edit/image-replacement code attempts to delete newly uploaded files when a later DB operation fails, but Staging had no DELETE policy on `storage.objects`. The cleanup request therefore could not be authorized, leaving orphaned images.
- Added Main migration `supabase/migrations/20261215150000_manager_product_image_cleanup_policy.sql`; applied to Staging as migration `manager_product_image_cleanup_policy` (database version `20261215111525`). It grants DELETE only for objects in the `product-images` bucket whose first path segment is the Manager's own approved shop ID, and only while that account is an active `shop_manager`. Existing INSERT/SELECT policies remain unchanged.
- Verified the new Storage DELETE policy is present with `TO authenticated` and the ownership/active-role/approved-shop predicate. Verified Admin product review and Manager image RPC are not executable by anon and are executable by authenticated.
- Main commit for the migration: `c1eae44f40a3bdf7cb5ac6eac00a43810e59af36`.
- Main Validation workflow run `49527288421` completed successfully. Test Worker deploy run `49527288975` was still in progress at the time this note was written; verify its final conclusion before reporting deployment complete.
- No image files were deleted, no products or business records were changed, and no test products/orders were created. Production Supabase and Production Worker remain untouched.


## 15. Delivery Partner lifecycle audit (2026-12-15)
- Audited `delivery.html`, Admin Delivery Partner review and payout UI, Staging schema, RLS policies, function definitions, and function execution privileges.
- Confirmed the lifecycle is implemented: application submission (active customer/partner account only, duplicate application blocked), Admin approval/rejection, verified+active+approved gate for Online/offer acceptance, automatic offers for confirmed packed COD orders, atomic offer acceptance (order lock and competing offers withdrawn), assigned-order pickup and out-for-delivery transitions, customer OTP completion with failed-attempt lockout, partner COD cash declaration, Admin cash receipt verification, and payout creation/payment.
- Confirmed delivery order access is scoped to the customer, assigned Partner, owning Shop Manager, or Admin; delivery event reads are scoped to order participants. Partner offers, payouts, and profile reads are scoped to the Partner (Admin can read partner profiles through the Admin policy).
- Confirmed critical lifecycle RPCs are not executable by anon and are executable by authenticated. Partner OTP completion creates a payout idempotently using the unique order payout index; COD ledger is created once on transition to delivered and distinguishes partner collection from shop collection.
- Found and fixed a real bug in `partner_set_availability('online')`: it previously inserted catch-up offers with a hard-coded ₹50 fee instead of the order's saved `delivery_fee`. New function uses the actual order fee, only offers confirmed packed COD orders with an unassigned Partner, and preserves the verified active Partner gate. No order or offer records were created or changed during this fix.
- Added Main migration `supabase/migrations/20261215160000_fix_partner_offer_delivery_fee.sql`; applied to Staging as `fix_partner_offer_delivery_fee`. Verified function definition and privileges: anon EXECUTE=false, authenticated EXECUTE=true.
- Main commit: `78cfb838eb4cf97a074db5b07f470419624e380b`.
- Validation workflow run `49527595699`: success. Test Worker deployment run `49527594539`: success.
- This is a code/schema/security audit, not a live end-to-end role test: no Partner application, offer, delivery, COD cash declaration, or payout was fabricated. Production Supabase and Production Worker remain untouched.


## 16. Push notification and COD reconciliation audit (2026-12-15)
- Audited the three authenticated push dispatchers and Firebase service worker: Partner assignment/offer push, customer order-status push, and Admin/Shop Manager workflow push.
- Confirmed each dispatcher validates the caller's Supabase JWT and active profile, checks the caller's relationship to the order, reads only the corresponding queued events, claims each event before sending, and removes FCM tokens reported as UNREGISTERED. All three Staging functions have JWT verification enabled.
- Found two reliability/navigation gaps and fixed them:
  1. A dispatcher crash after marking an event `sending` could leave it stuck indefinitely because subsequent calls only retried pending/failed events. Each dispatcher now recovers `sending` events older than 30 minutes to `failed` before claiming new work.
  2. Two notification payloads hard-coded the Test Worker URL. Removed those environment-specific links and hardened the service worker click handler to read the URL from either nested FCM message data or notification data, then navigate on the current origin.
- Updated Main source files: `supabase/functions/dispatch-delivery-partner-push/index.ts`, `supabase/functions/dispatch-order-status-push/index.ts`, `supabase/functions/dispatch-order-workflow-push/index.ts`, and `firebase-messaging-sw.js`.
- Deployed the three updated Edge Functions to Staging project `hagyetelvyadnuqtqxlr` (all ACTIVE; JWT verification remains enabled). Main Validation run `49527985796`: success. Test Worker deployment run `49527985444`: success.
- Staging push queue snapshot at audit time: Partner push 4 sent; order-status push 10 sent; workflow push 24 sent and 1 pending. The pending event is a Shop Manager payout notification and its recipient currently has a registered token; it remains pending, so it was not falsely marked sent. It needs an authenticated Admin/Shop Manager dispatcher invocation to retry; no session was available to execute that action from this audit.
- Staging token table currently has 4 account/device rows, one token per account in the snapshot; RLS permits only the active signed-in account to manage its own tokens. The token rows were not changed.
- COD ledger snapshot: one Partner-collected COD entry is verified for the full due/collected/remitted amount; two older rows have legacy null collector_type but are also verified for their full amounts. Partner payout snapshot: three paid cash payouts; no pending Partner payouts at audit time.
- No test notification, order, payout, or cash ledger record was created. No existing event was manually marked sent or retried. Production Supabase and Production Worker remain untouched.
- Live notification receipt/click behavior still requires a real signed-in device acceptance test; code deployment and queue/database checks are not a substitute for that device-level test.


## 17. Customer COD checkout and full order lifecycle correction (2026-12-15)
- Audited Customer cart/checkout/order history, Manager COD order board, Admin COD order board, the `create_cod_order_with_location` RPC, both guarded decision RPCs, and the finalizer.
- Found a critical mismatch: Customer checkout was creating orders directly as `accepted/confirmed`, setting a hard-coded ₹50 delivery fee, and therefore bypassing the intended Shop Manager + Admin two-party approval and Admin-set delivery fee workflow. Manager/Admin screens and `finalize_cod_order_decisions` were designed for `placed/pending` orders, so the checkout RPC was out of alignment.
- Corrected Staging RPC `create_cod_order_with_location`: new orders now start as `placed`, `customer_confirmation_status='pending'`, delivery fee ₹0 pending Admin decision, and initial total equal to product subtotal. The existing stock reservation remains transactional at checkout and product price/approval/stock checks remain server-side. Function stays SECURITY DEFINER with empty search_path; anon cannot execute and authenticated can.
- Corrected `finalize_cod_order_decisions`: when either party cancels or product/shop revalidation fails, reserved product stock is restored once within the same transaction. The finalizer is not executable by anon or authenticated directly; it remains called through guarded decision RPCs. When both parties approve and Admin has set the delivery fee, the order is confirmed without a second stock decrement.
- Updated Customer cart to stop displaying a fixed ₹50 delivery charge or a false final COD total. Customer order history, Manager order board, and Admin order board now label the delivery fee as “Admin নির্ধারণ করবেন” while the Admin decision is pending. Customer/Manager views show the correct delivery method; Manager order status now labels `placed` as a new order.
- Added Main migration `supabase/migrations/202612150004_correct_cod_checkout_two_party_flow.sql`; applied successfully to Staging as `correct_cod_checkout_two_party_flow` (recorded migration version `20261215112251`).
- Staging verification: new-order RPC contains `placed`, pending confirmation, zero initial delivery fee, subtotal initial total; anon EXECUTE=false and authenticated EXECUTE=true. Finalizer contains stock restoration in both cancellation branches; anon/authenticated direct EXECUTE=false. Existing Staging orders and COD ledger were only read; no order, product stock, or financial record was modified by the audit.
- Main source commits for this batch: migration `90cc1aa333571d5c7ab9ed936e8ae6d3bbcf9da6`; customer/manager UI `065c478d3feae91fb57e06e1f5c4ec887c673e6d`; Admin UI `4924fe38c43309af311152f21f6dbf5326c60d24`.
- Final Main Validation run `49528888270`: success. Final Test Worker deployment run `49528888199`: success; the latest Main build is deployed to the Test Worker.
- No live checkout/approval/cancellation was fabricated. Production Supabase and Production Worker remain untouched.


## 18. User correction: immediate COD confirmation is intended (2026-12-15)
- User explicitly corrected the prior audit conclusion: immediate order confirmation directly from Customer Checkout is the intended behavior and must be preserved. The earlier recommendation to make new orders `placed/pending` for two-party approval was an incorrect assistant assumption and has been reversed.
- Restored `create_cod_order_with_location` on Staging and Main to create an immediately accepted/confirmed COD order, with COD payment still pending, the existing ₹50 delivery fee and subtotal+₹50 total. The return payload reports `status='accepted'` and `delivery_fee=50`. Existing server-side price/stock checks and atomic stock decrement at checkout are preserved.
- Restored Customer cart display to ₹50 delivery fee and the correct total; restored Customer/Manager order fee display and Admin COD total label. Manager delivery method and accurate order status labels remain.
- Forward corrective migrations added on Main and applied to Staging:
  - `202612150005_restore_immediate_cod_confirmation.sql`
  - `202612150006_keep_cod_payment_pending.sql`
  - `202612150007_restore_customer_order_confirmation_status.sql`
- Verified final Staging RPC: order_status `accepted`, payment_method `cod`, payment_status `pending`, delivery_fee ₹50, total subtotal+₹50, customer_confirmation_status `confirmed`; anon EXECUTE=false, authenticated EXECUTE=true.
- The earlier two-party checkout migration remains in migration history but is superseded by the corrective forward migrations above. Do not reapply it or treat its intended behavior as the project requirement.
- The stock-restoration addition in the COD finalizer remains present for guarded cancellation/revalidation paths; do not remove without a separate lifecycle audit. No live order or inventory was changed.


## 19. Product image approval and complaint evidence access (2026-12-15)
- Corrected a real workflow mismatch: Manager's approved-product image editor previously called `msh_manager_change_approved_product_images` and immediately changed public images without Admin review, despite the requested separate Admin product review workflow.
- Added Staging/Main migration `20261215170000_product_image_admin_approval_and_complaint_photo_access.sql` (Staging applied as `product_image_admin_approval_and_complaint_photo_access`):
  - Added private-RLS `product_image_change_requests` table, with one pending request per product.
  - Added `manager_request_product_image_change`: validates active Shop Manager, ownership of approved shop/product, 1-5 uploaded image URLs scoped to that shop, and verifies Storage objects exist.
  - Added Admin-only `admin_list_product_image_change_requests` and `admin_review_product_image_change`. Approval atomically replaces product images; rejection preserves current images.
  - Removed the obsolete direct image-change RPC so managers cannot bypass Admin review.
  - New request records are not directly selectable by anon/authenticated; access is through guarded RPCs. RLS enabled; anon EXECUTE denied; authenticated EXECUTE granted with role/ownership checks.
- Updated Manager image UI: now submits an Admin approval request and clearly tells Manager that Customer Catalogue continues showing old images until approval.
- Updated Admin Product tab: separate Product Image Change Approval queue shows old/new images, product/shop/manager context, and approve/reject actions. It loads at Admin sign-in and refresh.
- Complaint image visibility: added a narrowly scoped SECURITY DEFINER predicate and Storage SELECT policy so a complaint's own Customer/Shop Manager/Delivery Partner can view images attached to that complaint's message thread, including Admin reply photos. Existing owner/Admin read policy remains. The helper checks `auth.uid()`, complaint ownership, participant role and exact message image path; anon EXECUTE denied.
- Follow-up migration `20261215171000_secure_complaint_evidence_participant_access.sql` applied to Staging.
- Verified Staging: request table exists with RLS enabled; Manager request/Admin list/Admin review/helper functions all have empty search_path; anon EXECUTE=false and authenticated EXECUTE=true; obsolete direct image RPC is removed; no pending image requests existed at audit time; public guest catalogue view filters both product and shop to `approval_status='approved'`.
- Complaint backend and UI already supported Customer/Manager submissions, Admin review/replies, threaded messages and up to 3 JPG/PNG/WebP photos (5 MB each). This batch corrected participant photo read access and clarified Admin complaint scope to include Customer, Manager and Delivery Partner.
- No product image request, complaint, product, order or other business record was fabricated. No live account/device acceptance test was possible without user sessions.


## 20. Admin policy access, multi-device sessions and two-attempt lockout (2026-12-15)
- Added a discreet “Admin Login” link at the very bottom of the shared role-policy renderer, after the policy body/footer. This applies to Customer, Shop Manager and Delivery Partner policy pages; it is not shown in the Customer Account menu.
- Admin dashboard Supabase client now persists its own isolated session key and enables token refresh. Logout explicitly uses `scope: 'local'`, so signing out from one device does not revoke other devices.
- Added private schema table `private.admin_login_attempts` and three server-only RPCs: `msh_admin_login_check`, `msh_admin_login_fail`, and `msh_admin_login_success`. The table is not exposed to anon/authenticated; only service_role can execute the RPCs. The SQL lockout sequence was tested transactionally: first failure no lock, second failure creates approximately 1-hour lock, lock check returns remaining seconds, and success clears the attempt row.
- Added `admin-login` Supabase Edge Function (verify_jwt=false by design for the login entry point). It accepts only the configured Admin email, verifies the password through Supabase Auth, checks `is_admin()` with the resulting access token before returning a session, and never logs or persists the password. Lockout key is SHA-256 of normalized Admin email + request IP. This scopes the one-hour block to the source network and avoids allowing an arbitrary remote IP to lock out all Admin devices.
- Updated `admin.html` to authenticate through the Edge Function and establish the returned independent session. Current-device logout is local only.
- Main migration file: `supabase/migrations/20261215180000_admin_login_two_attempt_lockout.sql`; applied to Staging as `admin_login_two_attempt_lockout`.
- Edge Function source is versioned at `supabase/functions/admin-login/index.ts`; Staging deployment active at version 2.
- Verified Staging SQL privileges: anon/authenticated cannot execute the lockout RPCs or access the private schema/table; service_role can execute the RPCs. Transactional SQL behavior test passed. Main Validation and Test Worker deployment for commit `69e9fe34d48ff93e33246efbbfb7937d6d5456d9` both completed successfully.
- Live Admin password entry and multi-device acceptance test have not been performed. Production Supabase and Production Worker remain untouched; these changes are in Main and Staging/Test only.


## 21. Admin sign out all devices (2026-12-15)
- Added a separate red “সব ডিভাইস থেকে লগআউট” control to the Admin dashboard, alongside the existing current-device-only logout.
- The all-device control requires browser confirmation and calls Supabase JS Auth `signOut({scope:'global'})`. The existing local logout remains `signOut({scope:'local'})` and is unchanged.
- Supabase Auth documentation confirms global scope revokes all refresh sessions; already-issued access JWTs remain usable until expiry, so the UI reports this limitation (normally up to the configured JWT lifetime, commonly 1 hour).
- No real Admin session was globally revoked during verification. UI/source checks confirm both controls and the confirmation guard exist.
- Main commit: `2fb35aba7a4a31c1e89a74104619429df03e09c0`. GitHub Actions validation and Test Worker deployment were triggered; final run status must be checked separately.
- Production Supabase and Production Worker remain untouched.


## 22. Email OTP confirmation for Admin global logout (2026-12-15)
- Replaced the immediate all-device logout action with a two-step email reauthentication flow in `admin.html`: click global logout -> call `client.auth.reauthenticate()` -> enter email OTP -> call `verifyOtp({ email, token, type: 'reauthentication' })` -> only after successful verification call `signOut({ scope: 'global' })`.
- Added OTP entry UI, numeric OTP validation, cancel control, loading/error states and explicit explanation. Current-device logout remains local and does not require OTP.
- Source code check confirms the global signOut call is sequenced after successful reauthentication OTP verification; local signOut remains unchanged.
- Important security boundary: this protects the Admin dashboard's normal global-logout flow. Supabase's Auth global logout endpoint itself is still a public authenticated Auth API; a person holding a valid Admin access token could potentially invoke that endpoint directly, bypassing this UI. Therefore this UI flow alone must not be represented as a hard server-side prohibition. A server-mediated, OTP-verified global logout endpoint and assessment of direct Auth API bypass are still required for stronger enforcement.
- Supabase reauthentication email template must be configured to display `{{ .Token }}` (not only a confirmation link) for a readable numeric OTP. No Auth email-template configuration was changed here.
- Main source commits: `9361d07951b6b00784598d9f9f586a762e370747` (OTP flow), `4ed089d542f95b706379dc6c8d7374973d3ea0fa` (digit validation fix). No real OTP was requested or tested; no Admin sessions were revoked.
- Production Supabase and Production Worker remain untouched.


## 23. Chat transfer and current state (2026-12-15, Asia/Kolkata)
- This chat continues the existing Monisha Shopping Hub project; do not restart or ask the user to repeat prior work.
- Current development branch is `main`, following the user's explicit Main takeover authorization recorded in the preceding section. Continue on Main. Do not deploy to Production without separate explicit confirmation.
- Active Staging Supabase project: `hagyetelvyadnuqtqxlr` (ACTIVE_HEALTHY). Production Supabase: `ssmmwvzmrxmpvteamhgo` (ACTIVE_HEALTHY). Production database and Production Worker remain untouched.
- Test Worker URL: https://monisha-shopping-hub-test.supercute5777.workers.dev/
- Latest confirmed successful Main validation and Test Worker deployment before this chat's source edits: commit `19543e970436833b0ce16761a18386d4caa1b273`; runs 49526174054 (Validate app files, success) and 49526173966 (Test Worker deploy, success).
- Current chat source commits on Main:
  - `e8c36ab1466b66e530736638b455617e86f1a3e0`: remove Admin Login from Customer Home header; Admin link remains at the bottom of the role-policy page.
  - `8db1e83488f5ecf1d0ac04e124612df19234fe29`: add migration file `supabase/migrations/20261215124500_complaint_evidence_owner_delete.sql`.
  - `f3f68257343cb49d586a796c6cebe89d3748a2b0`: cleanup uploaded complaint evidence when customer/manager complaint upload or reply RPC fails.
- The Staging migration `complaint_evidence_owner_delete` was successfully applied. It permits an authenticated user to delete only objects in the `complaint-evidence` bucket whose first path folder equals that user's auth UID. Verified the policy is present in Staging.
- Frontend cleanup now covers partial multi-image upload failure and failed complaint submit/reply RPCs for Customer and Shop Manager. Existing Admin reply cleanup remains in place.
- Supabase Staging schema contains complaint threads/messages, customer/manager/admin complaint RPCs, order push queues, partner push events, COD ledger, and shop payout tables. The complaint RPC inventory includes `admin_list_complaints`, `admin_reply_to_complaint`, `admin_review_complaint`, `customer_list_own_complaints`, `customer_reply_to_complaint`, `customer_submit_complaint`, `manager_list_own_complaints`, `manager_reply_to_complaint`, and `manager_submit_complaint`.
- User's latest instruction supersedes older global-logout notes above: remove the all-devices/global logout feature entirely because the user does not want an OTP/manual process for it. Current `admin.html` has only current-device logout via `signOut({scope:'local'})`; no global logout or reauthentication OTP UI should be reintroduced. Previous sections describing global logout and its OTP flow are historical and superseded.
- Current Admin Login UI requirement: no Admin Login link in Customer Home header or Account page; keep the small Admin Login link only at the bottom of the relevant role-policy page.
- Latest Staging aggregate snapshot during this audit: 3 delivered orders, 1 processing order, 4 partner push events marked sent, and 1 shop payout marked paid. No order, payout, token, or customer/partner business record was modified by this audit.
- Staging logs show two historical `claim_approved_shop_for_verified_user` failures on 2026-12-15 at 10:02 UTC with SQLSTATE P0002: no approved application matched the verified email. This is a legitimate eligibility mismatch response (no approved application for that email), not a schema failure; the Edge Function maps P0002 to HTTP 404. Do not change the claim workflow to bypass the approved-email check.
- Staging HTTP error counts over the last 24h included 403/401/400 responses and two 500s; the two 500s above were the P0002 claim errors surfaced through a direct RPC call. A separate logged `resolution_note` missing-column error came from an ad-hoc management query, not the app runtime.
- Workflows have not yet been confirmed for commits `e8c36ab`/`f3f6825`; do not claim these changes are deployed to the Test Worker until a successful validation and deployment run is observed. Trigger or verify both workflows, then inspect the Test Worker. No Production deployment.
- User preference: finish source/backend work in a coherent batch before asking for a single consolidated app test. Avoid repetitive tiny progress updates or asking the user to paste SQL/code.


## 24. Post-transfer validation and Test deployment (2026-12-15)
- The workflow uncertainty noted in section 23 is now resolved for the source state recorded by handoff commit `3305f11d1ef93d01754862caeb22eec6eae4894f`.
- GitHub Actions validation run `49542987356` (Validate app files, run 634) completed successfully. The inline JavaScript validation and Wrangler configuration validation steps both succeeded.
- GitHub Actions Test Worker deployment run `49542987381` (Deploy Monisha Shopping Hub test Worker, run 560) completed successfully. The asset preparation and `wrangler deploy` steps both succeeded.
- Current Main source checks: Customer Home has exactly one Admin Login link, in the role-policy footer; the top/header Admin Login entry is absent. Customer/Manager complaint cleanup helper is present with seven call sites. Admin uses local-only logout; there is no global logout scope or reauthentication OTP UI.
- Staging Storage policy `complaint_evidence_owner_delete` was re-queried after deployment and remains present, scoped to authenticated users deleting only their own `complaint-evidence` UID folder.
- Staging migration history confirms `complaint_evidence_owner_delete` is recorded as applied (migration version `20261215124243`).
- The Test Worker deployment action succeeded, but an independent direct HTTP fetch of the Test Worker could not be completed from the current runtime due to DNS/network resolution failure. Do not claim browser-level smoke verification has been completed. The user should perform one consolidated real-device check when the remaining source/backend review is finished.
- Production Supabase and Production Worker remain untouched.


## 25. Additional Staging order/notification/complaint audit (2026-12-15)
- Read-only audit found 4 Staging orders: 3 are delivered and paid COD; 1 older order remains `processing`, COD payment pending, Admin decision `confirm`, customer confirmation `pending`. It was created 2026-12-14 and updated 2026-12-15. Do not auto-deliver, cancel, or alter it; determine whether it is an intentional test record or a genuine order before any state change.
- Workflow push events: 10 customer order-status events sent; 4 delivery-partner events sent; 24 workflow events sent; 1 workflow event remains pending. All events for the latest delivered order, including new-order, packed, partner-assigned, picked-up, out-for-delivery and delivered notifications, are marked sent.
- The one pending workflow event is a `shop_payout_paid_...` notification to an active Shop Manager with one registered push device. The event remains pending with zero attempts; no dispatch-function request was logged after the event was created. The frontend already contains a dispatcher call after the Admin payout-paid RPC, but this particular event was not dispatched. Do not mark it sent manually or fabricate a notification. Revisit dispatch retry behavior in the Admin UI so pending payout-paid notifications can be retried safely.
- Complaint status snapshot: 2 resolved, 1 open, 1 awaiting_response. Complaint RPCs exist for Admin, Customer and Manager, including image-path reply support. No complaint records were changed in this audit.
- A prior ad-hoc query against `complaint_responses.resolution_note` failed because that column does not exist; this was not an app query. Use the actual current table schema before writing future audit SQL.
- No order status, payment, payout, notification event, customer, shop, or delivery-partner record was modified during this audit.


## 26. Admin payout notification retry, checkout role guard, and Manager workspace restoration (2026-12-15)
- Admin payout notification dispatch now returns actionable errors instead of silently swallowing missing-session, HTTP, Edge Function, or failed-delivery responses. The Admin payout-paid flow still preserves the successful payout result and refreshes the payout list even if notification dispatch fails.
- Paid shop payout rows now expose a scoped “পেমেন্ট নোটিফিকেশন পুনরায় পাঠান” action. It invokes the existing authenticated `dispatch-order-workflow-push` function for that order only; it does not change payout status or mark events sent manually. If no pending/failed event exists, the UI reports that no retryable notification remains.
- Checkout frontend now blocks `delivery_partner_customer_mode` from attempting COD order submission and clearly asks the user to sign in with a separate active Customer account. This matches the Staging `create_cod_order_with_location` SECURITY DEFINER role check, which requires an active `customer` profile. The backend role restriction was intentionally not weakened.
- The active final `render` override previously replaced the newer sectioned Manager workspace with an older single-page Manager dashboard. The renderer now routes authenticated Shop Manager sessions directly to `mshRenderManagerWorkspace()`, preserving the newer navigation sections: Overview, Profile, Shop, Products, Orders, Earnings, Payments, Complaints and Settings.
- The Manager “Shop” section is now a shop-profile editor and product count view, while Pending/Approved product lists remain in the Products section. This removes duplicate `managerPendingProducts` / `managerApprovedProducts` element IDs and uses the existing manager-owned approved-shop RLS policy for shop profile updates.
- Staging schema/RLS audit confirmed the `shops` table has the fields used by the profile editor and that the Manager UPDATE policy is restricted to the active `shop_manager` who owns an approved shop. No shop profile was changed.
- The single older Staging order remains unchanged: it is still `processing`, with Admin decision `confirm`, shop availability decision unset, customer confirmation `pending`, and no delivery timeline events. Manager UI exposes the shop availability decision controls for this state. Do not mutate it until the user identifies whether it is a test order or a genuine order.
- GitHub Actions validation run `49544457557` and Test Worker deployment run `49544457402`, for source commit `2a7988e42c5d8636b63fb66e99a81d3f5ecee835`, both completed successfully. Inline JavaScript and Wrangler configuration checks passed; Test Worker deploy step succeeded.
- No Production Worker or Production Supabase project was changed. The successful deployment is not equivalent to a real-device browser smoke test; no Admin/Manager session is available in this environment to click through the protected UI or deliver the pending push event.
- No Staging order status, payment, payout, complaint, profile, or notification event was changed during this work.


## 14. Main Customer App blank-page fix and deployment verification (2026-12-15)
- User asked to complete the Main Customer App audit and proceed with the fixes.
- Confirmed root cause of the blank customer content: the second inline JavaScript block in root `index.html` contained malformed string concatenation/quotation in `deliveryApplyForm()`. The entire script block failed to parse, preventing the main customer app renderer and its event handlers from running.
- Fixed `deliveryApplyForm()` using a template literal and escaped customer email/name values with `mshEscape()`. The form still requires a signed-in Customer account and retains the full name, vehicle type, optional registration and delivery area fields.
- Updated the Local Shops page to identify server-loaded approved shops accurately and removed misleading Demo-shop wording.
- Confirmed Staging Guest Catalogue contains one approved shop and one approved product; the corresponding public views each return one row. Staging orders count was four at audit time. No customer/order/product records were changed.
- GitHub Actions HTML/inline-JavaScript validation passed after the fix (Main run `49572215743`; final Test Worker validation run `49572215636`). The validator checks all root HTML files, inline JS, service worker syntax, manifest and icon files.
- Deployment smoke test initially exposed a separate packaging defect: Test Worker did not copy `manifest.json` or `icons/` into `public/`, so `/manifest.json` returned HTTP 404. Fixed the Test deployment workflow to copy the manifest and icon assets. This was verified by a later full smoke test.
- Test Worker smoke test passed for `/`, `/admin.html`, `/delivery.html`, `/manifest.json`, and `/firebase-messaging-sw.js`; each returned HTTP 200. The root page was also checked to contain the Staging Supabase URL.
- Final Main integration commit: `2952e469b24a964a62bb3b6b25aa83ae4d95bed1`.
- Final Test Worker deployment run: `49572215636` — success. Cloudflare Test Worker version: `f3b28d00-d191-486a-9338-09424c65b268`. Test URL: https://monisha-shopping-hub-test.supercute5777.workers.dev/
- Production workflow run `49572215766` was skipped by its new guard. Production deployment now requires a manual `workflow_dispatch` with the exact confirmation `DEPLOY`; ordinary Main pushes cannot deploy Production.
- Production Worker and Production Supabase were not changed. The working source changes are on Main.
- Remaining verification: real-device browser interaction is still required to confirm the visual Home Page, live shop/product cards, search, customer sign-in, cart, COD checkout and order history. CI smoke tests verify static routes and configuration, not authenticated UI interactions. Do not claim those user journeys have passed until tested with a real browser session.
- No Staging customer/order/product/payout/complaint/profile records were changed during this fix.


## 2026-12-15: Remaining foreign-key index pass
- Supabase performance audit identified 12 remaining unindexed foreign keys across delivery push events, order push events, product image change requests, legacy shop payouts, and shop payouts.
- Applied additive, non-destructive index migration to Staging project `hagyetelvyadnuqtqxlr` and Production project `ssmmwvzmrxmpvteamhgo`: `index_remaining_foreign_keys_20261215`.
- Added matching source migration `supabase/migrations/20261215160000_index_remaining_foreign_keys.sql` to Main.
- No rows, orders, payouts, customer records, or tokens were changed.
- Post-migration Staging performance advisor no longer reports `unindexed_foreign_keys`; remaining info findings are unused-index notices (38). Do not drop those indexes based solely on short-term usage statistics.
- Staging security advisor still reports leaked-password protection disabled and 50 authenticated-callable SECURITY DEFINER functions. The latter require function-by-function authorization review; many are intentional Admin/Manager/Customer/Partner RPCs and must not be blanket-revoked. RLS-enabled/no-policy notices are expected for internal tables accessed only through guarded SECURITY DEFINER RPCs, but require continued role-path verification.
- Staging and Production DB migrations both applied successfully. Main source migration commit: `97913e70f550c680245abc3db8bc6d395f40755f`.
- Latest Main app commit remains the previous application commit; this new commit only adds migration documentation/source. Production Worker deployment remains manual-only and has not been dispatched. Four-role real-device E2E and actual FCM receipt remain unverified.

- Follow-up Production-only index pass: the Production project had 25 additional foreign keys without covering indexes that were already indexed in Staging. Applied additive migration `index_production_remaining_foreign_keys_20261215` to Production and added matching source file `supabase/migrations/20261215161000_index_production_remaining_foreign_keys.sql` to Main. Post-migration SQL confirms zero unindexed foreign keys in both Staging and Production.
- Latest migration-source commit: `8496bbe2e4c89d4b8b1cde9982d3c468b3acd7b1`. Validation completed successfully; Test Worker deployment was still running at the time of this handoff update. Production Worker workflow correctly skipped because it requires manual confirmation.


---

## CURRENT AUDIT UPDATE — 2026-12-17 (Feature Branch / MSH-STAGING)

### Protected scope
- Work continued only on `fix/test-worker-root-index-fallback-20261216`; Main/Production was not modified.
- Latest feature-branch HEAD at this update: `399bcf8200b550df664730ef99995dac766541df`.
- Supabase staging project ref: `hagyetelvyadnuqtqxlr` (MSH-STAGING). Production project remains separate.

### Changes completed and verified
1. Fixed the JavaScript syntax failure in the Customer/Manager/Delivery/Admin policy renderer. Inline-script validation now passes.
2. Corrected Cloudflare static-asset routing so Worker security headers wrap the website pages. Added `run_worker_first: true`, removed the root asset rewrite that caused a redirect loop, and repaired the Worker entry point.
3. Updated customer order lookup to use the actual DB field `assigned_partner_id` (not nonexistent `delivery_partner_id`).
4. Added staging-only RPC `customer_get_delivery_partner_contacts()`. It returns only assigned Delivery Partner name/phone for that signed-in active customer’s own orders in `out_for_delivery` or `delivered` status. It checks role/status and approved/verified partner; EXECUTE is denied to anon and granted to authenticated.
5. Updated Customer Order Tracking to use that RPC instead of querying private `profiles` rows directly. Partner phone can now be shown with a `tel:` call link where authorized.
6. Delivery Partner Dashboard already obtains customer name/phone from its guarded `delivery_partner_get_dashboard()` RPC for the partner’s assigned orders and displays a call link.
7. Corrected the `handle_new_user()` Auth trigger to store signup phone metadata in `profiles.phone`; safely backfilled existing staging profiles from Auth user metadata where phone was missing. Staging audit now reports customer 4/4, manager 1/1 and delivery partner 1/1 profiles with phone present; admin profile phone remains absent because its metadata had no phone.
8. Verified the customer contact RPC under a simulated active customer JWT claim in staging: it returned one eligible assigned order contact and name/phone fields were present. No phone number values were printed in this test.
9. Supabase table inventory, RLS policies and API grants were reviewed. Orders and order_items are read only by customer, assigned partner, owning shop manager or admin; profiles are self/admin only. The contact RPC provides the narrow cross-role phone disclosure needed for delivery coordination.
10. GitHub Actions run #908 succeeded end-to-end: inline HTML/JS validation, PWA manifest/assets build, Cloudflare Worker deployment, HTTP 200 smoke checks for app/admin/delivery/manifest/service worker/Asset Links/PNG icons, root start URL, security headers, and exact Test Worker origin CORS check for Admin Login. Invalid credentials were used only for CORS smoke testing; no real login or data mutation was performed.
11. Test Worker URL: https://monisha-shopping-hub-test.supercute5777.workers.dev
12. Latest successful deployment version reported by Wrangler: `5b290eef-853e-46f6-a318-91aaa14f11a4`.

### Current known limitations / follow-up verification
- The staging database has demo/test records; no real Customer, Manager or Delivery Partner login session was used to complete a live browser end-to-end order. User-facing phone display still needs a real test with the signed-in customer and assigned delivery partner.
- Admin profile has no phone stored in staging Auth metadata; if Admin phone display is ever required, add/verify it explicitly through the Admin profile workflow.
- Supabase security advisors currently report leaked-password protection disabled, 61 SECURITY DEFINER functions executable by authenticated users (many are intentionally guarded by role checks; review grants and guard clauses individually), 19 RLS-enabled tables without policies (currently no anon/authenticated table grants were found for those tables), 7 unindexed foreign keys and 36 unused indexes. Do not blindly revoke RPC access: Admin/Manager/Partner panels call authenticated RPCs. Continue function-by-function authorization review and enable leaked-password protection in Auth settings.
- The app remains staging/test deployment; do not call it production-ready or merge to Main until live role/order/contact/payment/complaint tests and final APK signing/release checks pass.

### Required live test checklist
- Customer: browse without login; sign in; checkout only from approved live products; submit COD order; see own order and contact assigned partner only after out-for-delivery/delivered.
- Manager: refresh and session persistence; own shop orders only; accept/pack; product pending approval; customer phone visible only for own orders; payout receipt confirmation Cash/UPI/Bank.
- Delivery Partner: active/approved/verified account; online/offline; offer accept/reject; assigned orders only; customer phone and call link; pickup → out-for-delivery → OTP completion; COD collection/remittance.
- Admin: hidden login gesture; approval queues separated; order/COD/complaint/payout controls; 28-day metrics; audit log; role restrictions.
- Confirm push/SMS delivery, complaint photo upload (up to 3), Manager/Admin/Customer policy screens, refresh/session behavior, Android WebView/TWA launch, and signed APK.


## HANDOFF ADDENDUM — 2026-12-17 06:48 UTC (after previous report)

This section records the additional completed work since the prior handoff update. Earlier entries remain as historical audit notes; where an earlier entry lists a finding that was later fixed, this addendum takes precedence for the current state.

### New work committed on the Feature Branch
- Policy renderer syntax fixed by replacing fragile nested quote/escape construction with safe role-specific back action strings and rebuilding the role policy page output. Inline JavaScript syntax checks passed.
- Cloudflare Worker-first asset handling repaired. `wrangler.jsonc` uses `run_worker_first: true`; Worker no longer rewrites the root to `/index.html` in a way that loops. Worker security headers are applied to static assets and health endpoint.
- Customer Order Tracking now queries `assigned_partner_id`, the actual staging schema column.
- Added and deployed staging RPC `public.customer_get_delivery_partner_contacts()`. It only returns partner contact data for the signed-in active customer’s own orders that are `out_for_delivery` or `delivered`, and only for active, approved, identity-verified delivery partners. It is SECURITY DEFINER with empty search path; PUBLIC/anon execution revoked and authenticated execution granted.
- Customer front end uses that narrow RPC for delivery-partner contact display rather than broad profile lookup. Partner contact details remain order-scoped and status-gated.
- Partner Dashboard already uses guarded `delivery_partner_get_dashboard()` to fetch customer contact details for that partner’s assigned orders.
- Signup Auth trigger `handle_new_user()` now copies validated phone metadata into `profiles.phone`; existing staging profiles with missing phone were backfilled from Auth metadata only. Staging phone audit showed customer 4/4, manager 1/1, delivery partner 1/1 populated. Admin profile phone not available in its Auth metadata.
- Simulated customer JWT/RPC test returned the expected eligible order contact with name and phone fields. Actual phone values were not logged or exposed during test.

### CI/deployment confirmation
- Workflow run #908 succeeded: https://github.com/supercute5777-del/monisha-shopping-hub/actions/runs/49994787730
- It validated inline HTML/JS, PWA manifest/assets, deployed to the Cloudflare Test Worker, and passed HTTP 200 smoke checks for customer app, Admin, Delivery, manifest, service worker, Android Asset Links and icons, root start URL, security headers, and exact Test Worker origin CORS for Admin Login.
- Latest handoff update commit: `6f933d3eb866476272f0ca76622af87072a90a25`.
- Handoff-file update workflow run #909 also completed successfully: https://github.com/supercute5777-del/monisha-shopping-hub/actions/runs/49995055523
- Test URL remains https://monisha-shopping-hub-test.supercute5777.workers.dev/
- Latest Worker deployment version associated with successful app run #908: `5b290eef-853e-46f6-a318-91aaa14f11a4`.
- Only Feature Branch and MSH-STAGING were changed during this work; Main and Production Worker/DB were not changed.

### Do not mark release-ready yet
- Successful CI smoke checks and SQL/RPC test are not a substitute for real Android/browser testing with real customer, manager and delivery-partner accounts.
- Remaining live checks: customer browse/login/COD checkout/order tracking; manager refresh/session and own-shop packing/product approvals; partner offer/accept/pickup/delivery OTP/COD remittance; partner/customer phone visibility only on assigned active orders; Admin review/complaints/28-day metrics/payout; push/SMS receipt; complaint upload (3 photos); hidden Admin access gesture and all role policy screens; final APK signing/installation/release.
- Security advisor review still needs attention: leaked-password protection is disabled; authenticated-executable SECURITY DEFINER RPCs need individual role/guard audit (do not blanket revoke); no-policy internal tables need privilege/access-path confirmation. Prior advisor counts were historical and may differ after latest migration/RPC changes; rerun advisor before release.
- The staging project contains test/demo data. Do not create new test applications/orders unless user explicitly authorizes a test run.


## CUSTOMER CART / COD CHECKOUT BLOCKER FIX — 2026-12-17
- User-provided screenshots showed a Customer account page, product detail page and product card all rendering a non-orderable Customer Preview state.
- Code audit found stale persisted Shop Manager session state (managerUser.backend) was blocking cart add and checkout even when a valid signed-in Customer (customerUser.role === customer) existed. The product card preview condition had already been corrected in a preceding commit, but actual add(id) and checkout() handlers still independently blocked orders.
- Fixed index.html add(id) and checkout() guards: only a Manager-only session without a Customer role is blocked; a real signed-in Customer can add the approved live product and proceed to COD checkout even if old manager preview state is cached. Manager-only preview remains blocked from ordering; delivery partner mode restrictions and live UUID/stock checks remain.
- Commit: fdcf2a8cdc58f9db949b6a0594ce4eb6de6d7e1d (branch fix/test-worker-root-index-fallback-20261216).
- Prior product-card fix commit: 9601f3d97ad1b5cceb483dad45707c2b963390e7. CI run #911 succeeded for that preceding commit: https://github.com/supercute5777-del/monisha-shopping-hub/actions/runs/49995958291
- The new handler fix is committed; verify its own GitHub Actions run and Test Worker deployment before telling user it is live. Static CI does not prove real Customer login/cart/COD end-to-end works.
- Required live test: refresh Test Worker; login with actual Customer account; open approved live product; add to cart; proceed to address form; submit a COD order only if user authorizes/chooses a real test order. Never create an unsolicited test order.
- Do not modify Main/Production.


## CUSTOMER ACCOUNT / CART / COD ISSUE — SCREENSHOTS + FIXES (2026-12-17)
- User sent screenshots of Customer Account, home catalogue and product detail/review screens. Account displayed a Customer label and phone; live catalogue showed one approved shop/product. Product card showed “শুধু পণ্য দেখা যাবে” and detail showed a Customer Preview notice saying orders were disabled.
- Root cause confirmed in `index.html`: stale Shop Manager session (`managerUser.backend`) incorrectly forced product preview/no-order mode even while a signed-in Customer role existed. The card condition was first fixed in commit `9601f3d97ad1b5cceb483dad45707c2b963390e7`.
- Further audit found add-to-cart handler `add(id)` and COD checkout handler `checkout()` had independent old Manager-only blocking guards, so fixing the card alone was insufficient.
- Corrected `index.html` add(id) and checkout() checks so a real authenticated Customer (`customerUser.role === 'customer'`) can add an approved live product and proceed to checkout despite a stale cached Manager session. Manager-only preview remains unable to order; delivery partner mode restrictions and existing UUID/stock checks remain intact.
- Main code fix commit: `fdcf2a8cdc58f9db949b6a0594ce4eb6de6d7e1d` on branch `fix/test-worker-root-index-fallback-20261216`.
- Handoff documentation update commit: `d064663fdf6987b9187fc154c6b585ae80332539` on same branch.
- GitHub Actions run #911 for preceding card-condition fix passed: https://github.com/supercute5777-del/monisha-shopping-hub/actions/runs/49995958291
- GitHub Actions run #912 for main add/checkout handler fix was checked and still in progress at last status query: https://github.com/supercute5777-del/monisha-shopping-hub/actions/runs/49996077067
- GitHub Actions run #913 for handoff docs update was checked and still in progress at last status query: https://github.com/supercute5777-del/monisha-shopping-hub/actions/runs/49996109554
- Do not tell user the latest fix is deployed/live until run #912 succeeds and the Test Worker is verified. Docs-only run #913 is not proof of app deployment.
- Real Customer account testing (login, approved product detail, add to cart, address, COD order submission) has not been performed. Do not create a real test order without user authorization.
- This update must be retained in all future handoff files. User explicitly requested that the project handoff file be updated automatically after every substantive work batch; do not wait for user to remind you.
- Main/Production must remain untouched.
