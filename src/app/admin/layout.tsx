import { notFound } from "next/navigation";
import { AdminFrame } from "@/components/admin/admin-frame";
import { DatabaseError } from "@/components/database-error";
import { cachedMyRoles } from "@/lib/artists/applications";

/**
 * The one gate for everything under /admin.
 *
 * WHO GETS IN: a manager or an admin (is_manager() is true for an admin, 0018).
 * Everybody else gets the ordinary 404, exactly as if the address were not a page,
 * so the area is not advertised. For a signed-out visitor and for a suspended
 * member the proxy gives the same 404 before this ever runs (src/proxy.ts), which
 * is why neither is handled here.
 *
 * Why the role is asked for in a LAYOUT and not only in each page, and why each
 * page still asks:
 *
 *   * A layout is where an address is turned away BEFORE anything is streamed, so
 *     the answer is a real 404 status and not a 200 page that says "not found".
 *   * But Next does not re-run a layout when somebody moves between two pages
 *     inside it, only the page. So the pages keep their own role checks (reports,
 *     artist requests and invite links need a manager; team and limits need an
 *     admin) and this is the front door, not the only lock.
 *   * And neither is the boundary. Every function behind these screens raises
 *     manager_only or admin_only in Postgres against rows the caller cannot read,
 *     and the anon key is public, so a Server Action is as reachable as any URL.
 *     This decides what to RENDER.
 *
 * WHEN A ROLE TAKES EFFECT: on the person's next request. The role is read from
 * the database by my_roles() on every request that reaches this file, through
 * React's cache(), which lasts for ONE render and is gone after it. Nothing keeps
 * a role longer: it is not in the sign-in token (only the id is read from it), the
 * proxy reads the profile row for suspension and consent and never a role, and no
 * module-level cache holds one. A role granted on /admin/team shows on that
 * person's next page load; one taken away stops working on their next request,
 * and each page re-checks it even without a reload.
 *
 * One call: my_roles() answers manager AND admin together, and the pages read the
 * same cached answer, so a page costs one role query however many places ask.
 */
export default async function AdminLayout({
  children,
}: {
  children: React.ReactNode;
}) {
  const roles = await cachedMyRoles();

  // A failed check is not "no". Turning an admin away with a 404 because the
  // database hiccuped would read as the area having vanished.
  if (roles.status === "error") {
    return (
      <AdminFrame title="Admin" backHref="/settings">
        <DatabaseError table="my_roles" error={roles.error} />
      </AdminFrame>
    );
  }

  if (!roles.data.isManager) notFound();

  return children;
}
