# Google Play release readiness — 2026-12-16

## Current facts from the uploaded APK
- Package: `com.monisha.shoppinghub`; versionCode 1; versionName 1.0.0.0.
- Target SDK: 36 (Android 16); minimum SDK: 24.
- APK archive signature verifies with a self-signed RSA-2048 / SHA-256 certificate.
- Certificate SHA-256 fingerprint matches the Test Worker `/.well-known/assetlinks.json`.
- The APK's merged manifest has `allowBackup=true`. It requests POST_NOTIFICATIONS; static manifest review found no SMS, contacts, microphone, camera, or location permissions.
- Static inspection is not malware certification, penetration testing, or a Play policy approval.
- The downloaded APK is a TWA wrapper pointing at the Test Worker, not a production app.

## Android hardening implemented on this branch
- Dedicated Android source is now tracked under `android/`.
- Target/compile SDK set to 36, AGP 8.13.0, Gradle 8.13, JDK 17.
- `allowBackup=false`, backup/data-transfer exclusions, cleartext HTTP disabled, system trust anchors only.
- TWA wrapper is configured for the Test Worker only. Production is deliberately not targeted or deployed.
- A Play preflight workflow builds a debug APK and an unsigned release AAB, runs Android lint, and checks package, target API, backup and cleartext settings.
- The debug APK uses the separate application ID `com.monisha.shoppinghub.debug`; it is for testing only.

## Signing and Digital Asset Links — not yet completed
- The old APK's self-signed certificate is not automatically the Google Play App Signing certificate.
- The existing signing-key info file in the user's Library contains key credentials; treat that key material as exposed and do not reuse it as a new Play upload key.
- Use Google Play App Signing with a new, separate upload key. Never commit a keystore or passwords to GitHub, source files, issue comments, logs, or this handoff.
- The final Play App Signing SHA-256 fingerprint must be added to the production host's `/.well-known/assetlinks.json` after the Play Console generates/displays it.
- The current Test Worker assetlinks entry only verifies the existing test APK certificate. Do not overwrite it with an unknown certificate.

## Play release blockers
1. A stable Production HTTPS host and Production app/backend readiness sign-off are required; the current wrapper intentionally points to Staging/Test.
2. A public Privacy Policy URL and in-app privacy access are required. Data Safety answers must be derived from actual collection/sharing by the app, backend and SDKs.
3. Account creation exists. Add and test an in-app account deletion request flow and a public web deletion-request URL, with legally required retention exceptions for order, payment, fraud and audit records.
4. Complete Data Safety, app access instructions for reviewers (Customer, Manager, Admin and Delivery Partner roles), content rating, target audience, ads declaration, store listing, screenshots and app icon.
5. Test TWA verification with the Play App Signing certificate, Android 16 behavior, notification permission, links, downloads, uploads, login and all four roles.
6. If this is a new personal Play developer account created after 13 Nov 2023, closed testing requires at least 12 testers opted in continuously for 14 days before requesting production access.
7. Play Console developer identity, registration and release submission must be completed by the account owner. No Play Console access or submission was performed by this workflow.

## Safety boundaries
- No Production Worker or Production Supabase changes.
- No release keystore or password in repository.
- No claim that a successful CI build equals Google Play approval or a complete security certification.

## CI preflight result — 2026-12-16
- Final preflight run `49787566241` passed all steps, including Android lint, debug APK build, release AAB build, package/target checks, and manifest checks for backup disabled and cleartext disabled.
- Artifact `Monisha-Play-Store-Preflight`, ID `16994023112`, expires 2026-12-30. It contains a debug APK and an unsigned release AAB.
- Inspected the downloaded AAB with `jarsigner`: it is unsigned, as intended for this preflight. It is not uploadable to Play Console until signed with a separately protected upload key.
- Inspected the debug APK manifest: package `com.monisha.shoppinghub.debug`, versionCode 2, targetSdk 36, minSdk 24, `allowBackup=false`, `fullBackupContent=false`, `usesCleartextTraffic=false`. It is intentionally a debuggable test build, not a store release.
- Build is still pointed at the Test Worker. No Play Console upload or Production release has occurred.