# Android rebuild checkpoint — 2026-12-16

## Scope and branch safety
- Working branch: `rebuild/android-release-2026-12-16`.
- Base: `feature/supabase-admin-approval`.
- Do not merge into `main` or deploy Production without separate authorization.
- Test Supabase: `hagyetelvyadnuqtqxlr`.
- Test Worker: `https://monisha-shopping-hub-test.supercute5777.workers.dev/`.
- The previous APK is not the build source for this rebuild. Build from repository source only.

## Confirmed diagnosis and changes
- Repository's deploy workflow creates the deployable `public/` assets during CI by copying root `index.html`, `admin.html`, `delivery.html`, manifest and service worker. The checked-in `public/` folder only contains the Android `.well-known/assetlinks.json` file before the workflow runs.
- The previous smoke tests used `curl --location`, which could follow redirects and hide the actual direct response. They did not test all HTML pages as direct non-redirect responses.
- Updated `wrangler.jsonc`: `html_handling: none`, so HTML filenames are not rewritten by Cloudflare asset handling.
- Updated Test Worker workflow to run on this rebuild branch and to test direct HTTP 200 responses for `/`, `/admin.html`, `/delivery.html`, and `/launch.html`, as well as PWA assets.
- Added 10 consecutive direct root checks, with retries for transient edge errors.
- No changes to Production Worker, Production Supabase, or `main`.

## Verified GitHub Actions
- Commit `8e789c65fd9299f6a696f3bc5fbb074b0c255f03`.
- Validation run `49763605787`: success.
- Test Worker deployment run `49763605666`: success.
- Deploy smoke test direct results: `/api/health`, `/`, `/admin.html`, `/delivery.html`, `/launch.html`, `/manifest.json`, `/firebase-messaging-sw.js`, both SVG icons and `/.well-known/assetlinks.json` returned HTTP 200.
- Root query URL returned HTTP 200.
- 10 consecutive direct root checks returned HTTP 200.
- Android Digital Asset Links JSON passed the package/fingerprint check.

## Important limitations / next work
- CI success does not prove that every mobile network/Chrome edge location is serving correctly. The user previously saw HTTP 404 on-device; one final phone check remains necessary after this deployment.
- No Android Gradle/TWA source or APK build workflow existed in the repository at the start of this rebuild. The APK must be created as a new native Android build from the web app, not copied from an old APK.
- Before a release APK is signed, establish a durable signing-key process. A TWA release requires the matching SHA-256 certificate fingerprint in `/.well-known/assetlinks.json`; never generate a new signing key on every build.
- Continue with Android project/build pipeline, then audit critical app roles and flows against Test Supabase. Do not modify existing real orders or sole test product during validation.
