// Monisha Shopping Hub — authenticated COD decision + Firebase Web Push delivery.
// Deploy with JWT verification enabled. Required Edge Function secrets:
// SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY,
// FIREBASE_PROJECT_ID, FIREBASE_CLIENT_EMAIL, FIREBASE_PRIVATE_KEY.
// Never expose the service-role key or Firebase private key to browser code.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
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
    "pkcs8",
    pemToBytes(privateKey.replace(/\\n/g, "\n")),
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signature = new Uint8Array(await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(unsigned),
  ));
  const assertion = unsigned + "." + base64Url(signature);
  const response = await fetch("https://oauth2.googleapis.com/token", {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  const data = await response.json().catch(() => ({}));
  if (!response.ok || !data.access_token) {
    throw new Error("Google OAuth token request failed: " + (data.error_description || data.error || response.status));
  }
  return String(data.access_token);
}

async function sendFcm(projectId: string, accessToken: string, token: string, title: string, body: string, orderId: string) {
  const response = await fetch(
    "https://fcm.googleapis.com/v1/projects/" + encodeURIComponent(projectId) + "/messages:send",
    {
      method: "POST",
      headers: {
        Authorization: "Bearer " + accessToken,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        message: {
          token,
          data: {
            order_id: orderId,
            title,
            body,
            url: "/?tab=orders",
          },
          // Data-only payload: firebase-messaging-sw.js displays exactly one
          // notification with showNotification() while the page is in background.
          webpush: {
            headers: { Urgency: "high" },
          },
        },
      }),
    },
  );
  const result = await response.json().catch(() => ({}));
  return { ok: response.ok, status: response.status, result };
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return reply(405, { error: "Method not allowed" });

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return reply(500, { error: "Supabase Edge Function configuration is incomplete" });
  }

  const authorization = req.headers.get("Authorization");
  if (!authorization?.startsWith("Bearer ")) return reply(401, { error: "Sign in is required" });
  const accessToken = authorization.slice(7).trim();
  if (!accessToken) return reply(401, { error: "Sign in is required" });

  const caller = createClient(supabaseUrl, anonKey, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: "Bearer " + accessToken } },
  });
  const { data: authData, error: authError } = await caller.auth.getUser(accessToken);
  if (authError || !authData.user) return reply(401, { error: "Session is invalid or expired" });

  let input: Record<string, unknown>;
  try { input = await req.json(); } catch { return reply(400, { error: "Invalid JSON body" }); }
  const orderId = typeof input.order_id === "string" ? input.order_id : "";
  const actor = input.actor;
  const decision = typeof input.decision === "string" ? input.decision : "";
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(orderId)) {
    return reply(400, { error: "A valid order_id is required" });
  }

  // The caller's JWT is retained so auth.uid(), is_admin(), and shop ownership
  // checks execute in the existing guarded RPCs exactly as designed.
  let rpcResult: unknown;
  if (actor === "shop_manager") {
    if (!["available", "unavailable"].includes(decision)) return reply(400, { error: "Invalid shop decision" });
    const { data, error } = await caller.rpc("shop_decide_cod_order", {
      p_order_id: orderId,
      p_decision: decision,
    });
    if (error) return reply(error.code === "42501" ? 403 : 400, { error: error.message });
    rpcResult = data;
  } else if (actor === "admin" && input.action === "retry_push") {
    // Manual retry is limited to a verified Admin and does not change order decisions.
    const { data: isAdmin, error: adminCheckError } = await caller.rpc("is_admin");
    if (adminCheckError || isAdmin !== true) return reply(403, { error: "Admin permission required" });
    rpcResult = { success: true, status: "push_retry_requested" };
  } else if (actor === "admin") {
    if (!["confirm", "cancel"].includes(decision)) return reply(400, { error: "Invalid admin decision" });
    const fee = input.delivery_fee;
    if (decision === "confirm" && (typeof fee !== "number" || !Number.isFinite(fee) || fee < 0 || fee > 100000)) {
      return reply(400, { error: "A valid delivery_fee is required for confirmation" });
    }
    const { data, error } = await caller.rpc("admin_decide_cod_order", {
      p_order_id: orderId,
      p_decision: decision,
      p_delivery_fee: decision === "confirm" ? fee : null,
    });
    if (error) return reply(error.code === "42501" ? 403 : 400, { error: error.message });
    rpcResult = data;
  } else {
    return reply(400, { error: "actor must be shop_manager or admin" });
  }

  const service = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  // No outbox row exists until both parties' decisions are complete.
  const { data: queued, error: queueError } = await service
    .from("order_push_outbox")
    .select("id,customer_id,title,body,delivery_status,attempt_count")
    .eq("order_id", orderId)
    .maybeSingle();

  if (queueError) {
    console.error("Push outbox lookup failed", queueError.message);
    return reply(200, { success: true, decision: rpcResult, push: "queued_but_not_dispatched" });
  }
  if (!queued || queued.delivery_status === "sent") {
    return reply(200, { success: true, decision: rpcResult, push: queued ? "already_sent" : "waiting_for_second_decision" });
  }

  const { data: devices, error: tokenError } = await service
    .from("customer_push_tokens")
    .select("id,fcm_token")
    .eq("customer_id", queued.customer_id);

  if (tokenError || !devices?.length) {
    // Keep pending so a later explicit retry can deliver it after device registration.
    return reply(200, { success: true, decision: rpcResult, push: "pending_no_registered_device" });
  }

  const projectId = Deno.env.get("FIREBASE_PROJECT_ID");
  const clientEmail = Deno.env.get("FIREBASE_CLIENT_EMAIL");
  const privateKey = Deno.env.get("FIREBASE_PRIVATE_KEY");
  if (!projectId || !clientEmail || !privateKey) {
    return reply(200, { success: true, decision: rpcResult, push: "pending_firebase_setup_required" });
  }

  try {
    const googleToken = await googleAccessToken(projectId, clientEmail, privateKey);
    let delivered = 0;
    const failures: string[] = [];
    for (const device of devices) {
      const sent = await sendFcm(projectId, googleToken, device.fcm_token, queued.title, queued.body, orderId);
      if (sent.ok) delivered++;
      else failures.push("HTTP " + sent.status + ": " + JSON.stringify(sent.result).slice(0, 400));
    }

    if (delivered > 0) {
      await service.from("order_push_outbox").update({
        delivery_status: "sent",
        sent_at: new Date().toISOString(),
        attempt_count: Number(queued.attempt_count || 0) + 1,
        last_error: failures.length ? failures.join(" | ").slice(0, 1500) : null,
      }).eq("id", queued.id);
      return reply(200, { success: true, decision: rpcResult, push: "sent", devices_sent: delivered, devices_failed: failures.length });
    }

    await service.from("order_push_outbox").update({
      delivery_status: "failed",
      attempt_count: Number(queued.attempt_count || 0) + 1,
      last_error: failures.join(" | ").slice(0, 1500) || "No device accepted the message",
    }).eq("id", queued.id);
    return reply(200, { success: true, decision: rpcResult, push: "failed", devices_sent: 0 });
  } catch (error) {
    const message = error instanceof Error ? error.message : "FCM delivery failed";
    await service.from("order_push_outbox").update({
      delivery_status: "failed",
      attempt_count: Number(queued.attempt_count || 0) + 1,
      last_error: message.slice(0, 1500),
    }).eq("id", queued.id);
    console.error("FCM delivery error", message);
    return reply(200, { success: true, decision: rpcResult, push: "failed", error: message });
  }
});
