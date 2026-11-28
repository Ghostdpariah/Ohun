/**
 * Photo constants, path rules and copy shared by the server and the browser.
 *
 * This file must stay importable from a client component. That means: no
 * `import "server-only"`, no `next/headers`, no `@/lib/supabase/server`, and
 * nothing that reads a session. Anything that touches the network belongs in
 * `photo.ts` (server) or `photo-client.ts` (browser).
 *
 * It exists because `photo-client.ts` used to import `AVATAR_BUCKET` from
 * `photo.ts`. That one constant was enough to pull `server-only` and
 * `next/headers` into the browser bundle and fail the build — the barrel was
 * the problem, not the constant.
 */

export const AVATAR_BUCKET = "avatars";

/**
 * The bucket's own limit (0013), restated for callers that want to explain it.
 * The browser has a separate and much larger guard on the *source* file, before
 * decoding — see MAX_SOURCE_BYTES in photo-client.ts. They are different
 * checks: this one bounds what is stored, that one bounds what is decoded.
 */
export const AVATAR_MAX_BYTES = 1024 * 1024;

/** The name a new upload gets. A fresh uuid, so nothing is ever overwritten. */
export function avatarPath(userId: string, id: string): string {
  return `${userId}/${id}.webp`;
}

export type PhotoActionResult = { ok: true } | { ok: false; error: string };

/**
 * Maps every photo refusal onto copy a person can act on. Shared because the
 * server actions return these strings and the browser renders them.
 *
 * P0013-P0016 were raised by set_my_photo() (0013, dropped in 0032) and are
 * raised by set_photo_slot() (0022), which reuses the same four codes for the
 * same four failures — the object is missing, too large, the wrong type, or the
 * reference is unusable.
 *
 * P0035, P0036 and P0038 are 0022's own: a slot number outside 1 to 6, a
 * visibility value that is not one of the three, and a slot with no photo in
 * it. P0037 is deliberately absent — it was the artist slot-1 refusal, which
 * was dropped before 0022 was applied, and it is a free code.
 */
export function photoErrorMessage(code: string | null | undefined): string {
  switch (code) {
    case "P0013":
      return "That photo was not stored in your folder. Try uploading it again.";
    case "P0014":
      return "The upload did not finish. Try again.";
    case "P0015":
      return "That photo is too large. Try a smaller one.";
    case "P0016":
      return "That photo was not saved in the right format. Try a different photo.";
    case "P0035":
      return "That is not one of your six photo slots.";
    case "P0036":
      return "That is not one of the visibility settings.";
    case "P0038":
      return "There is no photo in that slot. Reload and try again.";
    // 0030: a slot that holds a photo taken down after a report is frozen. The
    // screen no longer offers any control on one, so this is for a page left
    // open from before it happened.
    case "P0065":
      return "That photo was removed after a report and can’t be changed.";
    default:
      return "We could not save that photo. Try again.";
  }
}
