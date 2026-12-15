-- Allow authenticated callers to reach the guarded SECURITY DEFINER COD decision RPCs.
-- Each function independently validates auth.uid(), account role/status, shop ownership or Admin status.
-- Do not grant direct execution of finalize_cod_order_decisions.
GRANT EXECUTE ON FUNCTION public.shop_decide_cod_order(uuid, text) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_decide_cod_order(uuid, text, numeric) TO authenticated;
