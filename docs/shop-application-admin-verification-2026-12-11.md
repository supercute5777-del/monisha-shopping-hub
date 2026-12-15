# Shop application and admin approval verification — 2026-12-11

This note reconciles the prior conversation evidence. It corrects an earlier assistant statement that incorrectly implied a successful shop application had been inserted.

## Confirmed prior test history
- On 2026-12-10, the published site displayed browser-side "CAPTCHA: Success" but "Supabase verification: Failed".
- The Edge Function returned HTTP 403 with `CAPTCHA verification failed`; the reported Cloudflare error code was `invalid-input-secret`.
- Cloudflare analytics at that time showed Challenges issued: 5, solved: 4, validation success: 0%.
- A later update/deployment of the existing `submit-shop-application` Edge Function was reported successful. The deployed function verifies the Turnstile token with Cloudflare Siteverify, then calls the existing `submit_shop_application` RPC, and returns an application ID and `pending` status if the RPC succeeds.
- A later diagnostic edit produced a Syntax Error and was not deployed; the previously successful function deployment remained active.
- No subsequent successful real application submission, application ID, or SQL insert result is recorded in the available prior-chat history.
- A database audit reported `shop_applications` had 0 rows at that audit time. Therefore a successful insert is not established.

## Admin approval status
- The `shop_applications` table and `submit_shop_application` RPC exist.
- An Admin SELECT policy named `shop_applications_admin_read` was observed.
- The RPC was observed as SECURITY DEFINER and returned UUID; EXECUTE grants at the time were limited to postgres/service_role.
- The Admin approval panel/workflow was described as demo/uncertain. No end-to-end Admin approve/reject test is recorded.
- Do not claim Admin approval is working until the real pending application is visible to Admin and an approve/reject action is verified against the database.

## Latest Turnstile settings action
- The existing Cloudflare widget "Monisha Shopping Hub" uses Sitekey `0x4AAAAAAGpHyq1JlCwm4PBv`, matching the current app `index.html`.
- User added the production Worker hostname `monisha-shopping-hub.supercute5777.workers.dev` while retaining `monisha-shopping-hub-test.supercute5777.workers.dev`.
- Cloudflare showed "Successfully updated site settings".
- Widget mode remained Managed.
- Do not rotate the Secret Key. Prior chat reports the Supabase `TURNSTILE_SECRET_KEY` had already been replaced with the matching Cloudflare secret; its value must never be exposed.

## Exact next step — no repeat of completed audits
1. Run one real shop application from the published test site, using valid applicant details and completing Turnstile. Do not create a fake database row.
2. Record the UI result. A success response must include an application ID and `pending` status; a browser CAPTCHA success alone is not sufficient.
3. Check Supabase Edge Function logs for the same request and check `shop_applications` for the corresponding row.
4. Only after a pending row is confirmed, test Admin visibility and approve/reject workflow. Do not repeat schema/RLS audits or redeploy the function unless the new test exposes a specific error.

## Safety
- Keep `main` unchanged; work on `feature/supabase-admin-approval`.
- Do not recreate the existing function/RPC, rotate Turnstile keys, or re-run already completed schema/RLS audits.
- Never disclose or paste Secret Key values.
