do $migration$
declare
  r record;
  v_columns text;
  v_index_name text;
begin
  for r in
    select c.oid, c.conrelid, c.conname, cl.relname as table_name,
           array_agg(a.attname order by u.ord) as column_names
    from pg_constraint c
    join pg_class cl on cl.oid = c.conrelid
    cross join lateral unnest(c.conkey) with ordinality u(attnum, ord)
    join pg_attribute a on a.attrelid = c.conrelid and a.attnum = u.attnum
    where c.contype = 'f'
      and c.connamespace = 'public'::regnamespace
      and not exists (
        select 1 from pg_index i
        where i.indrelid = c.conrelid and i.indisvalid and i.indisready
          and i.indnkeyatts >= cardinality(c.conkey)
          and (i.indkey::smallint[])[0:cardinality(c.conkey)-1] = c.conkey
      )
    group by c.oid, c.conrelid, c.conname, cl.relname
  loop
    select string_agg(format('%I', x), ', ') into v_columns
    from unnest(r.column_names) as x;
    v_index_name := left('idx_fk_' || r.table_name || '_' || r.conname, 54)
                    || '_' || substr(md5(r.conname), 1, 8);
    execute format('create index if not exists %I on %s (%s)',
                   v_index_name, r.conrelid::regclass, v_columns);
  end loop;
end;
$migration$;

alter policy msh_stg_manager_insert_pending_products
on public.products
with check (
  approval_status = 'pending'
  and quality_declaration = true
  and cost_price is not null
  and cost_price > 0
  and selling_price > 0
  and stock_quantity >= 0
  and exists (
    select 1
    from public.shops s
    join public.profiles p on p.id = s.owner_id
    where s.id = products.shop_id
      and s.owner_id = (select auth.uid())
      and s.approval_status = 'approved'
      and p.app_role = 'shop_manager'
      and p.account_status = 'active'
  )
);