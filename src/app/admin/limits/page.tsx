import type { Metadata } from "next";
import { AdminFrame, AdminRefusal } from "@/components/admin/admin-frame";
import { LimitsForm, TermsVersionForm } from "@/components/admin/limits-form";
import { DatabaseError } from "@/components/database-error";
import { cachedMyRoles } from "@/lib/artists/applications";
import { getLimits } from "@/lib/referrals/queries";

export const metadata: Metadata = {
  title: "Limits and sign-ups",
};

/**
 * /admin/limits: the controls only an ADMIN has, in one place.
 *
 * The member cap, joins per day, the three link defaults, the sign-ups switch and
 * the terms version used to sit inside /admin/links, a page managers work in all
 * day, with a note telling them the controls were not theirs. They are here now,
 * and the hub does not even offer this page to a manager.
 *
 * The page asks for the admin role itself (the layout only lets managers in, and
 * is not re-run between pages): a manager who types the address gets the plain
 * refusal. That is navigation. update_limits() and set_terms_version() raise
 * admin_only in Postgres, which is what actually stops them.
 *
 * The forms are the ones that were on the links page, unchanged: the two writes
 * stay separate on purpose (src/components/admin/limits-form.tsx says why).
 */
export default async function AdminLimitsPage() {
  // Awaited alone, before anything else: nothing on this screen should be
  // fetched for somebody who may not be allowed to see any of it.
  const roles = await cachedMyRoles();

  if (roles.status === "error") {
    return (
      <AdminFrame title="Limits and sign-ups">
        <DatabaseError table="my_roles" error={roles.error} />
      </AdminFrame>
    );
  }

  if (!roles.data.isAdmin) {
    return (
      <AdminFrame title="Limits and sign-ups">
        <AdminRefusal reason="admin_only" />
      </AdminFrame>
    );
  }

  const limits = await getLimits();

  // The values ARE the screen: a form prefilled with nothing, or with defaults
  // that are not the real ones, would be saved over them.
  if (limits.status === "error") {
    return (
      <AdminFrame title="Limits and sign-ups">
        <DatabaseError table="get_limits" error={limits.error} />
      </AdminFrame>
    );
  }

  return (
    <AdminFrame title="Limits and sign-ups">
      <div className="mt-2 rounded-[20px] bg-surface-1 p-4">
        <h2 className="text-lg font-extrabold">Campus limits</h2>
        <LimitsForm limits={limits.data} />
        <TermsVersionForm current={limits.data.terms_version} />
      </div>
    </AdminFrame>
  );
}
