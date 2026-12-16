CREATE OR REPLACE FUNCTION public.admin_get_finance_summary()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_received numeric(14,2); v_partner_paid numeric(14,2); v_shop_paid numeric(14,2);
 v_partner_pending numeric(14,2); v_shop_pending numeric(14,2); v_shop_unconfirmed numeric(14,2);
 v_shop_disputed numeric(14,2); v_shop_confirmed numeric(14,2);
begin
 if not public.is_admin() then raise exception 'Admin access required' using errcode='42501'; end if;
 select coalesce(sum(amount_remitted),0) into v_received from public.cod_ledger where verification_status='verified';
 select coalesce(sum(amount),0) into v_partner_paid from public.partner_payouts where payout_status='paid';
 select coalesce((select sum(amount) from public.shop_payouts where payout_status='paid'),0)+coalesce((select sum(amount) from public.shop_legacy_payouts where payout_status='paid'),0) into v_shop_paid;
 select coalesce(sum(amount),0) into v_partner_pending from public.partner_payouts where payout_status in ('pending','approved');
 select coalesce((select sum(amount) from public.shop_payouts where payout_status='pending'),0)+coalesce((select sum(amount) from public.shop_legacy_payouts where payout_status='pending'),0) into v_shop_pending;
 select coalesce((select sum(amount) from public.shop_payouts where payout_status='paid' and shop_receipt_status='awaiting_shop_confirmation'),0)+coalesce((select sum(amount) from public.shop_legacy_payouts where payout_status='paid' and shop_receipt_status='awaiting_shop_confirmation'),0) into v_shop_unconfirmed;
 select coalesce((select sum(amount) from public.shop_payouts where shop_receipt_status='disputed'),0)+coalesce((select sum(amount) from public.shop_legacy_payouts where shop_receipt_status='disputed'),0) into v_shop_disputed;
 select coalesce((select sum(amount) from public.shop_payouts where shop_receipt_status in ('confirmed','resolved')),0)+coalesce((select sum(amount) from public.shop_legacy_payouts where shop_receipt_status in ('confirmed','resolved')),0) into v_shop_confirmed;
 return jsonb_build_object('verified_cod_received_all_time',v_received,'partner_paid_all_time',v_partner_paid,
  'shop_paid_all_time',v_shop_paid,'partner_pending_all_time',v_partner_pending,'shop_pending_all_time',v_shop_pending,
  'admin_cash_on_hand_estimate',v_received-v_partner_paid-v_shop_paid,'total_unpaid_partner_liability',v_partner_pending,
  'total_unpaid_shop_liability',v_shop_pending,'shop_receipt_unconfirmed_all_time',v_shop_unconfirmed,
  'shop_receipt_disputed_all_time',v_shop_disputed,'shop_receipt_confirmed_all_time',v_shop_confirmed);
end;
$function$
;
revoke execute on function public.admin_get_finance_summary() from public,anon;
grant execute on function public.admin_get_finance_summary() to authenticated;
