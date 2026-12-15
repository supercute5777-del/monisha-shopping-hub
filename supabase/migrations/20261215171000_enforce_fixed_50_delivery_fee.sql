CREATE OR REPLACE FUNCTION public.admin_decide_cod_order(
  p_order_id uuid,
  p_decision text,
  p_delivery_fee numeric DEFAULT NULL
)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path TO ''
AS $function$
DECLARE
  v_actor uuid:=auth.uid();
BEGIN
  IF v_actor IS NULL OR NOT public.is_admin() THEN
    RAISE EXCEPTION 'Admin permission required' USING ERRCODE='42501';
  END IF;
  IF p_decision IS NULL OR p_decision NOT IN ('confirm','cancel') THEN
    RAISE EXCEPTION 'Invalid Admin decision' USING ERRCODE='22023';
  END IF;
  IF p_decision='confirm' AND p_delivery_fee IS DISTINCT FROM 50::numeric THEN
    RAISE EXCEPTION 'Delivery fee is fixed at ₹50' USING ERRCODE='22023';
  END IF;

  UPDATE public.orders
  SET admin_order_decision=p_decision,
      admin_decided_at=now(),
      delivery_fee=CASE WHEN p_decision='confirm' THEN 50 ELSE delivery_fee END,
      total_amount=CASE WHEN p_decision='confirm' THEN subtotal+50 ELSE total_amount END,
      delivery_fee_set_by=CASE WHEN p_decision='confirm' THEN v_actor ELSE delivery_fee_set_by END,
      delivery_fee_set_at=CASE WHEN p_decision='confirm' THEN now() ELSE delivery_fee_set_at END
  WHERE id=p_order_id
    AND admin_order_decision IS NULL
    AND customer_confirmation_status='pending';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Order not found, already decided or closed';
  END IF;

  RETURN public.finalize_cod_order_decisions(p_order_id);
END;
$function$;

REVOKE ALL ON FUNCTION public.admin_decide_cod_order(uuid,text,numeric) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.admin_decide_cod_order(uuid,text,numeric) TO authenticated;