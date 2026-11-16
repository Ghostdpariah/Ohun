"use client";

import type { ReactNode } from "react";
import { logAppEvent } from "@/lib/events/client";
import type { HandlePlatform } from "@/lib/events/constants";

/**
 * A link out to a matched person's WhatsApp or Instagram.
 *
 * It is a plain anchor that opens in a new tab, exactly as before, with one
 * addition: a tap tells log_app_event() that THIS member tapped out to that
 * PLATFORM (0031). The event carries the platform and nothing else. It does not
 * say whose handle it was, which match, or what was typed, and the database has
 * no column that could hold any of it.
 *
 * The report is fire and forget and never touches the click. It does not
 * preventDefault, does not wait, and cannot fail visibly; the link opens in a
 * new tab, so this page stays alive while the request goes out.
 *
 * The href is whatever whatsappUrl() or instagramUrl() built, which is only ever
 * a value that passed the 0027 patterns. This component never builds a URL.
 */
export function HandleLink({
  platform,
  href,
  className,
  ariaLabel,
  children,
}: {
  platform: HandlePlatform;
  href: string;
  className: string;
  ariaLabel?: string;
  children: ReactNode;
}) {
  function report() {
    void logAppEvent({ name: "handle_tapped", platform });
  }

  return (
    <a
      href={href}
      target="_blank"
      rel="noopener noreferrer"
      aria-label={ariaLabel}
      className={className}
      onClick={report}
      // A middle click opens the link in a new tab without a click event, and it
      // is just as much a tap out. A right click only opens a menu and is not.
      onAuxClick={(event) => {
        if (event.button === 1) report();
      }}
    >
      {children}
    </a>
  );
}
