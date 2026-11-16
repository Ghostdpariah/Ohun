import "server-only";

import { listManagers, listPendingApplications } from "@/lib/artists/admin";
import { getLimits } from "@/lib/referrals/queries";
import {
  getReportsQueue,
  getSuspendedMembers,
  getTakedowns,
} from "@/lib/reports/admin";

/**
 * The numbers on the hub's cards. Every one is OPTIONAL: a count that cannot be
 * read is null and its card is drawn without it, because a number that failed to
 * load is worse than no number (a "0" there would read as "nothing to do").
 *
 * They are the lengths of the lists the screens themselves read, through the
 * same functions, so a count and the screen behind it cannot disagree and no new
 * SQL is needed. The queues are small at beta size; if one ever is not, a
 * count-only function is the replacement. The admin-only counts are not even
 * asked for unless the person is an admin.
 *
 * All asked at once. A role is still enforced by each function in the database
 * (manager_only, admin_only): asking an admin-only one as a manager would only
 * return an error, which is why it is not asked.
 */
export type HubCounts = {
  reports: number | null;
  applications: number | null;
  team: number | null;
  takedowns: number | null;
  suspended: number | null;
  /** The sign-ups switch, for the Limits card. null when it could not be read. */
  signupsOpen: boolean | null;
};

function length<T>(result: { status: string; data?: T[] }): number | null {
  return result.status === "ok" && Array.isArray(result.data)
    ? result.data.length
    : null;
}

export async function getHubCounts(roles: {
  isAdmin: boolean;
}): Promise<HubCounts> {
  const [reports, applications, team, takedowns, suspended, limits] =
    await Promise.all([
      getReportsQueue("open"),
      listPendingApplications(),
      roles.isAdmin ? listManagers() : null,
      roles.isAdmin ? getTakedowns() : null,
      roles.isAdmin ? getSuspendedMembers() : null,
      roles.isAdmin ? getLimits() : null,
    ]);

  return {
    reports: length(reports),
    applications: length(applications),
    team: team ? length(team) : null,
    takedowns: takedowns ? length(takedowns) : null,
    suspended: suspended ? length(suspended) : null,
    signupsOpen:
      limits && limits.status === "ok" ? limits.data.signups_open : null,
  };
}
