"use server";

import { redirect } from "next/navigation";
import { revalidatePath } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { logDevError } from "@/lib/log";
import { selectList } from "@/lib/schema-contract";
import {
  MAX_GENRES,
  MAX_INTENTS,
  MAX_PINNED_SONGS,
  type Genre,
  type Intent,
} from "@/lib/profile/constants";
import {
  PROFILE_ERROR_MESSAGES,
  type ProfileErrorCode,
} from "@/lib/profile/errors";
import {
  parseDisplayName,
  parseGenre,
  parseIntent,
  parsePhotoVisibility,
  parsePosition,
  parseSong,
  parseSongSource,
} from "@/lib/profile/validate";

/**
 * Server actions for the profile editor.
 *
 * Everything is parsed server-side before it reaches Postgres, and RLS scopes
 * each statement to the caller's own rows. No optimistic UI: the page is
 * revalidated after each change.
 *
 * Two error channels:
 *   * forms with text input use useActionState and return a message inline;
 *   * plain toggle forms redirect back with ?error=<code>, rendered as a
 *     banner. Neither ever falls back to "something went wrong".
 */

export type FormState =
  | { status: "idle" }
  | { status: "saved" }
  | { status: "error"; message: string };

/** Maps a Postgres error onto copy a person can act on. */
function messageForDbError(
  error: { code?: string | null },
  fallback: ProfileErrorCode,
): string {
  switch (error.code) {
    case "23505": // unique_violation
      return PROFILE_ERROR_MESSAGES.slot_taken;
    case "23514": // check_violation
      return PROFILE_ERROR_MESSAGES.not_allowed;
    case "42501": // insufficient_privilege
      return PROFILE_ERROR_MESSAGES.permission;
    default:
      return PROFILE_ERROR_MESSAGES[fallback];
  }
}

function failToProfile(code: ProfileErrorCode): never {
  redirect(`/profile?error=${code}`);
}

async function currentUserId(): Promise<string | null> {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  return user?.id ?? null;
}

// ---------------------------------------------------------------------------
// Display name
//
// The trigger in 0007 flips display_name_set when this column changes, so the
// client never writes that flag and cannot mark the generated name as chosen.
// ---------------------------------------------------------------------------
export async function updateDisplayName(
  _previous: FormState,
  formData: FormData,
): Promise<FormState> {
  const parsed = parseDisplayName(formData.get("display_name"));
  if (!parsed.ok) return { status: "error", message: parsed.error };

  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return { status: "error", message: PROFILE_ERROR_MESSAGES.session_expired };
  }

  const { error } = await supabase
    .from("profiles")
    .update({ display_name: parsed.value })
    .eq("id", user.id);

  if (error) {
    logDevError("updateDisplayName", error);
    return { status: "error", message: messageForDbError(error, "save_failed") };
  }

  revalidatePath("/profile");
  return { status: "saved" };
}

// ---------------------------------------------------------------------------
// Pinned songs
// ---------------------------------------------------------------------------
export async function addPinnedSong(
  _previous: FormState,
  formData: FormData,
): Promise<FormState> {
  const parsed = parseSong(formData.get("title"), formData.get("artist"));
  if (!parsed.ok) return { status: "error", message: parsed.error };

  const provenance = parseSongSource(
    formData.get("source"),
    formData.get("source_id"),
  );
  if (!provenance.ok) return { status: "error", message: provenance.error };

  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return { status: "error", message: PROFILE_ERROR_MESSAGES.session_expired };
  }

  const { data: existing } = await supabase
    .from("pinned_songs")
    .select(selectList("pinned_songs"))
    .eq("user_id", user.id);

  const taken = new Set(
    ((existing ?? []) as unknown as { position: number }[]).map(
      (row) => row.position,
    ),
  );

  if (taken.size >= MAX_PINNED_SONGS) {
    return {
      status: "error",
      message: PROFILE_ERROR_MESSAGES.too_many_songs,
    };
  }

  const free = Array.from(
    { length: MAX_PINNED_SONGS },
    (_, index) => index + 1,
  ).find((position) => !taken.has(position));

  if (!free) {
    return {
      status: "error",
      message: PROFILE_ERROR_MESSAGES.too_many_songs,
    };
  }

  const { error } = await supabase.from("pinned_songs").insert({
    user_id: user.id,
    position: free,
    title: parsed.value.title,
    artist: parsed.value.artist,
    source: provenance.value.source,
    source_id: provenance.value.sourceId,
  });

  if (error) {
    logDevError("addPinnedSong", error);
    return { status: "error", message: messageForDbError(error, "save_failed") };
  }

  revalidatePath("/profile");
  return { status: "saved" };
}

export async function replacePinnedSong(
  _previous: FormState,
  formData: FormData,
): Promise<FormState> {
  const position = parsePosition(formData.get("position"));
  if (!position.ok) return { status: "error", message: position.error };

  const parsed = parseSong(formData.get("title"), formData.get("artist"));
  if (!parsed.ok) return { status: "error", message: parsed.error };

  const provenance = parseSongSource(
    formData.get("source"),
    formData.get("source_id"),
  );
  if (!provenance.ok) return { status: "error", message: provenance.error };

  const userId = await currentUserId();
  if (!userId) {
    return { status: "error", message: PROFILE_ERROR_MESSAGES.session_expired };
  }

  const supabase = await createClient();
  const { data, error } = await supabase
    .from("pinned_songs")
    .update({
      title: parsed.value.title,
      artist: parsed.value.artist,
      source: provenance.value.source,
      source_id: provenance.value.sourceId,
    })
    .eq("user_id", userId)
    .eq("position", position.value)
    .select(selectList("pinned_songs"));

  if (error) {
    logDevError("replacePinnedSong", error);
    return { status: "error", message: messageForDbError(error, "save_failed") };
  }

  // Nothing updated means the row moved or was removed in another tab.
  if (!data || data.length === 0) {
    return { status: "error", message: PROFILE_ERROR_MESSAGES.song_missing };
  }

  revalidatePath("/profile");
  return { status: "saved" };
}

/** Plain form action: the row is identified by its slot. */
export async function removePinnedSong(formData: FormData): Promise<void> {
  const position = parsePosition(formData.get("position"));
  if (!position.ok) failToProfile("not_allowed");

  const userId = await currentUserId();
  if (!userId) failToProfile("session_expired");

  const supabase = await createClient();
  const { error } = await supabase
    .from("pinned_songs")
    .delete()
    .eq("user_id", userId)
    .eq("position", position.value);

  if (error) {
    logDevError("removePinnedSong", error);
    failToProfile("save_failed");
  }

  revalidatePath("/profile");
}

// ---------------------------------------------------------------------------
// Taste chips
// ---------------------------------------------------------------------------
export async function toggleGenre(formData: FormData): Promise<void> {
  const genre = parseGenre(formData.get("genre"));
  if (!genre.ok) failToProfile("not_allowed");

  const userId = await currentUserId();
  if (!userId) failToProfile("session_expired");

  const supabase = await createClient();
  const { data, error: readError } = await supabase
    .from("profiles")
    .select(selectList("profiles"))
    .eq("id", userId)
    .maybeSingle();

  if (readError) {
    logDevError("toggleGenre:read", readError);
    failToProfile("save_failed");
  }

  const current = ((data as { genres?: string[] } | null)?.genres ?? []) as string[];
  const toggled = current.includes(genre.value)
    ? current.filter((item) => item !== genre.value)
    : [...current, genre.value];

  // Dedupe before writing: the column is a plain text[] and nothing else stops
  // a repeated value from ending up in it.
  const next = Array.from(new Set(toggled));

  const { error } = await supabase
    .from("profiles")
    .update({ genres: next })
    .eq("id", userId);

  if (error) {
    logDevError("toggleGenre", error);
    failToProfile(error.code === "23514" ? "not_allowed" : "save_failed");
  }

  revalidatePath("/profile");
}

export async function toggleIntent(formData: FormData): Promise<void> {
  const intent = parseIntent(formData.get("intent"));
  if (!intent.ok) failToProfile("not_allowed");

  const userId = await currentUserId();
  if (!userId) failToProfile("session_expired");

  const supabase = await createClient();
  const { data, error: readError } = await supabase
    .from("profiles")
    .select(selectList("profiles"))
    .eq("id", userId)
    .maybeSingle();

  if (readError) {
    logDevError("toggleIntent:read", readError);
    failToProfile("save_failed");
  }

  const current = ((data as { intents?: string[] } | null)?.intents ??
    []) as string[];
  const toggled = current.includes(intent.value)
    ? current.filter((item) => item !== intent.value)
    : [...current, intent.value];

  // Same dedupe as genres.
  const next = Array.from(new Set(toggled));

  /*
    Checked here as well as by profiles_intents_max, for the message rather
    than for safety. There are five chips and a ceiling of four (0021), so
    this is a refusal a person will actually meet, and the constraint on its
    own produces 23514 — which the branch below can only render as "that value
    is not allowed", about a value that is perfectly allowed.

    Genres need no equivalent: there are exactly seven and the ceiling is
    seven, so the limit is unreachable by tapping.
  */
  if (next.length > MAX_INTENTS) {
    failToProfile("too_many_intents");
  }

  /*
    And the floor. This is a consequence of the intents gate rather than a
    rule of its own: with an empty array the proxy sends you to the taste
    step, so removing your last intent from the editor would yank you out of
    your own profile and into onboarding on the very next render. Refusing the
    write is the only version of this that is not a trap.
  */
  if (next.length === 0) {
    failToProfile("need_one_intent");
  }

  const { error } = await supabase
    .from("profiles")
    .update({ intents: next })
    .eq("id", userId);

  if (error) {
    logDevError("toggleIntent", error);

    // 23514 can still arrive: the constraint covers the vocabulary as well as
    // the count, and it is the authority either way.
    failToProfile(error.code === "23514" ? "not_allowed" : "save_failed");
  }

  revalidatePath("/profile");
}

// ---------------------------------------------------------------------------
// The taste step
//
// One UPDATE for both profile columns, unlike the toggles above. TasteStep
// holds its selection in component state and submits once, because intents are
// what the gate reads: a per-tap write would make the array non-empty on the
// first tap and the step would vanish mid-choice. Genres ride along because
// they sit on the same row.
//
// Pinned songs are NOT written here. They are rows in another table with their
// own actions, and nothing about them touches the gate.
//
// Everything is validated again. The client disables chips at each limit and
// the Continue button below one intent, and none of that is a constraint — a
// Server Action is as reachable as any other endpoint.
// ---------------------------------------------------------------------------
export async function saveTaste(
  _previous: FormState,
  formData: FormData,
): Promise<FormState> {
  /*
    Parsed and deduped BEFORE the counts are checked. Both columns store a
    set, so the set is what the limits are about: a payload repeating one
    value would otherwise fail a length test it does not actually breach.
  */
  const intents: Intent[] = [];

  for (const entry of formData.getAll("intent")) {
    const parsed = parseIntent(entry);
    if (!parsed.ok) return { status: "error", message: parsed.error };
    if (!intents.includes(parsed.value)) intents.push(parsed.value);
  }

  if (intents.length === 0) {
    return { status: "error", message: PROFILE_ERROR_MESSAGES.need_one_intent };
  }

  if (intents.length > MAX_INTENTS) {
    return {
      status: "error",
      message: PROFILE_ERROR_MESSAGES.too_many_intents,
    };
  }

  const genres: Genre[] = [];

  for (const entry of formData.getAll("genre")) {
    const parsed = parseGenre(entry);
    if (!parsed.ok) return { status: "error", message: parsed.error };
    if (!genres.includes(parsed.value)) genres.push(parsed.value);
  }

  /*
    Genres are optional: an empty list is a valid answer and writes an empty
    array. MAX_GENRES mirrors profiles_genres_max, and GENRES has exactly 7
    entries, so no tap can reach it — this is a backstop against a payload
    that did not come from the screen, not a rule anybody meets. The step
    shows no count for the same reason.
  */
  if (genres.length > MAX_GENRES) {
    return { status: "error", message: PROFILE_ERROR_MESSAGES.too_many_genres };
  }

  const userId = await currentUserId();
  if (!userId) {
    return { status: "error", message: PROFILE_ERROR_MESSAGES.session_expired };
  }

  const supabase = await createClient();
  const { error } = await supabase
    .from("profiles")
    .update({ intents, genres })
    .eq("id", userId);

  if (error) {
    logDevError("saveTaste", error);
    return { status: "error", message: messageForDbError(error, "save_failed") };
  }

  revalidatePath("/profile");

  // On to the photo step rather than the feed. The gate stops firing the
  // moment this commits, so /profile is reachable again and the parameter is
  // what selects the last screen.
  //
  // Last statement, in no try block: redirect() works by throwing.
  redirect("/profile?step=photo");
}

// ---------------------------------------------------------------------------
// Photo visibility (stored only in M2 — nothing reads it yet)
// ---------------------------------------------------------------------------
export async function setPhotoVisibility(formData: FormData): Promise<void> {
  const visibility = parsePhotoVisibility(formData.get("photo_visibility"));
  if (!visibility.ok) failToProfile("not_allowed");

  const userId = await currentUserId();
  if (!userId) failToProfile("session_expired");

  const supabase = await createClient();
  const { error } = await supabase
    .from("profiles")
    .update({ photo_visibility: visibility.value })
    .eq("id", userId);

  if (error) {
    logDevError("setPhotoVisibility", error);
    failToProfile(error.code === "23514" ? "not_allowed" : "save_failed");
  }

  revalidatePath("/profile");
  revalidatePath("/settings");
}
