alter table public.shop_payouts drop constraint if exists shop_payouts_receipt_status_valid;
alter table public.shop_payouts add constraint shop_payouts_receipt_status_valid
 check(shop_receipt_status in ('awaiting_admin_payment','awaiting_shop_confirmation','confirmed','disputed','resolved','legacy_confirmed'));

update public.shop_payouts
set shop_receipt_status='legacy_confirmed'
where shop_confirmed_at is not null and shop_received_amount is null and shop_receipt_status='confirmed';

update public.shop_legacy_payouts
set shop_receipt_status='legacy_confirmed'
where shop_confirmed_at is not null and shop_received_amount is null and shop_receipt_status='confirmed';
