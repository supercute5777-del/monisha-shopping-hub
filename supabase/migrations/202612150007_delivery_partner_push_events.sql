-- Queue push notifications for new delivery offers and newly assigned delivery orders.
create table if not exists public.delivery_partner_push_events (
 id uuid primary key default gen_random_uuid(),
 order_id uuid not null references public.orders(id) on delete cascade,
 partner_id uuid not null references public.profiles(id) on delete cascade,
 event_type text not null check (event_type in ('new_offer','assigned')),
 title text not null,
 body text not null,
 delivery_status text not null default 'pending' check (delivery_status in ('pending','sending','sent','failed')),
 attempt_count integer not null default 0,
 last_error text,
 created_at timestamptz not null default now(),
 sent_at timestamptz,
 unique(order_id,partner_id,event_type)
);
alter table public.delivery_partner_push_events enable row level security;
revoke all on public.delivery_partner_push_events from anon, authenticated;
grant all on public.delivery_partner_push_events to service_role;

create or replace function public.queue_delivery_partner_push_event()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_order_id uuid; v_partner_id uuid; v_type text; v_title text; v_body text;
begin
 if tg_table_name='partner_order_offers' then
   v_order_id:=new.order_id; v_partner_id:=new.partner_id; v_type:='new_offer';
   v_title:='নতুন Delivery Offer';
   v_body:='আপনার জন্য একটি নতুন ডেলিভারি অর্ডার অফার এসেছে। অ্যাপ খুলে দেখুন।';
 elsif tg_table_name='orders' then
   if new.assigned_partner_id is null or old.assigned_partner_id is not distinct from new.assigned_partner_id then return new; end if;
   v_order_id:=new.id; v_partner_id:=new.assigned_partner_id; v_type:='assigned';
   v_title:='নতুন Order Assign হয়েছে';
   v_body:='একটি অর্ডার আপনার নামে নির্ধারিত হয়েছে। বিস্তারিত দেখুন।';
 else return new;
 end if;
 insert into public.delivery_partner_push_events(order_id,partner_id,event_type,title,body)
 values(v_order_id,v_partner_id,v_type,v_title,v_body)
 on conflict(order_id,partner_id,event_type) do nothing;
 return new;
end; $$;
revoke execute on function public.queue_delivery_partner_push_event() from public,anon,authenticated;
grant execute on function public.queue_delivery_partner_push_event() to service_role;
drop trigger if exists trg_queue_partner_offer_push on public.partner_order_offers;
create trigger trg_queue_partner_offer_push after insert on public.partner_order_offers
for each row execute function public.queue_delivery_partner_push_event();
drop trigger if exists trg_queue_partner_assignment_push on public.orders;
create trigger trg_queue_partner_assignment_push after update of assigned_partner_id on public.orders
for each row execute function public.queue_delivery_partner_push_event();
