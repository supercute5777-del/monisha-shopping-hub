-- FCM dispatchers use the service-role client to remove only exact tokens
-- that Firebase reports as UNREGISTERED. The server role needs DELETE on the
-- token table; this does not grant deletion to anon or authenticated users.
GRANT DELETE ON TABLE public.customer_push_tokens TO service_role;
