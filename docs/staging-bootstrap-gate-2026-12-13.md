# Monisha Shopping Hub — Staging bootstrap gate

Date: 2026-12-13
Target branch: `feature/supabase-admin-approval`
Staging project ID: `hagyetelvyadnuqtqxlr`
Staging URL: `https://hagyetelvyadnuqtqxlr.supabase.co`

## Current state

- The Staging Supabase project is newly created and reports Healthy.
- Data API was enabled at project creation (user screenshot).
- The main production project remains separate and was not modified.
- The old `Monisha Shopping Hub Test1` project was paused by the user; it was not deleted.
- The repository contains additive migrations for admin shop review, approved shop claim, guest-view hardening draft, manager product-image controls, and the COD workflow.
- The repository does **not** contain a complete initial/core schema migration for all existing application tables, policies, views, triggers, storage buckets, and helper functions. The original core schema was created outside the checked-in migration history; this is documented in the SQL execution register.

## Safety decision

Do not apply `202612120005_cod_two_party_location_workflow.sql` to the empty Staging project yet. It references existing `profiles`, `shops`, `products`, `orders`, and `order_items` tables and helpers such as `is_admin()`. The new project does not inherit these objects from production. Applying the COD migration before establishing the baseline schema would fail and would not constitute a valid test.

Do not copy production customer/shop/product/order rows into Staging. For COD testing, use synthetic records only after the schema and policies are reproduced.

## One-pass Staging baseline check

Run this single read-only query in the **Staging** SQL Editor. It makes no changes and reports whether the baseline objects required by the existing app and COD migration exist.

```sql
WITH required_objects(object_name, object_type) AS (
  VALUES
    ('profiles','table'),
    ('shops','table'),
    ('products','table'),
    ('orders','table'),
    ('order_items','table'),
    ('shop_applications','table'),
    ('public_guest_shops','view'),
    ('public_guest_products','view')
),
observed AS (
  SELECT
    r.object_name,
    r.object_type,
    CASE
      WHEN r.object_type='table' THEN to_regclass('public.'||r.object_name) IS NOT NULL
      ELSE EXISTS (
        SELECT 1 FROM information_schema.views v
        WHERE v.table_schema='public' AND v.table_name=r.object_name
      )
    END AS exists_now
  FROM required_objects r
)
SELECT
  count(*) FILTER (WHERE exists_now) AS existing_required_objects,
  count(*) FILTER (WHERE NOT exists_now) AS missing_required_objects,
  jsonb_agg(
    jsonb_build_object(
      'name',object_name,
      'type',object_type,
      'exists',exists_now
    ) ORDER BY object_type,object_name
  ) AS object_inventory
FROM observed;
```

## Next engineering gate

If the baseline objects are missing (expected for a new blank project), reconstruct the schema from the source-of-truth SQL / database schema export before applying app migrations. The checked-in repo does not currently provide a complete reproducible bootstrap. Do not improvise a partial replacement schema: it would make the COD test misleading and could hide integration failures.

Once baseline schema exists, apply the relevant checked-in migrations in dependency order, run `docs/cod-staging-post-migration-check.sql`, then test signup and the COD workflow with synthetic users/products only. Firebase push delivery remains a separate configuration/deployment step.

## Explicit non-actions

- No production SQL was run.
- No production data was copied.
- No COD migration was applied to Staging yet.
- No secrets or service-role keys were requested or stored.


## Recovery of existing Library artifacts (reviewed 2026-12-13)

The following user-owned Library files were found and inspected; no new SQL export is needed from the user at this point:

- `Monisha_Shopping_Hub_Core_Database.sql` and `Monisha_Shopping_Hub_Core_Database_Safe.sql` — early core-schema scripts. They are not the final source of truth for the current live schema; early role names differ from the later `shop_manager` schema.
- `monisha_base_schema_phase1_corrected_review_only.sql` — reconstructed column-only phase, explicitly incomplete/review-only.
- `Monisha_Test_Base_Schema_REVIEW_ONLY.sql` — reconstructed 17-table base schema, explicitly omits policies/grants/functions/triggers/views.
- `Monisha_Test_Base_Schema_INSTALL_CANDIDATE.sql` and `Monisha_Test_Base_Schema_INSTALL_FIXED.sql` — 17-table test install candidates with constraints/indexes/RLS/functions/views and a restrictive API lockdown. Both headers target the retired test project ID `ygjaagnbjapqrgrfgidf`, not the newly created Staging project `hagyetelvyadnuqtqxlr`. They have not been executed against live PostgreSQL. They also intentionally give anon/authenticated no table privileges and install no application policies, so they are not by themselves a working app/COD staging environment.
- `Monisha_Test_Post_Install_Verification.sql` — read-only verification script for the 17 base tables, guest views, and functions.

### Revised next step

Do not ask the user to re-export the same schema. Reconcile the recovered install candidate with the latest COD migration, current app callsites, and existing reviewed security findings. Produce a Staging-specific, clearly labeled install package for project `hagyetelvyadnuqtqxlr`; do not simply run or relabel the retired-project candidate. Keep app-facing grants/policies closed until the reviewed least-privilege phase is ready. No SQL has been applied to Staging or Production in this recovery step.


## Additional recovered security-design artifacts

A further Library search found `monisha_base_schema_completeness_audit.md`, `Monisha_Test_Base_Schema_Audit.md`, and `monisha_security_migration_design_review_only.sql`.

Confirmed from those artifacts:
- The reconstructed base inventory is 17 tables / 161 columns, but completeness is not proven for every source export.
- The reconstructed audit counted 90 constraints, 30 indexes, 8 public functions and 2 guest views; the install candidate intentionally does not establish a working application permission model.
- The legacy `Monisha_Shopping_Hub_Core_Database_Safe.sql` has known policy weaknesses: shop-owner product INSERT does not force pending approval; product UPDATE can modify protected approval fields; shops owner UPDATE does not itself protect approval status; policy role vocabulary includes legacy `shopkeeper` and does not match current `shop_manager`.
- The security design review correctly requires column-limited profile/shop/product updates, guarded COD RPCs before revoking direct order INSERT, participant-scoped order reads, and exact guest-view security options.
- The historical grant export was truncated/limited, so a complete grant inventory is still not proven by the recovered files.

## Engineering decision

The staging bootstrap must be split into independently reviewable phases: (1) base objects only, (2) reviewed current-role functions/auth bootstrap, (3) least-privilege grants and RLS, (4) guest views, (5) COD workflow, (6) synthetic end-to-end tests. Do not combine a partial schema with permissive legacy policies. Do not label the COD workflow deployable until the RPCs, browser callsites, and delivery-status transitions have been tested together.


## Phase 1 package created

Created `supabase/staging/20261213_staging_base_phase1.sql` from the recovered 77 KB `Monisha_Test_Base_Schema_INSTALL_FIXED.sql` artifact. The package is explicitly retargeted to Staging project ref `hagyetelvyadnuqtqxlr`, adds a preflight guard that aborts if any public base table already exists, preserves the 17-table baseline and reviewed functions/views/auth profile trigger, keeps anon/authenticated table and sequence access locked down, and does not register the database-wide RLS event trigger.

This is a guarded one-time base install candidate, not yet executed or PostgreSQL-validated. It is not a working app environment by itself; customer/manager/admin API access remains blocked until Phase 2 is fully reconciled and tested.

## Why Phase 2 is not yet an executable grant script

The recovered security design review and completeness audit explicitly say the historic grants export was truncated, and current policies contain unsafe legacy writes. The exact current frontend access patterns and all table/column/sequence ACLs are not completely proven by the saved exports. Therefore no guessed permissive RLS policy/grant SQL is generated. Phase 2 must be authored only after those exact ACL and policy facts are reconciled; otherwise the app could either remain broken or expose cross-user/shop data.


## Phase 2 COD-only access package created

Created `supabase/staging/20261213_staging_cod_access_phase2.sql` (commit `1848c72`). This is intentionally limited to staging COD validation:
- anon: approved shops/products through the security-invoker guest views and underlying read policies.
- authenticated: own profile; approved catalogue plus own-shop/admin reads; orders and order_items only when customer, owning shop manager, assigned delivery partner, or Admin.
- exposes only the guarded COD checkout, shop-decision and admin-decision RPCs.
- explicitly revokes direct client writes on orders, order_items and profiles.
- includes a preflight guard that aborts unless the base tables and three COD RPCs exist.

Apply order in Staging only: Phase 1 base schema -> existing COD workflow migration `202612120005_cod_two_party_location_workflow.sql` -> Phase 2 COD access. Phase 2 is not the complete app security model; it does not enable product editing, shop manager CRUD, delivery status transitions, complaints, payouts, or all Admin dashboard operations. No SQL has been executed on Staging or Production by the assistant.
