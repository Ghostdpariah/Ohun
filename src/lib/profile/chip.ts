/**
 * The chip look, in one place.
 *
 * Two screens draw the same chips and must not drift: the taste editor on the
 * normal profile, and the intent step that replaces the profile when somebody
 * has not chosen yet. They differ in behaviour — one writes per tap, the other
 * holds a selection until Continue — and in nothing else.
 *
 * A plain string function with no imports, so either a server or a client
 * component can call it. CLAUDE.md rule 5: shared things live in small shared
 * modules rather than being reached for across the boundary.
 */
export function chipClass(
  selected: boolean,
  /** Greyed out because the pick limit is reached and this one is not in it. */
  disabled = false,
): string {
  return [
    "inline-flex h-[var(--h-chip)] items-center gap-2 whitespace-nowrap rounded-chip px-4",
    "text-sm transition-colors",
    selected
      ? "bg-accent-fill font-extrabold text-on-accent"
      : disabled
        ? "bg-surface-2 font-bold text-muted opacity-50"
        : "bg-surface-2 font-bold text-text hover:bg-surface-3",
  ].join(" ");
}
