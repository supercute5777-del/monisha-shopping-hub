ALTER TABLE public.order_items
  ADD COLUMN IF NOT EXISTS unit_cost_snapshot numeric(12,2);

COMMENT ON COLUMN public.order_items.unit_cost_snapshot IS
  'Product cost price captured at order-item creation time; historical rows remain NULL when no snapshot exists.';

CREATE OR REPLACE FUNCTION public.capture_order_item_cost_snapshot()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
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
$function$;

REVOKE ALL ON FUNCTION public.capture_order_item_cost_snapshot() FROM PUBLIC;
REVOKE ALL ON FUNCTION public.capture_order_item_cost_snapshot() FROM anon;
REVOKE ALL ON FUNCTION public.capture_order_item_cost_snapshot() FROM authenticated;

DROP TRIGGER IF EXISTS trg_capture_order_item_cost_snapshot ON public.order_items;
CREATE TRIGGER trg_capture_order_item_cost_snapshot
BEFORE INSERT ON public.order_items
FOR EACH ROW
EXECUTE FUNCTION public.capture_order_item_cost_snapshot();
