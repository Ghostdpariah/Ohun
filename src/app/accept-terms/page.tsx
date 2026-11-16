import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { AcceptForm } from "@/components/terms/accept-form";
import { DatabaseError } from "@/components/database-error";
import { getCurrentTermsVersion } from "@/lib/referrals/queries";
import { getProfilePageData } from "@/lib/profile/queries";
import { safeNext } from "@/lib/auth/finish-sign-in";
import { Wordmark } from "@/components/wordmark";

export const metadata: Metadata = {
  title: "Our terms",
};

/**
 * The consent interstitial.
 *
 * Reached only from the terms gate in src/proxy.ts, which sends every other
 * route here while profiles.terms_accepted_at is null or profiles.terms_version
 * differs from current_terms_version(). Two kinds of member arrive:
 *
 *   * an invite-code member, who has no consent record at all, because
 *     redeem_invite() never writes one;
 *   * anybody at all, after an admin calls set_terms_version().
 *
 * Which one it is changes the words, not the form, so the page works it out
 * from terms_accepted_at and hands the answer down.
 *
 * Everything here is re-checked rather than assumed. The proxy already
 * guarantees a session and a profile, and this is the belt: a page that can
 * only be correct because a route guard ran is a page that breaks the day the
 * guard is refactored.
 */
export default async function AcceptTermsPage({
  searchParams,
}: {
  searchParams: Promise<{ next?: string }>;
}) {
  const [{ next }, profile, version] = await Promise.all([
    searchParams,
    getProfilePageData(),
    getCurrentTermsVersion(),
  ]);

  /*
    A failed version read is fatal here, exactly as it is in the proxy. This
    page's whole job is to record consent against the version in force; with no
    version there is nothing honest to show, and rendering the boxes anyway
    would collect a consent we could not file. The proxy normally catches this
    first and rewrites to /unavailable — this is the case where the failure
    starts between its read and this one.
  */
  if (version.status === "error") {
    return <DatabaseError table="current_terms_version" error={version.error} />;
  }

  if (profile.status === "error") {
    return <DatabaseError table={profile.table} error={profile.error} />;
  }

  // A session with no profile row is not a member. Same answer /profile gives.
  if (profile.status === "no-profile") {
    redirect("/signup?error=invite_required");
  }

  const { terms_accepted_at: acceptedAt, terms_version: acceptedVersion } =
    profile.data.profile;

  /*
    Consent is already current. The gate would not have sent them, so they
    navigated here by hand or came back after submitting — either way there is
    nothing to ask, and showing the boxes would invite a second, pointless
    write. accept_terms() is idempotent, so this is tidiness rather than
    safety.
  */
  if (acceptedAt !== null && acceptedVersion === version.data) {
    redirect(safeNext(next));
  }

  return (
    <main className="mx-auto flex min-h-dvh w-full max-w-[480px] flex-col bg-bg px-5 pb-[max(2.5rem,env(safe-area-inset-bottom))] pt-[env(safe-area-inset-top)]">
      <header className="flex h-[72px] items-center pt-3">
        <Wordmark className="text-[26px] tracking-[-0.5px]" />
      </header>

      <AcceptForm
        termsVersion={version.data}
        next={safeNext(next)}
        isNewToTerms={acceptedAt === null}
      />
    </main>
  );
}
