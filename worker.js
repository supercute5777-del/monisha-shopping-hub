/**
 * Monisha Shopping Hub — Cloudflare Worker entry point.
 *
 * Static app pages are served from the bound ASSETS directory. Authentication
 * and application data remain protected by Supabase RLS and Edge Functions.
 * Never place service-role or Turnstile secret values in this file.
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
          assetsBound: Boolean(env.ASSETS)
        },
        {
          headers: {
            "Cache-Control": "no-store, max-age=0",
            "X-Content-Type-Options": "nosniff"
          }
        }
      );
    }

    if (!env.ASSETS) {
      return new Response("Static asset binding ASSETS is not configured.", {
        status: 503,
        headers: {
          "Content-Type": "text/plain; charset=utf-8",
          "Cache-Control": "no-store, max-age=0"
        }
      });
    }

    // Keep the Android launch URL at "/" and serve a verified local app shell.
    // If the primary static asset is missing at an edge, retry once and then
    // fall back to the separately deployed launch.html copy.
    if (url.pathname === "/" || url.pathname === "" || url.pathname === "/index.html") {
      const headersFor = (response) => {
        const headers = new Headers(response.headers);
        headers.set("Cache-Control", "no-store, no-cache, must-revalidate, max-age=0");
        headers.set("Pragma", "no-cache");
        headers.set("Expires", "0");
        headers.set("X-Content-Type-Options", "nosniff");
        return headers;
      };
      let response = await env.ASSETS.fetch(new Request(new URL("/index.html", url), request));
      if (!response.ok) {
        response = await env.ASSETS.fetch(new Request(new URL("/index.html", url), request));
      }
      if (!response.ok) {
        response = await env.ASSETS.fetch(new Request(new URL("/launch.html", url), request));
      }
      return new Response(response.body, {
        status: response.status,
        statusText: response.statusText,
        headers: headersFor(response)
      });
    }

    // Keep the app shell fresh when opened directly as /index.html too.
    const response = await env.ASSETS.fetch(request);
    if (url.pathname === "/index.html") {
      const headers = new Headers(response.headers);
      headers.set("Cache-Control", "no-store, max-age=0, must-revalidate");
      headers.set("X-Content-Type-Options", "nosniff");
      return new Response(response.body, {
        status: response.status,
        statusText: response.statusText,
        headers
      });
    }
    return response;
  }
};
