# Monisha Shopping Hub — Progress Checkpoint

Checked: 2026-12-11

## Branch safety
- Repository: `supercute5777-del/monisha-shopping-hub`
- Working branch: `feature/supabase-admin-approval`
- Keep `main` unchanged. This checkpoint is documentation only; no application code, database schema, rows, policies, views, or deployment were changed.

## Verified Supabase test results supplied by the user
- `public.shops`: total rows = 0; approved rows = 0.
- `public.products`: total rows = 0; approved rows = 0.
- Guest-view count: `public.public_guest_shops` = 0.
- Guest-view count: `public.public_guest_products` = 0.
- Earlier anon privilege test: direct SELECT on `public.shops` and `public.products` = false.
- These zero counts are consistent with there being no approved shop/product records. They do not, by themselves, prove that the views are incorrectly configured.

## Verified repository code observations
- The current `index.html` on this branch has Cloudflare Turnstile UI and posts shop applications to the existing Supabase Edge Function endpoint `submit-shop-application`.
- The same file still uses browser `localStorage` for customer sessions, cart, orders, local shop/product data, complaints, manager/delivery state, and other demo workflows.
- The separate Supabase review HTML is not the current `index.html`; do not assume its guest-read implementation is deployed.
- Do not repeat the prior schema/RLS/privilege audits or rerun the just-completed zero-row guest-view tests unless a later change specifically requires regression testing.

## Next safe work
1. Confirm which exact app build is currently active on Cloudflare before changing deployment.
2. Verify the existing `submit-shop-application` Edge Function's current implementation and Turnstile server-side token validation; do not recreate the function or repeat its earlier deployment.
3. Test one controlled shop application only after confirming the active endpoint and validation behavior. Do not insert fake shop/product records merely to make guest counts nonzero.
4. Only after a real shop application is accepted and Admin approval is implemented, test public guest visibility with that approved record.
5. Replace localStorage write workflows one at a time using the exact existing database schema and server-authoritative permissions.

## Safety constraints
- Never put a Supabase service-role secret in browser code.
- Keep Supabase Data API enabled.
- Preserve existing tables, data, RLS, and UI; no destructive SQL.
- Do not deploy to or modify `main` as part of this work.
