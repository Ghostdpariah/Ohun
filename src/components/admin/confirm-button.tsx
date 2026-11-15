"use client";

import { useEffect, useState } from "react";

type Props = {
  /** The submitter's name and value: what the action reads as the intent. */
  name: string;
  value: string;
  label: string;
  /** What it says once armed: the sentence that names what the second tap does. */
  armedLabel: string;
  disabled?: boolean;
  /** "solid" is the red primary; "quiet" is the outlined one under a photo. */
  variant?: "solid" | "quiet";
};

const ARMED_MS = 4000;

/**
 * A submit button that needs a second tap.
 *
 * Taking a photo or a track down, and suspending somebody, cannot be undone by
 * a manager: only an admin reverses either. The design draws them as one tap,
 * which is one misread card away from an owner being emailed about something
 * that was not theirs. This costs one more tap and says, on the second, exactly
 * what it is about to do.
 *
 * It is a REAL submit button the whole time. The first tap is intercepted and
 * arms it; the second is allowed through, so the form submits with this
 * button's name and value as its submitter, and nothing about it depends on
 * script beyond the arming. It disarms after four seconds or when it loses
 * focus, so a tap made later reads as a first tap again.
 */
export function ConfirmButton({
  name,
  value,
  label,
  armedLabel,
  disabled = false,
  variant = "solid",
}: Props) {
  const [armed, setArmed] = useState(false);

  useEffect(() => {
    if (!armed) return;

    const timer = window.setTimeout(() => setArmed(false), ARMED_MS);

    return () => window.clearTimeout(timer);
  }, [armed]);

  const base =
    variant === "solid"
      ? "h-11 flex-1 rounded-full bg-danger text-sm font-extrabold text-bg"
      : "mt-1.5 h-11 w-full rounded-full border-2 border-border bg-bg px-1 text-[13px] font-extrabold text-danger";

  return (
    <button
      type="submit"
      name={name}
      value={value}
      disabled={disabled}
      onClick={(event) => {
        if (!armed) {
          event.preventDefault();
          setArmed(true);
        }
      }}
      onBlur={() => setArmed(false)}
      className={[
        base,
        "transition-opacity disabled:opacity-60",
        armed ? "ring-2 ring-danger ring-offset-2 ring-offset-surface-1" : "",
      ].join(" ")}
    >
      {armed ? armedLabel : label}
    </button>
  );
}
