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
 * `signup_attempts` (check_rate_limit) are never queried directly.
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
      "photo_url",
      "genres",
      "intents",
      "photo_visibility",
      "created_at",
    ],
    write: ["display_name", "genres", "intents", "photo_visibility"],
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
