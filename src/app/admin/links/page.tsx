import type { Metadata } from "next";
import Link from "next/link";
import { ChevronLeft } from "lucide-react";
import { DatabaseError } from "@/components/database-error";
import { LinkRow } from "@/components/admin/link-row";
import { NewLinkForm } from "@/components/admin/new-link-form";
import { LimitsForm, TermsVersionForm } from "@/components/admin/limits-form";
import { REFERRAL_ERRORS } from "@/lib/referrals/messages";
import {
  cachedIsAdmin,
  cachedIsManager,
  getLimits,
  listLinks,
} from "@/lib/referrals/queries";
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
  title: "Invite links — Ohun",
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
  searchParams: Promise<{ kind?: string; new?: string; limits?: string }>;
}) {
  const params = await searchParams;
  const kind = isLinkKind(params.kind) ? params.kind : null;

  /*
    The two panels open through the URL rather than client state. It keeps the
    "New link" button in the header where the design puts it — a disclosure
    rendered from a flex row cannot open underneath it — and it costs nothing:
    both are server round trips on an admin screen, and the back button works.
  */
  const newOpen = params.new === "1";
  const limitsOpen = params.limits === "1";

  // Awaited alone, before anything else: nothing on this screen should be
  // fetched for somebody who may not be allowed to see any of it.
  const manager = await cachedIsManager();

  if (manager.status === "error") {
    return (
      <Frame>
        <DatabaseError table="is_manager" error={manager.error} />
      </Frame>
    );
  }

  if (!manager.data) {
    return (
      <Frame>
        <Refusal />
      </Frame>
    );
  }

  const [admin, limits, links] = await Promise.all([
    cachedIsAdmin(),
    getLimits(),
    listLinks(kind ?? undefined),
  ]);

  // The list IS the screen: without it there is nothing to show, nothing to
  // switch and nothing to cap, so a failure here takes the page down with its
  // code and message rather than rendering an empty table that looks like "no
  // links exist".
  if (links.status === "error") {
    return (
      <Frame>
        <DatabaseError table="list_links" error={links.error} />
      </Frame>
    );
  }

  /*
    These two degrade instead of failing, and for different reasons.

    A failed is_admin() hides the admin controls. That is the same direction
    the settings row errs in: hiding a door is better than showing one that
    refuses to open, and update_limits() and set_terms_version() refuse anyway.

    A failed get_limits() loses the ceilings panel and the new-link prefill.
    Everything else on the screen — the list, the switches, the caps — is
    unaffected, so taking the page down over it would be a worse answer than
    saying the panel is unavailable.
  */
  const isAdmin = admin.status === "ok" && admin.data;
  const ceilings = limits.status === "ok" ? limits.data : null;

  const base = kind ? `/admin/links?kind=${kind}` : "/admin/links";
  const open = (key: "new" | "limits") =>
    `${base}${kind ? "&" : "?"}${key}=1`;

  return (
    <Frame
      action={
        <Link
          href={newOpen ? base : open("new")}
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

      <Ceilings
        ceilings={ceilings}
        isAdmin={isAdmin}
        limitsOpen={limitsOpen}
        editHref={open("limits")}
        closeHref={base}
      />

      {limitsOpen && isAdmin && ceilings ? (
        <div className="mt-3 rounded-[20px] bg-surface-1 p-4">
          <h2 className="text-lg font-extrabold">Campus limits</h2>
          <LimitsForm limits={ceilings} />
          <TermsVersionForm current={ceilings.terms_version} />
        </div>
      ) : null}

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
    </Frame>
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

function Frame({
  children,
  action,
}: {
  children: React.ReactNode;
  action?: React.ReactNode;
}) {
  return (
    <div className="mx-auto flex min-h-dvh w-full max-w-[480px] flex-col bg-bg px-5 pb-10">
      <header className="flex h-[72px] items-center gap-3 pt-3">
        <Link
          href="/settings"
          aria-label="Back"
          className="flex size-11 shrink-0 items-center justify-center rounded-full bg-surface-2 text-text transition-colors hover:bg-surface-3"
        >
          <ChevronLeft aria-hidden="true" size={22} strokeWidth={2} />
        </Link>
        <h1 className="min-w-0 flex-1 text-[22px] font-extrabold tracking-[-0.4px]">
          Invite links
        </h1>
        {action}
      </header>

      {children}
    </div>
  );
}

/**
 * Not a manager.
 *
 * Uses the same manager_only copy the RPC refusal maps to, so somebody who
 * navigates here directly and somebody whose action is refused read the same
 * sentence. There is no retry and nothing to act on.
 */
function Refusal() {
  const copy = REFERRAL_ERRORS.manager_only;

  return (
    <div className="mt-6 rounded-[20px] bg-surface-1 p-6">
      <h2 className="text-[22px] font-extrabold leading-[1.15] tracking-[-0.4px]">
        {copy.title}
      </h2>
      <p className="mt-2.5 text-[15px] leading-[1.5] text-muted">{copy.body}</p>

      <Link
        href="/profile"
        className="mt-5 inline-flex h-[var(--h-button)] items-center justify-center rounded-full bg-surface-2 px-5 text-sm font-bold text-text transition-colors hover:bg-surface-3"
      >
        Back to your taste
      </Link>
    </div>
  );
}

/** The ceilings. See the note at the top about the bars the design has. */
function Ceilings({
  ceilings,
  isAdmin,
  limitsOpen,
  editHref,
  closeHref,
}: {
  ceilings: AppLimits | null;
  isAdmin: boolean;
  limitsOpen: boolean;
  editHref: string;
  closeHref: string;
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

      {isAdmin ? (
        <Link
          href={limitsOpen ? closeHref : editHref}
          className="mt-3 inline-block text-[13px] font-bold text-accent-text underline"
        >
          {limitsOpen ? "Close" : "Edit limits"}
        </Link>
      ) : (
        <p className="mt-3 text-xs leading-[1.45] text-muted">
          Changing these is admin-only. You can create campaign links, switch
          any link off and change its places.
        </p>
      )}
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
