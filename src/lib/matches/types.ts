/**
 * The shapes the matches screens pass around.
 *
 * Client-safe: plain data, no imports from server modules. Nothing here has a
 * field for a storage path or a profile id. A card is identified by its OFFER
 * id (0027), an opaque token scoped to one viewer, and a photo is a short-lived
 * URL the server minted. The URL still embeds the key it came from, and so the
 * owner's uuid: the accepted leak in docs/SECURITY.md.
 */

/** One card in the stack, as my_matches() returns it. */
export type MatchCardData = {
  offerId: string;
  displayName: string;
  /** Music only, composed in 0027. Rendered as-is, as a text child. */
  reason: string | null;
  /** Filtered in the database: meet_someone only when the viewer chose it too. */
  intents: string[];
  genres: string[];
};

export type SharedArtist = {
  /** An artist id: public by design (/artists/<id>), unlike a member's. */
  artistId: string;
  name: string;
  photoUrl: string | null;
};

export type SharedSong = {
  /** The Apple id, or null for a hand-typed pin. Never a tracks.id. */
  sourceId: string | null;
  title: string;
  artistName: string;
};

/**
 * Everything match_detail() returns, with photo 0 signed and the rest left for
 * when somebody taps to them.
 */
export type MatchDetail = {
  /** How many photos the candidate has set to Everyone. */
  photoCount: number;
  /**
   * One slot per photo. Null means "not loaded yet", not "no photo": only the
   * photos about to show are signed.
   */
  photoUrls: (string | null)[];
  sharedArtists: SharedArtist[];
  sharedSongs: SharedSong[];
  sharedGenres: string[];
};

export type DecideResult =
  | { status: "ok"; mutual: boolean; whatsapp: string | null; instagram: string | null }
  /** P0047 or P0048: the card is gone or already decided. Move on quietly. */
  | { status: "gone" }
  | { status: "error" };
