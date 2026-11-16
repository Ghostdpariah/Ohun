import type { Metadata } from "next";
import Link from "next/link";
import { ChevronLeft } from "lucide-react";
import { ApplyForm } from "@/components/artists/apply-form";
import { DatabaseError } from "@/components/database-error";
import { Button } from "@/components/ui/button";
import { getMyApplication, getMyRoles } from "@/lib/artists/applications";
import { timeAgo } from "@/lib/time";

export const metadata: Metadata = {
  title: "Become an artist — Ohun",
};

/**
 * Four states, decided here, only one rendered.
 *
 *   1. already an artist      -> the way to the upload screen
 *   2. an application open    -> what happens next, and no form
 *   3. the last one declined  -> what was asked for, and a form to try again
 *   4. anything else          -> the form
 *
 * State 1 is read from is_artist(), not from an approved application, and the
 * order matters. Somebody made an artist by hand in the SQL editor has no
 * application at all, and is still an artist — the screen has to agree with
 * public.artists rather than with the paperwork.
 *
 * The reverse case, an approved application with no artists row, falls through
 * to the form. That can only happen if the artists row was removed after
 * approval, and then they ARE free to apply again: apply_to_be_artist() sees
 * no artists row and no open application and allows it. Telling them "you are
 * an artist" because a stored status says so would be the one answer that is
 * certainly wrong.
 *
 * Both reads being fatal here is deliberate, and it is the opposite of what
 * /settings does with the same call. This screen is nothing but those two
 * answers; a failed read has no honest version of itself. A settings ROW can
 * sensibly go missing, because the rest of the screen still works.
 */
export default async function BecomeArtistPage() {
  const [roles, application] = await Promise.all([
    getMyRoles(),
    getMyApplication(),
  ]);

  if (roles.status === "error") {
    return <DatabaseError table="my_roles" error={roles.error} />;
  }

  if (application.status === "error") {
    return (
      <DatabaseError
        table="my_artist_application"
        error={application.error}
      />
    );
  }

  const app = application.data;
  const isArtist = roles.data.isArtist;
  const pending = !isArtist && app?.status === "pending";
  const declined = !isArtist && !pending && app?.status === "declined";
  // Only the pending screen says it. A decline does not need "we turned you
  // down three days ago" attached to it.
  const ago = pending && app ? timeAgo(app.createdAt) : null;

  return (
    <main className="mx-auto flex min-h-dvh w-full max-w-[480px] flex-col bg-bg px-5 pb-[max(2.5rem,env(safe-area-inset-bottom))] pt-[env(safe-area-inset-top)]">
      <header className="flex h-[72px] items-center gap-3 pt-3">
        <Link
          href="/settings"
          aria-label="Back"
          className="flex size-11 items-center justify-center rounded-full bg-surface-2 text-text transition-colors hover:bg-surface-3"
        >
          <ChevronLeft aria-hidden="true" size={22} strokeWidth={2} />
        </Link>
        <h1 className="text-[22px] font-extrabold tracking-[-0.4px]">
          {isArtist ? "Your music" : "Become an artist"}
        </h1>
      </header>

      {isArtist ? (
        <section className="mt-4 rounded-[20px] bg-surface-1 p-4">
          <h2 className="text-lg font-extrabold">You are an artist</h2>
          <p className="mt-1.5 text-[13px] leading-[1.5] text-muted">
            You can upload tracks, and you have an artist page people can
            follow. Up to 10 MB a track.
          </p>

          <Button asChild size="lg" className="mt-5 w-full">
            <Link href="/upload">Go to your uploads</Link>
          </Button>
        </section>
      ) : pending ? (
        <section className="mt-4 rounded-[20px] bg-surface-1 p-4">
          <h2 className="text-lg font-extrabold">We are looking at it</h2>
          <p className="mt-1.5 text-[13px] leading-[1.5] text-muted">
            You applied as{" "}
            <span className="font-bold text-text">{app?.artistName}</span>
            {ago ? `, ${ago}` : null}. One of us will go through it and you
            will see the answer here either way.
          </p>
          <p className="mt-3 text-[13px] leading-[1.5] text-muted">
            Nothing else to do for now — you can keep listening in the
            meantime.
          </p>
        </section>
      ) : (
        <section className="mt-4 rounded-[20px] bg-surface-1 p-4">
          {declined ? (
            <>
              <h2 className="text-lg font-extrabold">Not this time</h2>
              <p className="mt-1.5 text-[13px] leading-[1.5] text-muted">
                We did not take{" "}
                <span className="font-bold text-text">{app?.artistName}</span>{" "}
                on. You can try again with a different name, and there is no
                limit on how often.
              </p>
            </>
          ) : (
            <>
              <h2 className="text-lg font-extrabold">Upload your own music</h2>
              <p className="mt-1.5 text-[13px] leading-[1.5] text-muted">
                Artists get an upload screen and a page of their own that
                people can follow. Tell us what to call you and we will have a
                look.
              </p>
            </>
          )}

          <ApplyForm again={declined} />
        </section>
      )}

      {/*
        Said on the screen rather than only in the Terms, because it is the
        thing people actually want to know before they put their own work up,
        and because CLAUDE.md's rule about not claiming verification cuts both
        ways: we check nothing, so we say we check nothing.
      */}
      <p className="mt-4 px-1 text-[13px] leading-[1.5] text-muted">
        We do not check who owns what. If somebody tells us a track is not
        yours, we take it down and ask you about it.
      </p>
    </main>
  );
}
