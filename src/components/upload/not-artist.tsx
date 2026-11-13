import Link from "next/link";
import { Music } from "lucide-react";
import { Button } from "@/components/ui/button";
import type { ApplicationStatus } from "@/lib/artists/constants";

/**
 * What a non-artist sees at /upload.
 *
 * This is the busiest dead end in the app: "Upload a track" sits on the feed
 * for every member, so everybody who wants to publish arrives here first. It
 * used to say "ask an admin to add you as an artist", which was true until
 * /become-artist landed and then quietly was not — the screen kept sending
 * people to find a person when there was a form waiting for them.
 *
 * So it is a signpost now rather than a wall, and it says something different
 * depending on where the person already is:
 *
 *   never applied   the way in
 *   pending         you have done this, nothing else to do
 *   declined        the way in again, worded as a second go
 *
 * The pending case is the one that justifies passing a status at all. Telling
 * somebody to apply for a thing they applied for last week is worse than
 * saying nothing.
 *
 * `status` is null when they have never applied AND when the role read failed.
 * Those are different facts, but the honest screen for both is the same one:
 * here is the way in. The link is what matters, and it is always drawn.
 */
export function NotArtistPage({
  status,
}: {
  status: ApplicationStatus | null;
}) {
  const pending = status === "pending";
  const declined = status === "declined";

  return (
    <div className="px-5 pb-10">
      <header className="flex h-16 items-center pt-3">
        <h1 className="text-[26px] font-extrabold tracking-[-0.5px]">
          Upload
        </h1>
      </header>

      <div className="mt-8 flex flex-col items-center text-center">
        <div className="flex size-16 items-center justify-center rounded-full bg-surface-2">
          <Music aria-hidden="true" size={32} className="text-muted" />
        </div>

        <h2 className="mt-5 text-lg font-extrabold">
          {pending ? "We are looking at your application" : "Uploads are for artists"}
        </h2>

        <p className="mt-2 max-w-[300px] text-sm leading-[1.5] text-muted">
          {pending
            ? "You have already applied. You will hear either way, and this screen becomes your studio if you are taken on."
            : declined
              ? "Your last application was not taken on. You can apply again, with a different name if you want to."
              : "Only artists can publish tracks on Ohun. If you make music, tell us what to call you and a manager will have a look."}
        </p>

        <Button asChild size="lg" className="mt-6 w-full max-w-[300px]">
          <Link href="/become-artist">
            {pending
              ? "See your application"
              : declined
                ? "Apply again"
                : "Apply to be an artist"}
          </Link>
        </Button>
      </div>
    </div>
  );
}
