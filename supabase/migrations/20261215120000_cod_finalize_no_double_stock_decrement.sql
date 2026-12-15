DO $msh$
DECLARE
  v_def text;
  v_loop_start integer;
  v_update_start integer;
  v_update_end integer;
BEGIN
  SELECT pg_get_functiondef('public.finalize_cod_order_decisions(uuid)'::regprocedure)
    INTO v_def;

  v_loop_start := strpos(v_def, 'FOR v_item IN');
  v_update_start := strpos(v_def, 'UPDATE public.products p');
  IF v_loop_start = 0 OR v_update_start = 0 OR v_update_start <= v_loop_start THEN
    RAISE EXCEPTION 'Expected COD stock-finalization block was not found; no change made';
  END IF;

  v_update_end := v_update_start + strpos(substr(v_def, v_update_start), ';') - 1;
  IF v_update_end < v_update_start THEN
    RAISE EXCEPTION 'Could not locate end of COD stock update; no change made';
  END IF;

  IF strpos(substr(v_def, v_update_end + 1), 'UPDATE public.products p') > 0 THEN
    RAISE EXCEPTION 'Unexpected additional product stock update in function; no change made';
  END IF;

  v_def := left(v_def, v_loop_start - 1)
       || E'-- Stock is already reserved by create_cod_order_with_location. Do not decrement it again.\n'
       || substr(v_def, v_update_end + 1);

  EXECUTE v_def;
END
$msh$;

DO $verify$
DECLARE
  v_finalize text;
  v_create text;
BEGIN
  SELECT pg_get_functiondef('public.finalize_cod_order_decisions(uuid)'::regprocedure) INTO v_finalize;
  SELECT pg_get_functiondef('public.create_cod_order_with_location(jsonb,text,text,text,double precision,double precision,text)'::regprocedure) INTO v_create;

  IF position('UPDATE public.products p' in v_finalize) > 0
     OR position('stock_quantity=p.stock_quantity-x.quantity' in v_finalize) > 0 THEN
    RAISE EXCEPTION 'Finalizer still contains a stock decrement';
  END IF;
  IF position('stock_quantity=p.stock_quantity-v_qty' in v_create) = 0 THEN
    RAISE EXCEPTION 'Order creation stock reservation is missing';
  END IF;
END
$verify$;