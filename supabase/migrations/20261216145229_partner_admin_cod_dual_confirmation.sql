alter table public.cod_ledger
  add column if not exists remittance_submitted_by uuid references public.profiles(id),
  add column if not exists admin_received_amount numeric(12,2),
  add column if not exists admin_received_at timestamptz,
  add column if not exists admin_received_by uuid references public.profiles(id),
  add column if not exists admin_received_method text,
  add column if not exists admin_received_reference text,
  add column if not exists remittance_dispute_note text;

do $$
begin
  if not exists (select 1 from pg_constraint where conname='cod_ledger_admin_received_amount_nonnegative') then
    alter table public.cod_ledger add constraint cod_ledger_admin_received_amount_nonnegative
      check (admin_received_amount is null or admin_received_amount >= 0);
  end if;
  if not exists (select 1 from pg_constraint where conname='cod_ledger_admin_received_method_valid') then
    alter table public.cod_ledger add constraint cod_ledger_admin_received_method_valid
      check (admin_received_method is null or admin_received_method in ('cash','upi','bank_transfer'));
  end if;
end $$;

create or replace function public.partner_submit_cod_remittance(
  p_ledger_id uuid,p_amount numeric,p_method text,p_reference text default null
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_uid uuid:=auth.uid(); v_l public.cod_ledger%rowtype; v_order public.orders%rowtype;
 v_ref text:=nullif(btrim(coalesce(p_reference,'')),'');
begin
 if v_uid is null or not exists(select 1 from public.profiles where id=v_uid and app_role='delivery_partner' and account_status='active') then
  raise exception 'Active delivery partner required' using errcode='42501';
 end if;
 if p_method not in ('cash','upi') then raise exception 'Select Cash or UPI as the transfer method' using errcode='22023'; end if;
 if p_amount is null or p_amount<=0 then raise exception 'Enter a valid remittance amount' using errcode='22023'; end if;
 if p_method='upi' and v_ref is null then raise exception 'UPI transaction reference is required' using errcode='22023'; end if;
 select * into v_l from public.cod_ledger where id=p_ledger_id and partner_id=v_uid for update;
 if not found then raise exception 'COD ledger record not found for this partner' using errcode='P0002'; end if;
 select * into v_order from public.orders where id=v_l.order_id for update;
 if not found or v_order.order_status<>'delivered' or v_order.payment_method<>'cod' then
  raise exception 'Only delivered COD orders can be remitted' using errcode='22023';
 end if;
 if v_l.collected_at is null or v_l.amount_collected<>v_l.amount_due then raise exception 'First confirm full customer collection' using errcode='22023'; end if;
 if p_amount<>v_l.amount_collected then raise exception 'Remittance amount must match the collected amount; report any shortage to Admin instead of confirming' using errcode='22023'; end if;
 if v_l.remittance_submitted_by is not null then
  if v_l.remittance_submitted_by=v_uid and v_l.amount_remitted=p_amount and v_l.remittance_method=p_method and coalesce(v_l.remittance_reference,'')=coalesce(v_ref,'') then
   return jsonb_build_object('success',true,'already_submitted',true,'status',v_l.verification_status);
  end if;
  raise exception 'Remittance has already been submitted; contact Admin to resolve it' using errcode='22023';
 end if;
 update public.cod_ledger set amount_remitted=p_amount,remittance_method=p_method,remittance_reference=v_ref,
  remitted_at=now(),remittance_submitted_by=v_uid,verification_status='pending' where id=p_ledger_id;
 insert into public.delivery_events(order_id,actor_id,event_type,note)
 values(v_l.order_id,v_uid,'cod_remittance_submitted','Delivery Partner declared remittance of '||p_amount::text||' via '||upper(p_method)||
 case when v_ref is null then '' else '; reference: '||v_ref end);
 return jsonb_build_object('success',true,'status','awaiting_admin_confirmation','amount_submitted',p_amount,'method',p_method,'submitted_at',now());
end;
$$;

create or replace function public.admin_confirm_cod_remittance(
 p_ledger_id uuid,p_received_amount numeric,p_received_method text,p_received_reference text default null
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_l public.cod_ledger%rowtype; v_order public.orders%rowtype;
 v_ref text:=nullif(btrim(coalesce(p_received_reference,'')),''); v_match boolean; v_new_status text;
begin
 if auth.uid() is null or not public.is_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 if p_received_method not in ('cash','upi','bank_transfer') then raise exception 'Select how Admin received the money' using errcode='22023'; end if;
 if p_received_amount is null or p_received_amount<0 then raise exception 'Enter the actual amount received' using errcode='22023'; end if;
 if p_received_method='upi' and v_ref is null then raise exception 'Admin UPI receipt reference is required' using errcode='22023'; end if;
 select * into v_l from public.cod_ledger where id=p_ledger_id for update;
 if not found then raise exception 'COD ledger record not found' using errcode='P0002'; end if;
 select * into v_order from public.orders where id=v_l.order_id for update;
 if not found then raise exception 'Related order not found' using errcode='P0002'; end if;
 if v_l.verification_status='verified' and v_l.admin_received_at is not null then return jsonb_build_object('success',true,'already_verified',true,'status','verified'); end if;
 if v_l.collector_type<>'partner' or v_l.partner_id is null then raise exception 'This confirmation flow is for Delivery Partner COD remittances' using errcode='22023'; end if;
 if v_order.order_status<>'delivered' or v_order.payment_method<>'cod' then raise exception 'Only delivered COD orders can be reconciled' using errcode='22023'; end if;
 if v_l.collected_at is null or v_l.amount_collected<>v_l.amount_due then raise exception 'Partner has not confirmed full customer collection' using errcode='22023'; end if;
 if v_l.remittance_submitted_by is null or v_l.remitted_at is null then raise exception 'Partner has not submitted the remittance declaration' using errcode='22023'; end if;
 if v_l.admin_received_at is not null then raise exception 'Admin receipt has already been recorded; contact support for correction' using errcode='22023'; end if;
 v_match:=p_received_amount=v_l.amount_remitted and p_received_amount=v_l.amount_collected and v_l.amount_collected=v_l.amount_due;
 v_new_status:=case when v_match then 'verified' else 'disputed' end;
 update public.cod_ledger set admin_received_amount=p_received_amount,admin_received_at=now(),
  admin_received_by=auth.uid(),admin_received_method=p_received_method,admin_received_reference=v_ref,
  verification_status=v_new_status,verified_by=case when v_match then auth.uid() else null end,
  remittance_dispute_note=case when v_match then null else 'Partner declared ₹'||v_l.amount_remitted::text||
   '; Admin recorded receipt ₹'||p_received_amount::text||'; customer collection ₹'||v_l.amount_collected::text||
   '; COD due ₹'||v_l.amount_due::text end
 where id=p_ledger_id;
 insert into public.delivery_events(order_id,actor_id,event_type,note)
 values(v_l.order_id,auth.uid(),case when v_match then 'cod_remittance_admin_confirmed' else 'cod_remittance_disputed' end,
  'Admin recorded actual receipt ₹'||p_received_amount::text||' via '||upper(p_received_method)||
  case when v_ref is null then '' else '; reference: '||v_ref end||
  case when v_match then '; amounts match and verified' else '; amount mismatch, dispute opened' end);
 if v_match then update public.orders set payment_status='paid',updated_at=now() where id=v_l.order_id and payment_method='cod'; end if;
 return jsonb_build_object('success',true,'status',v_new_status,'partner_declared_amount',v_l.amount_remitted,
  'admin_received_amount',p_received_amount,'amounts_match',v_match);
end;
$$;

create or replace function public.partner_get_cod_ledger()
returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare v_uid uuid:=auth.uid(); v_rows jsonb;
begin
 if v_uid is null or not exists(select 1 from public.profiles where id=v_uid and app_role='delivery_partner' and account_status='active') then
  raise exception 'Active delivery partner required' using errcode='42501';
 end if;
 select coalesce(jsonb_agg(jsonb_build_object(
  'id',l.id,'order_id',l.order_id,'amount_due',l.amount_due,'amount_collected',l.amount_collected,
  'amount_remitted',l.amount_remitted,'verification_status',l.verification_status,'collected_at',l.collected_at,
  'remitted_at',l.remitted_at,'collection_method',l.collection_method,'collection_reference',l.collection_reference,
  'remittance_method',l.remittance_method,'remittance_reference',l.remittance_reference,
  'remittance_submitted_by',l.remittance_submitted_by,'admin_received_amount',l.admin_received_amount,
  'admin_received_at',l.admin_received_at,'admin_received_method',l.admin_received_method,
  'admin_received_reference',l.admin_received_reference,'remittance_dispute_note',l.remittance_dispute_note,
  'delivery_address',o.delivery_address,'delivery_landmark',o.delivery_landmark,
  'delivery_latitude',o.delivery_latitude,'delivery_longitude',o.delivery_longitude,'order_status',o.order_status
 ) order by l.created_at desc),'[]'::jsonb) into v_rows
 from public.cod_ledger l join public.orders o on o.id=l.order_id where l.partner_id=v_uid;
 return v_rows;
end;
$$;

create or replace function public.admin_get_cod_remittances()
returns jsonb language plpgsql stable security definer set search_path=''
as $$
declare v_rows jsonb;
begin
 if not public.is_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 select coalesce(jsonb_agg(jsonb_build_object(
  'id',l.id,'order_id',l.order_id,'partner_id',l.partner_id,
  'collector_type',coalesce(l.collector_type,case when l.partner_id is not null then 'partner' else 'shop' end),
  'collector_name',case when l.collector_type='shop' or l.partner_id is null then s.shop_name else p.full_name end,
  'collector_phone',case when l.collector_type='shop' or l.partner_id is null then coalesce(p_shop.phone,s.phone) else p.phone end,
  'shop_name',s.shop_name,'amount_due',l.amount_due,'amount_collected',l.amount_collected,
  'amount_remitted',l.amount_remitted,'collection_method',l.collection_method,'collection_reference',l.collection_reference,
  'remittance_method',l.remittance_method,'remittance_reference',l.remittance_reference,
  'remittance_submitted_by',l.remittance_submitted_by,'admin_received_amount',l.admin_received_amount,
  'admin_received_at',l.admin_received_at,'admin_received_by',l.admin_received_by,
  'admin_received_method',l.admin_received_method,'admin_received_reference',l.admin_received_reference,
  'remittance_dispute_note',l.remittance_dispute_note,'verification_status',l.verification_status,
  'collected_at',l.collected_at,'remitted_at',l.remitted_at,'partner_name',p.full_name,'partner_phone',p.phone,
  'delivery_address',o.delivery_address,'order_status',o.order_status
 ) order by l.created_at desc),'[]'::jsonb) into v_rows
 from public.cod_ledger l join public.orders o on o.id=l.order_id
 left join public.profiles p on p.id=l.partner_id left join public.shops s on s.id=o.shop_id
 left join public.profiles p_shop on p_shop.id=s.owner_id;
 return v_rows;
end;
$$;

revoke execute on function public.partner_submit_cod_remittance(uuid,numeric,text,text) from public,anon;
grant execute on function public.partner_submit_cod_remittance(uuid,numeric,text,text) to authenticated;
revoke execute on function public.admin_confirm_cod_remittance(uuid,numeric,text,text) from public,anon;
grant execute on function public.admin_confirm_cod_remittance(uuid,numeric,text,text) to authenticated;
revoke execute on function public.partner_get_cod_ledger() from public,anon;
grant execute on function public.partner_get_cod_ledger() to authenticated;
revoke execute on function public.admin_get_cod_remittances() from public,anon;
grant execute on function public.admin_get_cod_remittances() to authenticated;
revoke execute on function public.admin_confirm_cod_cash_received(uuid,numeric,text) from authenticated;
