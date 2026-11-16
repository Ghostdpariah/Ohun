/**
 * What may leave in an error report, and what may not. Pure functions, no Sentry
 * import and nothing that runs on its own, so they can be read, tested and reused
 * by the browser and the server alike.
 *
 * The promise to members (content/privacy.md) is that an error report carries
 * what failed and where, the browser type and the app version, and NOT an email
 * address, a contact handle, a phone number or anything after a question mark in
 * a web address. Sentry's own defaults help (sendDefaultPii is off) but they are
 * not that promise: an exception message can contain whatever was in the code
 * that threw it, and a breadcrumb can contain a URL. So every event and every
 * breadcrumb is rewritten here before it is sent, and anything that cannot be
 * made safe is dropped.
 *
 * What it does:
 *   * removes the user, the request's headers, cookies, body and query string, and
 *     the server's hostname;
 *   * in every string anywhere in the event: email addresses become [email],
 *     phone numbers (E.164, or the 11-digit Nigerian form) become [phone], an
 *     @handle becomes [handle], and the part of a web address from the ? on is cut;
 *   * drops console breadcrumbs entirely (they are free text);
 *   * caps how deep it looks, so a strange event cannot make it loop.
 *
 * This is a safety net, not a licence: nothing should put a person's details in
 * an error message in the first place.
 */

const EMAIL = /[A-Za-z0-9._%+'-]+@[A-Za-z0-9-]+(?:\.[A-Za-z0-9-]+)+/g;
const PHONE = /\+\d[\d\s-]{7,16}\d|\b0\d{10}\b/g;
const HANDLE = /(^|[\s"'(\[,:=])@[A-Za-z0-9._]{1,30}/g;
/** A ? that starts a query string: something follows it that is not a space. */
const QUERY = /(?<=\S)\?(?=[^\s"'<>#)])[^\s"'<>#)]*/g;

const MAX_DEPTH = 10;

export function scrubString(value: string): string {
  return value
    .replace(EMAIL, "[email]")
    .replace(PHONE, "[phone]")
    .replace(HANDLE, "$1[handle]")
    .replace(QUERY, "");
}

/** A URL without its query string and fragment. Anything that is not one is scrubbed as text. */
export function scrubUrl(value: string): string {
  return scrubString(value.split("#")[0].split("?")[0]);
}

export function scrubValue(value: unknown, depth = 0): unknown {
  if (typeof value === "string") return scrubString(value);

  if (value === null || typeof value !== "object" || depth >= MAX_DEPTH) {
    return depth >= MAX_DEPTH && typeof value === "object" ? "[too deep]" : value;
  }

  if (Array.isArray(value)) return value.map((item) => scrubValue(item, depth + 1));

  const out: Record<string, unknown> = {};

  for (const [key, inner] of Object.entries(value as Record<string, unknown>)) {
    out[key] = scrubValue(inner, depth + 1);
  }

  return out;
}

type Loose = Record<string, unknown>;

/** The whole event. Returns a new object; the original is not touched. */
export function scrubEvent<T extends object>(event: T): T {
  const copy = { ...(event as Loose) };

  delete copy.user;
  delete copy.server_name;

  if (copy.request && typeof copy.request === "object") {
    const request = { ...(copy.request as Loose) };

    delete request.headers;
    delete request.cookies;
    delete request.data;
    delete request.query_string;

    if (typeof request.url === "string") request.url = scrubUrl(request.url);

    copy.request = request;
  }

  return scrubValue(copy) as T;
}

/** One breadcrumb, or null to drop it. */
export function scrubBreadcrumb<T extends object>(crumb: T): T | null {
  const copy = { ...(crumb as Loose) };

  // Console output is free text and routinely holds whatever was being logged.
  if (copy.category === "console") return null;

  if (copy.data && typeof copy.data === "object") {
    const data = { ...(copy.data as Loose) };

    for (const key of ["url", "from", "to"]) {
      if (typeof data[key] === "string") data[key] = scrubUrl(data[key]);
    }

    copy.data = data;
  }

  return scrubValue(copy) as T;
}
