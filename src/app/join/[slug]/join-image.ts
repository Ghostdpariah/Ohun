import "server-only";

import { headers } from "next/headers";
import { joinPreview } from "@/lib/og/join-preview";
import { overMissLimit, recordMiss } from "@/lib/og/miss-limit";
import { renderJoinImage } from "@/lib/og/render";
import { clientIp } from "@/lib/rate-limit";
import { SLUG_PATTERN, normaliseSlug } from "@/lib/referrals/constants";
import { getLinkStatus } from "@/lib/referrals/queries";

/**
 * The /join/[slug] link preview, for both the Open Graph and the X image.
 *
 * It uses ONLY what referral_link_status() already returns to anybody, through
 * the same read the join page makes (and its 30-second cache): the label of an
 * open campaign or artist link, which the function itself never makes a member's
 * name. A closed, full or unknown link, a malformed slug, a database error and an
 * address that has used up its misses all get the site's own picture, so the
 * preview never says which of them it was.
 *
 * NO DATABASE WRITES. referral_link_status() is a read (STABLE). The join page
 * counts misses with check_rate_limit(), which writes; this route must not, so it
 * keeps its own count in memory (src/lib/og/miss-limit.ts) to stop the preview
 * being a way round that cap.
 */
export async function joinImage(rawSlug: string) {
  const slug = normaliseSlug(rawSlug);

  // A slug that cannot exist is not worth a read, or a miss.
  if (!SLUG_PATTERN.test(slug)) return renderJoinImage({ kind: "default" });

  const ip = clientIp(await headers());

  if (overMissLimit(ip)) return renderJoinImage({ kind: "default" });

  const result = await getLinkStatus(slug);
  const preview = joinPreview(result.status === "ok" ? result.data : null);

  // A miss is anything that is not an open link, errors included: they cost the
  // same to produce and are what a walk through candidates generates.
  if (preview.kind === "default") recordMiss(ip);

  return renderJoinImage(preview);
}
