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

    // Cloudflare's root path can be treated as a directory lookup before
    // SPA fallback on some request classes. Resolve the storefront entry
    // explicitly to the uploaded index.html asset.
    if (url.pathname === "/" || url.pathname === "") {
      if (!env || !env.ASSETS) {
        return new Response("Static asset binding ASSETS is unavailable", {
          status: 503,
          headers: { "Cache-Control": "no-store" }
        });
      }
      const indexResponse = await env.ASSETS.fetch(new URL("/index.html" + url.search, url.origin));
      if (indexResponse.status !== 404) return indexResponse;
      // Fallback to the separately staged launch entry if index.html is missing.
      return env.ASSETS.fetch(new URL("/launch.html" + url.search, url.origin));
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
