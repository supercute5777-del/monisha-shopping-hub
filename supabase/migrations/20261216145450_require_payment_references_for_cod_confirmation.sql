create or replace function public.partner_confirm_cod_cash_collected(
 p_ledger_id uuid,p_method text default 'cash',p_reference text default null
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_uid uuid:=auth.uid(); v_l public.cod_ledger%rowtype; v_ref text:=nullif(btrim(coalesce(p_reference,'')),'');
begin
 if v_uid is null or not exists(select 1 from public.profiles where id=v_uid and app_role='delivery_partner' and account_status='active') then
  raise exception 'Active delivery partner required' using errcode='42501';
 end if;
 if p_method is null or p_method not in ('cash','upi') then raise exception 'Select Cash or UPI' using errcode='22023'; end if;
 if p_method='upi' and v_ref is null then raise exception 'Customer UPI transaction reference is required' using errcode='22023'; end if;
 select * into v_l from public.cod_ledger where id=p_ledger_id and partner_id=v_uid for update;
 if not found then raise exception 'COD ledger record not found' using errcode='P0002'; end if;
 if not exists(select 1 from public.orders where id=v_l.order_id and order_status='delivered' and payment_method='cod') then
  raise exception 'Order must be delivered COD' using errcode='22023';
 end if;
 if v_l.collected_at is not null and v_l.amount_collected=v_l.amount_due then
  if v_l.collection_method=p_method and coalesce(v_l.collection_reference,'')=coalesce(v_ref,'') then
   return jsonb_build_object('success',true,'already_collected',true,'amount_collected',v_l.amount_collected);
  end if;
  raise exception 'Customer collection already confirmed; contact Admin for correction' using errcode='22023';
 end if;
 update public.cod_ledger set amount_collected=amount_due,collected_at=now(),collection_method=p_method,
  collection_reference=v_ref,collector_type='partner',collector_id=v_uid where id=p_ledger_id;
 insert into public.delivery_events(order_id,actor_id,event_type,note)
 values(v_l.order_id,v_uid,'cod_cash_collected','Delivery partner confirmed customer COD collection by '||upper(p_method)||
 case when v_ref is null then '' else '; customer transaction reference: '||v_ref end);
 return jsonb_build_object('success',true,'amount_collected',v_l.amount_due,'collection_method',p_method,'status','collected');
end;
$$;

create or replace function public.partner_submit_cod_remittance(
 p_ledger_id uuid,p_amount numeric,p_method text,p_reference text default null
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_uid uuid:=auth.uid(); v_l public.cod_ledger%rowtype; v_order public.orders%rowtype; v_ref text:=nullif(btrim(coalesce(p_reference,'')),'');
begin
 if v_uid is null or not exists(select 1 from public.profiles where id=v_uid and app_role='delivery_partner' and account_status='active') then raise exception 'Active delivery partner required' using errcode='42501'; end if;
 if p_method is null or p_method not in ('cash','upi') then raise exception 'Select Cash or UPI as transfer method' using errcode='22023'; end if;
 if p_amount is null or p_amount<=0 then raise exception 'Enter a valid remittance amount' using errcode='22023'; end if;
 if p_method='upi' and v_ref is null then raise exception 'UPI transaction reference is required' using errcode='22023'; end if;
 select * into v_l from public.cod_ledger where id=p_ledger_id and partner_id=v_uid for update;
 if not found then raise exception 'COD ledger record not found for this partner' using errcode='P0002'; end if;
 select * into v_order from public.orders where id=v_l.order_id for update;
 if not found or v_order.order_status<>'delivered' or v_order.payment_method<>'cod' then raise exception 'Only delivered COD orders can be remitted' using errcode='22023'; end if;
 if v_l.collected_at is null or v_l.amount_collected<>v_l.amount_due then raise exception 'First confirm full customer collection' using errcode='22023'; end if;
 if p_amount<>v_l.amount_collected then raise exception 'Remittance amount must match collected amount' using errcode='22023'; end if;
 if v_l.remittance_submitted_by is not null then
  if v_l.remittance_submitted_by=v_uid and v_l.amount_remitted=p_amount and v_l.remittance_method=p_method and coalesce(v_l.remittance_reference,'')=coalesce(v_ref,'') then return jsonb_build_object('success',true,'already_submitted',true,'status',v_l.verification_status); end if;
  raise exception 'Remittance already submitted; contact Admin for correction' using errcode='22023';
 end if;
 update public.cod_ledger set amount_remitted=p_amount,remittance_method=p_method,remittance_reference=v_ref,
  remitted_at=now(),remittance_submitted_by=v_uid,verification_status='pending' where id=p_ledger_id;
 insert into public.delivery_events(order_id,actor_id,event_type,note)
 values(v_l.order_id,v_uid,'cod_remittance_submitted','Partner declared remittance ₹'||p_amount::text||' via '||upper(p_method)||
 case when v_ref is null then '' else '; reference: '||v_ref end);
 return jsonb_build_object('success',true,'status','awaiting_admin_confirmation','amount_submitted',p_amount);
end;
$$;

create or replace function public.admin_confirm_cod_remittance(
 p_ledger_id uuid,p_received_amount numeric,p_received_method text,p_received_reference text default null
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_l public.cod_ledger%rowtype; v_order public.orders%rowtype; v_ref text:=nullif(btrim(coalesce(p_received_reference,'')),''); v_match boolean; v_new_status text;
begin
 if auth.uid() is null or not public.is_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 if p_received_method is null or p_received_method not in ('cash','upi','bank_transfer') then raise exception 'Select how Admin received the money' using errcode='22023'; end if;
 if p_received_amount is null or p_received_amount<0 then raise exception 'Enter actual amount received' using errcode='22023'; end if;
 if p_received_method='upi' and v_ref is null then raise exception 'Admin UPI receipt reference is required' using errcode='22023'; end if;
 select * into v_l from public.cod_ledger where id=p_ledger_id for update;
 if not found then raise exception 'COD ledger record not found' using errcode='P0002'; end if;
 select * into v_order from public.orders where id=v_l.order_id for update;
 if not found then raise exception 'Related order not found' using errcode='P0002'; end if;
 if v_l.verification_status='verified' and v_l.admin_received_at is not null then return jsonb_build_object('success',true,'already_verified',true,'status','verified'); end if;
 if v_l.collector_type<>'partner' or v_l.partner_id is null then raise exception 'Delivery Partner remittance only' using errcode='22023'; end if;
 if v_order.order_status<>'delivered' or v_order.payment_method<>'cod' then raise exception 'Only delivered COD orders can be reconciled' using errcode='22023'; end if;
 if v_l.collected_at is null or v_l.amount_collected<>v_l.amount_due then raise exception 'Partner has not confirmed full collection' using errcode='22023'; end if;
 if v_l.remittance_submitted_by is null or v_l.remitted_at is null then raise exception 'Partner remittance declaration required' using errcode='22023'; end if;
 if v_l.admin_received_at is not null then raise exception 'Admin receipt already recorded; contact support' using errcode='22023'; end if;
 v_match:=p_received_amount=v_l.amount_remitted and p_received_amount=v_l.amount_collected and v_l.amount_collected=v_l.amount_due;
 v_new_status:=case when v_match then 'verified' else 'disputed' end;
 update public.cod_ledger set admin_received_amount=p_received_amount,admin_received_at=now(),admin_received_by=auth.uid(),
  admin_received_method=p_received_method,admin_received_reference=v_ref,verification_status=v_new_status,
  verified_by=case when v_match then auth.uid() else null end,
  remittance_dispute_note=case when v_match then null else 'Partner declared ₹'||v_l.amount_remitted::text||
   '; Admin recorded receipt ₹'||p_received_amount::text||'; customer collection ₹'||v_l.amount_collected::text||
   '; COD due ₹'||v_l.amount_due::text end where id=p_ledger_id;
 insert into public.delivery_events(order_id,actor_id,event_type,note)
 values(v_l.order_id,auth.uid(),case when v_match then 'cod_remittance_admin_confirmed' else 'cod_remittance_disputed' end,
  'Admin recorded receipt ₹'||p_received_amount::text||' via '||upper(p_received_method)||
  case when v_ref is null then '' else '; reference: '||v_ref end||
  case when v_match then '; amounts match and verified' else '; amount mismatch, dispute opened' end);
 if v_match then update public.orders set payment_status='paid',updated_at=now() where id=v_l.order_id and payment_method='cod'; end if;
 return jsonb_build_object('success',true,'status',v_new_status,'partner_declared_amount',v_l.amount_remitted,
  'admin_received_amount',p_received_amount,'amounts_match',v_match);
end;
$$;
grant execute on function public.partner_confirm_cod_cash_collected(uuid,text,text) to authenticated;
grant execute on function public.partner_submit_cod_remittance(uuid,numeric,text,text) to authenticated;
grant execute on function public.admin_confirm_cod_remittance(uuid,numeric,text,text) to authenticated;
