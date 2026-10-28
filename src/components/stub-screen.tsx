/**
 * Temporary placeholder for a tab whose screen is not built yet. It only
 * exists so the bottom nav has a destination; it is replaced by the real
 * screen in the milestone noted below.
 */
export function StubScreen({
  title,
  milestone,
}: {
  title: string;
  milestone: string;
}) {
  return (
    <div className="px-5 pt-8">
      <h1 className="text-[22px] font-extrabold tracking-[-0.4px]">{title}</h1>
      <p className="mt-2 text-sm text-muted">
        This screen is built in {milestone}.
      </p>
    </div>
  );
}
