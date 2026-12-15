-- Queue one customer notification for each meaningful order status.
create table if not exists public.order_status_push_events (
  id uuid primary key default gen_random_uuid(),
  order_id uuid not null references public.orders(id) on delete cascade,
  customer_id uuid not null references public.profiles(id) on delete cascade,
  order_status text not null,
  title text not null,
  body text not null,
  delivery_status text not null default 'pending'
    check (delivery_status in ('pending','sending','sent','failed')),
  attempt_count integer not null default 0,
  last_error text,
  created_at timestamptz not null default now(),
  sent_at timestamptz,
  unique(order_id, order_status)
);
create index if not exists order_status_push_events_pending_idx
  on public.order_status_push_events(delivery_status, created_at)
  where delivery_status in ('pending','failed');
alter table public.order_status_push_events enable row level security;
revoke all on public.order_status_push_events from anon, authenticated;
grant all on public.order_status_push_events to service_role;

create or replace function public.queue_order_status_push_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_title text;
  v_body text;
  v_status text;
begin
  if tg_op = 'UPDATE' and new.order_status is not distinct from old.order_status then
    return new;
  end if;
  v_status := new.order_status;
  v_title := case v_status
    when 'pending' then 'নতুন অর্ডার তৈরি হয়েছে'
    when 'accepted' then 'আপনার অর্ডার নিশ্চিত হয়েছে'
    when 'processing' then 'আপনার অর্ডার প্রস্তুত করা হচ্ছে'
    when 'packed' then 'আপনার অর্ডার প্যাকিং সম্পন্ন'
    when 'picked_up' then 'ডেলিভারি পার্টনার পণ্য সংগ্রহ করেছেন'
    when 'out_for_delivery' then 'আপনার অর্ডার ডেলিভারির পথে'
    when 'delivered' then 'আপনার অর্ডার পৌঁছে দেওয়া হয়েছে'
    when 'cancelled' then 'আপনার অর্ডার বাতিল হয়েছে'
    else 'আপনার অর্ডারের অবস্থা পরিবর্তিত হয়েছে'
  end;
  v_body := 'অর্ডার #' || left(new.id::text,8) || ' — ' || v_title || '।';
  insert into public.order_status_push_events(order_id,customer_id,order_status,title,body)
  values(new.id,new.customer_id,v_status,v_title,v_body)
  on conflict(order_id,order_status) do nothing;
  return new;
end;
$function$;

drop trigger if exists trg_queue_order_status_push_event on public.orders;
create trigger trg_queue_order_status_push_event
after insert or update of order_status on public.orders
for each row execute function public.queue_order_status_push_event();


create or replace function public.queue_order_status_push_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_title text;
  v_body text;
  v_status text;
begin
  if tg_op = 'UPDATE' and new.order_status is not distinct from old.order_status then
    return new;
  end if;
  v_status := new.order_status;
  -- Accepted/cancelled COD decisions already use the legacy finalized-order
  -- outbox in decide-cod-order; avoid sending those twice.
  if v_status in ('accepted','cancelled') then
    return new;
  end if;
  v_title := case v_status
    when 'pending' then 'নতুন অর্ডার তৈরি হয়েছে'
    when 'processing' then 'আপনার অর্ডার প্রস্তুত করা হচ্ছে'
    when 'packed' then 'আপনার অর্ডার প্যাকিং সম্পন্ন'
    when 'picked_up' then 'ডেলিভারি পার্টনার পণ্য সংগ্রহ করেছেন'
    when 'out_for_delivery' then 'আপনার অর্ডার ডেলিভারির পথে'
    when 'delivered' then 'আপনার অর্ডার পৌঁছে দেওয়া হয়েছে'
    else 'আপনার অর্ডারের অবস্থা পরিবর্তিত হয়েছে'
  end;
  v_body := 'অর্ডার #' || left(new.id::text,8) || ' — ' || v_title || '।';
  insert into public.order_status_push_events(order_id,customer_id,order_status,title,body)
  values(new.id,new.customer_id,v_status,v_title,v_body)
  on conflict(order_id,order_status) do nothing;
  return new;
end;
$function$;

-- Trigger execution is internal; do not expose this SECURITY DEFINER function via PostgREST.
revoke all on function public.queue_order_status_push_event() from public, anon, authenticated;
grant execute on function public.queue_order_status_push_event() to service_role;
