import type { Metadata } from "next";
import { AddTeammateForm } from "@/components/admin/add-teammate-form";
import { AdminFrame, AdminRefusal } from "@/components/admin/admin-frame";
import { DatabaseError } from "@/components/database-error";
import { TeamRow } from "@/components/admin/team-row";
import { getMyEmail, listManagers } from "@/lib/artists/admin";
import { cachedIsAdmin } from "@/lib/referrals/queries";

export const metadata: Metadata = {
  title: "Team — Ohun",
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
 * ---- is_manager and is_admin are independent columns --------------------
 *
 * public.is_manager() returns true for an admin whose is_manager column is
 * false (0018), which is the usual state of an admin. So a row can read "Not a
 * manager" next to "Admin" and both are true: the column is off, the
 * capability is there. The note at the bottom says so, because a switch that
 * looks wrong is a switch somebody will keep pressing.
 *
 * Like the other admin screens, this is not the boundary. Every function
 * raises admin_only in Postgres, and set_admin() refuses any change that would
 * leave the campus with no admin at all.
 */
export default async function TeamPage() {
  // Awaited alone: nothing on this screen should be fetched for somebody who
  // may not be allowed to see any of it — least of all a list of addresses.
  const admin = await cachedIsAdmin();

  if (admin.status === "error") {
    return (
      <AdminFrame title="Team">
        <DatabaseError table="is_admin" error={admin.error} />
      </AdminFrame>
    );
  }

  if (!admin.data) {
    return (
      <AdminFrame title="Team">
        <AdminRefusal reason="admin_only" />
      </AdminFrame>
    );
  }

  const [team, myEmail] = await Promise.all([listManagers(), getMyEmail()]);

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

      <p className="mt-4 text-xs leading-[1.5] text-muted">
        An admin can do everything a manager can, whether or not the manager
        switch is on — so an admin usually reads as “Not a manager” here and
        still sees every manager screen.
      </p>

      <p className="mt-2 text-xs leading-[1.5] text-muted">
        {admins === 1
          ? "One admin, which is why that role cannot be taken off right now. Make somebody else an admin first."
          : `${admins} admins. The last one cannot be removed.`}
      </p>

      <p className="mt-2 text-xs leading-[1.5] text-muted">
        Managers approve artists and look after invite links. Admins also set
        the campus limits and publish the terms. Up to 200 people.
      </p>
    </AdminFrame>
  );
}
