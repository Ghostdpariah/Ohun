import type { Metadata } from "next";
import { notFound } from "next/navigation";
import { AdminFrame } from "@/components/admin/admin-frame";
import { HubView } from "@/components/admin/hub-view";
import { DatabaseError } from "@/components/database-error";
import { cachedMyRoles } from "@/lib/artists/applications";
import { getHubCounts } from "@/lib/admin/hub";

export const metadata: Metadata = {
  title: "Admin",
};

/**
 * /admin: where a manager or an admin starts.
 *
 * A card per section, each with one line and, where it was cheap to read, a
 * count. The cards come from ONE list (src/lib/admin/sections.ts) filtered by the
 * person's role, so an admin-only card is not drawn for a manager at all, rather
 * than drawn and disabled (src/components/admin/hub-view.tsx). That is
 * navigation. The screens behind the cards and the database functions behind
 * those enforce the role themselves.
 *
 * The layout has already turned everybody else away with a 404; this page asks
 * again (the cached answer, so it costs nothing) because a layout is not re-run
 * when somebody moves between pages inside it.
 *
 * A count that cannot be read is simply missing from its card.
 */
export default async function AdminHubPage() {
  const roles = await cachedMyRoles();

  if (roles.status === "error") {
    return (
      <AdminFrame title="Admin" backHref="/settings">
        <DatabaseError table="my_roles" error={roles.error} />
      </AdminFrame>
    );
  }

  if (!roles.data.isManager) notFound();

  const counts = await getHubCounts({ isAdmin: roles.data.isAdmin });

  return <HubView roles={roles.data} counts={counts} />;
}
