/**
 * Monisha Shopping Hub — Cloudflare Worker entry point.
 *
 * This first runtime layer deliberately exposes only a health endpoint.
 * Application data/authentication remains protected by Supabase RLS and
 * the existing Edge Functions. Do not place service-role or Turnstile
 * secret values in this file.
 */
export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (url.pathname === "/api/health") {
      return Response.json(
        {
          ok: true,
          service: "monisha-shopping-hub",
          runtime: "cloudflare-worker",
          assetsBound: Boolean(env.ASSETS),
          note: "Runtime is active; Supabase admin approval is not verified by this endpoint."
        },
        {
          headers: {
            "Cache-Control": "no-store",
            "X-Content-Type-Options": "nosniff"
          }
        }
      );
    }

    // Serve the existing HTML/CSS/JS site without changing its design.
    if (env.ASSETS) {
      return env.ASSETS.fetch(request);
    }

    return new Response("Static asset binding ASSETS is not configured.", {
      status: 503,
      headers: { "Content-Type": "text/plain; charset=utf-8" }
    });
  }
};
