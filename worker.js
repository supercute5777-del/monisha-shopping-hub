/**
 * Monisha Shopping Hub — Cloudflare Worker.
 * Explicitly resolve the storefront entry asset, with a root fallback.
 */
async function getAppShell(request, env) {
  const url = new URL(request.url);
  const headers = new Headers(request.headers);
  headers.delete("range");

  const indexUrl = new URL("/index.html", url);
  let response = await env.ASSETS.fetch(
    new Request(indexUrl.toString(), { method: "GET", headers })
  );

  if (!response.ok) {
    const rootUrl = new URL("/", url);
    response = await env.ASSETS.fetch(
      new Request(rootUrl.toString(), { method: "GET", headers })
    );
  }
  return response;
}

export default {
  async fetch(request, env) {
    const url = new URL(request.url);

    if (!env.ASSETS) {
      return new Response("Static asset binding ASSETS is not configured.", {
        status: 503,
        headers: {
          "Content-Type": "text/plain; charset=utf-8",
          "Cache-Control": "no-store, max-age=0"
        }
      });
    }

    if (url.pathname === "/api/health") {
      const shell = await getAppShell(request, env);
      const body = await shell.clone().text();
      const htmlOk = shell.ok && /<html[\s>]/i.test(body) &&
        body.includes("hagyetelvyadnuqtqxlr.supabase.co");
      return Response.json({
        ok: htmlOk,
        service: "monisha-shopping-hub",
        runtime: "cloudflare-worker",
        assetsBound: true,
        appShellStatus: shell.status,
        appShellBytes: new TextEncoder().encode(body).length,
        appShellContainsExpectedApp: htmlOk
      }, {
        status: htmlOk ? 200 : 503,
        headers: { "Cache-Control": "no-store, max-age=0, must-revalidate" }
      });
    }

    let response;
    if (url.pathname === "/" || url.pathname === "/index.html" || url.pathname === "/launch.html") {
      response = await getAppShell(request, env);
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

    response = await env.ASSETS.fetch(request);
    return response;
  }
};
