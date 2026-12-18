# Affiliate Catalogue Setup — Monisha Shopping Hub

## Feature branch
`feature/affiliate-catalogue-admin-20261217` (based on `release/play-store-hardening-20261216`).
The production/main branch was not changed.

## Added
- `affiliate_products` migration with Amazon/Flipkart platform metadata, tracking tag, commission note and draft/active/hidden/retired statuses.
- RLS: public catalogue reads active entries only; all management operations require authenticated `public.is_admin() = true`.
- `affiliate-catalogue.js`: mixed customer catalogue cards with Partner Store Buy Now links; source platform and tracking fields are not rendered to customers.
- `affiliate-admin.html`: Admin login + `is_admin()` verification, add/edit/retire product records and metadata management.
- Admin dashboard link to Affiliate Catalogue Management.

## Required before activation
1. Migration has been applied successfully to `MSH-STAGING` (project ref `hagyetelvyadnuqtqxlr`); production project remains untouched.
2. Use only valid, approved Amazon/Flipkart affiliate URLs with your actual program tracking IDs. Do not fabricate a partner account or tag.
3. Verify that `public.is_admin()` is present and returns true only for actual Admins; migration depends on it.
4. Test logged-out/public active catalogue read, non-admin denied write, admin CRUD, hidden/draft products absent from customer view, HTTPS partner links and mobile rendering.
5. Verify affiliate program terms and required disclosure wording before Play Store release.

## Important scope
Affiliate checkout, order, payment, stock and delivery remain on the Partner Store website; affiliate items do not enter Monisha's internal COD cart. Partner price/availability may change. This branch adds catalogue display and admin data management only; migration is applied to staging only, not production; feature has not yet been live end-to-end tested.
