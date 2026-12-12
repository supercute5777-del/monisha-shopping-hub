# Firebase Web Push setup — Monisha Shopping Hub

This is a setup guide; no Firebase credentials are committed here.

## Firebase Console
1. Create a Firebase project (Spark / no-cost plan is sufficient to start).
2. Add a Web App and copy its public Web App config into both:
   - the `MSH_FIREBASE_CONFIG` object in `index.html`
   - the `firebase.initializeApp({...})` object in `firebase-messaging-sw.js`
3. In Project settings → Cloud Messaging → Web Push certificates, generate a key pair. Put only the **public VAPID key** into `MSH_FIREBASE_VAPID_KEY` in `index.html`.
4. Enable Firebase Cloud Messaging for the project.
5. Do not commit a service-account JSON file or private key.

## Supabase Edge Function secrets
Set these secrets for `decide-cod-order`:
- `FIREBASE_PROJECT_ID`
- `FIREBASE_CLIENT_EMAIL`
- `FIREBASE_PRIVATE_KEY` (service-account private key; store only as an Edge Function secret)

Use a dedicated Firebase service account with the minimum permissions needed to send Firebase Cloud Messaging messages. Never paste its private key into chat, HTML, GitHub, or Cloudflare public assets.

## Deployment
Deploy `supabase/functions/decide-cod-order/index.ts` with JWT verification enabled.
The customer must sign in and explicitly allow notifications on each device/browser. The browser creates an FCM token and stores it in `public.customer_push_tokens` under the signed-in customer using RLS.

## Important delivery behavior
- The database writes one private push-outbox row only after both Shop Manager and Admin decisions have been recorded and the order is finalized.
- The trusted Edge Function runs when the second decision is submitted, then sends the queued message to the customer's registered FCM devices.
- If no device token exists, the outbox remains pending; the order status remains available in My Orders.
- Push delivery depends on device/browser permission, connectivity, Firebase configuration and token validity. My Orders remains the source of truth.
- This is Web Push for the hosted HTTPS/PWA site. A future native Android APK will need native Firebase Messaging integration separately.
