import {
  movementLabel,
  type ChartMovement,
} from "@/lib/chart/constants";

/**
 * The little badge at the right of a chart row: an arrow and a number, a dash,
 * or "New". The arrow shapes are the design's; the colours are tokens. Up and
 * New are the accent colour, down and unchanged are muted, as the design draws
 * them. On the gold leader card the badge takes the card's own colour and says
 * "this week", which is the one place the design spells it out.
 *
 * The visible text is only a shape and a number, so the sentence is spoken
 * instead: "Up 2 places since last week".
 *
 * Renders nothing for the first chart, which has no week before to move against.
 */
export function MovementBadge({
  movement,
  onGold = false,
}: {
  movement: ChartMovement;
  onGold?: boolean;
}) {
  const label = movementLabel(movement);
  if (label === null) return null;

  const accent = movement.kind === "up" || movement.kind === "new";
  const colour = onGold
    ? "text-on-accent"
    : accent
      ? "text-accent-text"
      : "text-muted";

  return (
    <span
      role="img"
      aria-label={label}
      className={`flex items-center gap-1 text-[12px] font-extrabold ${colour}`}
    >
      <span aria-hidden="true" className="flex items-center gap-1">
        {movement.kind === "up" ? (
          <>
            <Arrow direction="up" />
            {movement.places}
            {onGold ? " this week" : ""}
          </>
        ) : null}

        {movement.kind === "down" ? (
          <>
            <Arrow direction="down" />
            {movement.places}
            {onGold ? " this week" : ""}
          </>
        ) : null}

        {movement.kind === "same" ? "–" : null}
        {movement.kind === "new" ? "New" : null}
      </span>
    </span>
  );
}

function Arrow({ direction }: { direction: "up" | "down" }) {
  return (
    <svg width="10" height="10" viewBox="0 0 10 10" aria-hidden="true">
      <path
        d={direction === "up" ? "M5 1l4 7H1z" : "M5 9L1 2h8z"}
        fill="currentColor"
      />
    </svg>
  );
}
