import type { Metadata } from "next";
import {
  CAMPUS_FULL,
  CAMPUS_SHORT,
  JOIN_DESCRIPTION,
  JOIN_INVITED_TITLE,
  joinArtistTitle,
} from "@/lib/brand";
import { joinPreviewForSlug } from "@/lib/og/join-lookup";
import { redirect } from "next/navigation";
import { headers } from "next/headers";
import { DatabaseError } from "@/components/database-error";
import { InviterCard } from "@/components/join/inviter-card";
import { JoinForm } from "@/components/join/join-form";
import { JoinUnavailable } from "@/components/join/join-unavailable";
import { isRateLimitConfigured, isSupabaseConfigured } from "@/lib/env";
import { clientIp, pseudonymise } from "@/lib/rate-limit";
import { logServerError } from "@/lib/log";
import { selectList } from "@/lib/schema-contract";
import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/supabase/user";
import { getLinkStatus } from "@/lib/referrals/queries";
import { REFERRAL_ERRORS, isReferralErrorKey } from "@/lib/referrals/messages";
import {
  JOIN_LIMITS,
  JOIN_WINDOW_SECONDS,
  SLUG_PATTERN,
  normaliseSlug,
} from "@/lib/referrals/constants";
import { Wordmark } from "@/components/wordmark";

/**
 * The page's own metadata, and the text a shared link shows (the picture comes from
 * opengraph-image.tsx beside this file). Only what an OPEN link already shows anybody:
 * a campaign or member link is "You're invited to Ohun", an artist link is "Join Ohun to
 * hear <artist name>" (public by design), and everything else keeps the plain "Join"
 * with the site's description. A closed, full or unknown link says nothing about which it
 * was (src/lib/og/join-lookup.ts). Nothing here claims anybody is verified.
 */
export async function generateMetadata({
  params,
}: {
  params: Promise<{ slug: string }>;
}): Promise<Metadata> {
  const base: Metadata = {
    title: "Join",
    /* A join link should not end up in a search index. */
    robots: { index: false, follow: false },
  };

  const preview = await joinPreviewForSlug((await params).slug);

  if (preview.kind === "default") return base;

  const title =
    preview.kind === "artist"
      ? joinArtistTitle(preview.name)
      : JOIN_INVITED_TITLE;

  return {
    ...base,
    title: { absolute: title },
    description: JOIN_DESCRIPTION,
    openGraph: {
      type: "website",
      siteName: "Ohun",
      locale: "en_NG",
      title,
      description: JOIN_DESCRIPTION,
    },
    twitter: { card: "summary_large_image", title, description: JOIN_DESCRIPTION },
  };
}

/**
 * /join/[slug] — the page an invite link opens.
 *
 * Reachable without a session: it is listed in PUBLIC_PREFIXES in src/proxy.ts,
 * because the whole point is that somebody who is not a member can open it.
 *
 * Enumeration, and what the miss ceiling is actually for.
 *
 * This page does confirm whether a slug exists: 'invalid' reads differently
 * from 'closed', because a mistyped link and a switched-off one are different
 * problems for the person holding them. The join_miss ceiling does NOT hide
 * that. A hit still renders the join page, so somebody working through
 * candidates can always tell a hit from a throttled miss — the ceiling is not
 * an existence oracle defence and must not be mistaken for one.
 *
 * Existence is not what is being protected, because for two of the three kinds
 * it is not a secret. An artist or campaign slug is readable on purpose and
 * goes on a poster; guessing one is no better than reading it. A member slug
 * is eight characters from a 32-character alphabet — about 1.1e12 — so it is
 * not reachable by guessing at any rate this page would serve.
 *
 * What the ceiling buys is COST. A miss is the cheapest answer to produce and
 * the one a walk through candidates generates most of, and every uncached miss
 * is an RPC that counts the link's joins, the campus headcount and the day's
 * joins. Capping misses per IP per hour bounds that spend. The 30-second cache
 * handles repetition of one slug; this handles volume across many.
 *
 * Note that it bounds rather than prevents: check_rate_limit() counts and
 * tests in a single call with no read-only form, so a request for an uncached
 * slug still costs its RPC before we know it was a miss.
 */
export default async function JoinPage({
  params,
  searchParams,
}: {
  params: Promise<{ slug: string }>;
  searchParams: Promise<{ error?: string }>;
}) {
  const { slug: rawSlug } = await params;
  const { error: errorParam } = await searchParams;

  // Next has already percent-decoded the dynamic segment. Decoding it again
  // throws URIError on an input like /join/%25 — the first decode turns it
  // into a bare "%", which is not a valid escape — and the page 500s instead
  // of rendering "that link does not work". normaliseSlug and SLUG_PATTERN
  // reject whatever arrives.
  const slug = normaliseSlug(rawSlug);

  // A slug that cannot match the column's CHECK constraint is not worth a
  // round trip, a cache entry, or a rate-limit increment.
  if (!SLUG_PATTERN.test(slug)) {
    return <Shell>{<JoinUnavailable errorKey="referral_invalid" />}</Shell>;
  }

  if (!isSupabaseConfigured()) {
    return <Shell>{<JoinUnavailable errorKey="unknown" />}</Shell>;
  }

  const supabase = await createClient();

  // A member who opens a friend's link has nothing to do here.
  const user = await getCurrentUser();

  if (user) {
    const { data: profile, error: profileError } = await supabase
      .from("profiles")
      .select(selectList("profiles"))
      .eq("id", user.id)
      .maybeSingle();

    if (profileError) {
      // A failed lookup is not an absent profile. Rendering the join form for
      // an existing member would be wrong, so surface the fault instead.
      logServerError("join:profiles", profileError);

      return (
        <Shell>
          <DatabaseError
            table="profiles"
            error={{
              code: profileError.code ?? "unknown",
              message: profileError.message ?? "no message",
            }}
          />
        </Shell>
      );
    }

    if (profile) redirect("/feed");

    // Signed in with no profile: the state a magic-link visitor is in when
    // redemption failed. The form below is the right thing to show — it sends
    // a fresh link, and the callback redeems it.
  }

  const status = await getLinkStatus(slug);

  if (status.status === "error") {
    return (
      <Shell>
        <DatabaseError table="referral_link_status" error={status.error} />
      </Shell>
    );
  }

  // Count the miss, and stop answering once this IP is over its allowance.
  if (status.data.status === "invalid" && isRateLimitConfigured()) {
    const requestHeaders = await headers();

    const { data: underLimit, error: limitError } = await supabase.rpc(
      "check_rate_limit",
      {
        p_bucket: JOIN_LIMITS.miss.bucket,
        p_key_hash: pseudonymise(clientIp(requestHeaders)),
        p_limit:
          process.env.NODE_ENV !== "production" ? 1000 : JOIN_LIMITS.miss.limit,
        p_window_seconds: JOIN_WINDOW_SECONDS,
      },
    );

    // A failed limiter must not become an open door, but it must not lock out
    // a legitimate visitor either. Log it and answer normally: the ceiling is
    // a disclosure control, not the membership boundary — every policy from M2
    // on requires is_member(), and none of that depends on this.
    if (limitError) {
      logServerError("join:check_rate_limit", limitError);
    } else if (underLimit === false) {
      return <Shell>{<JoinUnavailable errorKey="rate_limited" />}</Shell>;
    }
  }

  if (status.data.status !== "open") {
    const errorKey =
      status.data.status === "full"
        ? "referral_full"
        : status.data.status === "closed"
          ? "signups_closed"
          : "referral_invalid";

    return <Shell>{<JoinUnavailable errorKey={errorKey} />}</Shell>;
  }

  // An OPEN link always carries a label: "a member" for a member link, the
  // name for an artist or campaign one. The member case must not be rendered
  // as a name, so it is passed through as null and the form's counts line uses
  // the neutral wording.
  const label = status.data.label ?? "a member";
  const isMemberLink = status.data.kind === "member";

  return (
    <Shell>
      <InviterCard label={label} kind={status.data.kind} />

      <h1 className="mt-5 text-[30px] font-extrabold leading-[1.1] tracking-[-0.8px]">
        Join the sound of {CAMPUS_FULL}.
      </h1>
      <p className="mt-2 text-[15px] leading-[1.5] text-muted">
        Hear artists from campus and meet people who share your taste.
      </p>

      {/*
        An error carried in the URL is looked up by key, never rendered as
        text: docs/SECURITY.md forbids showing free text from a URL. An
        unrecognised key renders nothing at all.
      */}
      {isReferralErrorKey(errorParam) ? (
        <div
          role="alert"
          className="mt-5 rounded-input border border-danger px-4 py-3"
        >
          <p className="text-sm font-bold text-danger">
            {REFERRAL_ERRORS[errorParam].title}
          </p>
          <p className="text-[13px] leading-[1.45] text-danger">
            {REFERRAL_ERRORS[errorParam].body}
          </p>
        </div>
      ) : null}

      <JoinForm
        slug={slug}
        termsVersion={status.data.terms_version}
        inviterLabel={isMemberLink ? null : label}
      />
    </Shell>
  );
}

function Shell({ children }: { children: React.ReactNode }) {
  return (
    <main className="mx-auto flex min-h-dvh w-full max-w-[480px] flex-col px-5 pb-[max(2.5rem,env(safe-area-inset-bottom))] pt-[env(safe-area-inset-top)]">
      <header className="flex h-[72px] items-center gap-2 pt-4">
        <Wordmark className="text-[26px] tracking-[-0.5px]" />
        {/* Plain text pill: no official OAU logo or crest. */}
        <span className="rounded-full bg-accent-fill px-2 py-[3px] text-xs font-extrabold text-on-accent">
          {CAMPUS_SHORT}
        </span>
      </header>

      {children}
    </main>
  );
}
