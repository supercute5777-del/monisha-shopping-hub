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

    // The installed Android TWA may retain an older cached response for "/".
    // Redirect the launch URL to a versioned app-shell URL so Chrome must
    // request the real entry page instead of reusing a stale root 404.
    if (url.pathname === "/" || url.pathname === "") {
      const appUrl = new URL("/index.html", url);
      for (const [key, value] of url.searchParams.entries()) {
        if (key !== "msh_launch") appUrl.searchParams.append(key, value);
      }
      appUrl.searchParams.set("msh_launch", "20261216-v2");
      return new Response(null, {
        status: 302,
        headers: {
          "Location": appUrl.href,
          "Cache-Control": "no-store, no-cache, must-revalidate, max-age=0",
          "Pragma": "no-cache",
          "Expires": "0",
          "X-Content-Type-Options": "nosniff"
        }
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
