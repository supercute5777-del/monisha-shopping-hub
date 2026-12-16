// Monisha Shopping Hub — authenticated COD decision + Firebase Web Push delivery.
// Deploy with JWT verification enabled. Required Edge Function secrets:
// SUPABASE_URL, SUPABASE_ANON_KEY, SUPABASE_SERVICE_ROLE_KEY,
// FIREBASE_PROJECT_ID, FIREBASE_CLIENT_EMAIL, FIREBASE_PRIVATE_KEY.
// Never expose the service-role key or Firebase private key to browser code.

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


function isUnregisteredFcmToken(result: any): boolean {
  const details = result?.error?.details;
  return Array.isArray(details) && details.some((item: any) => item?.errorCode === "UNREGISTERED");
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
  if (!queued) {
    return reply(200, { success: true, decision: rpcResult, push: "waiting_for_second_decision" });
  }

  const { data: devices, error: tokenError } = await service
    .from("customer_push_tokens")
    .select("id,fcm_token")
    .eq("customer_id", queued.customer_id);

  if (tokenError || !devices?.length) {
    return reply(200, { success: true, decision: rpcResult, push: "pending_no_registered_device" });
  }

  // Create one delivery record per device. Existing rows (including sent rows)
  // are preserved so retries never resend to a device that already succeeded.
  const { error: seedError } = await service.from("order_push_deliveries").upsert(
    devices.map((device) => ({ outbox_id: queued.id, token_id: device.id })),
    { onConflict: "outbox_id,token_id", ignoreDuplicates: true },
  );
  if (seedError) {
    console.error("Push delivery ledger initialization failed", seedError.message);
    return reply(200, { success: true, decision: rpcResult, push: "queued_but_not_dispatched" });
  }

  // Recover claims left in "sending" by a timed-out invocation.
  const staleBefore = new Date(Date.now() - 5 * 60 * 1000).toISOString();
  await service.from("order_push_deliveries").update({
    delivery_status: "failed",
    last_error: "Previous delivery attempt timed out; safe retry scheduled",
  }).eq("outbox_id", queued.id)
    .eq("delivery_status", "sending")
    .lt("claimed_at", staleBefore);

  const { data: deliveries, error: deliveryReadError } = await service
    .from("order_push_deliveries")
    .select("id,token_id,delivery_status,attempt_count")
    .eq("outbox_id", queued.id);
  if (deliveryReadError || !deliveries) {
    console.error("Push delivery ledger read failed", deliveryReadError?.message);
    return reply(200, { success: true, decision: rpcResult, push: "queued_but_not_dispatched" });
  }

  const tokenById = new Map(devices.map((device) => [device.id, device.fcm_token]));
  const projectId = Deno.env.get("FIREBASE_PROJECT_ID");
  const clientEmail = Deno.env.get("FIREBASE_CLIENT_EMAIL");
  const privateKey = Deno.env.get("FIREBASE_PRIVATE_KEY");
  let googleToken: string | null = null;
  let newlySent = 0;
  let newlyFailed = 0;

  for (const delivery of deliveries) {
    if (!["pending", "failed"].includes(delivery.delivery_status)) continue;
    const deviceToken = tokenById.get(delivery.token_id);
    if (!deviceToken) continue;

    // Conditional update claims this device row; concurrent invocations cannot
    // both send while its state is "sending".
    const { data: claimed, error: claimError } = await service
      .from("order_push_deliveries")
      .update({
        delivery_status: "sending",
        claimed_at: new Date().toISOString(),
        attempt_count: Number(delivery.attempt_count || 0) + 1,
        last_error: null,
      })
      .eq("id", delivery.id)
      .in("delivery_status", ["pending", "failed"])
      .select("id")
      .maybeSingle();

    if (claimError || !claimed) continue;

    try {
      if (!projectId || !clientEmail || !privateKey) {
        throw new Error("Firebase service-account secrets are not configured");
      }
      if (!googleToken) googleToken = await googleAccessToken(projectId, clientEmail, privateKey);
      const sent = await sendFcm(projectId, googleToken, deviceToken, queued.title, queued.body, orderId);
      if (!sent.ok && isUnregisteredFcmToken(sent.result)) {
        const { error: tokenDeleteError } = await service.from("customer_push_tokens")
          .delete().eq("id", delivery.token_id).eq("customer_id", queued.customer_id).eq("fcm_token", deviceToken);
        const reason = tokenDeleteError ? "FCM token is unregistered; token cleanup failed: " + tokenDeleteError.message : "FCM token is unregistered; stale device token removed. Notification was not delivered to this device.";
        await service.from("order_push_deliveries").update({ delivery_status: "failed", last_error: reason.slice(0, 1000) }).eq("id", delivery.id);
        newlyFailed++;
        continue;
      }
      if (!sent.ok) {
        throw new Error("FCM HTTP " + sent.status + ": " + JSON.stringify(sent.result).slice(0, 400));
      }
      const { error: markSentError } = await service.from("order_push_deliveries").update({
        delivery_status: "sent",
        sent_at: new Date().toISOString(),
        last_error: null,
      }).eq("id", delivery.id);
      if (markSentError) throw new Error("Could not save device delivery status: " + markSentError.message);
      newlySent++;
    } catch (error) {
      const message = error instanceof Error ? error.message : "FCM delivery failed";
      await service.from("order_push_deliveries").update({
        delivery_status: "failed",
        last_error: message.slice(0, 1000),
      }).eq("id", delivery.id);
      newlyFailed++;
    }
  }

  const { data: finalStates, error: finalReadError } = await service
    .from("order_push_deliveries")
    .select("delivery_status")
    .eq("outbox_id", queued.id);
  if (finalReadError || !finalStates) {
    return reply(200, {
      success: true, decision: rpcResult, push: "delivery_status_unknown",
      devices_sent_this_attempt: newlySent, devices_failed_this_attempt: newlyFailed,
    });
  }

  const failed = finalStates.filter((row) => row.delivery_status === "failed").length;
  const pending = finalStates.filter((row) => row.delivery_status === "pending" || row.delivery_status === "sending").length;
  const allSent = finalStates.length > 0 && failed === 0 && pending === 0;
  const summary = allSent ? "sent" : failed > 0 ? "partial_or_failed" : "pending";

  await service.from("order_push_outbox").update({
    delivery_status: allSent ? "sent" : failed > 0 ? "failed" : "pending",
    sent_at: allSent ? new Date().toISOString() : null,
    attempt_count: Number(queued.attempt_count || 0) + 1,
    last_error: failed > 0 ? failed + " device(s) still need retry" : null,
  }).eq("id", queued.id);

  return reply(200, {
    success: true,
    decision: rpcResult,
    push: summary,
    devices_total: finalStates.length,
    devices_sent: finalStates.length - failed - pending,
    devices_failed: failed,
    devices_pending: pending,
    devices_sent_this_attempt: newlySent,
    devices_failed_this_attempt: newlyFailed,
  });
});
