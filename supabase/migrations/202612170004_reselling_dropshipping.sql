-- Monisha Shopping Hub: reseller / dropship product and fulfillment tracking
create table if not exists public.reselling_products (
 id uuid primary key default gen_random_uuid(),
 title text not null check(char_length(title) between 2 and 180),
 category text not null default 'অন্যান্য',
 image_url text not null default '',
 supplier_name text not null,
 supplier_product_url text not null default '',
 supplier_sku text not null default '',
 purchase_price numeric(12,2) not null default 0 check(purchase_price>=0),
 selling_price numeric(12,2) not null default 0 check(selling_price>=0),
 fulfillment_type text not null default 'dropshipping' check(fulfillment_type in ('reselling','dropshipping')),
 stock_note text not null default 'supplier_stock',
 status text not null default 'draft' check(status in ('draft','active','hidden')),
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 constraint reselling_supplier_url_https check(supplier_product_url='' or supplier_product_url ~ '^https://')
);
create index if not exists reselling_products_public_idx on public.reselling_products(status,category,updated_at desc);
alter table public.reselling_products enable row level security;
drop policy if exists reselling_products_public_read on public.reselling_products;
create policy reselling_products_public_read on public.reselling_products for select to anon,authenticated using(status='active');
drop policy if exists reselling_products_admin_all on public.reselling_products;
create policy reselling_products_admin_all on public.reselling_products for all to authenticated using(public.is_admin()=true) with check(public.is_admin()=true);

create table if not exists public.supplier_fulfillment_orders (
 id uuid primary key default gen_random_uuid(),
 msh_order_ref text not null,
 customer_name text not null default '',
 customer_phone text not null default '',
 delivery_address text not null default '',
 product_id uuid references public.reselling_products(id) on delete set null,
 product_title text not null,
 qty integer not null default 1 check(qty>0),
 customer_total numeric(12,2) not null default 0,
 supplier_cost numeric(12,2) not null default 0,
 supplier_name text not null,
 supplier_order_ref text not null default '',
 tracking_ref text not null default '',
 fulfillment_status text not null default 'awaiting_supplier' check(fulfillment_status in ('awaiting_supplier','submitted_to_supplier','accepted','packed','shipped','delivered','cancelled','returned','supplier_issue')),
 admin_note text not null default '',
 created_by uuid references auth.users(id) on delete set null,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create index if not exists supplier_fulfillment_orders_status_idx on public.supplier_fulfillment_orders(fulfillment_status,created_at desc);
alter table public.supplier_fulfillment_orders enable row level security;
drop policy if exists supplier_fulfillment_orders_admin_all on public.supplier_fulfillment_orders;
create policy supplier_fulfillment_orders_admin_all on public.supplier_fulfillment_orders for all to authenticated using(public.is_admin()=true) with check(public.is_admin()=true);