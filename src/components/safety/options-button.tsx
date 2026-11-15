"use client";

type Props = {
  /** Spoken, and the only label: the control is three dots. */
  label: string;
  onClick: () => void;
  /** The artist page draws it as a filled circle; a list row draws it bare. */
  filled?: boolean;
  /** Layout only, such as a negative margin to give a crowded row its width. */
  className?: string;
};

/**
 * The ⋯ that opens an options sheet. 44px square, the touch minimum, and an
 * icon-only button so it needs a label for anybody who cannot see the dots.
 */
export function OptionsButton({
  label,
  onClick,
  filled = false,
  className = "",
}: Props) {
  return (
    <button
      type="button"
      aria-label={label}
      aria-haspopup="dialog"
      onClick={onClick}
      className={[
        "flex size-11 shrink-0 items-center justify-center rounded-full",
        filled
          ? "bg-surface-2 text-text transition-colors hover:bg-surface-3"
          : "text-muted transition-colors hover:text-text",
        className,
      ].join(" ")}
    >
      <svg
        width="22"
        height="22"
        viewBox="0 0 24 24"
        fill="currentColor"
        aria-hidden="true"
      >
        <circle cx="5" cy="12" r="1.8" />
        <circle cx="12" cy="12" r="1.8" />
        <circle cx="19" cy="12" r="1.8" />
      </svg>
    </button>
  );
}
