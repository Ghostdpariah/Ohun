/**
 * Contact handles: the two patterns, the normalising, and the links built from
 * them.
 *
 * Client-safe by design. The handles form is a client component and the save
 * action is a server action, and both run THE SAME code from this file: a form
 * that accepted something the action then refused would be a worse error than
 * either one alone. No "server-only", no imports.
 *
 * The two patterns mirror profiles_whatsapp_shape and profiles_instagram_shape
 * (0027) exactly. They are not a security boundary, the database is, and they
 * exist so a bad value becomes a sentence next to the field instead of a 23514
 * the page has to apologise for.
 *
 * Both patterns make a control character, a newline or a scrap of markup
 * unrepresentable, which is also what makes the links below safe to build by
 * concatenation: nothing that can pass either pattern can break out of a URL.
 */

/** E.164 with a leading +, 8 to 15 digits, first digit not zero. */
export const WHATSAPP_PATTERN = /^\+[1-9][0-9]{7,14}$/;

/** Instagram's own character set, 1 to 30, no leading @. */
export const INSTAGRAM_PATTERN = /^[A-Za-z0-9._]{1,30}$/;

export const HANDLE_FIELDS = {
  whatsapp: "whatsapp",
  instagram: "instagram",
  /** Which submit button was pressed: "save" or "clear". */
  intent: "intent",
  /** Carries from=matches through the form. Compared, never used as a path. */
  from: "from",
} as const;

/**
 * Where a save returns to, and how the confirmation travels.
 *
 * /profile/handles is reached from two places: the row on /profile, which
 * carries nothing, and the "add yours" prompts on /matches, which carry
 * from=matches so the member lands back where they were. After a successful
 * save the action redirects, and the page it lands on shows one fixed
 * sentence for saved=handles.
 *
 * THE RETURN PATH IS AN ALLOW-LIST, NOT A VALUE. handlesReturnPath() maps the
 * one known word to one of two literal paths and sends everything else to
 * /profile, so nothing a person puts in the URL or the form can ever become the
 * redirect's destination. That is what keeps this from being an open redirect:
 * the input chooses between two constants, it is never used as the target.
 *
 * The saved value is a closed set too. It is never echoed, only compared, per
 * the rule in docs/SECURITY.md about free text from a URL.
 */
export const HANDLES_FROM_PARAM = HANDLE_FIELDS.from;
export const HANDLES_FROM_MATCHES = "matches";
export const HANDLES_SAVED_PARAM = "saved";
export const HANDLES_SAVED_VALUE = "handles";

/** The link into the form from /matches. The /profile row uses no parameter. */
export const HANDLES_HREF_FROM_MATCHES = `/profile/handles?${HANDLES_FROM_PARAM}=${HANDLES_FROM_MATCHES}`;

export function handlesReturnPath(from: unknown): "/matches" | "/profile" {
  return from === HANDLES_FROM_MATCHES ? "/matches" : "/profile";
}

export function isHandlesSaved(value: unknown): boolean {
  return value === HANDLES_SAVED_VALUE;
}

export type HandleResult =
  | { ok: true; value: string | null }
  | { ok: false };

/**
 * WhatsApp.
 *
 *   * Spaces and dashes are stripped. Nothing else is: a bracket or a letter
 *     is a typo, and guessing what it meant would store a wrong number.
 *   * An 11-digit number starting with 0 is a Nigerian national number, and
 *     becomes +234 followed by its last 10 digits. This is the only
 *     country-specific rule here, because it is the only one the campus needs.
 *   * Everything else has to match the 0027 pattern as it stands, so a number
 *     typed without its + is refused rather than guessed at.
 *   * Empty is a deliberate "none" and returns null.
 */
export function normaliseWhatsapp(raw: string): HandleResult {
  const stripped = raw.replace(/[\s-]/g, "");

  if (stripped === "") return { ok: true, value: null };

  const international = /^0[0-9]{10}$/.test(stripped)
    ? `+234${stripped.slice(1)}`
    : stripped;

  return WHATSAPP_PATTERN.test(international)
    ? { ok: true, value: international }
    : { ok: false };
}

/**
 * Instagram.
 *
 * Whitespace is stripped and ONE leading @ is dropped, because the form draws
 * the @ itself and people paste it anyway. A second @ is not removed: it is
 * not in the character set, so it fails, which is the right answer to "@@x".
 * Empty is a deliberate "none" and returns null.
 */
export function normaliseInstagram(raw: string): HandleResult {
  const stripped = raw.replace(/\s/g, "").replace(/^@/, "");

  if (stripped === "") return { ok: true, value: null };

  return INSTAGRAM_PATTERN.test(stripped)
    ? { ok: true, value: stripped }
    : { ok: false };
}

/**
 * wa.me wants the number with no +. Returns null for anything that does not
 * match the pattern, so a link is only ever built from a validated value.
 */
export function whatsappUrl(number: string | null): string | null {
  if (!number || !WHATSAPP_PATTERN.test(number)) return null;
  return `https://wa.me/${number.slice(1)}`;
}

export function instagramUrl(handle: string | null): string | null {
  if (!handle || !INSTAGRAM_PATTERN.test(handle)) return null;
  return `https://www.instagram.com/${handle}/`;
}

/** What /profile says under "How matches reach you". */
export function handlesSummary(
  whatsapp: string | null,
  instagram: string | null,
): string {
  if (whatsapp && instagram) return "WhatsApp and Instagram";
  if (whatsapp) return "WhatsApp";
  if (instagram) return "Instagram";
  return "Not set yet";
}
