import Link from "next/link";
import { ChevronLeft, ChevronRight } from "lucide-react";
import { ThemeToggle } from "@/components/theme-toggle";
import { signOut } from "@/app/settings/actions";
import { cachedIsManager } from "@/lib/referrals/queries";

type Row = { label: string; value?: string; href?: string };

// Both were inert placeholders until /terms and /privacy existed.
const ABOUT_ROWS: Row[] = [
  { label: "Terms", href: "/terms" },
  { label: "Privacy policy", href: "/privacy" },
];

function SettingsRow({ label, value, href }: Row) {
  const body = (
    <>
      <span className="flex-1">{label}</span>
      {value ? (
        <span className="text-sm font-medium text-muted">{value}</span>
      ) : null}
      <ChevronRight aria-hidden="true" size={18} className="text-muted" />
    </>
  );

  const className =
    "flex h-14 w-full items-center gap-2 border-b border-border text-left text-[15px] font-bold";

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
  // is_manager() goes through the request-scoped cached form, so if anything
  // else on this page ever gates on the same check it costs one RPC, not two.
  const manager = await cachedIsManager();

  // A failed role check hides the row rather than taking the screen down. It
  // is a navigation shortcut, and /admin/links enforces the real boundary
  // itself — every function behind it raises manager_only. Erring towards
  // hiding is also the safe direction: the alternative shows a door that
  // refuses to open.
  const isManager = manager.status === "ok" && manager.data;

  const privacyRows: Row[] = [
    // No single value to report any more: visibility is per photo (0022), and
    // six settings do not collapse into one word. The row says where they
    // live and takes you there.
    {
      label: "Who can see my photos",
      value: "Per photo",
      href: "/profile",
    },
    // Blocked people is still a stub — it lands in M5.
    { label: "Blocked people" },
  ];

  return (
    <div className="mx-auto flex min-h-dvh w-full max-w-[480px] flex-col bg-bg px-5 pb-10">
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
        Light is the default. System follows your phone’s setting.
      </p>

      <h2 className="mb-1 mt-7 text-lg font-extrabold">Your link</h2>
      <SettingsRow label="Invite friends" href="/invite" />
      {isManager ? (
        <SettingsRow label="Manage invite links" href="/admin/links" />
      ) : null}

      <h2 className="mb-1 mt-7 text-lg font-extrabold">Privacy and safety</h2>
      {privacyRows.map((row) => (
        <SettingsRow key={row.label} {...row} />
      ))}

      <h2 className="mb-1 mt-7 text-lg font-extrabold">About</h2>
      {ABOUT_ROWS.map((row) => (
        <SettingsRow key={row.label} {...row} />
      ))}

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
