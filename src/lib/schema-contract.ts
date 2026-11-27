/**
 * Every table and column this app reads or writes.
 *
 * Queries must build their select list from here (`selectList("profiles")`)
 * rather than an inline string, so a renamed or dropped column shows up as a
 * failing query in one obvious place instead of a silent `null` at runtime.
 * `npm run check:schema` prints the SQL that verifies this file against the
 * live database — paste it into the Supabase SQL Editor.
 *
 * Tables the app only reaches through SECURITY DEFINER functions are not
 * listed: `invites` (invite_is_redeemable, redeem_invite) and
 * `signup_attempts` (check_rate_limit) are never queried directly. So is
 * `track_plays`: it has no client grants at all, and its only ways in and out
 * are record_play() and my_track_stats() (0012). So is `app_events` (0031):
 * no client grants, written only by log_app_event(), read only in the SQL
 * editor. The chart tables are the existing `tracks` and `artists`, read for
 * the ids weekly_chart() (0031) returns, so 0031 adds no column to this file.
 *
 * 0038 (applied to the DEVELOPMENT database, 2026-11-27) adds no table and no column
 * either, so it adds nothing here. beta_numbers(date, date) is an RPC: it reads
 * profiles, track_plays, app_events, match_decisions, ambient_taps, artist_applications,
 * tracks and reports INSIDE the function, and the app only ever sees its one row of
 * totals (src/lib/admin/numbers.ts). The `report` rate-limit bucket is an argument to
 * check_rate_limit(), not a column. This file lists columns only: check:schema compares
 * it to information_schema.columns, so a function or a bucket has no entry to make.
 *
 * Adding a column here without adding it in a migration makes check:schema
 * fail. Adding it in a migration without listing it here is allowed but
 * pointless — nothing would read it.
 */

export const SCHEMA_CONTRACT = {
  profiles: {
    read: [
      "id",
      "display_name",
      "display_name_set",
      // Photos are not columns of this table any more: they are the six slots in
      // profile_photos (0022), reached through my_photos() and the slot
      // functions. photo_path (0013) and photo_visibility (0006) were dropped by
      // 0032; photo_url (0001) is legacy and is not read.
      "genres",
      "intents",
      "created_at",
      // 0016. The two consent columns the terms gate in src/proxy.ts reads:
      // it holds a member on /accept-terms while terms_accepted_at is null OR
      // terms_version differs from current_terms_version() (0019).
      //
      // The other three columns 0016 adds are deliberately NOT here.
      // age_confirmed_at and referred_by_link are written by redeem_referral()
      // and read by nothing — counts come from my_member_link() and
      // list_links(), never from a select. is_manager is read through the
      // is_manager() function instead, for two reasons: docs/SECURITY.md lists
      // the column as one that is never granted, and the function also returns
      // true for an admin, whose is_manager column is false. A page reading the
      // column would lock the admin out of their own screen.
      "terms_accepted_at",
      "terms_version",
      // 0027, applied. Own row only (profiles_select_own), read for the handles
      // form and the profile row that says which are set. Another member's
      // handle is never a select: it comes from decide_match() and
      // my_connections(), and only for a mutual pair.
      "whatsapp",
      "instagram",
      // 0030, applied. Own row only, like every other column here. The proxy
      // reads it to send a suspended member to /suspended before any other
      // gate. It is in NO column grant, so no client can write it: only
      // suspend_member() and lift_suspension() do, through
      // private.write_suspension().
      "suspended_at",
      // 0037, applied. The five About-you fields, own row only (profiles_select_own).
      // They are the member's own and are also read, tolerantly, by
      // src/lib/profile/about.ts. Everybody else's reach the app only through
      // my_matches(), match_detail() and my_connections(), never a select.
      //
      // oau_verified_at is deliberately NOT here: nothing selects it. The app learns
      // whether somebody is verified from my_oau_status() (the member's own state),
      // my_matches(), match_detail(), my_connections() and artist_oau_verified(), and
      // it is in NO column grant: only verify_oau_code() writes it.
      "course",
      "level",
      "music_skills",
      "prompt_key",
      "prompt_answer",
    ],
    // Every column 0016 added is written by a SECURITY DEFINER function; none
    // is client-writable, and is_manager must never become so. The two handle
    // columns are the exception to "nothing new": 0027 grants UPDATE on exactly
    // those two, and /profile/handles is their only writer. 0037 grants UPDATE on
    // exactly the five About-you columns, and /profile/about is their only writer.
    write: [
      "display_name",
      "genres",
      "intents",
      "whatsapp",
      "instagram",
      "course",
      "level",
      "music_skills",
      "prompt_key",
      "prompt_answer",
    ],
  },
  pinned_songs: {
    read: ["id", "user_id", "position", "title", "artist", "source", "source_id"],
    write: [
      "user_id",
      "position",
      "title",
      "artist",
      "source",
      "source_id",
    ],
  },
  artists: {
    read: ["id", "artist_name", "created_at"],
    write: ["artist_name"],
  },
  tracks: {
    // audio_path is deliberately NOT here: it never reaches the client.
    // The playback route handler reads it server-side through a dedicated
    // query and uses it only to mint a signed URL.
    read: [
      "id",
      "artist_id",
      "title",
      "genre",
      "cover_path",
      "cover_thumb_path",
      "size_bytes",
      "status",
      "created_at",
    ],
    write: ["title", "genre", "cover_path", "cover_thumb_path"],
  },
  saved_tracks: {
    read: ["user_id", "track_id", "created_at"],
    // user_id is not writable: it is filled by its auth.uid() default, and the
    // column grant covers track_id only. See 0011.
    write: ["track_id"],
  },
  artist_follows: {
    read: ["user_id", "artist_id", "created_at"],
    write: ["artist_id"],
  },
} as const;

export type ContractTable = keyof typeof SCHEMA_CONTRACT;

export type ContractTableSpec = {
  readonly read: readonly string[];
  readonly write: readonly string[];
};

/** Columns the app may select. */
export function readColumns(table: ContractTable): readonly string[] {
  return SCHEMA_CONTRACT[table].read;
}

/** Ready-made PostgREST select list. No spaces: the parser is literal. */
export function selectList(table: ContractTable): string {
  return SCHEMA_CONTRACT[table].read.join(",");
}

/** Columns the app may write. Enforced in the database by column grants. */
export function writeColumns(table: ContractTable): readonly string[] {
  return SCHEMA_CONTRACT[table].write;
}
