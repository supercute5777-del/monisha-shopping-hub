// Monisha Shopping Hub — claim an approved shop for the verified applicant.
// Deploy as: supabase/functions/claim-approved-shop/index.ts
// Required Edge Function secrets: SUPABASE_URL, SUPABASE_ANON_KEY,
// SUPABASE_SERVICE_ROLE_KEY. Never expose the service-role key to the browser.
// Keep JWT verification enabled for this function.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "https://monisha-shopping-hub-test.supercute5777.workers.dev",
  "Vary": "Origin",
    "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
      "Access-Control-Allow-Methods": "POST, OPTIONS",
      };

      function response(status: number, body: Record<string, unknown>) {
        return new Response(JSON.stringify(body), {
            status,
                headers: { ...corsHeaders, "Content-Type": "application/json" },
                  });
                  }

                  Deno.serve(async (req: Request) => {
                    if (req.method === "OPTIONS") {
                        return new Response("ok", { headers: corsHeaders });
                          }

                            if (req.method !== "POST") {
                                return response(405, { error: "Method not allowed" });
                                  }

                                    const supabaseUrl = Deno.env.get("SUPABASE_URL");
                                      const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
                                        const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");

                                          if (!supabaseUrl || !anonKey || !serviceRoleKey) {
                                              console.error("Missing required Supabase Edge Function environment variables");
                                                  return response(500, { error: "Server configuration is incomplete" });
                                                    }

                                                      const authorization = req.headers.get("Authorization");
                                                        if (!authorization?.startsWith("Bearer ")) {
                                                            return response(401, { error: "Sign in is required" });
                                                              }

                                                                const accessToken = authorization.slice("Bearer ".length).trim();
                                                                  if (!accessToken) {
                                                                      return response(401, { error: "Sign in is required" });
                                                                        }

                                                                          const authClient = createClient(supabaseUrl, anonKey, {
                                                                              auth: { persistSession: false, autoRefreshToken: false },
                                                                                  global: { headers: { Authorization: `Bearer ${accessToken}` } },
                                                                                    });

                                                                                      const { data: authData, error: authError } = await authClient.auth.getUser(accessToken);
                                                                                        if (authError || !authData.user) {
                                                                                            return response(401, { error: "Your session is invalid or expired" });
                                                                                              }

                                                                                                const user = authData.user;
                                                                                                  const verifiedEmail = user.email?.trim().toLowerCase();

                                                                                                    if (!verifiedEmail || !user.email_confirmed_at) {
                                                                                                        return response(403, { error: "Verify the same email address used in your shop application first" });
                                                                                                          }

                                                                                                            const adminClient = createClient(supabaseUrl, serviceRoleKey, {
                                                                                                                auth: { persistSession: false, autoRefreshToken: false },
                                                                                                                  });

                                                                                                                    const { data, error } = await adminClient.rpc(
                                                                                                                        "claim_approved_shop_for_verified_user",
                                                                                                                            {
                                                                                                                                  p_user_id: user.id,
                                                                                                                                        p_verified_email: verifiedEmail,
                                                                                                                                            },
                                                                                                                                              );

                                                                                                                                                if (error) {
                                                                                                                                                    console.error("Approved shop claim failed", {
                                                                                                                                                          code: error.code,
                                                                                                                                                                message: error.message,
                                                                                                                                                                    });

                                                                                                                                                                        if (error.code === "P0002") {
                                                                                                                                                                              return response(404, { error: error.message });
                                                                                                                                                                                  }
                                                                                                                                                                                      if (error.code === "42501") {
                                                                                                                                                                                            return response(403, { error: error.message });
                                                                                                                                                                                                }
                                                                                                                                                                                                    if (error.code === "23505" || error.code === "21000") {
                                                                                                                                                                                                          return response(409, { error: error.message });
                                                                                                                                                                                                              }
                                                                                                                                                                                                                  if (error.code === "22023") {
                                                                                                                                                                                                                        return response(400, { error: error.message });
                                                                                                                                                                                                                            }
                                                                                                                                                                                                                                return response(500, { error: "Unable to complete shop account setup" });
                                                                                                                                                                                                                                  }

                                                                                                                                                                                                                                    const result = Array.isArray(data) ? data[0] : data;
                                                                                                                                                                                                                                      if (!result?.shop_id || !result?.application_id) {
                                                                                                                                                                                                                                          console.error("Claim RPC returned an unexpected response");
                                                                                                                                                                                                                                              return response(500, { error: "Shop setup could not be confirmed" });
                                                                                                                                                                                                                                                }

                                                                                                                                                                                                                                                  return response(200, {
                                                                                                                                                                                                                                                      success: true,
                                                                                                                                                                                                                                                          shop: {
                                                                                                                                                                                                                                                                id: result.shop_id,
                                                                                                                                                                                                                                                                      application_id: result.application_id,
                                                                                                                                                                                                                                                                            name: result.shop_name,
                                                                                                                                                                                                                                                                                },
                                                                                                                                                                                                                                                                                    already_claimed: Boolean(result.already_claimed),
                                                                                                                                                                                                                                                                                      });
                                                                                                                                                                                                                                                                                      });
                                                                                                                                                                                                                                                                                      