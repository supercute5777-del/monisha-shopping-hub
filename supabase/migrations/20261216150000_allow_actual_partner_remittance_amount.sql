create or replace function public.partner_submit_cod_remittance(
 p_ledger_id uuid,p_amount numeric,p_method text,p_reference text default null
) returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_uid uuid:=auth.uid(); v_l public.cod_ledger%rowtype; v_order public.orders%rowtype; v_ref text:=nullif(btrim(coalesce(p_reference,'')),'');
begin
 if v_uid is null or not exists(select 1 from public.profiles where id=v_uid and app_role='delivery_partner' and account_status='active') then
  raise exception 'Active delivery partner required' using errcode='42501';
 end if;
 if p_method is null or p_method not in ('cash','upi') then raise exception 'Select Cash or UPI as transfer method' using errcode='22023'; end if;
 if p_amount is null or p_amount<=0 then raise exception 'Enter actual remittance amount' using errcode='22023'; end if;
 if p_method='upi' and v_ref is null then raise exception 'UPI transaction reference is required' using errcode='22023'; end if;
 select * into v_l from public.cod_ledger where id=p_ledger_id and partner_id=v_uid for update;
 if not found then raise exception 'COD ledger record not found for this partner' using errcode='P0002'; end if;
 select * into v_order from public.orders where id=v_l.order_id for update;
 if not found or v_order.order_status<>'delivered' or v_order.payment_method<>'cod' then raise exception 'Only delivered COD orders can be remitted' using errcode='22023'; end if;
 if v_l.collected_at is null or v_l.amount_collected<>v_l.amount_due then raise exception 'First confirm full customer collection' using errcode='22023'; end if;
 if v_l.remittance_submitted_by is not null then
  if v_l.remittance_submitted_by=v_uid and v_l.amount_remitted=p_amount and v_l.remittance_method=p_method and coalesce(v_l.remittance_reference,'')=coalesce(v_ref,'') then
   return jsonb_build_object('success',true,'already_submitted',true,'status',v_l.verification_status);
  end if;
  raise exception 'Remittance already submitted; contact Admin for correction' using errcode='22023';
 end if;
 update public.cod_ledger set amount_remitted=p_amount,remittance_method=p_method,remittance_reference=v_ref,
  remitted_at=now(),remittance_submitted_by=v_uid,verification_status='pending' where id=p_ledger_id;
 insert into public.delivery_events(order_id,actor_id,event_type,note)
 values(v_l.order_id,v_uid,'cod_remittance_submitted','Partner declared actual remittance ₹'||p_amount::text||
  ' against customer collection ₹'||v_l.amount_collected::text||' via '||upper(p_method)||
  case when v_ref is null then '' else '; reference: '||v_ref end);
 return jsonb_build_object('success',true,'status','awaiting_admin_confirmation','amount_submitted',p_amount,
  'expected_amount',v_l.amount_collected,'amount_matches',p_amount=v_l.amount_collected);
end;
$$;
grant execute on function public.partner_submit_cod_remittance(uuid,numeric,text,text) to authenticated;
