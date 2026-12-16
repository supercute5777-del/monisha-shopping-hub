/**
 * Monisha Shopping Hub test Worker.
 * Route API requests through this Worker and explicitly forward every
 * non-API request to Cloudflare Static Assets. This keeps the storefront,
 * PWA manifest, icons, service worker and Android asset links reachable
 * even when run_worker_first routing is enabled or changed.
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

    // Serve the storefront HTML directly at both the root and Android launch path.
    // Do not redirect: Android TWA/WebView must remain on the verified origin.
    if (url.pathname === "/" || url.pathname === "" || url.pathname === "/launch.html") {
      if (!env || !env.ASSETS) {
        return new Response("Static asset binding ASSETS is unavailable", {
          status: 503,
          headers: { "Cache-Control": "no-store" }
        });
      }
      const page = await env.ASSETS.fetch(new URL("/index.html" + url.search, url.origin));
      const headers = new Headers(page.headers);
      headers.set("Cache-Control", "no-store, no-cache, must-revalidate, max-age=0");
      headers.set("Pragma", "no-cache");
      headers.set("X-MSH-Launch-Route", "worker-index-html");
      return new Response(page.body, { status: page.status, statusText: page.statusText, headers });
    }

    // Explicitly serve all website and PWA assets from the configured binding.
    if (!env || !env.ASSETS) {
      return new Response("Static asset binding ASSETS is unavailable", {
        status: 503,
        headers: { "Cache-Control": "no-store" }
      });
    }

    return env.ASSETS.fetch(request);
  }
};
