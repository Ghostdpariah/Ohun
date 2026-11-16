import type { Metadata } from "next";
import Link from "next/link";
import { DatabaseError } from "@/components/database-error";
import { AdminFrame, AdminRefusal } from "@/components/admin/admin-frame";
import { LinkRow } from "@/components/admin/link-row";
import { NewLinkForm } from "@/components/admin/new-link-form";
import { cachedMyRoles } from "@/lib/artists/applications";
import { getLimits, listLinks } from "@/lib/referrals/queries";
import {
  LINK_KIND_FILTERS,
  LINK_KIND_PLURALS,
  isLinkKind,
  joinUrlForDisplay,
  type AdminLinkRow,
  type AppLimits,
  type LinkKind,
} from "@/lib/referrals/constants";
import { cn } from "@/lib/utils";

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
  searchParams: Promise<{ kind?: string; new?: string }>;
}) {
  const params = await searchParams;
  const kind = isLinkKind(params.kind) ? params.kind : null;

  /*
    The new-link form opens through the URL rather than client state. It keeps
    the "New link" button in the header where the design puts it — a disclosure
    rendered from a flex row cannot open underneath it — and it costs nothing:
    it is a server round trip on an admin screen, and the back button works.
  */
  const newOpen = params.new === "1";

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
    listLinks(kind ?? undefined),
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

  const base = kind ? `/admin/links?kind=${kind}` : "/admin/links";
  const newHref = `${base}${kind ? "&" : "?"}new=1`;

  return (
    <AdminFrame
      title="Invite links"
      action={
        <Link
          href={newOpen ? base : newHref}
          className="flex h-11 shrink-0 items-center rounded-full bg-accent-fill px-4 text-sm font-extrabold text-on-accent"
        >
          {newOpen ? "Close" : "New link"}
        </Link>
      }
    >
      {newOpen ? (
        <NewLinkForm
          defaultCap={ceilings?.campaign_default_max_joins ?? null}
        />
      ) : null}

      <Ceilings ceilings={ceilings} isAdmin={isAdmin} />

      <nav
        aria-label="Filter by kind"
        className="mt-3 flex gap-2 overflow-x-auto"
      >
        <Chip href="/admin/links" active={kind === null}>
          All
        </Chip>
        {LINK_KIND_FILTERS.map((value) => (
          <Chip
            key={value}
            href={`/admin/links?kind=${value}`}
            active={kind === value}
          >
            {LINK_KIND_PLURALS[value]}
          </Chip>
        ))}
      </nav>

      {links.data.length === 0 ? (
        <Empty kind={kind} />
      ) : (
        links.data.map((link) => (
          <LinkRow
            key={link.id}
            link={link}
            displayUrl={displayUrlFor(link)}
            changedOn={formatChanged(link.updated_at)}
          />
        ))
      )}

      <p className="mt-3 text-xs leading-[1.5] text-muted">
        Sorted by active joins, newest first among equals. You see counts only,
        never who joined. Up to 200 links.
      </p>
    </AdminFrame>
  );
}

/**
 * The URL a manager can hand out, for the links that are theirs to hand out.
 *
 * Null for a member link: that URL belongs to the member, and its slug is
 * already the row's heading. joinUrlForDisplay() goes through siteUrl(), which
 * throws when NEXT_PUBLIC_SITE_URL is unset in production — deliberate, and
 * the same call /invite already makes on every render.
 */
function displayUrlFor(link: AdminLinkRow): string | null {
  return link.kind === "member" ? null : joinUrlForDisplay(link.slug);
}

/**
 * A date, in Lagos. Formatted here, on the server, so the client component
 * rendering it has no Intl call to disagree with the server's output over.
 *
 * The exact minute a cap changed is not a decision anybody makes, so the time
 * is dropped.
 */
function formatChanged(value: string | null): string | null {
  if (!value) return null;

  const parsed = new Date(value);

  if (Number.isNaN(parsed.getTime())) return null;

  return parsed.toLocaleDateString("en-GB", {
    day: "numeric",
    month: "short",
    year: "numeric",
    timeZone: "Africa/Lagos",
  });
}

/*
  Frame and Refusal used to live here. They moved to
  src/components/admin/admin-frame.tsx when /admin/artist-requests and
  /admin/team landed: three copies of one header is three places for a back
  button to point somewhere different, and the refusal copy has to be the same
  sentence on every one of them.
*/

/** The ceilings. See the note at the top about the bars the design has. */
function Ceilings({
  ceilings,
  isAdmin,
}: {
  ceilings: AppLimits | null;
  isAdmin: boolean;
}) {
  if (!ceilings) {
    return (
      <div className="mt-2 rounded-[20px] bg-surface-1 p-4">
        <p className="text-sm font-bold">Limits unavailable</p>
        <p className="mt-1 text-[13px] leading-[1.45] text-muted">
          We could not read the campus limits just now. The links below are
          unaffected — you can still switch them and change their places.
        </p>
      </div>
    );
  }

  return (
    <div className="mt-2 rounded-[20px] bg-surface-1 p-4">
      <div className="flex items-baseline justify-between gap-3">
        <p className="text-sm font-bold">
          {ceilings.signups_open ? "Sign-ups are open" : "Sign-ups are paused"}
        </p>
        <p className="text-xs text-muted">{ceilings.terms_version}</p>
      </div>

      {!ceilings.signups_open ? (
        <p className="mt-1 text-[13px] leading-[1.45] text-muted">
          Every join is refused while this is off, whatever a link says below.
        </p>
      ) : null}

      <dl className="mt-3 grid grid-cols-2 gap-x-3 gap-y-2.5">
        <Figure term="Members, max" value={ceilings.max_members} />
        <Figure term="Joins per day" value={ceilings.max_joins_per_day} />
        <Figure
          term="Member link default"
          value={ceilings.member_link_max_joins}
        />
        <Figure
          term="Artist link default"
          value={ceilings.artist_link_max_joins}
        />
        <Figure
          term="Campaign default"
          value={ceilings.campaign_default_max_joins}
        />
      </dl>

      {/* Only an admin is offered the way to change them. A manager is shown the
          figures as facts and no control, because none would work for them. */}
      {isAdmin ? (
        <Link
          href="/admin/limits"
          className="mt-3 inline-block text-[13px] font-bold text-accent-text underline"
        >
          Edit limits and sign-ups
        </Link>
      ) : null}
    </div>
  );
}

function Figure({ term, value }: { term: string; value: number }) {
  return (
    <div>
      <dt className="text-xs text-muted">{term}</dt>
      <dd className="text-lg font-extrabold leading-tight">{value}</dd>
    </div>
  );
}

function Chip({
  href,
  active,
  children,
}: {
  href: string;
  active: boolean;
  children: React.ReactNode;
}) {
  return (
    <Link
      href={href}
      aria-current={active ? "page" : undefined}
      className={cn(
        "flex h-[var(--h-chip)] shrink-0 items-center whitespace-nowrap rounded-chip px-4 text-sm transition-colors",
        active
          ? "bg-accent-fill font-extrabold text-on-accent"
          : "bg-surface-2 font-bold text-text hover:bg-surface-3",
      )}
    >
      {children}
    </Link>
  );
}

function Empty({ kind }: { kind: LinkKind | null }) {
  return (
    <div className="mt-3 rounded-[20px] bg-surface-1 p-4">
      <p className="text-sm font-bold">
        {kind ? `No ${LINK_KIND_PLURALS[kind].toLowerCase()} yet` : "No links yet"}
      </p>
      <p className="mt-1 text-[13px] leading-[1.45] text-muted">
        {kind === "member"
          ? "Every profile gets a member link when it is created, so this is empty only before anybody has joined."
          : kind === "artist"
            ? "Every artist gets a link when they are approved."
            : "Make one with New link above."}
      </p>
    </div>
  );
}
