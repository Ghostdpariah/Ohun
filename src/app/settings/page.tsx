import Link from "next/link";
import { ChevronLeft, ChevronRight } from "lucide-react";
import { ThemeToggle } from "@/components/theme-toggle";
import { signOut } from "@/app/settings/actions";

type Row = { label: string; value?: string };

const PRIVACY_ROWS: Row[] = [
  { label: "Who can see my photo", value: "Matches only" },
  { label: "Blocked people" },
];

const ABOUT_ROWS: Row[] = [{ label: "Upload terms" }, { label: "Privacy policy" }];

function SettingsRow({ label, value }: Row) {
  return (
    <button
      type="button"
      className="flex h-14 w-full items-center gap-2 border-b border-border text-left text-[15px] font-bold"
    >
      <span className="flex-1">{label}</span>
      {value ? (
        <span className="text-sm font-medium text-muted">{value}</span>
      ) : null}
      <ChevronRight aria-hidden="true" size={18} className="text-muted" />
    </button>
  );
}

export default function SettingsPage() {
  return (
    <div className="mx-auto flex min-h-dvh w-full max-w-[430px] flex-col bg-bg px-5 pb-10">
      <header className="flex h-[72px] items-center gap-3 pt-3">
        <Link
          href="/feed"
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

      <h2 className="mb-1 mt-7 text-lg font-extrabold">Privacy and safety</h2>
      {PRIVACY_ROWS.map((row) => (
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
