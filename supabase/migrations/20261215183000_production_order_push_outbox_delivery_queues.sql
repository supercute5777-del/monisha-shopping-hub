-- Production additive order push delivery queues.
-- Client roles cannot read or mutate these service-managed queues.
create table if not exists public.order_push_outbox (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  customer_id uuid not null references public.profiles(id) on delete cascade,
  title text not null,
  body text not null,
  delivery_status text not null default 'pending',
  attempt_count integer not null default 0,
  last_error text,
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  constraint order_push_outbox_delivery_status_check check (delivery_status = any (array['pending','processing','sent','failed'])),
  constraint order_push_outbox_attempt_count_check check (attempt_count >= 0),
  constraint order_push_outbox_order_id_key unique (order_id)
);
create table if not exists public.order_push_deliveries (
  id uuid primary key default gen_random_uuid(),
  outbox_id uuid not null references public.order_push_outbox(id) on delete cascade,
  token_id uuid not null references public.customer_push_tokens(id) on delete cascade,
  delivery_status text not null default 'pending',
  attempt_count integer not null default 0,
  last_error text,
  created_at timestamptz not null default now(),
  claimed_at timestamptz,
  sent_at timestamptz,
  constraint order_push_deliveries_status_check check (delivery_status = any (array['pending','processing','sent','failed'])),
  constraint order_push_deliveries_attempt_count_check check (attempt_count >= 0),
  constraint order_push_deliveries_outbox_id_token_id_key unique (outbox_id,token_id)
);
create index if not exists order_push_outbox_customer_id_idx on public.order_push_outbox(customer_id);
create index if not exists order_push_deliveries_token_id_idx on public.order_push_deliveries(token_id);
alter table public.order_push_outbox enable row level security;
alter table public.order_push_deliveries enable row level security;
revoke all on public.order_push_outbox from anon, authenticated;
revoke all on public.order_push_deliveries from anon, authenticated;
grant all on public.order_push_outbox to service_role;
grant all on public.order_push_deliveries to service_role;
