import type { Metadata } from "next";
import Link from "next/link";
import { ChevronLeft } from "lucide-react";
import { ApplyForm } from "@/components/artists/apply-form";
import { DatabaseError } from "@/components/database-error";
import { Button } from "@/components/ui/button";
import { getMyApplication, getMyRoles } from "@/lib/artists/applications";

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
/**
 * How long ago, in elapsed time rather than calendar days.
 *
 * Formatted on the server, which is the pattern formatChanged() in
 * /admin/links already follows: one Intl-free string, rendered the same way
 * everywhere, with no client call to disagree with it.
 *
 * Deliberately no "today" or "yesterday". Those are claims about a calendar,
 * and this page has no business deciding whose — somebody who applied at 23:00
 * and looks at 01:00 applied two hours ago and also yesterday, and only one of
 * those two sentences is true in every timezone. Elapsed time is true in all
 * of them.
 *
 * Returns null for a value that will not parse, and the sentence then simply
 * does not carry the phrase.
 */
function appliedAgo(value: string): string | null {
  const parsed = new Date(value);
  if (Number.isNaN(parsed.getTime())) return null;

  const minutes = Math.floor((Date.now() - parsed.getTime()) / 60_000);

  // A clock skew, or a row from the future. Saying nothing beats counting
  // backwards.
  if (minutes < 0) return null;

  if (minutes < 60) return "in the last hour";

  const hours = Math.floor(minutes / 60);
  if (hours < 24) return hours === 1 ? "an hour ago" : `${hours} hours ago`;

  const days = Math.floor(hours / 24);
  if (days < 14) return days === 1 ? "a day ago" : `${days} days ago`;

  const weeks = Math.floor(days / 7);
  return `${weeks} weeks ago`;
}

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
  const ago = pending && app ? appliedAgo(app.createdAt) : null;

  return (
    <main className="mx-auto flex min-h-dvh w-full max-w-[480px] flex-col bg-bg px-5 pb-10">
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
            follow. Five tracks each, up to 10 MB a track.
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
