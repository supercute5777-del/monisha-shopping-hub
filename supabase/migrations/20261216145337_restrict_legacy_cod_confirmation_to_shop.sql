drop function if exists public.admin_confirm_cod_cash_received(uuid,numeric,text);
create function public.admin_confirm_cod_cash_received(p_ledger_id uuid,p_amount numeric,p_reference text default null)
returns jsonb language plpgsql security definer set search_path=''
as $$
declare v_l public.cod_ledger%rowtype; v_order public.orders%rowtype; v_method text; v_ref text;
begin
 if auth.uid() is null or not public.is_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 select * into v_l from public.cod_ledger where id=p_ledger_id for update;
 if not found then raise exception 'COD ledger record not found' using errcode='P0002'; end if;
 if coalesce(v_l.collector_type,case when v_l.partner_id is not null then 'partner' else 'shop' end)<>'shop' then
  raise exception 'Delivery Partner remittances must use the two-party confirmation flow' using errcode='22023';
 end if;
 select * into v_order from public.orders where id=v_l.order_id for update;
 if not found or v_order.payment_method<>'cod' or v_order.order_status<>'delivered' then
  raise exception 'Only delivered shop COD orders can be reconciled' using errcode='22023';
 end if;
 if v_l.collected_at is null or v_l.amount_collected<>v_l.amount_due then raise exception 'Shop has not confirmed full collection' using errcode='22023'; end if;
 if p_amount is null or p_amount<>v_l.amount_due then raise exception 'Received amount must exactly match COD due' using errcode='22023'; end if;
 if v_l.verification_status='verified' then return jsonb_build_object('success',true,'already_verified',true); end if;
 v_method:=case when upper(coalesce(p_reference,'')) like 'UPI|%' then 'upi'
  when upper(coalesce(p_reference,'')) like 'BANK_TRANSFER|%' then 'bank_transfer' else 'cash' end;
 v_ref:=nullif(split_part(coalesce(p_reference,''),'|',2),'');
 update public.cod_ledger set amount_remitted=p_amount,remittance_reference=coalesce(v_ref,'Received by Main Admin'),
  remittance_method=v_method,remitted_at=now(),verified_by=auth.uid(),verification_status='verified' where id=p_ledger_id;
 update public.orders set payment_status='paid',updated_at=now() where id=v_l.order_id;
 insert into public.delivery_events(order_id,actor_id,event_type,note)
 values(v_l.order_id,auth.uid(),'cod_cash_remitted','Admin verified full shop COD received via '||upper(v_method));
 return jsonb_build_object('success',true,'status','verified','payment_status','paid');
end;
$$;
revoke execute on function public.admin_confirm_cod_cash_received(uuid,numeric,text) from public,anon;
grant execute on function public.admin_confirm_cod_cash_received(uuid,numeric,text) to authenticated;
revoke execute on function public.partner_confirm_cod_cash_collected(uuid) from public,anon,authenticated;
