CREATE OR REPLACE FUNCTION public.manager_confirm_shop_payout_received(p_payout_id uuid, p_received_amount numeric, p_received_method text, p_received_reference text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_shop_id uuid; v_payout public.shop_payouts%rowtype; v_legacy public.shop_legacy_payouts%rowtype;
 v_ref text:=nullif(btrim(coalesce(p_received_reference,'')),''); v_match boolean; v_status text; v_is_legacy boolean:=false;
 v_expected numeric;
begin
 if auth.uid() is null then raise exception 'Authentication required' using errcode='42501'; end if;
 select s.id into v_shop_id from public.shops s join public.profiles p on p.id=s.owner_id
 where s.owner_id=auth.uid() and s.approval_status='approved' and p.app_role='shop_manager' and p.account_status='active' limit 1;
 if v_shop_id is null then raise exception 'Approved active shop manager access required' using errcode='42501'; end if;
 if p_received_amount is null or p_received_amount<0 then raise exception 'Enter actual amount received' using errcode='22023'; end if;
 if p_received_method not in ('cash','upi','bank_transfer') then raise exception 'Select actual receipt method' using errcode='22023'; end if;
 if p_received_method<>'cash' and v_ref is null then raise exception 'UPI/Bank reference is required' using errcode='22023'; end if;

 select * into v_payout from public.shop_payouts where id=p_payout_id and shop_id=v_shop_id for update;
 if found then
  if v_payout.payout_status<>'paid' then raise exception 'Admin has not marked this payout paid' using errcode='22023'; end if;
  if v_payout.shop_receipt_status in ('confirmed','resolved') then return jsonb_build_object('success',true,'already_recorded',true,'receipt_status',v_payout.shop_receipt_status); end if;
  if v_payout.shop_receipt_status='disputed' then raise exception 'Receipt is disputed; contact Admin' using errcode='22023'; end if;
  v_expected:=coalesce(v_payout.admin_paid_amount,v_payout.amount);
  v_match:=p_received_amount=v_expected and p_received_amount=v_payout.amount and p_received_method=v_payout.payment_method and (p_received_method='cash' or coalesce(v_ref,'')=coalesce(v_payout.payment_reference,''));
  v_status:=case when v_match then 'confirmed' else 'disputed' end;
  update public.shop_payouts set shop_received_amount=p_received_amount,shop_received_method=p_received_method,
   shop_received_reference=v_ref,shop_confirmed_at=now(),shop_confirmed_by=auth.uid(),shop_receipt_status=v_status,
   shop_dispute_note=case when v_match then null else 'Admin paid ₹'||v_expected::text||' via '||
    coalesce(v_payout.payment_method,'unknown')||'; Manager reports ₹'||p_received_amount::text||' via '||
    p_received_method||'; shop due ₹'||v_payout.amount::text end
  where id=p_payout_id;
  return jsonb_build_object('success',true,'receipt_status',v_status,'admin_paid_amount',v_expected,'shop_received_amount',p_received_amount,'amounts_match',v_match);
 end if;

 select * into v_legacy from public.shop_legacy_payouts where id=p_payout_id and shop_id=v_shop_id for update;
 if not found then raise exception 'Payout record not found for your shop' using errcode='P0002'; end if;
 v_is_legacy:=true;
 if v_legacy.payout_status<>'paid' then raise exception 'Admin has not marked this legacy payout paid' using errcode='22023'; end if;
 if v_legacy.shop_receipt_status in ('confirmed','resolved') then return jsonb_build_object('success',true,'already_recorded',true,'receipt_status',v_legacy.shop_receipt_status); end if;
 if v_legacy.shop_receipt_status='disputed' then raise exception 'Receipt is disputed; contact Admin' using errcode='22023'; end if;
 v_expected:=coalesce(v_legacy.admin_paid_amount,v_legacy.amount);
 v_match:=p_received_amount=v_expected and p_received_amount=v_legacy.amount and p_received_method=v_legacy.payment_method and (p_received_method='cash' or coalesce(v_ref,'')=coalesce(v_legacy.payment_reference,''));
 v_status:=case when v_match then 'confirmed' else 'disputed' end;
 update public.shop_legacy_payouts set shop_received_amount=p_received_amount,shop_received_method=p_received_method,
  shop_received_reference=v_ref,shop_confirmed_at=now(),shop_confirmed_by=auth.uid(),shop_receipt_status=v_status,
  shop_dispute_note=case when v_match then null else 'Admin paid ₹'||v_expected::text||' via '||
   coalesce(v_legacy.payment_method,'unknown')||'; Manager reports ₹'||p_received_amount::text||' via '||
   p_received_method||'; shop due ₹'||v_legacy.amount::text end
 where id=p_payout_id;
 return jsonb_build_object('success',true,'receipt_status',v_status,'admin_paid_amount',v_expected,'shop_received_amount',p_received_amount,'amounts_match',v_match);
end;
$function$
;
revoke execute on function public.manager_confirm_shop_payout_received(uuid,numeric,text,text) from public,anon;
grant execute on function public.manager_confirm_shop_payout_received(uuid,numeric,text,text) to authenticated;
