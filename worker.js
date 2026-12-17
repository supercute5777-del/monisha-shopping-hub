/**
 * Monisha Shopping Hub — Cloudflare Worker entry point.
 *
 * This first runtime layer deliberately exposes only a health endpoint.
 * Application data/authentication remains protected by Supabase RLS and
 * the existing Edge Functions. Do not place service-role or Turnstile
 * secret values in this file.
 * Security headers are applied to every Worker response before returning it.
 */
function withSecurityHeaders(response) {
  const headers = new Headers(response.headers);
  headers.set("X-Content-Type-Options", "nosniff");
  headers.set("X-Frame-Options", "DENY");
  headers.set("Referrer-Policy", "strict-origin-when-cross-origin");
  headers.set("Permissions-Policy", "camera=(), microphone=(), geolocation=(self)");
  headers.set("Strict-Transport-Security", "max-age=15552000");
  // Narrow CSP directives that do not block existing inline scripts.
  headers.set("Content-Security-Policy", "base-uri 'self'; object-src 'none'; frame-ancestors 'none'");
  return new Response(response.body, { status: response.status, statusText: response.statusText, headers });
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (url.pathname === "/api/health") {
      return withSecurityHeaders(Response.json(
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
      ));
    }

    // Serve the app shell explicitly at the TWA start URL.
    // Some Worker asset deployments return 404 for "/" even when
    // "/index.html" exists, which breaks the installed Android app icon.
    if (env.ASSETS) {
      const assetUrl = new URL(request.url);
      if (assetUrl.pathname === "/" || assetUrl.pathname === "") {
        assetUrl.pathname = "/index.html";
        // Build a clean internal asset request instead of cloning the incoming
        // navigation request. This avoids carrying a redirect mode/body from
        // a TWA/WebView launch request into the asset fallback.
        const indexRequest = new Request(assetUrl.toString(), {
          method: "GET",
          headers: request.headers,
          redirect: "manual"
        });
        const indexResponse = await env.ASSETS.fetch(indexRequest);
        // Return the index shell directly at "/" so the app start URL stays
        // stable and does not need a browser-visible redirect to /index.html.
        return withSecurityHeaders(new Response(indexResponse.body, {
          status: indexResponse.status,
          statusText: indexResponse.statusText,
          headers: indexResponse.headers
        }));
      }
      return withSecurityHeaders(await env.ASSETS.fetch(request));
    }

    return withSecurityHeaders(new Response("Static asset binding ASSETS is not configured.", {
      status: 503,
      headers: { "Content-Type": "text/plain; charset=utf-8" }
    }));
  }
};
