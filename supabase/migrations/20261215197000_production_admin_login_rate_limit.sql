CREATE SCHEMA IF NOT EXISTS private;
REVOKE ALL ON SCHEMA private FROM PUBLIC, anon, authenticated;
CREATE TABLE IF NOT EXISTS private.admin_login_attempts (
 identity_hash text PRIMARY KEY CHECK (length(identity_hash)=64),
 failed_attempts integer NOT NULL DEFAULT 0 CHECK (failed_attempts BETWEEN 0 AND 2),
 blocked_until timestamptz,
 updated_at timestamptz NOT NULL DEFAULT now()
);
REVOKE ALL ON TABLE private.admin_login_attempts FROM PUBLIC, anon, authenticated;
GRANT USAGE ON SCHEMA private TO service_role;
GRANT SELECT,INSERT,UPDATE,DELETE ON TABLE private.admin_login_attempts TO service_role;

CREATE OR REPLACE FUNCTION public.msh_admin_login_check(p_identity_hash text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;

CREATE OR REPLACE FUNCTION public.msh_admin_login_fail(p_identity_hash text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
$function$
;

CREATE OR REPLACE FUNCTION public.msh_admin_login_success(p_identity_hash text)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  if p_identity_hash is null or length(p_identity_hash) <> 64 then
    raise exception 'invalid identity';
  end if;
  delete from private.admin_login_attempts where identity_hash = p_identity_hash;
  return true;
end;
$function$
;
REVOKE ALL ON FUNCTION public.msh_admin_login_check(p_identity_hash text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.msh_admin_login_check(p_identity_hash text) TO service_role;

REVOKE ALL ON FUNCTION public.msh_admin_login_fail(p_identity_hash text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.msh_admin_login_fail(p_identity_hash text) TO service_role;

REVOKE ALL ON FUNCTION public.msh_admin_login_success(p_identity_hash text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.msh_admin_login_success(p_identity_hash text) TO service_role;