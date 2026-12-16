/**
 * Monisha Shopping Hub — Cloudflare Worker.
 * Only API requests reach this Worker. The storefront and its static files
 * are served directly by Cloudflare Workers Static Assets.
 */
export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (url.pathname === "/api/health") {
      const assetsBound = Boolean(env.ASSETS);
      return Response.json({
        ok: assetsBound,
        service: "monisha-shopping-hub",
        runtime: "cloudflare-worker",
        assetsBound
      }, {
        status: assetsBound ? 200 : 503,
        headers: { "Cache-Control": "no-store, max-age=0, must-revalidate" }
      });
    }

    return new Response("Not Found", {
      status: 404,
      headers: { "Cache-Control": "no-store, max-age=0" }
    });
  }
};
