import {
  ADMIN_FIELDS,
  UUID_PATTERN,
  type AdminFieldName,
} from "@/lib/referrals/constants";
import { REFERRAL_ERRORS, referralMessage } from "@/lib/referrals/messages";

/**
 * What the admin forms share: the state a form action returns, and the small
 * parsers and refusals the actions are built from.
 *
 * A module of its own because the writes now live in two action files (the
 * manager's links, the admin's limits), and a "use server" file may export only
 * async functions, so these cannot be exported from either. Nothing here checks a
 * role: the database does (manager_only, admin_only), and each action says so.
 */

export type AdminState =
  | { status: "idle" }
  | { status: "saved"; message: string }
  | {
      status: "error";
      title?: string;
      message: string;
      field?: AdminFieldName;
    };

export function text(formData: FormData, field: AdminFieldName): string {
  return String(formData.get(field) ?? "").trim();
}

export function invalid(message: string, field?: AdminFieldName): AdminState {
  return { status: "error", message, field };
}

/** A named refusal from the shared map, so no page writes its own copy. */
export function refuse(key: keyof typeof REFERRAL_ERRORS): AdminState {
  return {
    status: "error",
    title: REFERRAL_ERRORS[key].title,
    message: REFERRAL_ERRORS[key].body,
  };
}

export function fromDb(error: {
  code?: string | null;
  message?: string | null;
}): AdminState {
  const copy = referralMessage(error);
  return { status: "error", title: copy.title, message: copy.body };
}

/**
 * Digits only, then the range.
 *
 * The regex comes first because Number("") is 0 and Number(" 12 ") is 12: a
 * parse-then-check would read an empty field as a cap of zero and send it on
 * to a function whose refusal the form cannot explain. Seven digits is more
 * than any ceiling here allows, and it stops a 40-character number string
 * reaching Number() at all.
 */
export function parseCount(raw: string, min: number, max: number): number | null {
  if (!/^\d{1,7}$/.test(raw)) return null;

  const value = Number(raw);
  return value >= min && value <= max ? value : null;
}

export function parseLinkId(formData: FormData): string | null {
  const id = text(formData, ADMIN_FIELDS.linkId);
  return UUID_PATTERN.test(id) ? id : null;
}

/**
 * One ceiling field, with the refusal it would produce. Shaped like the
 * parsers in src/lib/profile/validate.ts so a caller is `if (!x.ok) return
 * x.state;` — which keeps the five fields in saveLimits() below readable
 * without collecting them into an array and asserting its length.
 */
export function count(
  formData: FormData,
  field: AdminFieldName,
  range: { min: number; max: number },
  noun: string,
): { ok: true; value: number } | { ok: false; state: AdminState } {
  const value = parseCount(text(formData, field), range.min, range.max);

  if (value === null) {
    return {
      ok: false,
      state: invalid(
        `${noun} must be a whole number between ${range.min} and ${range.max}.`,
        field,
      ),
    };
  }

  return { ok: true, value };
}
