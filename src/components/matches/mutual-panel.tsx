import Link from "next/link";
import { MessageSquare } from "lucide-react";
import { HandleLink } from "@/components/matches/handle-link";
import { OpenerCard } from "@/components/matches/opener-card";
import {
  HANDLES_HREF_FROM_MATCHES,
  instagramUrl,
  whatsappUrl,
} from "@/lib/matches/handles";

type Props = {
  displayName: string;
  /** The card's own music reason, or null. */
  reason: string | null;
  theirPhotoUrl: string | null;
  myPhotoUrl: string | null;
  whatsapp: string | null;
  instagram: string | null;
  /** Whether the viewer has any handle of their own, which changes one line. */
  viewerHasHandles: boolean;
  /** A suggested first line, built on the device (src/lib/matches/opener.ts), or null. */
  opener: string | null;
  onKeepSwiping: () => void;
};

/**
 * Both said hi.
 *
 * It appears only when decide_match() says the pair is mutual, and that is the
 * one moment, outside Connections, a handle is shown. The handles arrive with
 * the answer; nothing here fetches them.
 *
 * The links are built by whatsappUrl() and instagramUrl(), which return null
 * for anything that does not match the 0027 patterns, so a link is only ever
 * made from a value that cannot carry markup or break out of a URL.
 *
 * "Tolu can see your handles now too" is true only if the viewer HAS handles.
 * Saying it to somebody who set none would be a small lie at exactly the moment
 * somebody is deciding whether to trust the screen, so without one it says how
 * to fix that instead.
 */
export function MutualPanel({
  displayName,
  reason,
  theirPhotoUrl,
  myPhotoUrl,
  whatsapp,
  instagram,
  viewerHasHandles,
  opener,
  onKeepSwiping,
}: Props) {
  const whatsappLink = whatsappUrl(whatsapp);
  const instagramLink = instagramUrl(instagram);
  const hasAnyHandle = whatsappLink !== null || instagramLink !== null;

  return (
    <>
      <section
        aria-labelledby="mutual-title"
        className="mt-3.5 rounded-3xl bg-surface-1 px-5 pb-5 pt-7 text-center"
      >
        <div aria-hidden="true" className="flex justify-center">
          <Face name="You" url={myPhotoUrl} />
          <Face name={displayName} url={theirPhotoUrl} overlap />
        </div>

        <h2
          id="mutual-title"
          className="mt-[18px] text-2xl font-extrabold tracking-[-0.3px]"
        >
          You and {displayName} matched
        </h2>

        <p className="mt-2 text-sm leading-[1.45] text-muted">
          {reason ? `${reason}. ` : ""}
          {hasAnyHandle
            ? `Say hello where ${displayName} said to find them.`
            : `${displayName} has not added a handle yet. You will find them in Connections once they do.`}
        </p>

        {opener ? <OpenerCard line={opener} /> : null}

        {whatsappLink ? (
          <HandleLink
            platform="whatsapp"
            href={whatsappLink}
            className="mt-5 flex h-[52px] items-center justify-center gap-2 rounded-full bg-accent-fill text-[15px] font-extrabold text-on-accent"
          >
            <MessageSquare aria-hidden="true" size={20} strokeWidth={2.2} />
            WhatsApp {displayName}
          </HandleLink>
        ) : null}

        {instagramLink ? (
          <HandleLink
            platform="instagram"
            href={instagramLink}
            className="mt-2.5 flex h-[52px] items-center justify-center gap-2 rounded-full bg-surface-2 text-[15px] font-bold text-text"
          >
            @{instagram} on Instagram
          </HandleLink>
        ) : null}

        {viewerHasHandles ? (
          <p className="mt-3.5 text-xs leading-[1.4] text-muted">
            {displayName} can see your handles now too. Find them again any
            time in Connections.
          </p>
        ) : (
          <Link
            href={HANDLES_HREF_FROM_MATCHES}
            className="mt-3.5 inline-flex min-h-11 items-center text-[13px] font-bold text-accent-text underline"
          >
            Add yours so {displayName} can reach you too
          </Link>
        )}
      </section>

      <button
        type="button"
        onClick={onKeepSwiping}
        className="mt-3.5 h-[52px] w-full rounded-full border-2 border-border bg-bg text-[15px] font-bold text-text"
      >
        Keep swiping
      </button>
    </>
  );
}

function Face({
  name,
  url,
  overlap = false,
}: {
  name: string;
  url: string | null;
  overlap?: boolean;
}) {
  return (
    <div
      className={[
        "size-24 overflow-hidden rounded-full border-4 border-surface-1",
        overlap ? "-ml-[22px]" : "",
      ].join(" ")}
    >
      {url ? (
        // eslint-disable-next-line @next/next/no-img-element -- signed, expiring URL
        <img loading="lazy" decoding="async" src={url} alt="" className="size-full object-cover" />
      ) : (
        <div className="flex size-full items-center justify-center bg-accent-fill text-3xl font-extrabold text-on-accent">
          {name.slice(0, 1).toUpperCase()}
        </div>
      )}
    </div>
  );
}
