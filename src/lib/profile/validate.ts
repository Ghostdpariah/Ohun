import "server-only";

import {
  isGenre,
  isIntent,
  isPhotoVisibility,
  isSongSource,
  MAX_DISPLAY_NAME,
  MAX_SONG_FIELD,
  type Genre,
  type Intent,
  type PhotoVisibility,
  type SongSource,
} from "@/lib/profile/constants";

/**
 * Server-side parsing for every profile action.
 *
 * The browser sends strings; nothing is trusted. Each parser returns either a
 * normalised value or a message intended for the person, never a raw error.
 * The database re-checks all of this in 0006 — this layer exists to give a
 * usable message and to keep bad input away from Postgres.
 */

export type Parsed<T> = { ok: true; value: T } | { ok: false; error: string };

const CONTROL_CHARACTERS = /[\u0000-\u001F\u007F]/;

function asString(value: FormDataEntryValue | null): string {
  return typeof value === "string" ? value : "";
}

/** Collapses internal whitespace runs and trims the ends. */
function normalise(value: string): string {
  return value.replace(/\s+/g, " ").trim();
}

export function parseDisplayName(input: FormDataEntryValue | null): Parsed<string> {
  const value = normalise(asString(input));

  if (value.length === 0) {
    return { ok: false, error: "Add a name so people know who they are listening to." };
  }

  if (value.length > MAX_DISPLAY_NAME) {
    return {
      ok: false,
      error: `Keep your name to ${MAX_DISPLAY_NAME} characters or fewer.`,
    };
  }

  if (CONTROL_CHARACTERS.test(value)) {
    return { ok: false, error: "That name contains characters we cannot show." };
  }

  return { ok: true, value };
}

export function parseGenre(input: FormDataEntryValue | null): Parsed<Genre> {
  const value = asString(input).trim();
  if (!isGenre(value)) {
    return { ok: false, error: "That genre is not on the list." };
  }
  return { ok: true, value };
}

export function parseIntent(input: FormDataEntryValue | null): Parsed<Intent> {
  const value = asString(input).trim();
  if (!isIntent(value)) {
    return { ok: false, error: "That option is not on the list." };
  }
  return { ok: true, value };
}

export function parsePhotoVisibility(
  input: FormDataEntryValue | null,
): Parsed<PhotoVisibility> {
  const value = asString(input).trim();
  if (!isPhotoVisibility(value)) {
    return { ok: false, error: "Pick who can see your photo." };
  }
  return { ok: true, value };
}

export type SongInput = { title: string; artist: string };

export function parseSong(
  titleInput: FormDataEntryValue | null,
  artistInput: FormDataEntryValue | null,
): Parsed<SongInput> {
  const title = normalise(asString(titleInput));
  const artist = normalise(asString(artistInput));

  if (title.length === 0 || artist.length === 0) {
    return { ok: false, error: "Both the song and the artist are needed." };
  }

  if (title.length > MAX_SONG_FIELD || artist.length > MAX_SONG_FIELD) {
    return {
      ok: false,
      error: `Song and artist must each be ${MAX_SONG_FIELD} characters or fewer.`,
    };
  }

  if (CONTROL_CHARACTERS.test(title) || CONTROL_CHARACTERS.test(artist)) {
    return { ok: false, error: "That text contains characters we cannot show." };
  }

  return { ok: true, value: { title, artist } };
}

export function parsePosition(
  input: FormDataEntryValue | null,
): Parsed<number> {
  const value = Number(asString(input));
  if (!Number.isInteger(value) || value < 1 || value > 3) {
    return { ok: false, error: "That slot does not exist." };
  }
  return { ok: true, value };
}

export type SongProvenance = {
  source: SongSource;
  sourceId: string | null;
};

/**
 * Where the pin came from. Anything not in the list is rejected rather than
 * defaulted, and a manual pin always drops source_id — a client cannot smuggle
 * an Apple id onto a hand-typed song.
 */
export function parseSongSource(
  sourceInput: FormDataEntryValue | null,
  sourceIdInput: FormDataEntryValue | null,
): Parsed<SongProvenance> {
  const rawSource = asString(sourceInput).trim() || "manual";

  if (!isSongSource(rawSource)) {
    return { ok: false, error: "That song source is not recognised." };
  }

  if (rawSource === "manual") {
    return { ok: true, value: { source: "manual", sourceId: null } };
  }

  // Apple trackIds are numeric; this also bounds the length at 40.
  const sourceId = asString(sourceIdInput).trim();
  if (!/^\d{1,40}$/.test(sourceId)) {
    return {
      ok: false,
      error: "That search result was incomplete. Pick it again, or type it in.",
    };
  }

  return { ok: true, value: { source: "itunes", sourceId } };
}
