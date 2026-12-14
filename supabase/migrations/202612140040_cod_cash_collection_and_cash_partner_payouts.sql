-- COD cash collection, Main Admin cash remittance verification, and cash partner payouts.
-- Staging applied first. Do not apply to Production until end-to-end verification.

ALTER TABLE public.partner_payouts ADD COLUMN IF NOT EXISTS payment_method text NOT NULL DEFAULT 'bank_transfer';
ALTER TABLE public.partner_payouts DROP CONSTRAINT IF EXISTS partner_payouts_payment_method_check;
ALTER TABLE public.partner_payouts ADD CONSTRAINT partner_payouts_payment_method_check CHECK (payment_method IN ('cash','upi','bank_transfer'));

CREATE OR REPLACE FUNCTION public.admin_mark_partner_payout_paid(p_payout_id uuid,p_payment_method text,p_payment_reference text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_payout public.partner_payouts%ROWTYPE;
BEGIN
 IF NOT public.is_admin() THEN RAISE EXCEPTION 'Admin access required' USING ERRCODE='42501'; END IF;
 IF p_payment_method NOT IN ('cash','upi','bank_transfer') THEN RAISE EXCEPTION 'Invalid payment method' USING ERRCODE='22023'; END IF;
 IF p_payment_method<>'cash' AND nullif(btrim(p_payment_reference),'') IS NULL THEN RAISE EXCEPTION 'Payment reference is required' USING ERRCODE='22023'; END IF;
 SELECT * INTO v_payout FROM public.partner_payouts WHERE id=p_payout_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Payout record not found' USING ERRCODE='P0002'; END IF;
 IF v_payout.payout_status='paid' THEN RETURN jsonb_build_object('success',true,'already_paid',true,'payout_id',p_payout_id); END IF;
 IF v_payout.payout_status NOT IN ('pending','approved') THEN RAISE EXCEPTION 'Only pending or approved payout can be marked paid' USING ERRCODE='22023'; END IF;
 IF NOT EXISTS (SELECT 1 FROM public.orders WHERE id=v_payout.order_id AND order_status='delivered') THEN RAISE EXCEPTION 'Order must be delivered before payout' USING ERRCODE='22023'; END IF;
 UPDATE public.partner_payouts SET payout_status='paid',payment_method=p_payment_method,payment_reference=coalesce(nullif(btrim(p_payment_reference),''),case when p_payment_method='cash' then 'Cash handover' end),approved_by=auth.uid(),paid_at=now() WHERE id=p_payout_id;
 RETURN jsonb_build_object('success',true,'payout_id',p_payout_id,'status','paid','payment_method',p_payment_method);
END $$;

CREATE OR REPLACE FUNCTION public.ensure_cod_ledger_for_delivered_order()
RETURNS trigger LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
BEGIN
 IF NEW.order_status='delivered' AND OLD.order_status IS DISTINCT FROM 'delivered' AND NEW.payment_method='cod' AND NEW.assigned_partner_id IS NOT NULL THEN
  INSERT INTO public.cod_ledger(order_id,partner_id,amount_due,amount_collected,amount_remitted,verification_status)
  VALUES(NEW.id,NEW.assigned_partner_id,NEW.total_amount,0,0,'pending') ON CONFLICT(order_id) DO NOTHING;
 END IF;
 RETURN NEW;
END $$;
DROP TRIGGER IF EXISTS trg_ensure_cod_ledger_for_delivered_order ON public.orders;
CREATE TRIGGER trg_ensure_cod_ledger_for_delivered_order AFTER UPDATE OF order_status ON public.orders FOR EACH ROW EXECUTE FUNCTION public.ensure_cod_ledger_for_delivered_order();
INSERT INTO public.cod_ledger(order_id,partner_id,amount_due,amount_collected,amount_remitted,verification_status)
SELECT o.id,o.assigned_partner_id,o.total_amount,0,0,'pending' FROM public.orders o
WHERE o.payment_method='cod' AND o.order_status='delivered' AND o.assigned_partner_id IS NOT NULL ON CONFLICT(order_id) DO NOTHING;

CREATE OR REPLACE FUNCTION public.partner_get_cod_ledger()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_uid uuid:=auth.uid(); v_rows jsonb;
BEGIN
 IF v_uid IS NULL OR NOT EXISTS(SELECT 1 FROM public.profiles WHERE id=v_uid AND app_role='delivery_partner' AND account_status='active') THEN RAISE EXCEPTION 'Active delivery partner required' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',l.id,'order_id',l.order_id,'amount_due',l.amount_due,'amount_collected',l.amount_collected,'amount_remitted',l.amount_remitted,'verification_status',l.verification_status,'collected_at',l.collected_at,'remitted_at',l.remitted_at,'delivery_address',o.delivery_address) ORDER BY l.created_at DESC),'[]'::jsonb) INTO v_rows
 FROM public.cod_ledger l JOIN public.orders o ON o.id=l.order_id WHERE l.partner_id=v_uid;
 RETURN v_rows;
END $$;

CREATE OR REPLACE FUNCTION public.partner_confirm_cod_cash_collected(p_ledger_id uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_uid uuid:=auth.uid(); v_l public.cod_ledger%ROWTYPE;
BEGIN
 IF v_uid IS NULL OR NOT EXISTS(SELECT 1 FROM public.profiles WHERE id=v_uid AND app_role='delivery_partner' AND account_status='active') THEN RAISE EXCEPTION 'Active delivery partner required' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_l FROM public.cod_ledger WHERE id=p_ledger_id AND partner_id=v_uid FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'COD ledger record not found' USING ERRCODE='P0002'; END IF;
 IF NOT EXISTS(SELECT 1 FROM public.orders WHERE id=v_l.order_id AND order_status='delivered' AND payment_method='cod') THEN RAISE EXCEPTION 'Order must be delivered COD' USING ERRCODE='22023'; END IF;
 IF v_l.amount_collected=v_l.amount_due AND v_l.collected_at IS NOT NULL THEN RETURN jsonb_build_object('success',true,'already_collected',true); END IF;
 UPDATE public.cod_ledger SET amount_collected=amount_due,collected_at=now() WHERE id=p_ledger_id;
 INSERT INTO public.delivery_events(order_id,actor_id,event_type,note) VALUES(v_l.order_id,v_uid,'cod_cash_collected','Delivery partner confirmed full COD cash collected');
 RETURN jsonb_build_object('success',true,'amount_collected',v_l.amount_due);
END $$;

CREATE OR REPLACE FUNCTION public.admin_get_cod_remittances()
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_rows jsonb;
BEGIN
 IF NOT public.is_admin() THEN RAISE EXCEPTION 'Admin access required' USING ERRCODE='42501'; END IF;
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',l.id,'order_id',l.order_id,'partner_id',l.partner_id,'amount_due',l.amount_due,'amount_collected',l.amount_collected,'amount_remitted',l.amount_remitted,'remittance_reference',l.remittance_reference,'verification_status',l.verification_status,'collected_at',l.collected_at,'remitted_at',l.remitted_at,'partner_name',p.full_name,'partner_phone',p.phone,'delivery_address',o.delivery_address) ORDER BY l.created_at DESC),'[]'::jsonb) INTO v_rows
 FROM public.cod_ledger l JOIN public.profiles p ON p.id=l.partner_id JOIN public.orders o ON o.id=l.order_id;
 RETURN v_rows;
END $$;

CREATE OR REPLACE FUNCTION public.admin_confirm_cod_cash_received(p_ledger_id uuid,p_amount numeric,p_reference text DEFAULT NULL)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO '' AS $$
DECLARE v_l public.cod_ledger%ROWTYPE;
BEGIN
 IF NOT public.is_admin() THEN RAISE EXCEPTION 'Admin access required' USING ERRCODE='42501'; END IF;
 SELECT * INTO v_l FROM public.cod_ledger WHERE id=p_ledger_id FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'COD ledger record not found' USING ERRCODE='P0002'; END IF;
 IF v_l.collected_at IS NULL OR v_l.amount_collected<>v_l.amount_due THEN RAISE EXCEPTION 'Partner has not confirmed full COD collection' USING ERRCODE='22023'; END IF;
 IF p_amount IS NULL OR p_amount<>v_l.amount_due THEN RAISE EXCEPTION 'Received cash must exactly match COD due' USING ERRCODE='22023'; END IF;
 IF v_l.verification_status='verified' THEN RETURN jsonb_build_object('success',true,'already_verified',true); END IF;
 UPDATE public.cod_ledger SET amount_remitted=p_amount,remittance_reference=coalesce(nullif(btrim(p_reference),''),'Cash received by Main Admin'),remitted_at=now(),verified_by=auth.uid(),verification_status='verified' WHERE id=p_ledger_id;
 INSERT INTO public.delivery_events(order_id,actor_id,event_type,note) VALUES(v_l.order_id,auth.uid(),'cod_cash_remitted','Main Admin confirmed COD cash received');
 RETURN jsonb_build_object('success',true,'status','verified');
END $$;

REVOKE ALL ON FUNCTION public.partner_get_cod_ledger() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.partner_confirm_cod_cash_collected(uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_get_cod_remittances() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.admin_confirm_cod_cash_received(uuid,numeric,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.partner_get_cod_ledger() TO authenticated;
GRANT EXECUTE ON FUNCTION public.partner_confirm_cod_cash_collected(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_get_cod_remittances() TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_confirm_cod_cash_received(uuid,numeric,text) TO authenticated;
