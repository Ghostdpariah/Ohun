/**
 * The bones of the loading screens (every route's loading.tsx is built from
 * these).
 *
 * Why they exist: a page here is dynamic (it reads who is signed in and asks
 * the database), so without a loading.tsx a tap on a tab does nothing visible
 * until the whole page is ready. With one, Next shows this the instant the tap
 * lands, and prefetch has something to fetch ahead of the tap: the nav's
 * links download the layout and the skeleton in advance, so the screen changes
 * before the server has answered at all.
 *
 * Rules the bones follow, so a skeleton never lies about the page:
 *   - Same boxes, same heights, same padding as the real screen (the numbers are
 *     copied from the components they stand in for), so the content replacing
 *     them does not jump.
 *   - Only the content area. The (shell) layout draws the nav and the player, so
 *     a skeleton inside it never repeats them.
 *   - No data, no words that depend on data. The few fixed titles ("Matches")
 *     are the screen's own and are drawn as a block anyway, because a title
 *     that is real text would be read aloud twice.
 *   - Semantic tokens only (bg-surface-2), and motion-reduce turns the pulse
 *     off.
 *
 * A server component: nothing here needs the browser.
 */

/** One grey block. Shape comes from the className (size, radius). */
export function Bone({ className = "" }: { className?: string }) {
  return (
    <div
      aria-hidden="true"
      className={`animate-pulse rounded-input bg-surface-2 motion-reduce:animate-none ${className}`}
    />
  );
}

/**
 * Wraps a whole skeleton so a screen reader hears one "Loading" instead of
 * silence (the bones are aria-hidden), and aria-busy says the region is not
 * final.
 */
export function SkeletonRoot({
  children,
  className = "",
}: {
  children: React.ReactNode;
  className?: string;
}) {
  return (
    <div role="status" aria-busy="true" className={className}>
      <span className="sr-only">Loading</span>
      {children}
    </div>
  );
}

/** A circle button, 44px, the minimum touch target. */
export function RoundBone({ className = "" }: { className?: string }) {
  return <Bone className={`size-11 shrink-0 !rounded-full ${className}`} />;
}

/**
 * Track rows as the feed, chart and artist page draw them: 68px each, a 52px
 * cover, two lines of text and a play button.
 */
export function TrackRowsSkeleton({
  count,
  className = "",
}: {
  count: number;
  className?: string;
}) {
  return (
    <ul className={`flex flex-col ${className}`} aria-hidden="true">
      {Array.from({ length: count }, (_, i) => (
        <li key={i} className="flex h-[68px] items-center gap-3 px-2">
          <Bone className="size-[52px] shrink-0 !rounded-[12px]" />
          <div className="flex min-w-0 flex-1 flex-col gap-2">
            <Bone className="h-4 w-3/5 !rounded-md" />
            <Bone className="h-3 w-2/5 !rounded-md" />
          </div>
          <RoundBone />
        </li>
      ))}
    </ul>
  );
}

/**
 * The frame of the screens that live outside the shell (Settings, Blocked,
 * Admin): the same centred 480px column with a back button and a title, as
 * AdminFrame and Settings draw it.
 */
export function FramedSkeleton({
  children,
  titleWidth = "w-36",
}: {
  children: React.ReactNode;
  titleWidth?: string;
}) {
  return (
    <SkeletonRoot className="mx-auto flex min-h-dvh w-full max-w-[480px] flex-col bg-bg px-5 pb-[max(2.5rem,env(safe-area-inset-bottom))] pt-[env(safe-area-inset-top)]">
      <div aria-hidden="true" className="flex h-[72px] items-center gap-3 pt-3">
        <RoundBone />
        <Bone className={`h-6 ${titleWidth} !rounded-md`} />
      </div>
      {children}
    </SkeletonRoot>
  );
}

/** A settings-style row: 56px tall with a hairline under it. */
export function RowBone({ className = "" }: { className?: string }) {
  return (
    <div
      aria-hidden="true"
      className="flex h-14 items-center justify-between border-b border-border"
    >
      <Bone className={`h-4 !rounded-md ${className || "w-2/5"}`} />
      <Bone className="size-5 !rounded-full" />
    </div>
  );
}
