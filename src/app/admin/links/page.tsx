import type { Metadata } from "next";
import { DatabaseError } from "@/components/database-error";
import { AdminFrame, AdminRefusal } from "@/components/admin/admin-frame";
import { LinksView } from "@/components/admin/links-view";
import { cachedMyRoles } from "@/lib/artists/applications";
import { getLimits, listLinks } from "@/lib/referrals/queries";
import { isLinkKind, type LinkKind } from "@/lib/referrals/constants";
import { normaliseLinkSearch } from "@/lib/referrals/link-search";

export const metadata: Metadata = {
  title: "Invite links",
};

/**
 * /admin/links — the manager surface.
 *
 * Outside the (shell) group, like /invite and /settings: a pushed screen with
 * a back button, not a tab.
 *
 * ---- what this screen is not -------------------------------------------
 *
 * It is not the boundary. Every RPC behind it raises manager_only or
 * admin_only in Postgres, against profiles rows the caller cannot read. The
 * gate below decides what to RENDER; the database decides what happens. That
 * matters because the anon key is public, so anybody can call these functions
 * directly without ever loading this page.
 *
 * It never names a person. list_links() returns counts and omits owner_id and
 * updated_by by return type, so there is nothing here to leak: a member row is
 * identified by its slug, and the only thing the screen can say about who
 * changed a link is the date.
 *
 * ---- the panel the design asks for and this does not have ---------------
 *
 * design/screens/invite-links-*.html shows "Joins today 42 of 150" and
 * "Members 318 of 600" as progress bars. Those two current counts are not
 * readable by this app: get_limits() returns the CEILINGS, profiles is
 * own-row-only under profiles_select_own (0001), and no function in 0016-0020
 * reports a campus headcount or a day's joins — redeem_referral() counts them
 * inline and keeps the numbers to itself. Drawing a bar would need a new
 * SECURITY DEFINER function, so the panel shows the ceilings as facts instead
 * of inventing a denominator with no numerator.
 */
export default async function AdminLinksPage({
  searchParams,
}: {
  searchParams: Promise<{ kind?: string; new?: string; q?: string }>;
}) {
  const params = await searchParams;

  // Campaigns are what a manager is here for, so they are the default. A member's
  // or an artist's own link is one click away on its own tab, with a search,
  // instead of filling the list (every member and every artist has one).
  const kind: LinkKind = isLinkKind(params.kind) ? params.kind : "campaign";

  // Search exists on the two tabs that can be long; a campaign list is short.
  const search = kind === "campaign" ? "" : normaliseLinkSearch(params.q);

  /*
    The new-link form opens through the URL rather than client state. It keeps
    the "New link" button in the header where the design puts it — a disclosure
    rendered from a flex row cannot open underneath it — and it costs nothing:
    it is a server round trip on an admin screen, and the back button works.
  */
  // New links are campaign links, so the form belongs to that tab alone.
  const newOpen = kind === "campaign" && params.new === "1";

  // Awaited alone, before anything else: nothing on this screen should be
  // fetched for somebody who may not be allowed to see any of it.
  const roles = await cachedMyRoles();

  if (roles.status === "error") {
    return (
      <AdminFrame title="Invite links">
        <DatabaseError table="my_roles" error={roles.error} />
      </AdminFrame>
    );
  }

  if (!roles.data.isManager) {
    return (
      <AdminFrame title="Invite links">
        <AdminRefusal reason="manager_only" />
      </AdminFrame>
    );
  }

  const [limits, links] = await Promise.all([
    getLimits(),
    listLinks(kind),
  ]);

  // The list IS the screen: without it there is nothing to show, nothing to
  // switch and nothing to cap, so a failure here takes the page down with its
  // code and message rather than rendering an empty table that looks like "no
  // links exist".
  if (links.status === "error") {
    return (
      <AdminFrame title="Invite links">
        <DatabaseError table="list_links" error={links.error} />
      </AdminFrame>
    );
  }

  /*
    A failed get_limits() degrades instead of failing: it loses the ceilings panel
    and the new-link prefill. Everything else on the screen — the list, the
    switches, the caps — is unaffected, so taking the page down over it would be a
    worse answer than saying the panel is unavailable.

    The limits themselves are EDITED on /admin/limits, which only an admin is
    shown; this page has no control that would refuse a manager, and an admin gets
    a link there.
  */
  const isAdmin = roles.data.isAdmin;
  const ceilings = limits.status === "ok" ? limits.data : null;

  return (
    <LinksView
      kind={kind}
      search={search}
      newOpen={newOpen}
      links={links.data}
      ceilings={ceilings}
      isAdmin={isAdmin}
    />
  );
}
