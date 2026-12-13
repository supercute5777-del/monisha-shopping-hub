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
