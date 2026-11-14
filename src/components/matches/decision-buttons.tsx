import { Check, X } from "lucide-react";

/**
 * The two buttons under the stack, and the same two on the expanded card.
 *
 * They are equal alternatives to swiping, not a fallback: the design draws them
 * as the primary controls, and a gesture is never the only way to decide. Both
 * are well over the 44 px minimum.
 *
 * A pass is silent and so is nothing else here: the copy says so beside the
 * buttons, once, where the member is about to rely on it.
 */
export function DecisionButtons({
  name,
  onDecide,
  disabled = false,
}: {
  name: string;
  onDecide: (decision: "pass" | "hi") => void;
  disabled?: boolean;
}) {
  return (
    <div className="flex items-center justify-center gap-7">
      <button
        type="button"
        onClick={() => onDecide("pass")}
        disabled={disabled}
        aria-label={`Pass on ${name}`}
        className="flex size-16 items-center justify-center rounded-full border-2 border-border bg-bg text-text transition-colors hover:bg-surface-1 disabled:opacity-50"
      >
        <X aria-hidden="true" size={26} strokeWidth={2.6} />
      </button>
      <button
        type="button"
        onClick={() => onDecide("hi")}
        disabled={disabled}
        aria-label={`Connect with ${name}`}
        className="flex size-[76px] items-center justify-center rounded-full bg-accent-fill text-on-accent transition-opacity hover:opacity-90 disabled:opacity-50"
      >
        <Check aria-hidden="true" size={30} strokeWidth={2.8} />
      </button>
    </div>
  );
}
