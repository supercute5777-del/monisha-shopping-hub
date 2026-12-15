# COD two-party workflow — staging test plan

Target branch: `feature/supabase-admin-approval`

Migration: `supabase/migrations/202612120005_cod_two_party_location_workflow.sql`

## Safety
- Do not run on production until read-only preflight checks pass.
- Use disposable customer and shop-manager accounts plus one approved test shop.
- Keep the Admin account separate.
- Do not use real customer addresses or phone numbers.
- Do not expose service-role credentials in the browser.
- The private push outbox is delivered by the trusted decide-cod-order Edge Function when the second decision is submitted; Firebase service-account secrets must be configured first.

## Required tests
1. Guest catalogue displays only approved products from approved shops.
2. Customer sign-up creates an active `profiles` row with role `customer`; email verification and sign-in work.
3. Customer cannot submit checkout without GPS coordinates.
4. Customer cannot submit an old local/demo product ID or products from more than one shop in one order.
5. A valid one-shop COD order is inserted with `order_status=processing`, `customer_confirmation_status=pending`, GPS, address, snapshots, and zero delivery fee.
6. Customer cannot directly INSERT into `orders` or `order_items`; the guarded RPC can.
7. The related shop manager sees the order and another shop manager cannot see or decide it.
8. Manager decision alone leaves the customer order pending and creates no push outbox row.
9. Admin decision alone leaves the customer order pending and creates no push outbox row.
10. If either party cancels / marks unavailable, the order becomes cancelled only after the second decision; exactly one cancellation push-outbox row is created.
11. If both approve, the Admin-set fee is used; the order becomes accepted/confirmed, total equals subtotal + delivery fee, stock is decremented exactly once, and exactly one confirmation push-outbox row is created.
12. A repeated RPC call cannot overwrite either party's decision, decrement stock again, or create a second outbox row.
13. The customer sees the final state and total on My Orders.
14. Existing shop applications, manager claims, product approvals, guest views, and delivery workflows still work.

## Not yet implemented
- Push delivery requires Firebase Web App config, public VAPID key, Edge Function deployment and Firebase service-account secrets.
- Automated integration tests against a disposable Supabase project.


## Push notification tests
15. Customer explicitly enables notifications on an HTTPS Android Chrome/PWA session.
16. The FCM token is stored only against the signed-in customer; another customer cannot read or modify it.
17. Manager's first decision does not create an outbox message or notify the customer.
18. The second decision finalizes the order and creates exactly one push outbox row.
19. The Edge Function sends one background notification to each registered device; repeated requests do not create another outbox row.
20. With notifications denied or no registered token, the order remains visible in My Orders and the outbox stays pending for later handling.
