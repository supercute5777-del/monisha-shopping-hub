/**
 * Monisha Shopping Hub — Cloudflare Worker entry point.
 * Serve the storefront shell explicitly at both "/" and "/index.html".
 * API and application data remain protected by Supabase RLS and Edge Functions.
 */
export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (url.pathname === "/api/health") {
      const assetUrl = new URL("/index.html", url);
      const assetResponse = env.ASSETS
        ? await env.ASSETS.fetch(new Request(assetUrl.toString(), { method: "GET", headers: request.headers }))
        : null;
      return Response.json(
        {
          ok: Boolean(assetResponse && assetResponse.status === 200),
          service: "monisha-shopping-hub",
          runtime: "cloudflare-worker",
          assetsBound: Boolean(env.ASSETS),
          appShellStatus: assetResponse?.status ?? 503
        },
        {
          status: assetResponse?.status === 200 ? 200 : 503,
          headers: {
            "Cache-Control": "no-store, max-age=0, must-revalidate",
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

    // Do not rely on Cloudflare's implicit directory-index behavior.
    // Map the exact app entry URL to the built static index asset.
    const assetUrl = new URL(
      url.pathname === "/" ? "/index.html" : url.pathname,
      url
    );
    const assetRequest = new Request(assetUrl, request);
    const response = await env.ASSETS.fetch(assetRequest);

    if (url.pathname === "/" || url.pathname === "/index.html") {
      const headers = new Headers(response.headers);
      headers.set("Cache-Control", "no-store, max-age=0, must-revalidate");
      headers.set("X-Content-Type-Options", "nosniff");
      headers.set("Content-Type", "text/html; charset=utf-8");
      return new Response(response.body, {
        status: response.status,
        statusText: response.statusText,
        headers
      });
    }

    return response;
  }
};
