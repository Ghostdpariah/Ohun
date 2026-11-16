/**
 * Development-only timing of every request the Supabase clients make.
 *
 * "The app feels slow" is a claim about round trips, and a round trip is only
 * visible if somebody writes it down. In development, each call a server client
 * makes (the proxy's, a page's, a route handler's) prints one line when it
 * finishes:
 *
 *   [sb] 14:02:11.482 +312ms  rpc my_matches
 *
 * The first column is the wall-clock time the call STARTED and the second how
 * long it took, so two lines whose start times differ by less than the earlier
 * one's duration ran at the same time, and a line that starts after another one
 * ended ran after it: a waterfall is a staircase of start times. The label is the
 * kind of call and its name (rpc my_matches, from profiles, auth user, storage
 * sign), never a value: no query string, no id, no token, no body.
 *
 * In production this returns nothing and the clients use the platform's own fetch
 * untouched, so none of it exists there. It has no imports on purpose: it is used
 * by the proxy, where server-only code and next/headers must not go.
 */

type FetchFn = typeof fetch;

function describe(method: string, url: string): string {
  let path = url;

  try {
    path = new URL(url).pathname;
  } catch {
    // Not an absolute URL: keep it as it is, there is no query string to lose.
  }

  const rpc = /\/rest\/v1\/rpc\/([A-Za-z0-9_]+)/.exec(path);
  if (rpc) return `rpc ${rpc[1]}`;

  const table = /\/rest\/v1\/([A-Za-z0-9_]+)/.exec(path);
  if (table) return `${method === "GET" ? "from" : method.toLowerCase()} ${table[1]}`;

  if (path.includes("/auth/v1/user")) return "auth user (network)";
  if (path.includes("/auth/v1/.well-known/jwks")) return "auth jwks";
  if (path.includes("/auth/v1/token")) return "auth refresh";
  if (path.includes("/auth/v1/")) return `auth ${path.split("/auth/v1/")[1]?.split("/")[0] ?? ""}`;
  if (path.includes("/storage/v1/object/sign")) return "storage sign";
  if (path.includes("/storage/v1/")) return "storage";

  return path.split("/").slice(0, 4).join("/");
}

const timedFetch: FetchFn = async (input, init) => {
  const startedAt = Date.now();
  const began = performance.now();

  const method = (
    init?.method ?? (input instanceof Request ? input.method : "GET")
  ).toUpperCase();

  const url =
    typeof input === "string"
      ? input
      : input instanceof URL
        ? input.href
        : input.url;

  try {
    return await fetch(input, init);
  } finally {
    const took = Math.round(performance.now() - began);
    const clock = new Date(startedAt).toISOString().slice(11, 23);

    console.log(`[sb] ${clock} +${String(took).padStart(4)}ms  ${describe(method, url)}`);
  }
};

/**
 * The extra options for createServerClient: the timing fetch in development, and
 * nothing at all in production.
 */
export function supabaseTimingOptions(): { global?: { fetch: FetchFn } } {
  return process.env.NODE_ENV === "production" ? {} : { global: { fetch: timedFetch } };
}
