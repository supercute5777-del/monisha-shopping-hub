# Production website deployment

This directory is a separate Production-connected build. It does not replace the existing Test Worker.

## Cloudflare Pages setup

Create a NEW Pages project; do not edit or delete `monisha-shopping-hub-test`.

- Connect repository: `supercute5777-del/monisha-shopping-hub`
- Production branch for this controlled rollout: `feature/supabase-admin-approval`
- Root directory: `production/public`
- Framework preset: `None`
- Build command: leave empty
- Build output directory: `.`

Deploy the new Pages project and keep its generated `.pages.dev` address private until the Production checks are complete.

## Important

- The page uses the Production Supabase project URL and its existing publishable key.
- It includes Manager login/claim and the current customer/shop application UI.
- It does not copy any service-role key or Turnstile secret into the browser.
- Do not point the Test Worker at this folder.
- Do not change the Production database schema as part of this deployment.
- A successful static deployment does not prove Manager login, product operations, COD operations, or shop application submission. Verify those separately before public launch.
