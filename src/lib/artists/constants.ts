/**
 * Artist application constants, shared by the server and the browser.
 *
 * Client-safe by design: the apply form is a client component and needs the
 * name limit and the field names. No "server-only", no imports.
 *
 * Nothing here is a security boundary. artist_applications_name_length and
 * artist_applications_status_known are the authority, apply_to_be_artist()
 * checks every value again, and public.artists has the same three name checks
 * a second time — these exist so a form can refuse an obviously bad value
 * without a round trip, and so one set of field names is used at both ends.
 */

/**
 * Mirrors artist_applications_name_length AND artists_name_length (0009), which
 * are deliberately the same number. A name this table would accept and the
 * artists table would refuse is an application that could never be approved.
 */
export const MAX_ARTIST_NAME = 40;

/** Mirrors artist_applications_status_known. */
export const APPLICATION_STATUSES = ["pending", "approved", "declined"] as const;

export type ApplicationStatus = (typeof APPLICATION_STATUSES)[number];

export function isApplicationStatus(value: unknown): value is ApplicationStatus {
  return (
    typeof value === "string" &&
    (APPLICATION_STATUSES as readonly string[]).includes(value)
  );
}

/**
 * The apply form's field names, in one place for the same reason JOIN_FIELDS
 * exists: the form writes them and the action reads them, and a typo in either
 * half is a silently empty value rather than an error.
 */
export const APPLY_FIELDS = {
  artistName: "artist_name",
  rightsConfirmed: "rights_confirmed",
} as const;

export const DECIDE_FIELDS = {
  applicationId: "application_id",
  approved: "approved",
} as const;

/**
 * What the decide action writes to ?done= and the queue reads back.
 *
 * It lives here rather than beside the action for a mechanical reason: a
 * "use server" module may only export async functions, so a type guard in
 * actions.ts is a build error, not a style choice. The right home is next to
 * DECIDE_FIELDS anyway — both are the vocabulary the queue page and its
 * action use to talk to each other, one in a form payload and one in a URL.
 *
 * The array is deliberately not exported: nothing iterates these the way a
 * form iterates TEAM_ROLES. It is here so the set is named once instead of
 * twice inside the guard.
 */
const DECISION_OUTCOMES = ["approved", "declined"] as const;

export type DecisionOutcome = (typeof DECISION_OUTCOMES)[number];

export function isDecisionOutcome(value: unknown): value is DecisionOutcome {
  return (
    typeof value === "string" &&
    (DECISION_OUTCOMES as readonly string[]).includes(value)
  );
}

export const TEAM_FIELDS = {
  email: "email",
  role: "role",
  enabled: "enabled",
} as const;

export const TEAM_ROLES = ["manager", "admin"] as const;

export type TeamRole = (typeof TEAM_ROLES)[number];

export function isTeamRole(value: unknown): value is TeamRole {
  return (
    typeof value === "string" && (TEAM_ROLES as readonly string[]).includes(value)
  );
}

/**
 * One row of the manager queue, as list_pending_applications() returns it.
 *
 * Declared here rather than beside the query, for the reason AdminLinkRow is:
 * the rows are rendered by client components and the query module imports
 * "server-only".
 *
 * Note what a row IS and is not. `id` identifies the application, which
 * decide_application() needs; there is no user id and no email, because a
 * manager decides whether a NAME may publish and needs neither.
 */
export type PendingApplication = {
  id: string;
  display_name: string;
  artist_name: string;
  created_at: string;
};

/**
 * One row of the team roster, as list_managers() returns it.
 *
 * The email is here because set_manager() and set_admin() are keyed by it and
 * two members can share a display name — a roster of names alone could not be
 * acted on safely. It is the only place in the app that shows anybody else's
 * address, it is admin-only, and it is limited to people who already hold a
 * role.
 *
 * is_manager and is_admin are INDEPENDENT columns, and an admin's is_manager is
 * usually false: public.is_manager() returns true for an admin without the
 * column being set (0018). The screen has to say so, or the switches look
 * broken.
 */
export type TeamMember = {
  display_name: string;
  email: string;
  is_manager: boolean;
  is_admin: boolean;
};
