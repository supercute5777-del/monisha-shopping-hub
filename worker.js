/**
 * Monisha Shopping Hub test Worker.
 * Route storefront launch requests explicitly to the canonical index asset.
 */
export default {
  async fetch(request, env) {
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

    if (url.pathname.startsWith("/api/")) {
      return Response.json({ ok: false, error: "API route not found" }, {
        status: 404,
        headers: { "Cache-Control": "no-store, max-age=0" }
      });
    }

    if (!env || !env.ASSETS) {
      return new Response("Static asset binding ASSETS is unavailable", {
        status: 503,
        headers: { "Cache-Control": "no-store" }
      });
    }

    // Ignore launch tracking parameters when resolving the actual HTML asset.
    if (url.pathname === "/" || url.pathname === "" || url.pathname === "/launch.html") {
      const assetUrl = new URL("/index.html", url.origin);
      const assetRequest = new Request(assetUrl.toString(), request);
      const page = await env.ASSETS.fetch(assetRequest);
      const headers = new Headers(page.headers);
      headers.set("Cache-Control", "no-store, no-cache, must-revalidate, max-age=0");
      headers.set("Pragma", "no-cache");
      headers.set("X-MSH-Launch-Route", "worker-index-html");
      return new Response(page.body, { status: page.status, statusText: page.statusText, headers });
    }

    return env.ASSETS.fetch(request);
  }
};
