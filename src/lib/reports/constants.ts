/**
 * The vocabulary of /admin/reports, shared by the server and the browser.
 *
 * Client-safe by design: the report cards are client components. No
 * "server-only" and no imports. It also lives apart from the server action for a
 * mechanical reason: a "use server" module may only export async functions
 * (docs/SECURITY.md, lesson 9), so the closed sets and the type guards the page
 * and the action both need cannot sit beside the action.
 *
 * Nothing here is a security boundary. Every function behind the screen raises
 * manager_only or admin_only in Postgres (0030), and every id a form sends is
 * checked again there.
 */

export type ReportItemType = "person" | "track";

/** One reason and how many reporters gave it. Never who. */
export type ReasonCount = { reason: string; count: number };

/**
 * One row of admin_reports_queue() (0030): an ITEM with its reports folded in.
 *
 * A manager gets ids here because the screens act on an item and need something
 * to name it, which no member ever does. What is NOT here, and is returned by
 * nothing, is who reported: test 16 asserts that against the catalog.
 */
export type QueueRow = {
  item_type: ReportItemType;
  /** The person, or the artist who owns the reported track. */
  subject_id: string;
  track_id: string | null;
  label: string;
  owner_name: string | null;
  track_genre: string | null;
  track_status: string | null;
  cover_thumb_path: string | null;
  report_count: number;
  reasons: ReasonCount[];
  /** The words reporters wrote, newest first. Never their names. */
  details: string[];
  first_reported_at: string;
  last_reported_at: string;
  closed_at: string | null;
  outcome: string | null;
  about_me: boolean;
  subject_suspended: boolean;
  takedown_id: string | null;
};

/** One row of report_person_photos(): never Hidden, a taken-down one has no path. */
export type PersonPhoto = {
  photo_id: string;
  slot: number;
  visibility: string;
  path: string | null;
};

/** One row of admin_takedowns() (admins only). */
export type TakedownRow = {
  takedown_id: string;
  item_type: "track" | "photo";
  owner_name: string;
  item_label: string;
  taken_down_at: string;
};

/** One row of admin_suspended_members() (admins only). */
export type SuspendedRow = {
  member_id: string;
  display_name: string;
  suspended_at: string;
};

/** What the acting functions return so the OWNER can be told. Never a reporter. */
export type OwnerNotice = {
  owner_email: string | null;
  owner_name: string | null;
  item_label: string | null;
};

// ---------------------------------------------------------------------------
// Reasons, in the words the reporter chose them in
// ---------------------------------------------------------------------------

/** Mirrors the person list in reports_reason_known and file_report() (0030). */
export const PERSON_REASONS: Record<string, string> = {
  impersonation: "Pretending to be someone else",
  harassment: "Harassment or threats",
  inappropriate_photos: "Inappropriate photos",
  under_18: "Seems to be under 18",
  spam_scam: "Spam or a scam",
  other: "Something else",
};

/** Mirrors the track list in reports_reason_known and file_report() (0030). */
export const TRACK_REASONS: Record<string, string> = {
  not_their_music: "It isn’t their music",
  hateful: "Hateful or offensive",
  spam: "Spam",
  other: "Something else",
};

/** A reason this build does not know reads as itself, never as nothing. */
export function reasonLabel(itemType: ReportItemType, reason: string): string {
  const table = itemType === "person" ? PERSON_REASONS : TRACK_REASONS;

  return table[reason] ?? reason;
}

/** The reasons, in the order the report sheets list them. */
export const PERSON_REASON_KEYS = Object.keys(PERSON_REASONS);
export const TRACK_REASON_KEYS = Object.keys(TRACK_REASONS);

// ---------------------------------------------------------------------------
// Filing a report (the reporter side)
// ---------------------------------------------------------------------------

/**
 * The four handles file_report() takes (0030). Three are the block handles, so
 * a client never holds a person's id: an offer (the expanded card), a connection
 * (a Connections row) and an artist id (an artist page, public by design). The
 * fourth is a track id, which is public too.
 */
export const REPORT_SOURCES = ["offer", "connection", "artist", "track"] as const;

export type ReportSource = (typeof REPORT_SOURCES)[number];

export function isReportSource(value: unknown): value is ReportSource {
  return (
    typeof value === "string" &&
    (REPORT_SOURCES as readonly string[]).includes(value)
  );
}

/** Mirrors reports_details_length and file_report() (0030). */
export const REPORT_DETAILS_MAX = 500;

/**
 * Per member: 10 reports an hour (0038, bucket "report"), keyed on an HMAC of the
 * member's id like oau_code.
 *
 * Why there is a limit at all: every report emails up to 50 managers and admins
 * (one email each, src/lib/email/recipients.ts). Reports used to be unlimited, so
 * one member sending a few hundred would have used up the day's email quota and
 * blocked the sign-in emails that share it. Ten an hour is far above what anyone
 * reporting in good faith needs.
 *
 * It fails OPEN, unlike the verification limits: a report must never be lost
 * because the counter could not answer. See src/lib/reports/limit.ts.
 */
export const REPORT_LIMIT = {
  bucket: "report",
  limit: 10,
  windowSeconds: 3600,
} as const;

/** What the sheet says when the limit is hit. */
export const REPORT_LIMITED_MESSAGE =
  "You’ve sent a lot of reports this hour. Try again later, or use Report a problem in Settings.";

/** What a report sheet asks the server to file. */
export type ReportInput = {
  source: ReportSource;
  /** The offer, connection, artist or track id the source names. */
  ref: string;
  reason: string;
  details: string;
  /** Block them in the same transaction, as the design's checkbox does. */
  alsoBlock: boolean;
};

export type ReportSubmitResult =
  | { status: "ok" }
  /** P0053: what was being reported is no longer there, or no longer visible. */
  | { status: "gone" }
  /** A reason or text the server refused: the sheet says which. */
  | { status: "invalid"; field: "reason" | "details" }
  /** P0031: not a member, or no session. */
  | { status: "signed_out" }
  /** The member has filed REPORT_LIMIT reports this hour. Nothing was filed or sent. */
  | { status: "limited" }
  | { status: "error" };

// ---------------------------------------------------------------------------
// The form and the URL
// ---------------------------------------------------------------------------

/**
 * The report form's field names, in one place for the reason JOIN_FIELDS and
 * DECIDE_FIELDS exist: the card writes them and the action reads them, and a
 * typo in either half is a silently empty value rather than an error.
 */
export const REPORT_FIELDS = {
  intent: "intent",
  itemType: "item_type",
  subjectId: "subject_id",
  trackId: "track_id",
  takedownId: "takedown_id",
  tab: "tab",
} as const;

/**
 * What a button can ask for. `take_down_photo` carries the photo as
 * `take_down_photo:<uuid>` so one button is one photo; the action splits it and
 * checks the uuid.
 */
export const REPORT_INTENTS = [
  "take_down_track",
  "take_down_photo",
  "suspend",
  "dismiss",
  "finish",
  "reverse",
  "lift",
] as const;

export type ReportIntent = (typeof REPORT_INTENTS)[number];

export function isReportIntent(value: unknown): value is ReportIntent {
  return (
    typeof value === "string" &&
    (REPORT_INTENTS as readonly string[]).includes(value)
  );
}

export type ReportsTab = "open" | "closed";

export function isReportsTab(value: unknown): value is ReportsTab {
  return value === "open" || value === "closed";
}

/**
 * What the action writes to ?done= and the page reads back: a closed set, each
 * value turned into one fixed sentence. Nothing from the URL is ever echoed
 * (docs/SECURITY.md), which is why a confirmation is a word and not a message.
 */
const REPORT_DONE = [
  "track_down",
  "photo_down",
  "suspended",
  "dismissed",
  "finished",
  "reversed",
  "lifted",
] as const;

export type ReportDone = (typeof REPORT_DONE)[number];

export function isReportDone(value: unknown): value is ReportDone {
  return (
    typeof value === "string" && (REPORT_DONE as readonly string[]).includes(value)
  );
}

export const REPORTS_PATH = "/admin/reports";

/**
 * Where the action sends the manager back to. `mail=0` rides along when the
 * owner could not be told, because the manager is the only person who can pass
 * the message on instead, and can only do that if they know it did not go.
 */
export function reportsHref(
  tab: ReportsTab,
  done?: ReportDone,
  mailed?: boolean,
): string {
  const params = new URLSearchParams();

  if (tab === "closed") params.set("tab", "closed");
  if (done) params.set("done", done);
  if (done && mailed === false) params.set("mail", "0");

  const query = params.toString();

  return query ? `${REPORTS_PATH}?${query}` : REPORTS_PATH;
}
