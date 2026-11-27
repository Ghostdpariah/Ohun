/**
 * The cards on the /admin hub, and who is shown which.
 *
 * ONE list, so that what the hub offers and what each role may open cannot drift
 * apart: a section carries the lowest role it is for, and sectionsFor() returns
 * only what the person holds. An admin-only card is left OUT for a manager, not
 * drawn disabled.
 *
 * "manager" here means "a manager or an admin" (is_manager() is true for an admin,
 * 0018), so the manager sections are also the admin's. The role split is the one
 * the database enforces, function by function:
 *
 *   manager  admin_reports_queue, close_reports, take_down_track, take_down_photo,
 *            suspend_member, list_pending_applications, decide_application,
 *            list_links, create_campaign_link, set_link_active, set_link_cap,
 *            get_limits, beta_numbers
 *   admin    list_managers, set_manager, set_admin, update_limits,
 *            set_terms_version, admin_takedowns, admin_suspended_members,
 *            reverse_takedown, lift_suspension
 *
 * This list only decides what to DRAW. Hiding a card is never the lock.
 */
export type AdminRole = "manager" | "admin";

export type AdminSectionId =
  | "reports"
  | "artist-requests"
  | "links"
  | "numbers"
  | "team"
  | "limits"
  | "reversals";

export type AdminSection = {
  id: AdminSectionId;
  title: string;
  description: string;
  href: string;
  /** The lowest role this section is for. */
  requires: AdminRole;
};

export const ADMIN_SECTIONS: readonly AdminSection[] = [
  {
    id: "reports",
    title: "Reports",
    description: "Take down, suspend or dismiss what members report.",
    href: "/admin/reports",
    requires: "manager",
  },
  {
    id: "artist-requests",
    title: "Artist requests",
    description: "Approve or decline people who want to upload music.",
    href: "/admin/artist-requests",
    requires: "manager",
  },
  {
    id: "links",
    title: "Invite links",
    description: "Create and manage campaign links.",
    href: "/admin/links",
    requires: "manager",
  },
  {
    id: "numbers",
    title: "Beta numbers",
    description: "Joins, returns, matches and reports for a range of days. Totals only.",
    href: "/admin/numbers",
    requires: "manager",
  },
  {
    id: "team",
    title: "Team",
    description: "Who is a member, a manager or an admin.",
    href: "/admin/team",
    requires: "admin",
  },
  {
    id: "limits",
    title: "Limits and sign-ups",
    description:
      "Member cap, joins per day, link defaults, the sign-ups switch and the terms version.",
    href: "/admin/limits",
    requires: "admin",
  },
  {
    id: "reversals",
    title: "Reversals",
    description: "Reverse takedowns and lift suspensions.",
    // The lists live in Reports, under Closed, and only an admin is shown them
    // there (src/app/admin/reports/page.tsx).
    href: "/admin/reports?tab=closed",
    requires: "admin",
  },
];

/** The sections this person may be shown. Nothing for somebody with no role. */
export function sectionsFor(roles: {
  isManager: boolean;
  isAdmin: boolean;
}): AdminSection[] {
  return ADMIN_SECTIONS.filter((section) =>
    section.requires === "admin" ? roles.isAdmin : roles.isManager || roles.isAdmin,
  );
}
