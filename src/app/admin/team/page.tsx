import type { Metadata } from "next";
import { AddTeammateForm } from "@/components/admin/add-teammate-form";
import { AdminFrame, AdminRefusal } from "@/components/admin/admin-frame";
import { DatabaseError } from "@/components/database-error";
import { TeamRow } from "@/components/admin/team-row";
import { getMyEmail, listManagers } from "@/lib/artists/admin";
import { cachedMyRoles } from "@/lib/artists/applications";
import { noticeRecipients, type NoticeRecipients } from "@/lib/email/recipients";
import { createClient } from "@/lib/supabase/server";

export const metadata: Metadata = {
  title: "Team",
};

/**
 * /admin/team — who holds a role, and the only screen in the app that shows
 * anybody else's email address.
 *
 * That is deliberate and it is bounded. list_managers() is admin-only, it
 * returns only people who already hold a role, and the address is there
 * because set_manager() and set_admin() are keyed by it — two members can
 * share a display name, so a roster of names alone could not be acted on
 * safely. No function in 0024 returns a person's id.
 *
 * ---- one role per person -------------------------------------------------
 *
 * Member, Manager or Admin, as ONE control per row. The database has two
 * independent flags, is_manager and is_admin, and an admin is a manager whether
 * or not the manager flag is set (0018), which is why two switches read as "Not
 * a manager" beside "Admin". The action turns the one choice into the two
 * functions (see actions.ts). The roster lists people who hold a role, so
 * choosing Member takes somebody off it.
 *
 * Like the other admin screens, this is not the boundary. Every function
 * raises admin_only in Postgres, and set_admin() refuses any change that would
 * leave the campus with no admin at all.
 */
/**
 * One line that says whether the application and report emails will reach people, so
 * a missing or wrong key shows up here and not as an email that never came.
 * Counts only: the addresses are on the rows below.
 */
function noticeLine(notice: NoticeRecipients): string {
  if (notice.source === "team") {
    const n = notice.to.length;

    return `${n} ${n === 1 ? "person gets" : "people get"} an email when an artist applies or something is reported. Switch people on or off on their row.`;
  }

  if (notice.why === "key_missing") {
    return "Emails about new applications and reports are not set up for everyone yet (the notification key is missing), so they go to one fallback address.";
  }

  if (notice.why === "call_failed") {
    return "Emails about new applications and reports could not read the team list (the notification key may not match the database), so they go to one fallback address.";
  }

  return notice.source === "fallback"
    ? "Nobody is switched on, so emails about new applications and reports go to one fallback address."
    : "Nobody is switched on and there is no fallback address, so nobody is emailed about new applications or reports.";
}

export default async function TeamPage() {
  // Awaited alone: nothing on this screen should be fetched for somebody who
  // may not be allowed to see any of it — least of all a list of addresses.
  const roles = await cachedMyRoles();

  if (roles.status === "error") {
    return (
      <AdminFrame title="Team">
        <DatabaseError table="my_roles" error={roles.error} />
      </AdminFrame>
    );
  }

  if (!roles.data.isAdmin) {
    return (
      <AdminFrame title="Team">
        <AdminRefusal reason="admin_only" />
      </AdminFrame>
    );
  }

  const supabase = await createClient();

  const [team, myEmail, notice] = await Promise.all([
    listManagers(),
    getMyEmail(),
    noticeRecipients(supabase),
  ]);

  // The roster IS the screen: without it there is nobody to change and no way
  // to tell whether you are the last admin. A failure takes the page down with
  // its code rather than showing an empty team.
  if (team.status === "error") {
    return (
      <AdminFrame title="Team">
        <DatabaseError table="list_managers" error={team.error} />
      </AdminFrame>
    );
  }

  const mine = myEmail?.trim().toLowerCase() ?? null;
  const admins = team.data.filter((member) => member.is_admin).length;

  return (
    <AdminFrame title="Team">
      <AddTeammateForm />

      <h2 className="mb-1 mt-7 text-lg font-extrabold">
        Managers and admins
      </h2>

      {team.data.length === 0 ? (
        /*
          Unreachable in practice: you are an admin, so you are on this list.
          It is here because "the list came back empty" and "the call failed"
          are different things, and only one of them is handled above.
        */
        <p className="mt-2 text-[13px] leading-[1.5] text-muted">
          Nobody holds a role yet.
        </p>
      ) : (
        team.data.map((member) => (
          <TeamRow
            key={member.email}
            member={member}
            isYou={mine !== null && member.email.toLowerCase() === mine}
          />
        ))
      )}

      <p
        role="status"
        className="mt-4 text-xs leading-[1.5] text-muted"
      >
        {noticeLine(notice)}
      </p>

      <p className="mt-2 text-xs leading-[1.5] text-muted">
        Choosing Member takes somebody off this list. They stay a member of
        Ohun, with no admin access.
      </p>

      <p className="mt-2 text-xs leading-[1.5] text-muted">
        {admins === 1
          ? "One admin, which is why that role cannot be taken off right now. Make somebody else an admin first."
          : `${admins} admins. The last one cannot be removed.`}
      </p>

      <p className="mt-2 text-xs leading-[1.5] text-muted">
        A manager or an admin has to be made a Member here before a manager can
        suspend them. Up to 200 people.
      </p>
    </AdminFrame>
  );
}
