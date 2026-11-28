import Link from "next/link";
import { AdminFrame } from "@/components/admin/admin-frame";
import { LinkRow } from "@/components/admin/link-row";
import { NewLinkForm } from "@/components/admin/new-link-form";
import {
  LINK_KIND_FILTERS,
  LINK_KIND_PLURALS,
  SHARE_MESSAGE_NEUTRAL,
  SHARE_MESSAGE_PERSONAL,
  joinUrl,
  joinUrlForDisplay,
  whatsAppShareUrl,
  type AdminLinkRow,
  type AppLimits,
  type LinkKind,
} from "@/lib/referrals/constants";
import {
  LINK_SEARCH_MAX,
  filterLinks,
} from "@/lib/referrals/link-search";
import { cn } from "@/lib/utils";

/**
 * What /admin/links draws: the tabs (Campaigns first), the search on Artists and
 * Members, the limits as facts, and the rows. Pure presentation, no data
 * fetching, so every tab and every state can be looked at without a database.
 * The page (src/app/admin/links/page.tsx) decides who may see it and fetches.
 */
export function LinksView({
  kind,
  search,
  newOpen,
  links,
  ceilings,
  isAdmin,
}: {
  kind: LinkKind;
  search: string;
  newOpen: boolean;
  links: AdminLinkRow[];
  ceilings: AppLimits | null;
  isAdmin: boolean;
}) {
  const base = tabHref("campaign");
  const newHref = `${base}?new=1`;

  const shown = filterLinks(links, search);
  const capped = links.length >= 200;

  return (
    <AdminFrame
      title="Invite links"
      action={
        kind === "campaign" ? (
          <Link
            href={newOpen ? base : newHref}
            className="flex h-11 shrink-0 items-center rounded-full bg-accent-fill px-4 text-sm font-extrabold text-on-accent"
          >
            {newOpen ? "Close" : "New link"}
          </Link>
        ) : undefined
      }
    >
      {newOpen ? (
        <NewLinkForm
          defaultCap={ceilings?.campaign_default_max_joins ?? null}
        />
      ) : null}

      <Ceilings ceilings={ceilings} isAdmin={isAdmin} />

      <nav aria-label="Kind of link" className="mt-3 flex gap-2 overflow-x-auto">
        {LINK_KIND_FILTERS.map((value) => (
          <Chip key={value} href={tabHref(value)} active={kind === value}>
            {LINK_KIND_PLURALS[value]}
          </Chip>
        ))}
      </nav>

      {kind !== "campaign" ? (
        <>
          <form
            action="/admin/links"
            method="get"
            role="search"
            className="mt-3 flex gap-2"
          >
            <input type="hidden" name="kind" value={kind} />
            <label htmlFor="link-search" className="sr-only">
              {kind === "artist"
                ? "Search artist links by slug or name"
                : "Search member links by slug"}
            </label>
            <input
              id="link-search"
              name="q"
              type="search"
              defaultValue={search}
              maxLength={LINK_SEARCH_MAX}
              autoComplete="off"
              spellCheck={false}
              placeholder={
                kind === "artist" ? "Search by slug or name" : "Search by slug"
              }
              className="h-11 min-w-0 flex-1 rounded-input border-2 border-border bg-surface-1 px-3 text-base font-bold text-text outline-none transition-colors placeholder:font-medium placeholder:text-muted focus-visible:border-accent-text"
            />
            <button
              type="submit"
              className="h-11 shrink-0 rounded-button bg-surface-2 px-5 text-sm font-extrabold text-text transition-colors hover:bg-surface-3"
            >
              Search
            </button>
          </form>

          {search ? (
            <p className="mt-2 text-[13px] text-muted">
              {shown.length} of {links.length}
              {" · "}
              <Link
                href={tabHref(kind)}
                className="font-bold text-accent-text underline"
              >
                Clear
              </Link>
            </p>
          ) : null}
        </>
      ) : null}

      {shown.length === 0 ? (
        search ? (
          <NoMatch search={search} />
        ) : (
          <Empty kind={kind} />
        )
      ) : (
        shown.map((link) => (
          <LinkRow
            key={link.id}
            link={link}
            displayUrl={displayUrlFor(link)}
            changedOn={formatChanged(link.updated_at)}
            shareUrl={joinUrl(link.slug)}
            whatsAppUrl={whatsAppShareUrl(link.slug, shareMessageFor(link))}
            shareText={shareMessageFor(link)}
            signupsPaused={ceilings ? !ceilings.signups_open : false}
          />
        ))
      )}

      <p className="mt-3 text-xs leading-[1.5] text-muted">
        Sorted by active joins, newest first among equals. You see counts only,
        never who joined.
        {capped
          ? " The list stops at 200, so a link outside the 200 most active will not show here or in a search."
          : null}
      </p>
    </AdminFrame>
  );
}

/**
 * What a shared link says. A campaign link has no person behind it, so it is
 * neutral; a member's or an artist's link is a person's, so it reads as an
 * invitation from whoever is sharing it. The address is built from
 * NEXT_PUBLIC_SITE_URL and never the request host (joinUrl).
 */
function shareMessageFor(link: AdminLinkRow): string {
  return link.kind === "campaign"
    ? SHARE_MESSAGE_NEUTRAL
    : SHARE_MESSAGE_PERSONAL;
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
        "flex h-[var(--h-chip)] shrink-0 items-center whitespace-nowrap rounded-chip px-3 min-[360px]:px-4 text-sm transition-colors",
        active
          ? "bg-accent-fill font-extrabold text-on-accent"
          : "bg-surface-2 font-bold text-text hover:bg-surface-3",
      )}
    >
      {children}
    </Link>
  );
}

/** The address of a tab: campaigns are the page itself, the others say so. */
function tabHref(kind: LinkKind): string {
  return kind === "campaign" ? "/admin/links" : `/admin/links?kind=${kind}`;
}

/** Nothing matched. The term is a JSX text child, so it is escaped like any text. */
function NoMatch({ search }: { search: string }) {
  return (
    <div className="mt-3 rounded-[20px] bg-surface-1 p-4">
      <p className="break-words text-sm font-bold">
        Nothing matches &ldquo;{search}&rdquo;
      </p>
      <p className="mt-1 text-[13px] leading-[1.45] text-muted">
        Check the spelling, or clear the search to see the whole list.
      </p>
    </div>
  );
}

function Empty({ kind }: { kind: LinkKind }) {
  return (
    <div className="mt-3 rounded-[20px] bg-surface-1 p-4">
      <p className="text-sm font-bold">
        {`No ${LINK_KIND_PLURALS[kind].toLowerCase()} yet`}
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
