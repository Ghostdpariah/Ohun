"use client";

import { useEffect } from "react";
import { usePathname } from "next/navigation";
import { TRAIL_LAST_KEY, TRAIL_PREVIOUS_KEY } from "@/lib/support/constants";

/**
 * Remembers the page the member was on BEFORE the current one, so "Report a
 * problem" can say where they came from. Renders nothing.
 *
 * It keeps two paths in sessionStorage (this tab only, gone when it closes):
 * the one just left and the one now. usePathname() has no query string, so only
 * the path is ever kept. A reload of the same page keeps the previous one rather
 * than overwriting it with itself. Storage can be unavailable (private windows),
 * in which case the report simply says the page is not known.
 */
export function PageTrail() {
  const pathname = usePathname();

  useEffect(() => {
    try {
      const last = window.sessionStorage.getItem(TRAIL_LAST_KEY);

      if (last && last !== pathname) {
        window.sessionStorage.setItem(TRAIL_PREVIOUS_KEY, last);
      }

      window.sessionStorage.setItem(TRAIL_LAST_KEY, pathname);
    } catch {
      // Not available: the report will say the page is not known.
    }
  }, [pathname]);

  return null;
}
