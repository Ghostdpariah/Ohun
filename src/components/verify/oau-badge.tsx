"use client";

import { useId, useState } from "react";
import { BadgeCheck } from "lucide-react";
import { BADGE_EXPLANATION, BADGE_LABEL } from "@/lib/verification/constants";

/**
 * "OAU verified", and a tap that says exactly what that means.
 *
 * The wording is fixed (docs/DECISIONS.md, CLAUDE.md hard rule 6): the badge claims one
 * thing, that the account's holder read a code sent to an @student.oauife.edu.ng address,
 * and the line that opens says so and says what it does not confirm. It is a button so a
 * phone can reach the line; the visible pill is small, and the 44 px tap target is an
 * invisible extension of it.
 *
 * Gold is a background here, always with the "on accent" colour for its text, as
 * everywhere else in the app. The explanation opens inline, under the badge, so it is
 * never clipped by a card's rounded corners.
 *
 * Drawn only where a function said the person IS verified: my_matches(), match_detail()
 * and my_connections() carry `verified` (0037), as do artist_oau_verified() and
 * my_oau_status(). Nothing here knows or guesses.
 */
export function OauBadge({ className = "" }: { className?: string }) {
  const [open, setOpen] = useState(false);
  const id = useId();

  return (
    <span className={`inline-flex flex-col items-start ${className}`}>
      <button
        type="button"
        aria-expanded={open}
        aria-controls={id}
        onClick={(event) => {
          // Inside a swipeable card or a row link: a tap here is only a tap here.
          event.stopPropagation();
          setOpen((current) => !current);
        }}
        className="relative inline-flex h-6 items-center gap-1 rounded-full bg-accent-fill px-2 text-xs font-extrabold text-on-accent before:absolute before:-inset-2.5 before:content-['']"
      >
        <BadgeCheck aria-hidden="true" size={14} strokeWidth={2.6} />
        {BADGE_LABEL}
      </button>

      {open ? (
        <span
          id={id}
          role="note"
          className="mt-1.5 max-w-[280px] rounded-xl bg-surface-2 px-3 py-2 text-xs font-medium leading-[1.4] text-text"
        >
          {BADGE_EXPLANATION}
        </span>
      ) : null}
    </span>
  );
}
