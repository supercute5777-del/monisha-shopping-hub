-- MONISHA SHOPPING HUB — STAGING BASE SCHEMA INSTALL (PHASE 1)
-- Target ONLY: new Staging project hagyetelvyadnuqtqxlr.
-- Never run on Production or paused legacy Test1. No production data is copied.
-- Creates 17 public base tables, constraints, indexes, RLS, reviewed public functions,
-- guest views, and the auth.users -> profiles bootstrap trigger.
-- SECURITY LOCKDOWN: anon/authenticated receive no table/sequence privileges and no policies.
-- service_role receives table/sequence privileges; service_role bypasses RLS in Supabase.
-- Event trigger ensure_rls is intentionally NOT installed.
-- Review before execution. Not yet executed against live PostgreSQL.
-- One-time install for an EMPTY public schema only; guard aborts if any public base table exists.
BEGIN;
DO $preflight$
BEGIN
  IF EXISTS (SELECT 1 FROM information_schema.tables WHERE table_schema='public' AND table_type='BASE TABLE') THEN
    RAISE EXCEPTION 'Staging bootstrap aborted: public base tables already exist. Do not rerun or overwrite.';
  END IF;
END
$preflight$;
CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE TABLE public."profiles" (
  "id" uuid NOT NULL,
  "full_name" text,
  "phone" text,
  "app_role" text DEFAULT 'customer'::text NOT NULL,
  "account_status" text DEFAULT 'active'::text NOT NULL,
  "created_at" timestamptz DEFAULT now() NOT NULL,
  "updated_at" timestamptz DEFAULT now() NOT NULL
);

CREATE TABLE public."shop_applications" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "applicant_name" text NOT NULL,
  "phone" text NOT NULL,
  "email" text,
  "shop_name" text NOT NULL,
  "description" text,
  "address" text NOT NULL,
  "latitude" double precision,
  "longitude" double precision,
  "opening_hours" text,
  "application_status" text DEFAULT 'pending'::text NOT NULL,
  "admin_note" text,
  "reviewed_by" uuid,
  "reviewed_at" timestamptz,
  "created_at" timestamptz DEFAULT now() NOT NULL,
  "updated_at" timestamptz DEFAULT now() NOT NULL
);

CREATE TABLE public."shops" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "owner_id" uuid NOT NULL,
  "shop_name" text NOT NULL,
  "description" text,
  "phone" text,
  "address" text,
  "latitude" double precision,
  "longitude" double precision,
  "opening_hours" text,
  "approval_status" text DEFAULT 'pending'::text NOT NULL,
  "admin_note" text,
  "created_at" timestamptz DEFAULT now() NOT NULL,
  "updated_at" timestamptz DEFAULT now() NOT NULL,
  "source_application_id" uuid
);

CREATE TABLE public."products" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "shop_id" uuid NOT NULL,
  "name" text NOT NULL,
  "description" text,
  "category" text,
  "image_urls" text[] DEFAULT '{}'::text[] NOT NULL,
  "cost_price" numeric,
  "selling_price" numeric NOT NULL,
  "stock_quantity" integer DEFAULT 0 NOT NULL,
  "quality_declaration" boolean DEFAULT false NOT NULL,
  "approval_status" text DEFAULT 'pending'::text NOT NULL,
  "admin_note" text,
  "created_at" timestamptz DEFAULT now() NOT NULL,
  "updated_at" timestamptz DEFAULT now() NOT NULL
);

CREATE TABLE public."role_policies" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "audience_role" text NOT NULL,
  "title" text NOT NULL,
  "version" text NOT NULL,
  "body" text NOT NULL,
  "is_published" boolean DEFAULT false NOT NULL,
  "effective_at" timestamptz,
  "created_by" uuid,
  "created_at" timestamptz DEFAULT now() NOT NULL
);

CREATE TABLE public."orders" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "customer_id" uuid NOT NULL,
  "shop_id" uuid NOT NULL,
  "assigned_partner_id" uuid,
  "order_status" text DEFAULT 'placed'::text NOT NULL,
  "payment_method" text DEFAULT 'cod'::text NOT NULL,
  "payment_status" text DEFAULT 'pending'::text NOT NULL,
  "subtotal" numeric DEFAULT 0 NOT NULL,
  "delivery_fee" numeric DEFAULT 0 NOT NULL,
  "total_amount" numeric DEFAULT 0 NOT NULL,
  "delivery_address" text NOT NULL,
  "delivery_latitude" double precision,
  "delivery_longitude" double precision,
  "delivery_otp_hash" text,
  "created_at" timestamptz DEFAULT now() NOT NULL,
  "updated_at" timestamptz DEFAULT now() NOT NULL
);

CREATE TABLE public."order_items" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "order_id" uuid NOT NULL,
  "product_id" uuid,
  "product_name_snapshot" text NOT NULL,
  "quantity" integer NOT NULL,
  "unit_price" numeric NOT NULL
);

CREATE TABLE public."audit_logs" (
  "id" bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  "actor_id" uuid,
  "action" text NOT NULL,
  "entity_table" text NOT NULL,
  "entity_id" text,
  "details" jsonb DEFAULT '{}'::jsonb NOT NULL,
  "created_at" timestamptz DEFAULT now() NOT NULL
);

CREATE TABLE public."cod_ledger" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "order_id" uuid NOT NULL,
  "partner_id" uuid NOT NULL,
  "amount_due" numeric NOT NULL,
  "amount_collected" numeric DEFAULT 0 NOT NULL,
  "amount_remitted" numeric DEFAULT 0 NOT NULL,
  "remittance_reference" text,
  "verification_status" text DEFAULT 'pending'::text NOT NULL,
  "collected_at" timestamptz,
  "remitted_at" timestamptz,
  "verified_by" uuid,
  "created_at" timestamptz DEFAULT now() NOT NULL
);

CREATE TABLE public."complaints" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "raised_by" uuid NOT NULL,
  "subject_role" text NOT NULL,
  "order_id" uuid,
  "shop_id" uuid,
  "product_id" uuid,
  "complaint_type" text NOT NULL,
  "description" text NOT NULL,
  "evidence_urls" text[] DEFAULT '{}'::text[] NOT NULL,
  "status" text DEFAULT 'open'::text NOT NULL,
  "admin_decision" text,
  "resolved_by" uuid,
  "created_at" timestamptz DEFAULT now() NOT NULL,
  "updated_at" timestamptz DEFAULT now() NOT NULL
);

CREATE TABLE public."complaint_responses" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "complaint_id" uuid NOT NULL,
  "responder_id" uuid NOT NULL,
  "response_text" text NOT NULL,
  "evidence_urls" text[] DEFAULT '{}'::text[] NOT NULL,
  "created_at" timestamptz DEFAULT now() NOT NULL
);

CREATE TABLE public."delivery_events" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "order_id" uuid NOT NULL,
  "actor_id" uuid NOT NULL,
  "event_type" text NOT NULL,
  "note" text,
  "created_at" timestamptz DEFAULT now() NOT NULL
);

CREATE TABLE public."delivery_location_updates" (
  "id" bigint GENERATED ALWAYS AS IDENTITY NOT NULL,
  "order_id" uuid NOT NULL,
  "partner_id" uuid NOT NULL,
  "latitude" double precision NOT NULL,
  "longitude" double precision NOT NULL,
  "recorded_at" timestamptz DEFAULT now() NOT NULL
);

CREATE TABLE public."delivery_partner_profiles" (
  "user_id" uuid NOT NULL,
  "vehicle_type" text,
  "vehicle_registration" text,
  "identity_verification_status" text DEFAULT 'pending'::text NOT NULL,
  "availability" text DEFAULT 'offline'::text NOT NULL,
  "approved" boolean DEFAULT false NOT NULL,
  "created_at" timestamptz DEFAULT now() NOT NULL
);

CREATE TABLE public."partner_order_offers" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "order_id" uuid NOT NULL,
  "partner_id" uuid NOT NULL,
  "offered_fee" numeric NOT NULL,
  "response" text DEFAULT 'offered'::text NOT NULL,
  "offered_at" timestamptz DEFAULT now() NOT NULL,
  "responded_at" timestamptz
);

CREATE TABLE public."partner_payouts" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "partner_id" uuid NOT NULL,
  "order_id" uuid,
  "amount" numeric NOT NULL,
  "payout_status" text DEFAULT 'pending'::text NOT NULL,
  "payment_reference" text,
  "approved_by" uuid,
  "paid_at" timestamptz,
  "created_at" timestamptz DEFAULT now() NOT NULL
);

CREATE TABLE public."policy_acceptances" (
  "id" uuid DEFAULT gen_random_uuid() NOT NULL,
  "user_id" uuid NOT NULL,
  "policy_id" uuid NOT NULL,
  "accepted_at" timestamptz DEFAULT now() NOT NULL,
  "policy_version" text NOT NULL
);

ALTER TABLE public."audit_logs" ADD CONSTRAINT "audit_logs_pkey" PRIMARY KEY (id);
ALTER TABLE public."cod_ledger" ADD CONSTRAINT "cod_ledger_pkey" PRIMARY KEY (id);
ALTER TABLE public."complaint_responses" ADD CONSTRAINT "complaint_responses_pkey" PRIMARY KEY (id);
ALTER TABLE public."complaints" ADD CONSTRAINT "complaints_pkey" PRIMARY KEY (id);
ALTER TABLE public."delivery_events" ADD CONSTRAINT "delivery_events_pkey" PRIMARY KEY (id);
ALTER TABLE public."delivery_location_updates" ADD CONSTRAINT "delivery_location_updates_pkey" PRIMARY KEY (id);
ALTER TABLE public."delivery_partner_profiles" ADD CONSTRAINT "delivery_partner_profiles_pkey" PRIMARY KEY (user_id);
ALTER TABLE public."order_items" ADD CONSTRAINT "order_items_pkey" PRIMARY KEY (id);
ALTER TABLE public."orders" ADD CONSTRAINT "orders_pkey" PRIMARY KEY (id);
ALTER TABLE public."partner_order_offers" ADD CONSTRAINT "partner_order_offers_pkey" PRIMARY KEY (id);
ALTER TABLE public."partner_payouts" ADD CONSTRAINT "partner_payouts_pkey" PRIMARY KEY (id);
ALTER TABLE public."policy_acceptances" ADD CONSTRAINT "policy_acceptances_pkey" PRIMARY KEY (id);
ALTER TABLE public."products" ADD CONSTRAINT "products_pkey" PRIMARY KEY (id);
ALTER TABLE public."profiles" ADD CONSTRAINT "profiles_pkey" PRIMARY KEY (id);
ALTER TABLE public."role_policies" ADD CONSTRAINT "role_policies_pkey" PRIMARY KEY (id);
ALTER TABLE public."shop_applications" ADD CONSTRAINT "shop_applications_pkey" PRIMARY KEY (id);
ALTER TABLE public."shops" ADD CONSTRAINT "shops_pkey" PRIMARY KEY (id);
ALTER TABLE public."cod_ledger" ADD CONSTRAINT "cod_ledger_order_id_key" UNIQUE (order_id);
ALTER TABLE public."partner_order_offers" ADD CONSTRAINT "partner_order_offers_order_id_partner_id_key" UNIQUE (order_id, partner_id);
ALTER TABLE public."policy_acceptances" ADD CONSTRAINT "policy_acceptances_user_id_policy_id_key" UNIQUE (user_id, policy_id);
ALTER TABLE public."role_policies" ADD CONSTRAINT "role_policies_audience_role_version_key" UNIQUE (audience_role, version);
ALTER TABLE public."cod_ledger" ADD CONSTRAINT "cod_ledger_amount_collected_check" CHECK (amount_collected >= 0::numeric);
ALTER TABLE public."cod_ledger" ADD CONSTRAINT "cod_ledger_amount_due_check" CHECK (amount_due >= 0::numeric);
ALTER TABLE public."cod_ledger" ADD CONSTRAINT "cod_ledger_amount_remitted_check" CHECK (amount_remitted >= 0::numeric);
ALTER TABLE public."cod_ledger" ADD CONSTRAINT "cod_ledger_verification_status_check" CHECK (verification_status = ANY (ARRAY['pending'::text, 'verified'::text, 'disputed'::text]));
ALTER TABLE public."complaints" ADD CONSTRAINT "complaints_status_check" CHECK (status = ANY (ARRAY['open'::text, 'under_review'::text, 'awaiting_response'::text, 'resolved'::text, 'rejected'::text, 'appealed'::text]));
ALTER TABLE public."complaints" ADD CONSTRAINT "complaints_subject_role_check" CHECK (subject_role = ANY (ARRAY['customer'::text, 'shopkeeper'::text, 'delivery_partner'::text, 'admin'::text]));
ALTER TABLE public."delivery_partner_profiles" ADD CONSTRAINT "delivery_partner_profiles_availability_check" CHECK (availability = ANY (ARRAY['online'::text, 'offline'::text]));
ALTER TABLE public."delivery_partner_profiles" ADD CONSTRAINT "delivery_partner_profiles_identity_verification_status_check" CHECK (identity_verification_status = ANY (ARRAY['pending'::text, 'verified'::text, 'rejected'::text]));
ALTER TABLE public."order_items" ADD CONSTRAINT "order_items_quantity_check" CHECK (quantity > 0);
ALTER TABLE public."order_items" ADD CONSTRAINT "order_items_unit_price_check" CHECK (unit_price >= 0::numeric);
ALTER TABLE public."orders" ADD CONSTRAINT "orders_delivery_fee_check" CHECK (delivery_fee >= 0::numeric);
ALTER TABLE public."orders" ADD CONSTRAINT "orders_order_status_check" CHECK (order_status = ANY (ARRAY['placed'::text, 'accepted'::text, 'packed'::text, 'picked_up'::text, 'out_for_delivery'::text, 'delivered'::text, 'cancelled'::text, 'refunded'::text]));
ALTER TABLE public."orders" ADD CONSTRAINT "orders_payment_method_check" CHECK (payment_method = ANY (ARRAY['cod'::text, 'online'::text]));
ALTER TABLE public."orders" ADD CONSTRAINT "orders_payment_status_check" CHECK (payment_status = ANY (ARRAY['pending'::text, 'paid'::text, 'failed'::text, 'refunded'::text]));
ALTER TABLE public."orders" ADD CONSTRAINT "orders_subtotal_check" CHECK (subtotal >= 0::numeric);
ALTER TABLE public."orders" ADD CONSTRAINT "orders_total_amount_check" CHECK (total_amount >= 0::numeric);
ALTER TABLE public."partner_order_offers" ADD CONSTRAINT "partner_order_offers_offered_fee_check" CHECK (offered_fee >= 0::numeric);
ALTER TABLE public."partner_order_offers" ADD CONSTRAINT "partner_order_offers_response_check" CHECK (response = ANY (ARRAY['offered'::text, 'accepted'::text, 'declined'::text, 'expired'::text, 'withdrawn'::text]));
ALTER TABLE public."partner_payouts" ADD CONSTRAINT "partner_payouts_amount_check" CHECK (amount >= 0::numeric);
ALTER TABLE public."partner_payouts" ADD CONSTRAINT "partner_payouts_payout_status_check" CHECK (payout_status = ANY (ARRAY['pending'::text, 'approved'::text, 'paid'::text, 'rejected'::text]));
ALTER TABLE public."products" ADD CONSTRAINT "products_approval_status_check" CHECK (approval_status = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text, 'suspended'::text]));
ALTER TABLE public."products" ADD CONSTRAINT "products_cost_price_check" CHECK (cost_price IS NULL OR cost_price >= 0::numeric);
ALTER TABLE public."products" ADD CONSTRAINT "products_selling_price_check" CHECK (selling_price >= 0::numeric);
ALTER TABLE public."products" ADD CONSTRAINT "products_stock_quantity_check" CHECK (stock_quantity >= 0);
ALTER TABLE public."profiles" ADD CONSTRAINT "profiles_account_status_check" CHECK (account_status = ANY (ARRAY['active'::text, 'pending'::text, 'suspended'::text, 'disabled'::text]));
ALTER TABLE public."profiles" ADD CONSTRAINT "profiles_app_role_check" CHECK (app_role = ANY (ARRAY['customer'::text, 'shop_manager'::text, 'delivery_partner'::text, 'admin'::text]));
ALTER TABLE public."role_policies" ADD CONSTRAINT "role_policies_audience_role_check" CHECK (audience_role = ANY (ARRAY['customer'::text, 'shopkeeper'::text, 'delivery_partner'::text, 'admin'::text]));
ALTER TABLE public."shop_applications" ADD CONSTRAINT "shop_applications_address_check" CHECK (length(TRIM(BOTH FROM address)) >= 5 AND length(TRIM(BOTH FROM address)) <= 500);
ALTER TABLE public."shop_applications" ADD CONSTRAINT "shop_applications_applicant_name_check" CHECK (length(TRIM(BOTH FROM applicant_name)) >= 2 AND length(TRIM(BOTH FROM applicant_name)) <= 100);
ALTER TABLE public."shop_applications" ADD CONSTRAINT "shop_applications_application_status_check" CHECK (application_status = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text]));
ALTER TABLE public."shop_applications" ADD CONSTRAINT "shop_applications_latitude_check" CHECK (latitude IS NULL OR latitude >= '-90'::integer::double precision AND latitude <= 90::double precision);
ALTER TABLE public."shop_applications" ADD CONSTRAINT "shop_applications_longitude_check" CHECK (longitude IS NULL OR longitude >= '-180'::integer::double precision AND longitude <= 180::double precision);
ALTER TABLE public."shop_applications" ADD CONSTRAINT "shop_applications_phone_check" CHECK (length(TRIM(BOTH FROM phone)) >= 8 AND length(TRIM(BOTH FROM phone)) <= 20);
ALTER TABLE public."shop_applications" ADD CONSTRAINT "shop_applications_shop_name_check" CHECK (length(TRIM(BOTH FROM shop_name)) >= 2 AND length(TRIM(BOTH FROM shop_name)) <= 150);
ALTER TABLE public."shops" ADD CONSTRAINT "shops_approval_status_check" CHECK (approval_status = ANY (ARRAY['pending'::text, 'approved'::text, 'rejected'::text, 'suspended'::text]));
ALTER TABLE public."audit_logs" ADD CONSTRAINT "audit_logs_actor_id_fkey" FOREIGN KEY (actor_id) REFERENCES profiles(id);
ALTER TABLE public."cod_ledger" ADD CONSTRAINT "cod_ledger_order_id_fkey" FOREIGN KEY (order_id) REFERENCES orders(id);
ALTER TABLE public."cod_ledger" ADD CONSTRAINT "cod_ledger_partner_id_fkey" FOREIGN KEY (partner_id) REFERENCES profiles(id);
ALTER TABLE public."cod_ledger" ADD CONSTRAINT "cod_ledger_verified_by_fkey" FOREIGN KEY (verified_by) REFERENCES profiles(id);
ALTER TABLE public."complaint_responses" ADD CONSTRAINT "complaint_responses_complaint_id_fkey" FOREIGN KEY (complaint_id) REFERENCES complaints(id) ON DELETE CASCADE;
ALTER TABLE public."complaint_responses" ADD CONSTRAINT "complaint_responses_responder_id_fkey" FOREIGN KEY (responder_id) REFERENCES profiles(id);
ALTER TABLE public."complaints" ADD CONSTRAINT "complaints_order_id_fkey" FOREIGN KEY (order_id) REFERENCES orders(id);
ALTER TABLE public."complaints" ADD CONSTRAINT "complaints_product_id_fkey" FOREIGN KEY (product_id) REFERENCES products(id);
ALTER TABLE public."complaints" ADD CONSTRAINT "complaints_raised_by_fkey" FOREIGN KEY (raised_by) REFERENCES profiles(id);
ALTER TABLE public."complaints" ADD CONSTRAINT "complaints_resolved_by_fkey" FOREIGN KEY (resolved_by) REFERENCES profiles(id);
ALTER TABLE public."complaints" ADD CONSTRAINT "complaints_shop_id_fkey" FOREIGN KEY (shop_id) REFERENCES shops(id);
ALTER TABLE public."delivery_events" ADD CONSTRAINT "delivery_events_actor_id_fkey" FOREIGN KEY (actor_id) REFERENCES profiles(id);
ALTER TABLE public."delivery_events" ADD CONSTRAINT "delivery_events_order_id_fkey" FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE;
ALTER TABLE public."delivery_location_updates" ADD CONSTRAINT "delivery_location_updates_order_id_fkey" FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE;
ALTER TABLE public."delivery_location_updates" ADD CONSTRAINT "delivery_location_updates_partner_id_fkey" FOREIGN KEY (partner_id) REFERENCES profiles(id);
ALTER TABLE public."delivery_partner_profiles" ADD CONSTRAINT "delivery_partner_profiles_user_id_fkey" FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE;
ALTER TABLE public."order_items" ADD CONSTRAINT "order_items_order_id_fkey" FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE;
ALTER TABLE public."order_items" ADD CONSTRAINT "order_items_product_id_fkey" FOREIGN KEY (product_id) REFERENCES products(id);
ALTER TABLE public."orders" ADD CONSTRAINT "orders_assigned_partner_id_fkey" FOREIGN KEY (assigned_partner_id) REFERENCES profiles(id);
ALTER TABLE public."orders" ADD CONSTRAINT "orders_customer_id_fkey" FOREIGN KEY (customer_id) REFERENCES profiles(id);
ALTER TABLE public."orders" ADD CONSTRAINT "orders_shop_id_fkey" FOREIGN KEY (shop_id) REFERENCES shops(id);
ALTER TABLE public."partner_order_offers" ADD CONSTRAINT "partner_order_offers_order_id_fkey" FOREIGN KEY (order_id) REFERENCES orders(id) ON DELETE CASCADE;
ALTER TABLE public."partner_order_offers" ADD CONSTRAINT "partner_order_offers_partner_id_fkey" FOREIGN KEY (partner_id) REFERENCES profiles(id);
ALTER TABLE public."partner_payouts" ADD CONSTRAINT "partner_payouts_approved_by_fkey" FOREIGN KEY (approved_by) REFERENCES profiles(id);
ALTER TABLE public."partner_payouts" ADD CONSTRAINT "partner_payouts_order_id_fkey" FOREIGN KEY (order_id) REFERENCES orders(id);
ALTER TABLE public."partner_payouts" ADD CONSTRAINT "partner_payouts_partner_id_fkey" FOREIGN KEY (partner_id) REFERENCES profiles(id);
ALTER TABLE public."policy_acceptances" ADD CONSTRAINT "policy_acceptances_policy_id_fkey" FOREIGN KEY (policy_id) REFERENCES role_policies(id);
ALTER TABLE public."policy_acceptances" ADD CONSTRAINT "policy_acceptances_user_id_fkey" FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE;
ALTER TABLE public."products" ADD CONSTRAINT "products_shop_id_fkey" FOREIGN KEY (shop_id) REFERENCES shops(id) ON DELETE CASCADE;
ALTER TABLE public."profiles" ADD CONSTRAINT "profiles_id_fkey" FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE;
ALTER TABLE public."role_policies" ADD CONSTRAINT "role_policies_created_by_fkey" FOREIGN KEY (created_by) REFERENCES profiles(id);
ALTER TABLE public."shop_applications" ADD CONSTRAINT "shop_applications_reviewed_by_fkey" FOREIGN KEY (reviewed_by) REFERENCES auth.users(id);
ALTER TABLE public."shops" ADD CONSTRAINT "shops_owner_id_fkey" FOREIGN KEY (owner_id) REFERENCES profiles(id);
ALTER TABLE public."shops" ADD CONSTRAINT "shops_source_application_id_fkey" FOREIGN KEY (source_application_id) REFERENCES shop_applications(id) ON DELETE RESTRICT;

CREATE INDEX IF NOT EXISTS idx_complaints_status ON public.complaints USING btree (status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_locations_order_time ON public.delivery_location_updates (order_id, recorded_at DESC);
CREATE INDEX IF NOT EXISTS idx_orders_customer_created ON public.orders USING btree (customer_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_orders_partner_status ON public.orders USING btree (assigned_partner_id, order_status);
CREATE INDEX IF NOT EXISTS idx_products_shop_status ON public.products USING btree (shop_id, approval_status);
CREATE INDEX IF NOT EXISTS idx_policies_role_published ON public.role_policies USING btree (audience_role, is_published);
CREATE INDEX IF NOT EXISTS shop_applications_status_idx ON public.shop_applications USING btree (application_status, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_shops_owner ON public.shops USING btree (owner_id);
CREATE UNIQUE INDEX IF NOT EXISTS shops_source_application_id_uidx ON public.shops USING btree (source_application_id) WHERE (source_application_id IS NOT NULL);

ALTER TABLE public."profiles" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."shop_applications" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."shops" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."products" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."role_policies" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."orders" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."order_items" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."audit_logs" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."cod_ledger" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."complaints" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."complaint_responses" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."delivery_events" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."delivery_location_updates" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."delivery_partner_profiles" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."partner_order_offers" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."partner_payouts" ENABLE ROW LEVEL SECURITY;
ALTER TABLE public."policy_acceptances" ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION public.current_app_role()
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select p.app_role from public.profiles p where p.id = (select auth.uid()) and p.account_status = 'active'
$function$;

CREATE OR REPLACE FUNCTION public.is_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
  select coalesce(public.current_app_role() = 'admin', false)
$function$;

CREATE OR REPLACE FUNCTION public.handle_new_user()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
  insert into public.profiles(id, full_name, app_role, account_status)
  values (new.id, coalesce(new.raw_user_meta_data->>'full_name',''), 'customer', 'active')
  on conflict (id) do nothing;
  return new;
end; $function$;

CREATE OR REPLACE FUNCTION public.admin_review_product(p_product_id uuid, p_decision text, p_admin_note text DEFAULT NULL::text)
 RETURNS TABLE(id uuid, approval_status text)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
          DECLARE
            v_actor uuid := auth.uid();
            BEGIN
              IF v_actor IS NULL THEN
                  RAISE EXCEPTION 'Authentication required'
                        USING ERRCODE = '42501';
                          END IF;

                            IF NOT public.is_admin() THEN
                                RAISE EXCEPTION 'Admin permission required'
                                      USING ERRCODE = '42501';
                                        END IF;

                                          IF p_decision NOT IN ('approved', 'rejected') THEN
                                              RAISE EXCEPTION 'Decision must be approved or rejected'
                                                    USING ERRCODE = '22023';
                                                      END IF;

                                                        RETURN QUERY
                                                          UPDATE public.products AS p
                                                               SET approval_status = p_decision,
                                                                        admin_note = NULLIF(btrim(p_admin_note), '')
                                                                           WHERE p.id = p_product_id
                                                                                AND p.approval_status = 'pending'
                                                                                  RETURNING p.id, p.approval_status;

                                                                                    IF NOT FOUND THEN
                                                                                        RAISE EXCEPTION 'Pending product not found or already reviewed'
                                                                                              USING ERRCODE = 'P0002';
                                                                                                END IF;
                                                                                                END;
                                                                                                $function$;

CREATE OR REPLACE FUNCTION public.admin_review_shop_application(p_application_id uuid, p_decision text, p_admin_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
            BEGIN

                -- Verify logged-in Admin
                    IF auth.uid() IS NULL OR NOT public.is_admin() THEN
                            RAISE EXCEPTION 'Admin access required'
                                        USING ERRCODE = '42501';
                                            END IF;

                                                -- Allow only approved or rejected
                                                    IF p_decision NOT IN ('approved', 'rejected') THEN
                                                            RAISE EXCEPTION 'Invalid decision'
                                                                        USING ERRCODE = '22023';
                                                                            END IF;

                                                                                -- Update only pending applications
                                                                                    UPDATE public.shop_applications
                                                                                        SET
                                                                                                application_status = p_decision,
                                                                                                        admin_note = NULLIF(BTRIM(p_admin_note), ''),
                                                                                                                reviewed_by = auth.uid(),
                                                                                                                        reviewed_at = now(),
                                                                                                                                updated_at = now()
                                                                                                                                    WHERE id = p_application_id
                                                                                                                                          AND application_status = 'pending';

                                                                                                                                              IF NOT FOUND THEN
                                                                                                                                                      RAISE EXCEPTION
                                                                                                                                                                  'Application not found or no longer pending'
                                                                                                                                                                              USING ERRCODE = 'P0002';
                                                                                                                                                                                  END IF;

                                                                                                                                                                                  END;
                                                                                                                                                                                  $function$;

CREATE OR REPLACE FUNCTION public.claim_approved_shop_for_verified_user(p_user_id uuid, p_verified_email text)
 RETURNS TABLE(shop_id uuid, application_id uuid, shop_name text, already_claimed boolean)
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
                                                                  DECLARE
                                                                    v_email text;
                                                                      v_match_count integer;
                                                                        v_application public.shop_applications%ROWTYPE;
                                                                          v_existing public.shops%ROWTYPE;
                                                                            v_profile_role text;
                                                                            BEGIN
                                                                              IF p_user_id IS NULL
                                                                                   OR p_verified_email IS NULL
                                                                                        OR btrim(p_verified_email) = '' THEN
                                                                                            RAISE EXCEPTION 'Verified user id and email are required'
                                                                                                  USING ERRCODE = '22023';
                                                                                                    END IF;

                                                                                                      v_email := lower(btrim(p_verified_email));

                                                                                                        PERFORM pg_catalog.pg_advisory_xact_lock(
                                                                                                            pg_catalog.hashtextextended(p_user_id::text, 0)
                                                                                                              );

                                                                                                                IF coalesce(auth.role(), '') <> 'service_role' THEN
                                                                                                                    RAISE EXCEPTION 'Trusted server execution required'
                                                                                                                          USING ERRCODE = '42501';
                                                                                                                            END IF;

                                                                                                                              SELECT count(*)::integer
                                                                                                                                  INTO v_match_count
                                                                                                                                    FROM public.shop_applications a
                                                                                                                                      WHERE lower(btrim(a.email)) = v_email
                                                                                                                                          AND a.application_status = 'approved';

                                                                                                                                            IF v_match_count = 0 THEN
                                                                                                                                                RAISE EXCEPTION 'No approved application matches this verified email'
                                                                                                                                                      USING ERRCODE = 'P0002';
                                                                                                                                                        ELSIF v_match_count > 1 THEN
                                                                                                                                                            RAISE EXCEPTION 'Multiple approved applications match this email; admin review required'
                                                                                                                                                                  USING ERRCODE = '21000';
                                                                                                                                                                    END IF;

                                                                                                                                                                      SELECT a.*
                                                                                                                                                                          INTO v_application
                                                                                                                                                                            FROM public.shop_applications a
                                                                                                                                                                              WHERE lower(btrim(a.email)) = v_email
                                                                                                                                                                                  AND a.application_status = 'approved'
                                                                                                                                                                                    FOR UPDATE;

                                                                                                                                                                                      SELECT p.app_role
                                                                                                                                                                                          INTO v_profile_role
                                                                                                                                                                                            FROM public.profiles p
                                                                                                                                                                                              WHERE p.id = p_user_id
                                                                                                                                                                                                  AND p.account_status = 'active'
                                                                                                                                                                                                    FOR UPDATE;

                                                                                                                                                                                                      IF NOT FOUND THEN
                                                                                                                                                                                                          RAISE EXCEPTION 'Active user profile not found'
                                                                                                                                                                                                                USING ERRCODE = '42501';
                                                                                                                                                                                                                  END IF;

                                                                                                                                                                                                                    IF v_profile_role NOT IN ('customer', 'shop_manager') THEN
                                                                                                                                                                                                                        RAISE EXCEPTION 'This account role cannot claim a shop'
                                                                                                                                                                                                                              USING ERRCODE = '42501';
                                                                                                                                                                                                                                END IF;

                                                                                                                                                                                                                                  SELECT s.*
                                                                                                                                                                                                                                      INTO v_existing
                                                                                                                                                                                                                                        FROM public.shops s
                                                                                                                                                                                                                                          WHERE s.source_application_id = v_application.id;

                                                                                                                                                                                                                                            IF FOUND THEN
                                                                                                                                                                                                                                                IF v_existing.owner_id <> p_user_id THEN
                                                                                                                                                                                                                                                      RAISE EXCEPTION 'This application has already been claimed'
                                                                                                                                                                                                                                                              USING ERRCODE = '42501';
                                                                                                                                                                                                                                                                  END IF;

                                                                                                                                                                                                                                                                      RETURN QUERY
                                                                                                                                                                                                                                                                            SELECT
                                                                                                                                                                                                                                                                                    v_existing.id,
                                                                                                                                                                                                                                                                                            v_application.id,
                                                                                                                                                                                                                                                                                                    v_existing.shop_name,
                                                                                                                                                                                                                                                                                                            true;
                                                                                                                                                                                                                                                                                                                RETURN;
                                                                                                                                                                                                                                                                                                                  END IF;

                                                                                                                                                                                                                                                                                                                    IF EXISTS (
                                                                                                                                                                                                                                                                                                                        SELECT 1
                                                                                                                                                                                                                                                                                                                            FROM public.shops s
                                                                                                                                                                                                                                                                                                                                WHERE s.owner_id = p_user_id
                                                                                                                                                                                                                                                                                                                                  ) THEN
                                                                                                                                                                                                                                                                                                                                      RAISE EXCEPTION 'This account already owns a shop'
                                                                                                                                                                                                                                                                                                                                            USING ERRCODE = '23505';
                                                                                                                                                                                                                                                                                                                                              END IF;

                                                                                                                                                                                                                                                                                                                                                INSERT INTO public.shops (
                                                                                                                                                                                                                                                                                                                                                    id,
                                                                                                                                                                                                                                                                                                                                                        owner_id,
                                                                                                                                                                                                                                                                                                                                                            shop_name,
                                                                                                                                                                                                                                                                                                                                                                description,
                                                                                                                                                                                                                                                                                                                                                                    phone,
                                                                                                                                                                                                                                                                                                                                                                        address,
                                                                                                                                                                                                                                                                                                                                                                            latitude,
                                                                                                                                                                                                                                                                                                                                                                                longitude,
                                                                                                                                                                                                                                                                                                                                                                                    opening_hours,
                                                                                                                                                                                                                                                                                                                                                                                        approval_status,
                                                                                                                                                                                                                                                                                                                                                                                            admin_note,
                                                                                                                                                                                                                                                                                                                                                                                                source_application_id,
                                                                                                                                                                                                                                                                                                                                                                                                    created_at,
                                                                                                                                                                                                                                                                                                                                                                                                        updated_at
                                                                                                                                                                                                                                                                                                                                                                                                          )
                                                                                                                                                                                                                                                                                                                                                                                                            VALUES (
                                                                                                                                                                                                                                                                                                                                                                                                                gen_random_uuid(),
                                                                                                                                                                                                                                                                                                                                                                                                                    p_user_id,
                                                                                                                                                                                                                                                                                                                                                                                                                        v_application.shop_name,
                                                                                                                                                                                                                                                                                                                                                                                                                            v_application.description,
                                                                                                                                                                                                                                                                                                                                                                                                                                v_application.phone,
                                                                                                                                                                                                                                                                                                                                                                                                                                    v_application.address,
                                                                                                                                                                                                                                                                                                                                                                                                                                        v_application.latitude,
                                                                                                                                                                                                                                                                                                                                                                                                                                            v_application.longitude,
                                                                                                                                                                                                                                                                                                                                                                                                                                                v_application.opening_hours,
                                                                                                                                                                                                                                                                                                                                                                                                                                                    'approved',
                                                                                                                                                                                                                                                                                                                                                                                                                                                        v_application.admin_note,
                                                                                                                                                                                                                                                                                                                                                                                                                                                            v_application.id,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                now(),
                                                                                                                                                                                                                                                                                                                                                                                                                                                                    now()
                                                                                                                                                                                                                                                                                                                                                                                                                                                                      )
                                                                                                                                                                                                                                                                                                                                                                                                                                                                        RETURNING * INTO v_existing;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                          UPDATE public.profiles
                                                                                                                                                                                                                                                                                                                                                                                                                                                                            SET app_role = 'shop_manager',
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  updated_at = now()
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    WHERE id = p_user_id
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        AND account_status = 'active';

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                          IF NOT FOUND THEN
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              RAISE EXCEPTION 'Could not activate shop-manager role'
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    USING ERRCODE = '42501';
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                      END IF;

                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        RETURN QUERY
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                            SELECT
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                  v_existing.id,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                        v_application.id,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                              v_existing.shop_name,
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    false;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    END;
                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                                    $function$;

CREATE OR REPLACE FUNCTION public.submit_shop_application(p_applicant_name text, p_phone text, p_email text, p_shop_name text, p_description text, p_address text, p_latitude double precision, p_longitude double precision, p_opening_hours text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
                                      DECLARE
                                          new_application_id uuid;
                                          BEGIN
                                              INSERT INTO public.shop_applications (
                                                      applicant_name,
                                                              phone,
                                                                      email,
                                                                              shop_name,
                                                                                      description,
                                                                                              address,
                                                                                                      latitude,
                                                                                                              longitude,
                                                                                                                      opening_hours
                                                                                                                          )
                                                                                                                              VALUES (
                                                                                                                                      trim(p_applicant_name),
                                                                                                                                              trim(p_phone),
                                                                                                                                                      nullif(trim(p_email), ''),
                                                                                                                                                              trim(p_shop_name),
                                                                                                                                                                      p_description,
                                                                                                                                                                              trim(p_address),
                                                                                                                                                                                      p_latitude,
                                                                                                                                                                                              p_longitude,
                                                                                                                                                                                                      p_opening_hours
                                                                                                                                                                                                          )
                                                                                                                                                                                                              RETURNING id INTO new_application_id;

                                                                                                                                                                                                                  RETURN new_application_id;
                                                                                                                                                                                                                  END;
                                                                                                                                                                                                                  $function$;

CREATE OR REPLACE FUNCTION public.rls_auto_enable()
 RETURNS event_trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'pg_catalog'
AS $function$
DECLARE
  cmd record;
  tbl name;
BEGIN
  FOR cmd IN
    SELECT *
    FROM pg_event_trigger_ddl_commands()
    WHERE command_tag IN ('CREATE TABLE', 'CREATE TABLE AS', 'SELECT INTO')
      AND object_type IN ('table','partitioned table')
  LOOP
     IF cmd.schema_name IS NOT NULL AND cmd.schema_name IN ('public') AND cmd.schema_name NOT IN ('pg_catalog','information_schema') AND cmd.schema_name NOT LIKE 'pg_toast%' AND cmd.schema_name NOT LIKE 'pg_temp%' THEN
      BEGIN
        SELECT c.relname INTO tbl FROM pg_catalog.pg_class c WHERE c.oid = cmd.objid;
        EXECUTE format('alter table if exists %I.%I enable row level security', cmd.schema_name, tbl);
        RAISE LOG 'rls_auto_enable: enabled RLS on %', cmd.object_identity;
      EXCEPTION
        WHEN OTHERS THEN
          RAISE LOG 'rls_auto_enable: failed to enable RLS on %', cmd.object_identity;
      END;
     ELSE
        RAISE LOG 'rls_auto_enable: skip % (either system schema or not in enforced list: %.)', cmd.object_identity, cmd.schema_name;
     END IF;
  END LOOP;
END;
$function$;

CREATE OR REPLACE VIEW public."public_guest_products" WITH (security_barrier=true, security_invoker=true) AS
SELECT p.id,
    p.shop_id,
    p.name,
    p.description,
    p.category,
    p.image_urls,
    p.selling_price,
    p.stock_quantity,
    p.quality_declaration
   FROM products p
     JOIN shops s ON s.id = p.shop_id
  WHERE p.approval_status = 'approved'::text AND s.approval_status = 'approved'::text;

CREATE OR REPLACE VIEW public."public_guest_shops" WITH (security_barrier=true, security_invoker=true) AS
SELECT id,
    shop_name,
    description,
    address,
    opening_hours
   FROM shops
  WHERE approval_status = 'approved'::text;

-- Bootstrap profile creation for new Supabase Auth users.
-- Safe for the known-empty Test project's auth.users trigger namespace.
DO $do$
BEGIN
  IF NOT EXISTS (
    SELECT 1
    FROM pg_catalog.pg_trigger t
    JOIN pg_catalog.pg_class c ON c.oid = t.tgrelid
    JOIN pg_catalog.pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'auth'
      AND c.relname = 'users'
      AND t.tgname = 'on_auth_user_created'
      AND NOT t.tgisinternal
  ) THEN
    EXECUTE 'CREATE TRIGGER on_auth_user_created
             AFTER INSERT ON auth.users
             FOR EACH ROW EXECUTE FUNCTION public.handle_new_user()';
  END IF;
END
$do$;

-- Lock down direct table/view and sequence access until the reviewed RLS migration is installed.
REVOKE ALL PRIVILEGES ON ALL TABLES IN SCHEMA public FROM PUBLIC, anon, authenticated;
REVOKE ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public FROM PUBLIC, anon, authenticated;
GRANT ALL PRIVILEGES ON ALL TABLES IN SCHEMA public TO service_role;
GRANT ALL PRIVILEGES ON ALL SEQUENCES IN SCHEMA public TO service_role;

-- SECURITY DEFINER functions must never retain PostgreSQL's default PUBLIC EXECUTE grant.
REVOKE ALL ON FUNCTION public.current_app_role() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.is_admin() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.admin_review_product(uuid, text, text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.admin_review_shop_application(uuid, text, text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.claim_approved_shop_for_verified_user(uuid, text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.submit_shop_application(text, text, text, text, text, text, double precision, double precision, text) FROM PUBLIC, anon, authenticated, service_role;
REVOKE ALL ON FUNCTION public.rls_auto_enable() FROM PUBLIC, anon, authenticated, service_role;

GRANT EXECUTE ON FUNCTION public.current_app_role() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.is_admin() TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_review_product(uuid, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.admin_review_shop_application(uuid, text, text) TO authenticated, service_role;
GRANT EXECUTE ON FUNCTION public.claim_approved_shop_for_verified_user(uuid, text) TO service_role;
GRANT EXECUTE ON FUNCTION public.submit_shop_application(text, text, text, text, text, text, double precision, double precision, text) TO service_role;

-- PHASE 1 ONLY: no anon/authenticated table policies or table/sequence grants are created.
-- App access remains intentionally unavailable until separately reviewed Phase 2 security.
-- The event trigger public.rls_auto_enable() is defined but NOT registered.
-- Before running, verify SQL Editor project name is Monisha Shopping Hub Staging.
COMMIT;