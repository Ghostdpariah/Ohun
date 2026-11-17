import type { Metadata } from "next";
import Link from "next/link";
import { ChevronLeft } from "lucide-react";
import { DeleteAccountForm } from "@/components/settings/delete-account-form";
import { cachedMyRoles } from "@/lib/artists/applications";

export const metadata: Metadata = {
  title: "Delete my account",
};

/**
 * Settings > Delete my account.
 *
 * It says what will happen BEFORE it asks, because the asking is a typed word and
 * the consequences are not obvious from one: an artist's page and tracks go, other
 * people lose them from their lists, a connection disappears for the other person,
 * and none of it can be undone. The only dynamic part is whether the member is an
 * artist (one more paragraph) or an admin (one more note), both read from my_roles(),
 * which only decides what to SAY. The deletion is decided by the database.
 *
 * A failed role check says the general things and leaves out the two extra
 * paragraphs; it never blocks the screen, because the database refuses what it must.
 */
export default async function DeleteAccountPage() {
  const roles = await cachedMyRoles();
  const isArtist = roles.status === "ok" && roles.data.isArtist;
  const isAdmin = roles.status === "ok" && roles.data.isAdmin;

  return (
    <div className="mx-auto flex min-h-dvh w-full max-w-[480px] flex-col bg-bg px-5 pb-[max(2.5rem,env(safe-area-inset-bottom))] pt-[env(safe-area-inset-top)]">
      <header className="flex h-[72px] items-center gap-3 pt-3">
        <Link
          href="/settings"
          aria-label="Back to settings"
          className="flex size-11 items-center justify-center rounded-full bg-surface-2 text-text transition-colors hover:bg-surface-3"
        >
          <ChevronLeft aria-hidden="true" size={22} strokeWidth={2} />
        </Link>
        <h1 className="text-[22px] font-extrabold tracking-[-0.4px]">
          Delete my account
        </h1>
      </header>

      <p className="mt-1 text-[15px] font-bold leading-[1.45]">
        This deletes your account for good. It cannot be undone.
      </p>

      <h2 className="mt-6 text-lg font-extrabold">What happens</h2>

      <ul className="mt-2 flex list-disc flex-col gap-2 pl-5 text-[14px] leading-[1.5] text-muted">
        <li>
          Your profile, photos, taste, pinned songs, plays, saves and follows are
          deleted, and so are the choices you made on Matches.
        </li>
        <li>
          Anybody you were connected with stops seeing you in their connections.
        </li>
        <li>
          Reports you filed stay with our team so they can be looked at, without
          your name on them.
        </li>
        <li>
          Your invite links stop working. People who joined through them keep
          their accounts.
        </li>
        {isArtist ? (
          <li>
            <strong className="text-text">Your artist page is deleted</strong>{" "}
            along with every track you uploaded, and the audio and cover files
            themselves. People who saved your tracks or follow you lose them
            from their lists, and your plays and saves are gone.
          </li>
        ) : null}
      </ul>

      <p className="mt-4 text-[14px] leading-[1.5] text-muted">
        Want a copy first?{" "}
        {/* A plain link: it is a file download, not a page. */}
        <a
          href="/api/me/export"
          download
          className="font-bold text-accent-text underline"
        >
          Download my data
        </a>
        .
      </p>

      {isAdmin ? (
        <p className="mt-4 rounded-input border border-border px-3 py-3 text-[13px] leading-[1.45] text-muted">
          You are an admin. If you are the only one, you will be asked to make
          somebody else an admin first, at Settings, Admin, Team.
        </p>
      ) : null}

      <p className="mt-4 text-[13px] leading-[1.45] text-muted">
        If your account is under review, we cannot delete it until that is done.
        Reply to our email, or send a note through Settings, Report a problem,
        and an admin will handle it.
      </p>

      <DeleteAccountForm />
    </div>
  );
}
