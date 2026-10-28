export type CoverPalette = "blue" | "coral" | "amber" | "teal" | "violet";
export type CoverShape = "circle" | "triangle" | "arc" | "diamond";

const FILL: Record<CoverPalette, string> = {
  blue: "var(--cover-blue)",
  coral: "var(--cover-coral)",
  amber: "var(--cover-amber)",
  teal: "var(--cover-teal)",
  violet: "var(--cover-violet)",
};

type CoverArtProps = {
  palette: CoverPalette;
  shape: CoverShape;
  size?: number;
  className?: string;
};

/**
 * Placeholder cover art, matching the reference screens: a coloured tile with
 * one simple motif. Real cover images replace this in M3.
 */
export function CoverArt({
  palette,
  shape,
  size = 52,
  className,
}: CoverArtProps) {
  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 52 52"
      aria-hidden="true"
      className={className}
    >
      <rect width="52" height="52" rx="10" fill={FILL[palette]} />
      {shape === "circle" && (
        <circle cx="26" cy="26" r="11" fill="var(--cover-motif)" opacity="0.9" />
      )}
      {shape === "triangle" && (
        <path d="M14 38L26 14l12 24z" fill="var(--on-accent)" />
      )}
      {shape === "arc" && (
        <path
          d="M12 34a14 14 0 0128 0"
          fill="none"
          stroke="var(--on-accent)"
          strokeWidth="5"
          strokeLinecap="round"
        />
      )}
      {shape === "diamond" && (
        <rect
          x="15"
          y="15"
          width="22"
          height="22"
          rx="4"
          transform="rotate(20 26 26)"
          fill="var(--cover-motif)"
          opacity="0.9"
        />
      )}
    </svg>
  );
}
