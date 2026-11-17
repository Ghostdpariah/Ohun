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
  /** The notification switch's NEW state: "on" or "off". Sent by the row's own form. */
  notifications: "notifications",
  /** The role the person should END UP with: member, manager or admin. */
  role: "role",
  /**
   * "set" makes the role exactly this one, in either direction (a row's
   * control). "add" only ever raises somebody (the add form): adding an admin's
   * address "as manager" must never demote them.
   */
  mode: "mode",
} as const;

/**
 * The three things a person can be on /admin/team, lowest first.
 *
 * They are ONE choice, not two switches. The database has two independent flags
 * (profiles.is_manager and profiles.is_admin, 0016 and 0018), and an admin is a
 * manager whether or not the manager flag is set, so two switches read as
 * "Not a manager" beside "Admin", which is a contradiction to anybody who does
 * not know the flags are separate. This is the vocabulary the screen speaks;
 * the action turns it into the two functions (set_manager, set_admin).
 */
export const TEAM_ROLES = ["member", "manager", "admin"] as const;

export type TeamRole = (typeof TEAM_ROLES)[number];

export function isTeamRole(value: unknown): value is TeamRole {
  return (
    typeof value === "string" && (TEAM_ROLES as readonly string[]).includes(value)
  );
}

export const TEAM_MODES = ["set", "add"] as const;

export type TeamMode = (typeof TEAM_MODES)[number];

export function isTeamMode(value: unknown): value is TeamMode {
  return (
    typeof value === "string" && (TEAM_MODES as readonly string[]).includes(value)
  );
}

export const TEAM_ROLE_LABELS: Record<TeamRole, string> = {
  member: "Member",
  manager: "Manager",
  admin: "Admin",
};

/** The one line under the control, for the role the person holds now. */
export const TEAM_ROLE_BLURBS: Record<TeamRole, string> = {
  member: "No admin access.",
  manager:
    "Approves artists, handles reports (takedowns, suspensions), manages invite links.",
  admin:
    "Everything a manager can, plus reversing takedowns, lifting suspensions, limits and terms, and roles.",
};

/**
 * The role a roster row shows. An admin is an admin whatever the manager flag
 * says: the flag is usually false for an admin and means nothing there.
 */
export function roleOf(member: {
  is_manager: boolean;
  is_admin: boolean;
}): TeamRole {
  if (member.is_admin) return "admin";
  if (member.is_manager) return "manager";
  return "member";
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
 * column being set (0018). The screen no longer shows them as two switches: it
 * shows ONE role per person (roleOf), and this stays the raw shape the function
 * returns.
 */
export type TeamMember = {
  display_name: string;
  email: string;
  is_manager: boolean;
  is_admin: boolean;
  /**
   * Whether they get the application and report emails (0035). Optional so the
   * roster still draws against a database that has not had 0035 applied: list_managers()
   * then has no such column, and the row simply shows no switch.
   */
  notifications?: boolean;
};
