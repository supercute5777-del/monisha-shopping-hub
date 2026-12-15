-- Admin and shop-manager workflow notifications; all device tokens remain owner-scoped.
create table if not exists public.order_workflow_push_events (
 id uuid primary key default gen_random_uuid(),
 order_id uuid not null references public.orders(id) on delete cascade,
 recipient_id uuid not null references public.profiles(id) on delete cascade,
 recipient_role text not null check(recipient_role in ('admin','shop_manager')),
 event_key text not null,title text not null,body text not null,
 delivery_status text not null default 'pending' check(delivery_status in ('pending','sending','sent','failed')),
 attempt_count integer not null default 0,last_error text,created_at timestamptz not null default now(),sent_at timestamptz,
 unique(order_id,recipient_id,event_key)
);
create index if not exists idx_order_workflow_push_pending on public.order_workflow_push_events(created_at) where delivery_status in ('pending','failed');
alter table public.order_workflow_push_events enable row level security;
revoke all on public.order_workflow_push_events from anon,authenticated;
grant all on public.order_workflow_push_events to service_role;
drop policy if exists customer_push_tokens_active_account_access on public.customer_push_tokens;
create policy customer_push_tokens_active_account_access on public.customer_push_tokens for all to authenticated
using(customer_id=(select auth.uid()) and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.app_role in ('customer','delivery_partner','shop_manager','admin') and p.account_status='active'))
with check(customer_id=(select auth.uid()) and exists(select 1 from public.profiles p where p.id=(select auth.uid()) and p.app_role in ('customer','delivery_partner','shop_manager','admin') and p.account_status='active'));
create or replace function public.queue_order_workflow_push()
returns trigger language plpgsql security definer set search_path=''
as $$
declare v_key text; v_title text; v_body text; v_owner uuid; v_admin record;
begin
 if tg_op='INSERT' then v_key:='new_order';v_title:='নতুন অর্ডার এসেছে';v_body:='নতুন অর্ডার #'||left(new.id::text,8)||' এসেছে। দ্রুত যাচাই করুন।';
 elsif new.order_status is distinct from old.order_status then
 v_key:='status_'||new.order_status;
 v_title:=case new.order_status when 'accepted' then 'অর্ডার নিশ্চিত হয়েছে' when 'processing' then 'দোকান অর্ডার প্রস্তুত করছে' when 'packed' then 'অর্ডার প্যাকিং সম্পন্ন' when 'picked_up' then 'ডেলিভারি পার্টনার পণ্য সংগ্রহ করেছেন' when 'out_for_delivery' then 'অর্ডার ডেলিভারির পথে' when 'delivered' then 'অর্ডার ডেলিভারি সম্পন্ন' when 'cancelled' then 'অর্ডার বাতিল হয়েছে' else 'অর্ডারের অবস্থা পরিবর্তিত হয়েছে' end;
 v_body:='অর্ডার #'||left(new.id::text,8)||' — '||v_title||'।';
 else return new; end if;
 select s.owner_id into v_owner from public.shops s where s.id=new.shop_id and s.approval_status='approved';
 if v_owner is not null then insert into public.order_workflow_push_events(order_id,recipient_id,recipient_role,event_key,title,body) values(new.id,v_owner,'shop_manager',v_key,v_title,v_body) on conflict do nothing; end if;
 for v_admin in select p.id from public.profiles p where p.app_role='admin' and p.account_status='active' loop
 insert into public.order_workflow_push_events(order_id,recipient_id,recipient_role,event_key,title,body) values(new.id,v_admin.id,'admin',v_key,v_title,v_body) on conflict do nothing;
 end loop;return new;
end; $$;
revoke execute on function public.queue_order_workflow_push() from public,anon,authenticated;
grant execute on function public.queue_order_workflow_push() to service_role;
drop trigger if exists trg_queue_order_workflow_push_insert on public.orders;
create trigger trg_queue_order_workflow_push_insert after insert on public.orders for each row execute function public.queue_order_workflow_push();
drop trigger if exists trg_queue_order_workflow_push_update on public.orders;
create trigger trg_queue_order_workflow_push_update after update of order_status on public.orders for each row execute function public.queue_order_workflow_push();