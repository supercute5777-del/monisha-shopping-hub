import "jsr:@supabase/functions-js/edge-runtime.d.ts";

const SUPABASE_URL = Deno.env.get("SUPABASE_URL")!;
const SERVICE_ROLE_KEY = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!;
const PUBLIC_KEY = Deno.env.get("SUPABASE_ANON_KEY") ?? Deno.env.get("SUPABASE_PUBLISHABLE_KEY") ?? "";
const ADMIN_EMAIL = "supercute5777@gmail.com";
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
  "Cache-Control": "no-store",
  "Content-Type": "application/json; charset=utf-8",
};
function reply(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), { status, headers: corsHeaders });
}
async function sha256(value: string): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", new TextEncoder().encode(value));
  return [...new Uint8Array(digest)].map((b) => b.toString(16).padStart(2, "0")).join("");
}
async function rpc(name: string, identityHash: string) {
  const response = await fetch(SUPABASE_URL + "/rest/v1/rpc/" + name, {
    method: "POST",
    headers: { apikey: SERVICE_ROLE_KEY, Authorization: "Bearer " + SERVICE_ROLE_KEY, "Content-Type": "application/json" },
    body: JSON.stringify({ p_identity_hash: identityHash }),
  });
  if (!response.ok) throw new Error("Login protection service unavailable");
  return await response.json();
}
Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return reply(405, { error: "Method not allowed" });
  try {
    if (!PUBLIC_KEY || !SERVICE_ROLE_KEY || !SUPABASE_URL) return reply(503, { error: "লগইন সুরক্ষা সার্ভার কনফিগার করা নেই।" });
    const body = await req.json();
    const email = String(body?.email ?? "").trim().toLowerCase();
    const password = String(body?.password ?? "");
    if (!email || !password || password.length > 1024 || email.length > 254) return reply(400, { error: "ইমেইল ও পাসওয়ার্ড দিন।" });
    if (email !== ADMIN_EMAIL) return reply(401, { error: "ইমেইল বা পাসওয়ার্ড সঠিক নয়।" });

    const ip = req.headers.get("cf-connecting-ip") ?? req.headers.get("x-real-ip") ?? req.headers.get("x-forwarded-for")?.split(",")[0]?.trim() ?? "unknown";
    const userAgent = req.headers.get("user-agent") ?? "unknown";
    const identityHash = await sha256(email + "|" + ip + "|" + userAgent);
    const remaining = Number(await rpc("msh_admin_login_check", identityHash));
    if (remaining > 0) return reply(429, {
      error: "দুইবার ভুল পাসওয়ার্ড দেওয়া হয়েছে। নিরাপত্তার জন্য এই ডিভাইস/নেটওয়ার্ক থেকে ১ ঘণ্টা লগইন বন্ধ আছে।",
      locked: true, retryAfter: remaining,
    });

    const authResponse = await fetch(SUPABASE_URL + "/auth/v1/token?grant_type=password", {
      method: "POST",
      headers: { apikey: PUBLIC_KEY, "Content-Type": "application/json" },
      body: JSON.stringify({ email, password }),
    });
    const authData = await authResponse.json().catch(() => ({}));
    if (!authResponse.ok) {
      if (authResponse.status === 400 || authResponse.status === 401) {
        const lockedFor = Number(await rpc("msh_admin_login_fail", identityHash));
        if (lockedFor > 0) return reply(429, {
          error: "দুইবার ভুল পাসওয়ার্ড দেওয়া হয়েছে। নিরাপত্তার জন্য এই ডিভাইস/নেটওয়ার্ক থেকে ১ ঘণ্টা লগইন বন্ধ আছে।",
          locked: true, retryAfter: lockedFor,
        });
        return reply(401, { error: "ইমেইল বা পাসওয়ার্ড সঠিক নয়। আর একবার ভুল হলে ১ ঘণ্টার জন্য লগইন বন্ধ হবে।" });
      }
      return reply(503, { error: "লগইন সার্ভার সাময়িকভাবে ব্যস্ত। কিছুক্ষণ পরে আবার চেষ্টা করুন।" });
    }

    const accessToken = String(authData.access_token ?? "");
    const refreshToken = String(authData.refresh_token ?? "");
    if (!accessToken || !refreshToken || !authData.user) return reply(503, { error: "লগইন সেশন তৈরি করা যায়নি।" });

    const roleResponse = await fetch(SUPABASE_URL + "/rest/v1/rpc/is_admin", {
      method: "POST",
      headers: { apikey: PUBLIC_KEY, Authorization: "Bearer " + accessToken, "Content-Type": "application/json" },
      body: "{}",
    });
    const isAdmin = roleResponse.ok && (await roleResponse.json()) === true;
    if (!isAdmin) {
      await fetch(SUPABASE_URL + "/auth/v1/logout", {
        method: "POST", headers: { apikey: PUBLIC_KEY, Authorization: "Bearer " + accessToken },
      }).catch(() => {});
      return reply(403, { error: "এই অ্যাকাউন্টের Admin অনুমতি নেই।" });
    }
    await rpc("msh_admin_login_success", identityHash);
    return reply(200, {
      user: authData.user,
      session: {
        access_token: accessToken, refresh_token: refreshToken,
        token_type: authData.token_type ?? "bearer",
        expires_in: authData.expires_in, expires_at: authData.expires_at,
      },
    });
  } catch (_error) {
    return reply(503, { error: "লগইন সুরক্ষা সার্ভারে সমস্যা হয়েছে। পরে আবার চেষ্টা করুন।" });
  }
});
