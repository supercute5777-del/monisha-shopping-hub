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

    // Serve the app shell explicitly at the TWA start URL.
    // Some Worker asset deployments return 404 for "/" even when
    // "/index.html" exists, which breaks the installed Android app icon.
    if (env.ASSETS) {
      const assetUrl = new URL(request.url);
      if (assetUrl.pathname === "/" || assetUrl.pathname === "") {
        assetUrl.pathname = "/index.html";
        return env.ASSETS.fetch(new Request(assetUrl.toString(), request));
      }
      return env.ASSETS.fetch(request);
    }

    return new Response("Static asset binding ASSETS is not configured.", {
      status: 503,
      headers: { "Content-Type": "text/plain; charset=utf-8" }
    });
  }
};
