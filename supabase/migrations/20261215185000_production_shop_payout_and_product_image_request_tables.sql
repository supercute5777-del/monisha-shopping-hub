-- Add empty Production payout ledgers and product image approval requests.
-- No historical payout rows are inserted or modified.
create table if not exists public.shop_payouts (
 id uuid primary key default gen_random_uuid(),
 shop_id uuid not null references public.shops(id) on delete restrict,
 order_id uuid not null unique references public.orders(id) on delete restrict,
 amount numeric not null check (amount >= 0),
 product_sales numeric not null check (product_sales >= 0),
 platform_margin numeric not null,
 payout_status text not null default 'pending' check (payout_status in ('pending','paid')),
 payment_method text check (payment_method in ('cash','upi','bank_transfer')),
 payment_reference text,
 created_at timestamptz not null default now(),
 paid_at timestamptz,
 paid_by uuid references public.profiles(id) on delete set null,
 cod_ledger_id uuid references public.cod_ledger(id) on delete set null,
 admin_received_amount numeric,
 shop_confirmed_at timestamptz,
 shop_confirmed_by uuid references public.profiles(id) on delete set null
);
create unique index if not exists shop_payouts_cod_ledger_uidx on public.shop_payouts(cod_ledger_id) where cod_ledger_id is not null;

create table if not exists public.shop_legacy_payouts (
 id uuid primary key default gen_random_uuid(),
 order_id uuid not null unique references public.orders(id) on delete restrict,
 shop_id uuid not null references public.shops(id) on delete restrict,
 amount numeric not null check (amount > 0),
 reason text not null,
 payout_status text not null default 'pending' check (payout_status in ('pending','paid')),
 payment_method text,
 payment_reference text,
 created_at timestamptz not null default now(),
 paid_at timestamptz,
 paid_by uuid references public.profiles(id) on delete set null,
 shop_confirmed_at timestamptz,
 shop_confirmed_by uuid references public.profiles(id) on delete set null,
 constraint shop_legacy_payouts_paid_method check (payout_status <> 'paid' or payment_method in ('cash','upi','bank_transfer'))
);

create table if not exists public.product_image_change_requests (
 id uuid primary key default gen_random_uuid(),
 product_id uuid not null references public.products(id) on delete cascade,
 shop_id uuid not null references public.shops(id) on delete cascade,
 manager_id uuid not null references public.profiles(id) on delete restrict,
 old_image_urls text[] not null default '{}',
 requested_image_urls text[] not null check (cardinality(requested_image_urls) between 1 and 5),
 status text not null default 'pending' check (status in ('pending','approved','rejected')),
 admin_note text,
 reviewed_by uuid references public.profiles(id) on delete set null,
 reviewed_at timestamptz,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create unique index if not exists product_image_change_one_pending_per_product
 on public.product_image_change_requests(product_id) where status='pending';
create index if not exists product_image_change_requests_pending_created
 on public.product_image_change_requests(status,created_at desc);

alter table public.shop_payouts enable row level security;
alter table public.shop_legacy_payouts enable row level security;
alter table public.product_image_change_requests enable row level security;
revoke all on public.shop_payouts,public.shop_legacy_payouts,public.product_image_change_requests from anon,authenticated;
grant all on public.shop_payouts,public.shop_legacy_payouts,public.product_image_change_requests to service_role;
