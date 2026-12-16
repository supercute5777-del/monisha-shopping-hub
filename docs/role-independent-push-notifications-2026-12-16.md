# Role-independent push notification fix — 2026-12-16

## User-visible issue
A Delivery Partner signed into the main app's Account page opened Push Notification settings and saw a message requiring Customer Sign In.

## Root cause
In Delivery Partner mode, the main app intentionally clears `customerUser` while retaining the valid Supabase Auth session in `mshCustomerSession` and the identity in `deliveryUser`. The notification page incorrectly treated the Customer UI object as proof of authentication.

## Fix
On branch `fix/role-independent-push-notifications-20261216`, the main app's shared notification handlers now:
- Resolve the token owner from `mshCustomerSession.user.id`, the authenticated Supabase user ID.
- Use that ID for checking, inserting and deleting only the current account's `customer_push_tokens` row.
- Permit the authenticated Delivery Partner session to use enable, status, self-test and disable actions without switching to Customer Mode.
- Use role-neutral sign-in guidance rather than asking for Customer Sign In.

## Existing role support
- The `test-customer-push` Edge Function already accepts active `customer`, `delivery_partner`, `shop_manager`, and `admin` profiles and sends a self-test only to the caller's registered devices. It does not create orders.
- The latest push-token RLS policy migration includes those four roles and enforces `customer_id = auth.uid()`, preserving per-account ownership.
- Manager, Admin and standalone Delivery Partner pages retain their existing role-specific controls.

## Safety and validation
- No SQL change or Edge Function change required.
- No Supabase deployment, Production Worker deployment, Main merge, or real notification send performed.
- Test each role on Test/Staging: enable permission, verify token saved under that user's ID, refresh status, send self-test, disable and confirm only that account's token is removed.
