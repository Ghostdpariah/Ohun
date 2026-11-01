"use server";

import { revalidatePath } from "next/cache";
import { createClient } from "@/lib/supabase/server";
import { logDevError } from "@/lib/log";
import { MAX_PINNED_SONGS } from "@/lib/profile/constants";
import {
  parseDisplayName,
  parseGenre,
  parseIntent,
  parsePhotoVisibility,
  parsePosition,
  parseSong,
} from "@/lib/profile/validate";

/**
 * Server actions for the profile editor.
 *
 * Every input is parsed server-side before it reaches Postgres, and RLS scopes
 * each statement to the caller's own rows. No optimistic UI: the page is
 * revalidated after each change, so what you see is what the database holds.
 */

export type FormState =
  | { status: "idle" }
  | { status: "saved" }
  | { status: "error"; message: string };

const SIGNED_OUT: FormState = {
  status: "error",
  message: "Your session expired. Sign in again.",
};
const SAVE_FAILED: FormState = {
  status: "error",
  message: "We could not save that. Try again.",
};

async function currentUserId(): Promise<string | null> {
  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  return user?.id ?? null;
}

// ---------------------------------------------------------------------------
// Display name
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
  if (!user) return SIGNED_OUT;

  const { error } = await supabase
    .from("profiles")
    .update({ display_name: parsed.value })
    .eq("id", user.id);

  if (error) {
    logDevError("updateDisplayName", error);
    return SAVE_FAILED;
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

  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();
  if (!user) return SIGNED_OUT;

  const { data: existing } = await supabase
    .from("pinned_songs")
    .select("position")
    .eq("user_id", user.id);

  const taken = new Set(
    ((existing ?? []) as { position: number }[]).map((row) => row.position),
  );

  const free = Array.from(
    { length: MAX_PINNED_SONGS },
    (_, index) => index + 1,
  ).find((position) => !taken.has(position));

  if (!free) {
    return {
      status: "error",
      message: `You already have ${MAX_PINNED_SONGS} songs pinned. Replace one instead.`,
    };
  }

  const { error } = await supabase.from("pinned_songs").insert({
    user_id: user.id,
    position: free,
    title: parsed.value.title,
    artist: parsed.value.artist,
  });

  if (error) {
    logDevError("addPinnedSong", error);
    return SAVE_FAILED;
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

  const userId = await currentUserId();
  if (!userId) return SIGNED_OUT;

  const supabase = await createClient();
  const { error } = await supabase
    .from("pinned_songs")
    .update({
      title: parsed.value.title,
      artist: parsed.value.artist,
      updated_at: new Date().toISOString(),
    })
    .eq("user_id", userId)
    .eq("position", position.value);

  if (error) {
    logDevError("replacePinnedSong", error);
    return SAVE_FAILED;
  }

  revalidatePath("/profile");
  return { status: "saved" };
}

/** Plain form action: the row is identified by its slot. */
export async function removePinnedSong(formData: FormData): Promise<void> {
  const position = parsePosition(formData.get("position"));
  if (!position.ok) return;

  const userId = await currentUserId();
  if (!userId) return;

  const supabase = await createClient();
  const { error } = await supabase
    .from("pinned_songs")
    .delete()
    .eq("user_id", userId)
    .eq("position", position.value);

  if (error) {
    logDevError("removePinnedSong", error);
    return;
  }

  revalidatePath("/profile");
}

// ---------------------------------------------------------------------------
// Taste chips
// ---------------------------------------------------------------------------
export async function toggleGenre(formData: FormData): Promise<void> {
  const genre = parseGenre(formData.get("genre"));
  if (!genre.ok) return;

  const userId = await currentUserId();
  if (!userId) return;

  const supabase = await createClient();
  const { data } = await supabase
    .from("profiles")
    .select("genres")
    .eq("id", userId)
    .maybeSingle();

  const current = ((data as { genres?: string[] } | null)?.genres ?? []) as string[];
  const next = current.includes(genre.value)
    ? current.filter((item) => item !== genre.value)
    : [...current, genre.value];

  const { error } = await supabase
    .from("profiles")
    .update({ genres: next })
    .eq("id", userId);

  if (error) {
    logDevError("toggleGenre", error);
    return;
  }

  revalidatePath("/profile");
}

export async function toggleIntent(formData: FormData): Promise<void> {
  const intent = parseIntent(formData.get("intent"));
  if (!intent.ok) return;

  const userId = await currentUserId();
  if (!userId) return;

  const supabase = await createClient();
  const { data } = await supabase
    .from("profiles")
    .select("intents")
    .eq("id", userId)
    .maybeSingle();

  const current = ((data as { intents?: string[] } | null)?.intents ??
    []) as string[];
  const next = current.includes(intent.value)
    ? current.filter((item) => item !== intent.value)
    : [...current, intent.value];

  const { error } = await supabase
    .from("profiles")
    .update({ intents: next })
    .eq("id", userId);

  if (error) {
    logDevError("toggleIntent", error);
    return;
  }

  revalidatePath("/profile");
}

// ---------------------------------------------------------------------------
// Photo visibility (stored only in M2 — nothing reads it yet)
// ---------------------------------------------------------------------------
export async function setPhotoVisibility(formData: FormData): Promise<void> {
  const visibility = parsePhotoVisibility(formData.get("photo_visibility"));
  if (!visibility.ok) return;

  const userId = await currentUserId();
  if (!userId) return;

  const supabase = await createClient();
  const { error } = await supabase
    .from("profiles")
    .update({ photo_visibility: visibility.value })
    .eq("id", userId);

  if (error) {
    logDevError("setPhotoVisibility", error);
    return;
  }

  revalidatePath("/profile");
  revalidatePath("/settings");
}
