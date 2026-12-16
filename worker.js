/**
 * Monisha Shopping Hub — Cloudflare Worker.
 * API health is handled here; every storefront/static request is explicitly
 * served from the bound Workers Static Assets store.
 */
export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (url.pathname === "/api/health") {
      return Response.json({
        ok: true,
        service: "monisha-shopping-hub",
        runtime: "cloudflare-worker",
        workerActive: true,
        assetsBound: Boolean(env.ASSETS)
      }, {
        status: env.ASSETS ? 200 : 503,
        headers: { "Cache-Control": "no-store, max-age=0, must-revalidate" }
      });
    }

    if (!env.ASSETS) {
      return new Response("Static assets binding is unavailable.", {
        status: 503,
        headers: { "Cache-Control": "no-store, max-age=0" }
      });
    }

    // The home screen must always resolve to the actual storefront file.
    if (url.pathname === "/" || url.pathname === "/launch.html") {
      const assetUrl = new URL("/index.html", url);
      const assetRequest = new Request(assetUrl.toString(), request);
      const response = await env.ASSETS.fetch(assetRequest);
      const headers = new Headers(response.headers);
      headers.set("Content-Type", "text/html; charset=utf-8");
      headers.set("Cache-Control", "no-store, max-age=0, must-revalidate");
      return new Response(response.body, {
        status: response.status,
        statusText: response.statusText,
        headers
      });
    }

    return env.ASSETS.fetch(request);
  }
};
