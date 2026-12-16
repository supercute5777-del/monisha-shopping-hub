import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "https://monisha-shopping-hub-test.supercute5777.workers.dev",
  "Vary": "Origin",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const respond = (data: unknown, status = 200) =>
  new Response(JSON.stringify(data), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });

const clean = (v: unknown, max: number) =>
  typeof v === "string" ? v.trim().slice(0, max) : "";

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return respond({ error: "Method not allowed" }, 405);

  try {
    const body = await req.json();
    const applicant_name = clean(body?.applicant_name, 100);
    const phone = clean(body?.phone, 20).replace(/[\s()-]/g, "");
    const email = clean(body?.email, 254).toLowerCase();
    const shop_name = clean(body?.shop_name, 120);
    const description = clean(body?.description, 1000);
    const address = clean(body?.address, 500);
    const opening_hours = clean(body?.opening_hours, 500);
    const turnstileToken = clean(body?.turnstileToken, 2048);
    const latitude = body?.latitude == null ? null : Number(body.latitude);
    const longitude = body?.longitude == null ? null : Number(body.longitude);

    if (!applicant_name || !shop_name || !address || !turnstileToken ||
        !/^[6-9]\d{9}$/.test(phone)) {
      return respond({ error: "Please provide valid required details and a 10-digit Indian mobile number." }, 400);
    }
    if ((email && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) ||
        (latitude !== null && (!Number.isFinite(latitude) || latitude < -90 || latitude > 90)) ||
        (longitude !== null && (!Number.isFinite(longitude) || longitude < -180 || longitude > 180))) {
      return respond({ error: "Invalid email or location details." }, 400);
    }

    const turnstileSecret = Deno.env.get("TURNSTILE_SECRET_KEY");
    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!turnstileSecret || !supabaseUrl || !serviceKey) {
      console.error("Required server environment variable is missing.");
      return respond({ error: "Application service is temporarily unavailable. Please contact support." }, 503);
    }

    const ip = req.headers.get("cf-connecting-ip") ?? req.headers.get("x-real-ip");
    const verify = await fetch("https://challenges.cloudflare.com/turnstile/v0/siteverify", {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({
        secret: turnstileSecret,
        response: turnstileToken,
        ...(ip ? { remoteip: ip } : {}),
      }),
    });
    if (!verify.ok) return respond({ error: "CAPTCHA verification is temporarily unavailable." }, 503);
    const captcha = await verify.json();
    if (!captcha.success) return respond({ error: "CAPTCHA verification failed. Please try again." }, 403);

    const supabase = createClient(supabaseUrl, serviceKey, {
      auth: { autoRefreshToken: false, persistSession: false },
    });

    // Limit repeated applications from the same phone number.
    const since = new Date(Date.now() - 24 * 60 * 60 * 1000).toISOString();
    const { count, error: countError } = await supabase
      .from("shop_applications")
      .select("id", { count: "exact", head: true })
      .eq("phone", phone)
      .gte("created_at", since);
    if (countError) {
      console.error("Application rate check failed:", countError.message);
      return respond({ error: "Could not verify application limit. Please try again later." }, 503);
    }
    if ((count ?? 0) >= 3) {
      return respond({ error: "This phone number has reached the application limit. Please try again after 24 hours." }, 429);
    }

    const { data, error } = await supabase.rpc("submit_shop_application", {
      p_applicant_name: applicant_name,
      p_phone: phone,
      p_email: email || null,
      p_shop_name: shop_name,
      p_description: description || null,
      p_address: address,
      p_latitude: latitude,
      p_longitude: longitude,
      p_opening_hours: opening_hours || null,
    });
    if (error) {
      if (error.code === "P0001" || error.message?.includes("APPLICATION_RATE_LIMIT")) {
        return respond({ error: "This phone number has reached the application limit. Please try again after 24 hours." }, 429);
      }
      if (error.code === "22023") {
        return respond({ error: "Please check the application details and try again." }, 400);
      }
      console.error("Shop application RPC error:", error.code, error.message);
      return respond({ error: "Application could not be saved. Please try again." }, 500);
    }
    return respond({
      success: true,
      message: "Shop application submitted successfully",
      application_id: data,
      application_status: "pending",
    });
  } catch (error) {
    console.error("Shop application error:", error instanceof Error ? error.message : "Unknown error");
    return respond({ error: "Invalid request or internal server error." }, 400);
  }
});