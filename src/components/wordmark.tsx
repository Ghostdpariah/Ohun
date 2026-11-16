import { cn } from "@/lib/utils";

/**
 * The Ohun wordmark: the gold ring IS the "O", followed by "hun", so it reads
 * Ohun and not "O Ohun". It is the same drawing as the app icon and the link
 * previews (src/lib/og/render.tsx), here made of the app's own tokens.
 *
 * Size it with the font size, nothing else: the ring is in `em`, so
 * `<Wordmark className="text-[26px]" />` scales the whole word. The ring is
 * 0.76 of the font size across (the capital O of Plus Jakarta Sans ExtraBold
 * measures 0.75 tall and 0.78 wide) with a stroke of a fifth of that, and sits
 * on the baseline with the tiny overshoot below it that a round letter has.
 * Colour comes from the surrounding text colour for "hun" and from --accent-fill
 * for the ring, so it follows the theme.
 *
 * The ring is drawn as a BACKGROUND (a radial gradient with a clear middle) and
 * not a border, because --accent-fill is a background colour: in the light theme
 * gold may not be used as a line or as text. A screen reader gets the word "Ohun"
 * once, from the hidden text; the two drawn parts are hidden from it.
 */
export function Wordmark({ className }: { className?: string }) {
  return (
    <span className={cn("whitespace-nowrap font-extrabold", className)}>
      <span
        aria-hidden="true"
        className="mr-[0.03em] inline-block size-[0.76em] align-[-0.01em] bg-[radial-gradient(circle_closest-side,transparent_59%,var(--accent-fill)_61%,var(--accent-fill)_98%,transparent_100%)]"
      />
      <span aria-hidden="true">hun</span>
      <span className="sr-only">Ohun</span>
    </span>
  );
}
