/**
 * Monisha Shopping Hub test Worker.
 * Cloudflare Static Assets serves the storefront, HTML pages and app files.
 * This Worker is invoked only for /api/* routes.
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
    return Response.json({ ok: false, error: "API route not found" }, {
      status: 404,
      headers: { "Cache-Control": "no-store, max-age=0" }
    });
  }
};
