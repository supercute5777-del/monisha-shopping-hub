create schema if not exists private;

create table if not exists private.admin_login_attempts (
  identity_hash text primary key,
  failed_attempts integer not null default 0 check (failed_attempts between 0 and 2),
  blocked_until timestamptz,
  updated_at timestamptz not null default now()
);

revoke all on schema private from public, anon, authenticated;
revoke all on table private.admin_login_attempts from public, anon, authenticated, service_role;

create or replace function public.msh_admin_login_check(p_identity_hash text)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row private.admin_login_attempts%rowtype;
begin
  if p_identity_hash is null or length(p_identity_hash) <> 64 then
    raise exception 'invalid identity';
  end if;
  select * into v_row from private.admin_login_attempts
   where identity_hash = p_identity_hash for update;
  if not found then return 0; end if;
  if v_row.blocked_until is not null and v_row.blocked_until > now() then
    return greatest(1, ceil(extract(epoch from (v_row.blocked_until - now())))::integer);
  end if;
  if v_row.blocked_until is not null then
    update private.admin_login_attempts
       set failed_attempts = 0, blocked_until = null, updated_at = now()
     where identity_hash = p_identity_hash;
  end if;
  return 0;
end;
$$;

create or replace function public.msh_admin_login_fail(p_identity_hash text)
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_row private.admin_login_attempts%rowtype;
begin
  if p_identity_hash is null or length(p_identity_hash) <> 64 then
    raise exception 'invalid identity';
  end if;
  insert into private.admin_login_attempts(identity_hash, failed_attempts, updated_at)
  values (p_identity_hash, 1, now())
  on conflict (identity_hash) do update
    set failed_attempts = case
          when private.admin_login_attempts.blocked_until > now() then private.admin_login_attempts.failed_attempts
          when private.admin_login_attempts.blocked_until is not null then 1
          else least(2, private.admin_login_attempts.failed_attempts + 1)
        end,
        blocked_until = case
          when private.admin_login_attempts.blocked_until > now() then private.admin_login_attempts.blocked_until
          when private.admin_login_attempts.blocked_until is not null then null
          when private.admin_login_attempts.failed_attempts + 1 >= 2 then now() + interval '1 hour'
          else null
        end,
        updated_at = now()
  returning * into v_row;
  if v_row.blocked_until is not null and v_row.blocked_until > now() then
    return greatest(1, ceil(extract(epoch from (v_row.blocked_until - now())))::integer);
  end if;
  return 0;
end;
$$;

create or replace function public.msh_admin_login_success(p_identity_hash text)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_identity_hash is null or length(p_identity_hash) <> 64 then
    raise exception 'invalid identity';
  end if;
  delete from private.admin_login_attempts where identity_hash = p_identity_hash;
  return true;
end;
$$;

revoke all on function public.msh_admin_login_check(text) from public, anon, authenticated;
revoke all on function public.msh_admin_login_fail(text) from public, anon, authenticated;
revoke all on function public.msh_admin_login_success(text) from public, anon, authenticated;
grant execute on function public.msh_admin_login_check(text) to service_role;
grant execute on function public.msh_admin_login_fail(text) to service_role;
grant execute on function public.msh_admin_login_success(text) to service_role;
