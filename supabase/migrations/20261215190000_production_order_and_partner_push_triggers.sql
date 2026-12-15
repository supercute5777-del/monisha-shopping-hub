-- Production push-event trigger functions.
create or replace function public.queue_order_status_push_event()
returns trigger language plpgsql security definer set search_path=''
as $function$
declare v_title text; v_body text; v_status text;
begin
 if tg_op='UPDATE' and new.order_status is not distinct from old.order_status then return new; end if;
 v_status:=new.order_status;
 if v_status in ('accepted','cancelled') then return new; end if;
 v_title:=case v_status when 'pending' then 'নতুন অর্ডার তৈরি হয়েছে' when 'processing' then 'আপনার অর্ডার প্রস্তুত করা হচ্ছে' when 'packed' then 'আপনার অর্ডার প্যাকিং সম্পন্ন' when 'picked_up' then 'ডেলিভারি পার্টনার পণ্য সংগ্রহ করেছেন' when 'out_for_delivery' then 'আপনার অর্ডার ডেলিভারির পথে' when 'delivered' then 'আপনার অর্ডার পৌঁছে দেওয়া হয়েছে' else 'আপনার অর্ডারের অবস্থা পরিবর্তিত হয়েছে' end;
 v_body:='অর্ডার #'||left(new.id::text,8)||' — '||v_title||'।';
 insert into public.order_status_push_events(order_id,customer_id,order_status,title,body) values(new.id,new.customer_id,v_status,v_title,v_body) on conflict(order_id,order_status) do nothing;
 return new;
end; $function$;

create or replace function public.queue_customer_partner_assigned_push()
returns trigger language plpgsql security definer set search_path=''
as $function$
begin
 if new.assigned_partner_id is null or old.assigned_partner_id is not distinct from new.assigned_partner_id then return new; end if;
 insert into public.order_status_push_events(order_id,customer_id,order_status,title,body) values(new.id,new.customer_id,'partner_assigned','ডেলিভারি পার্টনার নির্ধারিত হয়েছে','আপনার অর্ডারের জন্য ডেলিভারি পার্টনার নির্ধারিত হয়েছে।') on conflict(order_id,order_status) do nothing;
 return new;
end; $function$;

create or replace function public.queue_delivery_partner_push_event()
returns trigger language plpgsql security definer set search_path=''
as $function$
declare v_order_id uuid; v_partner_id uuid; v_type text; v_title text; v_body text;
begin
 if tg_table_name='partner_order_offers' then v_order_id:=new.order_id;v_partner_id:=new.partner_id;v_type:='new_offer';v_title:='নতুন Delivery Offer';v_body:='আপনার জন্য একটি নতুন ডেলিভারি অর্ডার অফার এসেছে। অ্যাপ খুলে দেখুন।';
 elsif tg_table_name='orders' then
  if new.assigned_partner_id is null or old.assigned_partner_id is not distinct from new.assigned_partner_id then return new; end if;
  v_order_id:=new.id;v_partner_id:=new.assigned_partner_id;v_type:='assigned';v_title:='নতুন Order Assign হয়েছে';v_body:='একটি অর্ডার আপনার নামে নির্ধারিত হয়েছে। বিস্তারিত দেখুন।';
 else return new; end if;
 insert into public.delivery_partner_push_events(order_id,partner_id,event_type,title,body) values(v_order_id,v_partner_id,v_type,v_title,v_body) on conflict(order_id,partner_id,event_type) do nothing;
 return new;
end; $function$;

create or replace function public.queue_order_workflow_push()
returns trigger language plpgsql security definer set search_path=''
as $function$
declare v_key text;v_title text;v_body text;v_owner uuid;v_admin record;
begin
 if tg_op='INSERT' then v_key:='new_order';v_title:='নতুন অর্ডার এসেছে';v_body:='নতুন অর্ডার #'||left(new.id::text,8)||' এসেছে। দ্রুত যাচাই করুন।';
 elsif new.order_status is distinct from old.order_status then
  v_key:='status_'||new.order_status;
  v_title:=case new.order_status when 'accepted' then 'অর্ডার নিশ্চিত হয়েছে' when 'processing' then 'দোকান অর্ডার প্রস্তুত করছে' when 'packed' then 'অর্ডার প্যাকিং সম্পন্ন' when 'picked_up' then 'ডেলিভারি পার্টনার পণ্য সংগ্রহ করেছেন' when 'out_for_delivery' then 'অর্ডার ডেলিভারির পথে' when 'delivered' then 'অর্ডার ডেলিভারি সম্পন্ন' when 'cancelled' then 'অর্ডার বাতিল হয়েছে' else 'অর্ডারের অবস্থা পরিবর্তিত হয়েছে' end;
  v_body:='অর্ডার #'||left(new.id::text,8)||' — '||v_title||'।';
 elsif new.assigned_partner_id is distinct from old.assigned_partner_id and new.assigned_partner_id is not null then v_key:='partner_assigned';v_title:='ডেলিভারি পার্টনার অফার গ্রহণ করেছেন';v_body:='অর্ডার #'||left(new.id::text,8)||' একজন Delivery Partner গ্রহণ করেছেন। প্রস্তুতি নিয়ে পরবর্তী ধাপ সম্পন্ন করুন।';
 else return new; end if;
 select s.owner_id into v_owner from public.shops s where s.id=new.shop_id and s.approval_status='approved';
 if v_owner is not null then insert into public.order_workflow_push_events(order_id,recipient_id,recipient_role,event_key,title,body) values(new.id,v_owner,'shop_manager',v_key,v_title,v_body) on conflict(order_id,recipient_id,event_key) do nothing; end if;
 for v_admin in select p.id from public.profiles p where p.app_role='admin' and p.account_status='active' loop
  insert into public.order_workflow_push_events(order_id,recipient_id,recipient_role,event_key,title,body) values(new.id,v_admin.id,'admin',v_key,v_title,v_body) on conflict(order_id,recipient_id,event_key) do nothing;
 end loop;
 return new;
end; $function$;

revoke all on function public.queue_order_status_push_event() from public,anon,authenticated;
revoke all on function public.queue_customer_partner_assigned_push() from public,anon,authenticated;
revoke all on function public.queue_delivery_partner_push_event() from public,anon,authenticated;
revoke all on function public.queue_order_workflow_push() from public,anon,authenticated;

drop trigger if exists trg_queue_order_status_push_event on public.orders;
create trigger trg_queue_order_status_push_event after insert or update of order_status on public.orders for each row execute function public.queue_order_status_push_event();
drop trigger if exists trg_queue_customer_partner_assigned_push on public.orders;
create trigger trg_queue_customer_partner_assigned_push after update of assigned_partner_id on public.orders for each row execute function public.queue_customer_partner_assigned_push();
drop trigger if exists trg_queue_partner_assignment_push on public.orders;
create trigger trg_queue_partner_assignment_push after update of assigned_partner_id on public.orders for each row execute function public.queue_delivery_partner_push_event();
drop trigger if exists trg_queue_partner_offer_push on public.partner_order_offers;
create trigger trg_queue_partner_offer_push after insert on public.partner_order_offers for each row execute function public.queue_delivery_partner_push_event();
drop trigger if exists trg_queue_order_workflow_push_insert on public.orders;
create trigger trg_queue_order_workflow_push_insert after insert on public.orders for each row execute function public.queue_order_workflow_push();
drop trigger if exists trg_queue_order_workflow_push_update on public.orders;
create trigger trg_queue_order_workflow_push_update after update of order_status,assigned_partner_id on public.orders for each row execute function public.queue_order_workflow_push();
