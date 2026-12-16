// Monisha Shopping Hub — safe, self-only Firebase Push test.
// Deploy to STAGING only with JWT verification enabled.
// Required secrets: SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY,
// FIREBASE_PROJECT_ID, FIREBASE_CLIENT_EMAIL, FIREBASE_PRIVATE_KEY.
// This endpoint never creates/updates orders and only sends to the caller's own registered devices.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "https://monisha-shopping-hub-test.supercute5777.workers.dev",
  "Vary": "Origin",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function reply(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function base64Url(input: Uint8Array | string): string {
  const bytes = typeof input === "string" ? new TextEncoder().encode(input) : input;
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}

function pemToBytes(pem: string): Uint8Array {
  const body = pem.replace(/-----BEGIN PRIVATE KEY-----/g, "")
    .replace(/-----END PRIVATE KEY-----/g, "").replace(/\s/g, "");
  const raw = atob(body);
  return Uint8Array.from(raw, (char) => char.charCodeAt(0));
}

async function googleAccessToken(projectId: string, clientEmail: string, privateKey: string) {
  const now = Math.floor(Date.now() / 1000);
  const header = base64Url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claim = base64Url(JSON.stringify({
    iss: clientEmail,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: "https://oauth2.googleapis.com/token",
    iat: now,
    exp: now + 3600,
  }));
  const unsigned = header + "." + claim;
  const key = await crypto.subtle.importKey(
    "pkcs8", pemToBytes(privateKey.replace(/\\n/g, "\n")),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" }, false, ["sign"],
  );
  const signature = new Uint8Array(await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5", key, new TextEncoder().encode(unsigned),
  ));
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion: unsigned + "." + base64Url(signature),
    }),
  });
  const data = await response.json().catch(() => ({}));
  if (!response.ok || !data.access_token) {
    throw new Error("Google OAuth token request failed: " + (data.error_description || data.error || response.status));
  }
  return String(data.access_token);
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return reply(405, { error: "Method not allowed" });

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  const projectId = Deno.env.get("FIREBASE_PROJECT_ID");
  const clientEmail = Deno.env.get("FIREBASE_CLIENT_EMAIL");
  const privateKey = Deno.env.get("FIREBASE_PRIVATE_KEY");
  if (!supabaseUrl || !anonKey || !serviceRoleKey || !projectId || !clientEmail || !privateKey) {
    return reply(500, { error: "Push test configuration is incomplete" });
  }

  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) return reply(401, { error: "Sign in is required" });
  const jwt = authorization.slice(7).trim();
  if (!jwt) return reply(401, { error: "Sign in is required" });

  const caller = createClient(supabaseUrl, anonKey, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: "Bearer " + jwt } },
  });
  const { data: authData, error: authError } = await caller.auth.getUser(jwt);
  if (authError || !authData.user) return reply(401, { error: "Session is invalid or expired" });

  const service = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // Self-only: no customer_id is accepted from request input.
  const { data: profile, error: profileError } = await service
    .from("profiles")
    .select("app_role,account_status")
    .eq("id", authData.user.id)
    .maybeSingle();
  if (profileError) return reply(500, { error: "Could not verify customer profile" });
  if (!profile || !["customer", "delivery_partner"].includes(profile.app_role) || profile.account_status !== "active") {
    return reply(403, { error: "An active customer or delivery partner account is required" });
  }

  const { data: devices, error: tokenError } = await service
    .from("customer_push_tokens")
    .select("id,fcm_token")
    .eq("customer_id", authData.user.id);
  if (tokenError) {
    console.error("test-customer-push token query failed", { code: tokenError.code, message: tokenError.message, details: tokenError.details, hint: tokenError.hint });
    return reply(500, { error: "Could not read this customer's registered devices", database_code: tokenError.code || null, database_message: tokenError.message || null, database_hint: tokenError.hint || null });
  }
  if (!devices?.length) return reply(404, { error: "No registered push device found for this account" });

  let googleToken: string;
  try {
    googleToken = await googleAccessToken(projectId, clientEmail, privateKey);
  } catch (error) {
    return reply(502, { error: error instanceof Error ? error.message : "Google authentication failed" });
  }

  const results = [];
  for (const device of devices) {
    const response = await fetch(
      "https://fcm.googleapis.com/v1/projects/" + encodeURIComponent(projectId) + "/messages:send",
      {
        method: "POST",
        headers: { Authorization: "Bearer " + googleToken, "Content-Type": "application/json" },
        body: JSON.stringify({
          message: {
            token: device.fcm_token,
            notification: {
              title: "Monisha Shopping Hub — Test",
              body: "আপনার Push Notification সঠিকভাবে কাজ করছে। এটি শুধু একটি পরীক্ষামূলক বার্তা; কোনো অর্ডার তৈরি হয়নি।",
            },
            data: {
              title: "Monisha Shopping Hub — Test",
              body: "আপনার Push Notification সঠিকভাবে কাজ করছে। এটি শুধু একটি পরীক্ষামূলক বার্তা; কোনো অর্ডার তৈরি হয়নি।",
              url: "/?tab=account",
              test: "true",
            },
            webpush: {
              headers: { Urgency: "high" },
              fcmOptions: { link: "https://monisha-shopping-hub-test.supercute5777.workers.dev/?tab=account" },
            },
          },
        }),
      },
    );
    const result = await response.json().catch(() => ({}));
    results.push({ device_id: device.id, success: response.ok, status: response.status,
      error: response.ok ? undefined : (result.error?.message || "FCM send failed") });
  }

  const sent = results.filter((r) => r.success).length;
  return reply(sent > 0 ? 200 : 502, {
    success: sent > 0,
    test_only: true,
    order_created: false,
    devices_checked: results.length,
    devices_sent: sent,
    devices_failed: results.length - sent,
    results,
  });
});
