CREATE OR REPLACE FUNCTION public.auto_offer_delivery_partners_for_order()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF NEW.order_status <> 'packed'
     OR NEW.customer_confirmation_status <> 'confirmed'
     OR NEW.payment_method <> 'cod'
     OR NEW.assigned_partner_id IS NOT NULL THEN
    RETURN NEW;
  END IF;

  INSERT INTO public.partner_order_offers(order_id, partner_id, offered_fee)
  SELECT NEW.id, d.user_id, NEW.delivery_fee
  FROM public.delivery_partner_profiles d
  JOIN public.profiles p ON p.id = d.user_id
  WHERE d.approved = true
    AND d.identity_verification_status = 'verified'
    AND d.availability = 'online'
    AND p.app_role = 'delivery_partner'
    AND p.account_status = 'active'
  ON CONFLICT (order_id, partner_id) DO NOTHING;

  RETURN NEW;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.auto_offer_packed_orders_to_online_partner()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF NEW.availability <> 'online'
     OR NEW.approved <> true
     OR NEW.identity_verification_status <> 'verified' THEN
    RETURN NEW;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM public.profiles p
    WHERE p.id = NEW.user_id
      AND p.app_role = 'delivery_partner'
      AND p.account_status = 'active'
  ) THEN
    RETURN NEW;
  END IF;

  INSERT INTO public.partner_order_offers(order_id, partner_id, offered_fee)
  SELECT o.id, NEW.user_id, o.delivery_fee
  FROM public.orders o
  WHERE o.order_status = 'packed'
    AND o.customer_confirmation_status = 'confirmed'
    AND o.payment_method = 'cod'
    AND o.assigned_partner_id IS NULL
  ON CONFLICT (order_id, partner_id) DO NOTHING;

  RETURN NEW;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.capture_order_item_cost_snapshot()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
BEGIN
  IF NEW.product_id IS NULL THEN
    NEW.unit_cost_snapshot := NULL;
    RETURN NEW;
  END IF;

  SELECT p.cost_price
    INTO NEW.unit_cost_snapshot
  FROM public.products AS p
  WHERE p.id = NEW.product_id;

  RETURN NEW;
END;
$function$
;

CREATE OR REPLACE FUNCTION public.ensure_cod_ledger_for_delivered_order()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if new.order_status='delivered'
     and old.order_status is distinct from 'delivered'
     and new.payment_method='cod' then
    insert into public.cod_ledger
      (order_id,partner_id,amount_due,amount_collected,amount_remitted,verification_status,collector_type,collector_id)
    values (
      new.id,
      case when new.delivery_method='delivery_partner' then new.assigned_partner_id else null end,
      new.total_amount,0,0,'pending',
      case when new.delivery_method='delivery_partner' then 'partner' else 'shop' end,
      case when new.delivery_method='delivery_partner' then new.assigned_partner_id else new.shop_id end
    )
    on conflict(order_id) do nothing;
  end if;
  return new;
end;
$function$
;

CREATE OR REPLACE FUNCTION public.queue_shop_payout_push()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_order_id uuid; v_shop_id uuid; v_amount numeric; v_method text; v_owner uuid; v_title text; v_body text; v_key text;
begin
 if new.payout_status<>'paid' or (tg_op='UPDATE' and old.payout_status='paid') then return new; end if;
 v_order_id:=new.order_id;v_shop_id:=new.shop_id;v_amount:=new.amount;v_method:=new.payment_method;
 select owner_id into v_owner from public.shops where id=v_shop_id and approval_status='approved';
 if v_owner is null then return new; end if;
 v_title:='Admin আপনাকে দোকানের পেমেন্ট করেছেন';
 v_body:='অর্ডার #'||left(v_order_id::text,8)||' — ₹'||to_char(v_amount,'FM999999990.00')||' ('||
 case v_method when 'cash' then 'Cash / নগদ' when 'upi' then 'UPI' when 'bank_transfer' then 'Bank Transfer' else 'Payment' end||
 ') পাঠানো হয়েছে। Manager পেজের পেমেন্ট তালিকায় গিয়ে টাকা পেলে Confirm করুন।';
 v_key:='shop_payout_paid_'||new.id::text;
 insert into public.order_workflow_push_events(order_id,recipient_id,recipient_role,event_key,title,body)
 values(v_order_id,v_owner,'shop_manager',v_key,v_title,v_body)
 on conflict(order_id,recipient_id,event_key) do nothing;
 return new;
end; $function$
;

REVOKE ALL ON FUNCTION public.auto_offer_delivery_partners_for_order() FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.auto_offer_packed_orders_to_online_partner() FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.capture_order_item_cost_snapshot() FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.ensure_cod_ledger_for_delivered_order() FROM PUBLIC, anon, authenticated;

REVOKE ALL ON FUNCTION public.queue_shop_payout_push() FROM PUBLIC, anon, authenticated;