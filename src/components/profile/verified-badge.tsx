/**
 * "OAU verified" mark. The squares and the tick swap colours between themes:
 * navy squares with a gold tick in light, gold squares with a navy tick in
 * dark — which is exactly on-accent and accent-fill exchanging roles.
 */
export function VerifiedBadge() {
  return (
    <svg width="18" height="18" viewBox="0 0 24 24" aria-hidden="true">
      <rect
        x="4.5"
        y="4.5"
        width="15"
        height="15"
        rx="3"
        className="fill-on-accent dark:fill-accent-fill"
      />
      <rect
        x="4.5"
        y="4.5"
        width="15"
        height="15"
        rx="3"
        transform="rotate(45 12 12)"
        className="fill-on-accent dark:fill-accent-fill"
      />
      <path
        d="M8.2 12.4l2.7 2.7 4.9-5.6"
        fill="none"
        strokeWidth="2.4"
        strokeLinecap="round"
        strokeLinejoin="round"
        className="stroke-accent-fill dark:stroke-on-accent"
      />
    </svg>
  );
}
