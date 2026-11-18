import { BackButton } from "@/components/back-button";
import { DraftBanner } from "@/components/content/draft-banner";
import { Markdown } from "@/components/content/markdown";
import { readContent, type ContentSlug } from "@/lib/content/pages";

/**
 * The shell both legal documents render in. /terms and /privacy differ only in
 * which file they read and what the heading says.
 *
 * Public: both are in PUBLIC_PREFIXES in src/proxy.ts, because somebody has to
 * be able to read what they are agreeing to before they have an account. That
 * is also why nothing on this page touches the database — it renders from a
 * file on disk and nothing else, so it works signed out, with no session and
 * with Supabase unconfigured.
 *
 * The back control is history.back() with a fallback, because these pages are
 * reached from four places: the /signup footer, the consent boxes on
 * /join/[slug], the About rows in Settings, and the terms interstitial. No
 * single "up" destination is right for all four.
 */
export async function ContentPage({
  slug,
  title,
  subtitle,
}: {
  slug: ContentSlug;
  title: string;
  /** One line under the heading: who the document is for. */
  subtitle?: string;
}) {
  const content = await readContent(slug);

  return (
    <main className="mx-auto flex min-h-dvh w-full max-w-[480px] flex-col bg-bg px-5 pb-[max(2.5rem,env(safe-area-inset-bottom))] pt-[env(safe-area-inset-top)]">
      <header className="flex h-[72px] items-center gap-3 pt-3">
        {/*
          /signup rather than /feed: a signed-out reader sent here from a join
          link has no session, and the proxy would bounce them off /feed to
          /signup anyway. A signed-in member who lands on /signup is redirected
          to /feed by that page, so one fallback is correct for both.
        */}
        <BackButton label="Back" fallbackHref="/signup" />
        <h1 className="min-w-0 flex-1 text-[22px] font-extrabold tracking-[-0.4px]">
          {title}
        </h1>
      </header>

      {subtitle ? (
        <p className="text-[13px] leading-[1.4] text-muted">{subtitle}</p>
      ) : null}

      <DraftBanner />

      {content.status === "ok" ? (
        <Markdown blocks={content.blocks} />
      ) : (
        /*
          The file could not be read. This is a deployment fault — almost
          certainly a missing outputFileTracingIncludes entry — and it is said
          plainly rather than rendering an empty document, which would look
          like a legal page with nothing in it.
        */
        <div className="mt-5 rounded-[20px] bg-surface-1 p-4">
          <p className="text-sm font-bold">This page is not available</p>
          <p className="mt-1 text-[13px] leading-[1.5] text-muted">
            We could not load the text. This is a fault on our side. Please ask
            us for it directly before you agree to anything.
          </p>
        </div>
      )}
    </main>
  );
}
