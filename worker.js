/**
 * Monisha Shopping Hub — Cloudflare Worker.
 * Only API requests reach this Worker. Storefront/static files are served
 * directly by Cloudflare Workers Static Assets.
 */
export default {
  async fetch(request) {
    const url = new URL(request.url);

    if (url.pathname === "/api/health") {
      return Response.json({
        ok: true,
        service: "monisha-shopping-hub",
        runtime: "cloudflare-worker",
        workerActive: true
      }, {
        status: 200,
        headers: { "Cache-Control": "no-store, max-age=0, must-revalidate" }
      });
    }

    return new Response("Not Found", {
      status: 404,
      headers: { "Cache-Control": "no-store, max-age=0" }
    });
  }
};
