-- Harden SECURITY DEFINER routines by removing pg_temp from their runtime search path.
-- Public object creation is already revoked from anon/authenticated/PUBLIC.
-- Existing unqualified public table references continue resolving in public.
ALTER FUNCTION public.admin_list_complaints(integer) SET search_path TO public;
ALTER FUNCTION public.admin_reply_to_complaint(uuid,text,text[]) SET search_path TO public;
ALTER FUNCTION public.admin_review_complaint(uuid,text,text) SET search_path TO public;
ALTER FUNCTION public.customer_issue_delivery_otp(uuid) SET search_path TO public, extensions;
ALTER FUNCTION public.customer_list_own_complaints(integer) SET search_path TO public;
ALTER FUNCTION public.customer_reply_to_complaint(uuid,text) SET search_path TO public;
ALTER FUNCTION public.customer_reply_to_complaint(uuid,text,text[]) SET search_path TO public;
ALTER FUNCTION public.customer_submit_complaint(text,text,uuid,text[]) SET search_path TO public;
ALTER FUNCTION public.delivery_partner_complete_with_otp(uuid,text) SET search_path TO public, extensions;
ALTER FUNCTION public.manager_list_own_complaints(integer) SET search_path TO public;
ALTER FUNCTION public.manager_reply_to_complaint(uuid,text,text[]) SET search_path TO public;
ALTER FUNCTION public.manager_submit_complaint(uuid,text,text,text[]) SET search_path TO public;
ALTER FUNCTION public.shop_complete_order_with_otp(uuid,text) SET search_path TO public, extensions;
