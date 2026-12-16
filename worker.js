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

    // Redirect the bare Android launch URL to the known static entry file.
    // This avoids edge-specific root-directory resolution returning a 404.
    if (url.pathname === "/" || url.pathname === "") {
      return Response.redirect(new URL("/index.html", url.origin).toString(), 302);
    }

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
