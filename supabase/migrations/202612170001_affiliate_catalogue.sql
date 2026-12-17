-- Monisha Shopping Hub: Amazon / Flipkart affiliate catalogue
-- Review and apply manually in Supabase SQL Editor before enabling affiliate items.
create table if not exists public.affiliate_products (
  id uuid primary key default gen_random_uuid(),
  title text not null check (char_length(title) between 2 and 180),
  description text not null default '' check (char_length(description) <= 3000),
  category text not null default 'অন্যান্য' check (char_length(category) <= 120),
  image_url text not null default '',
  price_display text not null default '' check (char_length(price_display) <= 80),
  platform text not null check (platform in ('amazon','flipkart')),
  partner_url text not null,
  tracking_tag text not null default '',
  commission_note text not null default '',
  status text not null default 'draft' check (status in ('draft','active','hidden','retired')),
  created_by uuid references auth.users(id) on delete set null,
  updated_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint affiliate_products_partner_url_https check (partner_url ~ '^https://')
);
create index if not exists affiliate_products_public_idx on public.affiliate_products(status, category, updated_at desc);
alter table public.affiliate_products enable row level security;
drop policy if exists affiliate_products_public_active_read on public.affiliate_products;
create policy affiliate_products_public_active_read on public.affiliate_products for select to anon, authenticated using (status = 'active');
drop policy if exists affiliate_products_admin_read on public.affiliate_products;
create policy affiliate_products_admin_read on public.affiliate_products for select to authenticated using (public.is_admin() = true);
drop policy if exists affiliate_products_admin_insert on public.affiliate_products;
create policy affiliate_products_admin_insert on public.affiliate_products for insert to authenticated with check (public.is_admin() = true);
drop policy if exists affiliate_products_admin_update on public.affiliate_products;
create policy affiliate_products_admin_update on public.affiliate_products for update to authenticated using (public.is_admin() = true) with check (public.is_admin() = true);
drop policy if exists affiliate_products_admin_delete on public.affiliate_products;
create policy affiliate_products_admin_delete on public.affiliate_products for delete to authenticated using (public.is_admin() = true);
