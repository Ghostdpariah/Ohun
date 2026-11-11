import { LinkPanel } from "@/components/invite/link-panel";
import { getMyArtistLink } from "@/lib/referrals/queries";
import {
  joinUrl,
  joinUrlForDisplay,
  whatsAppShareUrl,
} from "@/lib/referrals/constants";

const WHATSAPP_MESSAGE =
  "I'm putting my music on Ohun. Join with my link and have a listen:";

/**
 * "Invite your fans" — the artist's own link, on the studio screen.
 *
 * An async Server Component rather than a prop-fed one, so the upload page does
 * not have to know this exists beyond mounting it. Returns null when there is
 * no link to show, which means the card simply does not appear.
 *
 * A failed lookup also renders nothing rather than an error block. This is one
 * card on a screen whose job is uploading tracks, and taking that screen down
 * over a link panel would be the wrong trade — the failure is logged by
 * queries.ts either way. That is deliberately the opposite choice from
 * /invite, where the panel IS the page.
 */
export async function InviteFansCard() {
  const result = await getMyArtistLink();

  if (result.status === "error" || !result.data) return null;

  const link = result.data;

  return (
    <section className="mt-7">
      <h2 className="text-lg font-extrabold">Invite your fans</h2>
      <p className="mt-1 text-[13px] leading-[1.5] text-muted">
        Put this on a poster or in your bio. You’ll see how many people joined
        through it, never who.
      </p>

      <LinkPanel
        link={link}
        displayUrl={joinUrlForDisplay(link.slug)}
        url={joinUrl(link.slug)}
        whatsAppUrl={whatsAppShareUrl(link.slug, WHATSAPP_MESSAGE)}
      />
    </section>
  );
}
