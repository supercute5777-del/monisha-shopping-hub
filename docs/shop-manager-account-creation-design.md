# Shop Manager Account Creation — Secure Design

Branch: `feature/supabase-admin-approval`

Status: DESIGN ONLY — no database, Edge Function, live app, or application records changed.

## Existing verified components

- `auth.users` has an `AFTER INSERT` trigger `on_auth_user_created` calling `public.handle_new_user()`.
- `handle_new_user()` creates a `profiles` row with `app_role='customer'` and `account_status='active'`.
- `public.current_app_role()` reads the active user's role from `profiles`.
- `public.is_admin()` compares that role to `admin`.
- `shops.owner_id` references `profiles.id`.
- Shop application review is handled by the existing admin-only `admin_review_shop_application` RPC.
- Existing manager UI in `index.html` uses browser `localStorage`; it is demo-only and must not be treated as authentication or authorization.

## Required flow

1. Shop owner submits an application without an account. It remains `pending`.
2. Admin reviews the application using the existing admin dashboard/RPC.
3. Only an `approved` application becomes eligible for manager onboarding.
4. Applicant signs up/signs in with Supabase Auth using the same email recorded on the application and completes Supabase email verification.
5. A server-side Edge Function validates the caller's JWT, retrieves the authenticated user's verified email from Auth, and finds the approved application with a matching normalized email.
6. The server checks that the application has not already been claimed and that the user does not already own a different shop.
7. In one database transaction, the server creates the shop using the application's approved details, sets `shops.owner_id = auth.uid()`, and changes the profile role to `shop_manager`. The function must be idempotent and return the existing shop if the same user retries the same claim.
8. All manager reads/writes remain protected by RLS using `auth.uid()`, `profiles.app_role='shop_manager'`, active account status, and `shops.owner_id=auth.uid()`.

## Critical security requirements

- Never accept `owner_id`, `app_role`, `approval_status`, or shop details as trusted client input.
- Never let a client set its own `app_role`.
- Never expose `SUPABASE_SERVICE_ROLE_KEY` in browser code.
- Edge Function must validate the JWT and require a verified email; do not disable JWT verification for this function.
- Do not use Application ID alone as proof of ownership.
- Do not auto-approve an application during account creation.
- Do not let this flow alter `New gol` or `TEST SHOP`; both remain pending unless explicitly approved by the user/admin.
- Do not create a test application or test manager account without explicit authorization.
- Keep `main` unchanged; implementation work belongs only on this feature branch.

## Important prerequisite before implementation

The current application form accepts both email and phone, but the available audit does not establish that the applicant's email is verified at submission time or that email is unique. The safe minimal onboarding route is to require the applicant to verify the same email through Supabase Auth before claiming the approved application. If the applicant's email can be changed after submission, an admin-controlled correction/audit process is required.

## Implementation components (not yet deployed)

A. Edge Function: `claim-approved-shop`
- Require authenticated caller JWT.
- Read verified email from Supabase Auth, not request JSON.
- Match exactly one approved `shop_applications` row by normalized email.
- Reject zero or multiple matches.
- Use a database-side transaction/RPC to atomically:
  - verify application status is still approved;
  - verify no existing claim/shop for the application;
  - verify profile exists and is active;
  - set profile role to `shop_manager` using trusted server-side execution;
  - insert the shop with `owner_id=auth.uid()` and `approval_status='approved'`;
  - persist a unique application-to-shop link or claim marker to prevent double claims.
- Return only the resulting shop ID and safe shop summary.

B. Database migration prerequisite
- Add a unique link from a shop to its source application (or a dedicated claim table) only after checking existing schema and constraints.
- Add uniqueness so one application cannot create multiple shops and one user cannot claim multiple unrelated applications unless product policy explicitly permits it.
- Ensure RLS does not permit authenticated users to modify `profiles.app_role`.
- Keep the existing customer signup trigger unchanged.

C. Frontend
- Replace localStorage manager password/account logic with Supabase Auth.
- Show manager onboarding only for a verified email with an approved application.
- After successful claim, load only the manager's own shop through RLS.
- Remove reliance on `appIndex` as an authorization boundary.

## Not yet implemented or tested

- No Edge Function source has been added.
- No SQL migration has been applied.
- No manager account has been created.
- No application has been approved or changed.
- No RLS negative tests have been run for cross-shop access.
- No changes have been made to `index.html`, `admin.html`, Supabase, or Cloudflare.

## Next required inspection

Before writing a migration, capture the exact current definitions of:
- `shops` and `shop_applications` columns and constraints;
- all policies on `profiles`, `shops`, and `shop_applications`;
- the existing `admin_review_shop_application` function;
- any existing Edge Function that handles shop application submission.

Then implement the atomic claim RPC and Edge Function without modifying the existing admin review workflow.
