-- Notify the customer when a delivery partner is assigned to their order.
create or replace function public.queue_customer_partner_assigned_push()
returns trigger language plpgsql security definer set search_path=''
as $$
begin
 if new.assigned_partner_id is null or old.assigned_partner_id is not distinct from new.assigned_partner_id then return new; end if;
 insert into public.order_status_push_events(order_id,customer_id,order_status,title,body)
 values(new.id,new.customer_id,'partner_assigned','ডেলিভারি পার্টনার নির্ধারিত হয়েছে','আপনার অর্ডারের জন্য ডেলিভারি পার্টনার নির্ধারিত হয়েছে।')
 on conflict(order_id,order_status) do nothing;
 return new;
end; $$;
revoke execute on function public.queue_customer_partner_assigned_push() from public,anon,authenticated;
grant execute on function public.queue_customer_partner_assigned_push() to service_role;
drop trigger if exists trg_queue_customer_partner_assigned_push on public.orders;
create trigger trg_queue_customer_partner_assigned_push after update of assigned_partner_id on public.orders
for each row execute function public.queue_customer_partner_assigned_push();
