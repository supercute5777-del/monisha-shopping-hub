-- Customer checkout does not ask the customer to choose a delivery method.
-- All new COD orders enter the delivery-partner workflow. A partner offer is
-- created by the existing orders trigger only after the shop manager marks
-- the order packed. The first eligible partner to accept is assigned.
CREATE OR REPLACE FUNCTION public.create_cod_order_with_location(
  p_items jsonb,
  p_customer_name text,
  p_customer_phone text,
  p_delivery_address text,
  p_delivery_latitude double precision,
  p_delivery_longitude double precision,
  p_delivery_landmark text DEFAULT NULL::text
)
RETURNS jsonb
LANGUAGE sql
SECURITY DEFINER
SET search_path TO ''
AS $function$
  SELECT public.create_cod_order_with_delivery_method(
    p_items,
    p_customer_name,
    p_customer_phone,
    p_delivery_address,
    p_delivery_latitude,
    p_delivery_longitude,
    p_delivery_landmark,
    'delivery_partner'
  );
$function$;

REVOKE ALL ON FUNCTION public.create_cod_order_with_location(
  jsonb, text, text, text, double precision, double precision, text
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_cod_order_with_location(
  jsonb, text, text, text, double precision, double precision, text
) TO authenticated;
