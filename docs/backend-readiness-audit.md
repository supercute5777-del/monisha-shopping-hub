# Monisha Shopping Hub — Backend Readiness Audit

Branch: `feature/supabase-admin-approval`

## Verified repository state

- `index.html` is the current app entry point and still uses browser `localStorage` for customer sessions, shop applications, manager sessions, product submissions/approvals, orders, complaints, delivery-partner applications, assignments, GPS snapshots, OTP checks, and audit records.
- The Admin panel explicitly labels itself as a demo and has no server-side authentication.
- `Monisha_Shopping_Hub_Supabase_Review_v2 (2).html` adds the Supabase JS client and reads only `public_guest_shops` and `public_guest_products`. It does not convert the write workflows above into Supabase operations.
- The review HTML calls `loadSupabasePublicData()` at startup, but it is not the repository's `index.html`.
- The repository contains a file named `wrangler.jsonc।` (with a trailing Bengali danda character), not `wrangler.jsonc`. Its contents configure static assets only; no Worker API routes or secrets are defined there.
- The Supabase publishable key is used in browser code. This is expected for a public client only when database grants and RLS are correctly restrictive. A service-role key must never be placed in browser code.

## Security work already reported as completed

- RLS is enabled on the 17 existing public tables.
- A prior migration revoked TRUNCATE, REFERENCES, and TRIGGER from anon/authenticated.
- EXECUTE on selected helper functions was restricted; the auth trigger function remains trigger-invoked.
- Guest views `public_guest_shops` and `public_guest_products` were created and SELECT granted to anon/authenticated.
- Important unresolved check: the guest views' security-invoker/owner semantics and anon visibility against the base-table grants/RLS have not yet been verified. Do not assume the views are safe until tested as anon.

## Implementation blockers — do not bypass

1. No authoritative full table DDL, enum definitions, constraints, or complete policy definitions are currently in this repository. The existing application schema cannot safely be guessed.
2. The current Admin/shop/product/order workflows are localStorage-only. A UI-only patch would not provide secure approval or cross-device persistence.
3. Shop/product approval must be enforced in PostgreSQL/RLS or trusted server-side code, not by hiding buttons in the browser.
4. Shop managers must be tied to an authenticated user and one approved shop; customers must not be able to set their own app role or approval state.
5. Product approval must be Admin-only. Shop managers must not be able to change `approval_status`.
6. Order totals, payment status, delivery assignment, OTP verification, complaint decisions, and audit events must be server-authoritative. Browser localStorage is not a trusted source.

## Safe next implementation sequence

1. Export the exact schema for the existing tables, functions, triggers, grants, views, and RLS policies from the connected Supabase project.
2. Verify guest-view access using anon and authenticated test sessions; correct view security semantics before exposing public data.
3. Add narrowly scoped SQL/RPC operations for shop applications, Admin shop decisions, manager onboarding, product submissions, and Admin product decisions, using the existing real schema.
4. Add Supabase Auth-backed customer and manager sessions and replace localStorage writes workflow-by-workflow.
5. Add server-authoritative order, delivery, complaint, and audit operations.
6. Test each role (anon, customer, shop manager, Admin, delivery partner) against positive and negative cases before deploying.

## Important deployment note

Do not deploy this repository as a production commerce app yet. The presence of Supabase client code or enabled RLS alone does not make the localStorage workflows secure or live.
