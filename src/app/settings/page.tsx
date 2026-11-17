import Link from "next/link";
import { ChevronLeft, ChevronRight } from "lucide-react";
import { ThemeToggle } from "@/components/theme-toggle";
import { signOut } from "@/app/settings/actions";
import { ReportProblemRow } from "@/components/settings/report-problem-row";
import { cachedMyRoles } from "@/lib/artists/applications";

type Row = {
  label: string;
  value?: string;
  href?: string;
  /** A file download, not a page: a plain anchor, so nothing prefetches it. */
  download?: boolean;
  /** The row that cannot be undone, in the danger colour like Sign out. */
  danger?: boolean;
};

// Both were inert placeholders until /terms and /privacy existed.
const ABOUT_ROWS: Row[] = [
  { label: "Terms", href: "/terms" },
  { label: "Privacy policy", href: "/privacy" },
];

function SettingsRow({ label, value, href, download, danger }: Row) {
  const body = (
    <>
      <span className="flex-1">{label}</span>
      {value ? (
        <span className="text-sm font-medium text-muted">{value}</span>
      ) : null}
      <ChevronRight aria-hidden="true" size={18} className="text-muted" />
    </>
  );

  const className = [
    "flex h-14 w-full items-center gap-2 border-b border-border text-left text-[15px] font-bold",
    danger ? "text-danger" : "",
  ].join(" ");

  if (href && download) {
    return (
      <a href={href} download className={className}>
        {body}
      </a>
    );
  }

  // Rows with a destination are links; the rest stay inert placeholders.
  if (href) {
    return (
      <Link href={href} className={className}>
        {body}
      </Link>
    );
  }

  return (
    <button type="button" className={className}>
      {body}
    </button>
  );
}

export default async function SettingsPage() {
  /*
    One call for every role-dependent row on this screen. my_roles() (0024)
    answers is_artist, is_manager, is_admin and the application status in a
    single row, which is why it exists: this page reads all four of them to
    draw up to four rows, and would otherwise have asked four times. It
    replaced cachedIsManager() here, which answered one of them.

    Through the request-scoped cached form, so anything else on the page that
    gates on the same answer costs no second RPC.
  */
  const roles = await cachedMyRoles();

  /*
    A failed role check hides the rows rather than taking the screen down. They
    are navigation shortcuts, and every screen behind them enforces its own
    boundary — the functions raise manager_only and admin_only in Postgres, so
    a hidden row is a missing shortcut and never a missing lock.

    Hiding is also the safe direction. The alternative shows a door that
    refuses to open, or worse, offers "Become an artist" to somebody who
    already is one. The note below says so rather than leaving the gap silent.
  */
  const known = roles.status === "ok";
  const isArtist = known && roles.data.isArtist;
  const isManager = known && roles.data.isManager;
  const applicationStatus = known ? roles.data.applicationStatus : null;

  /*
    An artist gets the upload screen; everybody else gets the way in. The
    status rides along as the row's value, so somebody who has applied can see
    that from here without opening the page.

    A declined application shows no value: the row is an invitation to try
    again, and "Declined" sitting in a settings list is a worse way to hear it
    than the screen that explains it.
  */
  const musicRow: Row = isArtist
    ? { label: "Your artist profile", href: "/upload" }
    : {
        label: "Become an artist",
        value: applicationStatus === "pending" ? "Pending" : undefined,
        href: "/become-artist",
      };

  const privacyRows: Row[] = [
    // No single value to report any more: visibility is per photo (0022), and
    // six settings do not collapse into one word. The row says where they
    // live and takes you there.
    {
      label: "Who can see my photos",
      value: "Per photo",
      href: "/profile",
    },
    { label: "Blocked people", href: "/settings/blocked" },
  ];

  // The two rows that are about the member's own data. Both are members-only (Settings
  // is, and so are the function behind each: export_my_data() and delete_my_account()).
  const dataRows: Row[] = [
    {
      label: "Download my data",
      value: "JSON file",
      href: "/api/me/export",
      download: true,
    },
    { label: "Delete my account", href: "/settings/delete-account", danger: true },
  ];

  return (
    <div className="mx-auto flex min-h-dvh w-full max-w-[480px] flex-col bg-bg px-5 pb-[max(2.5rem,env(safe-area-inset-bottom))] pt-[env(safe-area-inset-top)]">
      <header className="flex h-[72px] items-center gap-3 pt-3">
        <Link
          href="/profile"
          aria-label="Back"
          className="flex size-11 items-center justify-center rounded-full bg-surface-2 text-text transition-colors hover:bg-surface-3"
        >
          <ChevronLeft aria-hidden="true" size={22} strokeWidth={2} />
        </Link>
        <h1 className="text-[22px] font-extrabold tracking-[-0.4px]">
          Settings
        </h1>
      </header>

      <h2 className="mt-4 text-lg font-extrabold">Appearance</h2>
      <div className="mt-3">
        <ThemeToggle />
      </div>
      <p className="mt-2 text-[13px] leading-[1.45] text-muted">
        System follows your phone’s setting, and it is the default until you choose Light or Dark.
      </p>

      <h2 className="mb-1 mt-7 text-lg font-extrabold">Your link</h2>
      <SettingsRow label="Invite friends" href="/invite" />

      {/*
        Hidden entirely when my_roles() failed, rather than guessing which of
        the two rows to draw. Offering "Become an artist" to an artist is the
        one outcome worth avoiding, and it is the outcome a default would pick.
      */}
      {known ? (
        <>
          <h2 className="mb-1 mt-7 text-lg font-extrabold">Your music</h2>
          <SettingsRow {...musicRow} />
        </>
      ) : null}

      {/*
        ONE row, for managers and admins. It opens the hub at /admin, which
        decides what each of them is shown: a manager gets reports, artist
        requests and invite links; an admin gets those and Team, Limits and
        sign-ups, and Reversals. This row used to be four, which put the role
        split in Settings and made every new admin screen a Settings change.

        is_manager() is true for an admin as well (0018), so isManager is "a
        manager or an admin". It is navigation: the hub's layout turns anybody
        else away with a 404, and every function behind it enforces its own role.
      */}
      {isManager ? (
        <>
          <h2 className="mb-1 mt-7 text-lg font-extrabold">Managing</h2>
          <SettingsRow label="Admin" href="/admin" />
        </>
      ) : null}

      {!known ? (
        <p role="alert" className="mt-7 text-[13px] leading-[1.45] text-muted">
          We could not check what your account can do, so some rows are
          missing. Reload to try again.
        </p>
      ) : null}

      <h2 className="mb-1 mt-7 text-lg font-extrabold">Privacy and safety</h2>
      {privacyRows.map((row) => (
        <SettingsRow key={row.label} {...row} />
      ))}

      <h2 className="mb-1 mt-7 text-lg font-extrabold">Your data</h2>
      {dataRows.map((row) => (
        <SettingsRow key={row.label} {...row} />
      ))}

      <h2 className="mb-1 mt-7 text-lg font-extrabold">About</h2>
      {ABOUT_ROWS.map((row) => (
        <SettingsRow key={row.label} {...row} />
      ))}
      {/* Settings is for members only (the proxy), and so is the action behind this. */}
      <ReportProblemRow />

      {/* Sign out clears the Supabase session cookie and returns to /signup. */}
      <form action={signOut}>
        <button
          type="submit"
          className="mt-2 h-14 text-left text-[15px] font-extrabold text-danger"
        >
          Sign out
        </button>
      </form>
    </div>
  );
}
