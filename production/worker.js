/**
 * Monisha Shopping Hub — isolated Production Worker.
 * Serves the Production-connected static application from ./public.
 */
export default {
  async fetch(request, env) {
    if (!env.ASSETS) {
      return new Response("Production assets are not configured.", {
        status: 503,
        headers: { "Content-Type": "text/plain; charset=utf-8" }
      });
    }
    return env.ASSETS.fetch(request);
  }
};
