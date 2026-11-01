import Link from "next/link";
import { ChevronLeft, ChevronRight } from "lucide-react";
import { ThemeToggle } from "@/components/theme-toggle";
import { DatabaseError } from "@/components/database-error";
import { signOut } from "@/app/settings/actions";
import { getPhotoVisibility } from "@/lib/profile/queries";
import { PHOTO_VISIBILITY_LABELS } from "@/lib/profile/constants";

type Row = { label: string; value?: string; href?: string };

const ABOUT_ROWS: Row[] = [
  { label: "Upload terms" },
  { label: "Privacy policy" },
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
  // The photo-visibility setting lives on the profile screen; this row reports
  // the stored value and takes you there.
  const visibility = await getPhotoVisibility();

  if (visibility.status === "error") {
    return (
      <DatabaseError table={visibility.table} error={visibility.error} />
    );
  }

  const privacyRows: Row[] = [
    {
      label: "Who can see my photo",
      value: PHOTO_VISIBILITY_LABELS[visibility.value],
      href: "/profile",
    },
    // Blocked people is still a stub — it lands in M5.
    { label: "Blocked people" },
  ];

  return (
    <div className="mx-auto flex min-h-dvh w-full max-w-[430px] flex-col bg-bg px-5 pb-10">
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
