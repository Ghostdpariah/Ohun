"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { Copy, Share2 } from "lucide-react";

/**
 * The two ways a link gets shared, and the clipboard handling they share.
 *
 * Both take the URL as a PROP rather than building it. joinUrl() calls
 * siteUrl(), which throws when NEXT_PUBLIC_SITE_URL is unset in production —
 * correct on a server, and a render-time crash in a browser bundle. The page
 * builds the string where that throw is useful and passes it down.
 */

/** "Copied" for a moment, then back. Cleared on unmount so a fast navigation
 *  does not set state on a gone component. */
function useCopied() {
  const [copied, setCopied] = useState(false);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => {
    return () => {
      if (timer.current) clearTimeout(timer.current);
    };
  }, []);

  const flash = useCallback(() => {
    setCopied(true);
    if (timer.current) clearTimeout(timer.current);
    timer.current = setTimeout(() => setCopied(false), 1800);
  }, []);

  return { copied, flash };
}

async function writeToClipboard(text: string): Promise<boolean> {
  // navigator.clipboard needs a secure context, so it is absent on plain http
  // beyond localhost. Returning false lets the caller say so rather than
  // appearing to succeed.
  if (!navigator.clipboard?.writeText) return false;

  try {
    await navigator.clipboard.writeText(text);
    return true;
  } catch {
    return false;
  }
}

/** Copy and WhatsApp, side by side. Used by /invite and the studio card. */
export function CopyAndWhatsApp({
  url,
  whatsAppUrl,
}: {
  url: string;
  whatsAppUrl: string;
}) {
  const { copied, flash } = useCopied();
  const [failed, setFailed] = useState(false);

  return (
    <div>
      <div className="mt-3.5 flex gap-2.5">
        <button
          type="button"
          onClick={async () => {
            const ok = await writeToClipboard(url);
            setFailed(!ok);
            if (ok) flash();
          }}
          className="flex h-12 flex-1 items-center justify-center gap-2 rounded-button border-2 border-accent-text text-sm font-extrabold text-accent-text transition-colors hover:bg-surface-2"
        >
          <Copy aria-hidden="true" size={20} strokeWidth={2} />
          {copied ? "Copied" : "Copy link"}
        </button>

        <a
          href={whatsAppUrl}
          target="_blank"
          rel="noopener noreferrer"
          className="flex h-12 flex-1 items-center justify-center gap-2 rounded-button bg-accent-fill text-sm font-extrabold text-on-accent"
        >
          <Share2 aria-hidden="true" size={20} strokeWidth={2} />
          WhatsApp
        </a>
      </div>

      {/* A live region, so the confirmation reaches a screen reader too. */}
      <p role="status" aria-live="polite" className="sr-only">
        {copied ? "Link copied" : ""}
      </p>

      {failed ? (
        <p className="mt-2 text-[13px] leading-[1.45] text-muted">
          Your browser would not let us copy. Select the link above and copy it
          by hand.
        </p>
      ) : null}
    </div>
  );
}

/**
 * Icon-only share, for the artist page.
 *
 * Icon-only because Play and Follow already take that row: three labelled
 * buttons at 390px would each be under the 44px minimum. This is 48px square.
 *
 * Uses the native share sheet when there is one — this is a phone-first app
 * and that sheet is what people expect — and falls back to the clipboard.
 */
export function ShareIconButton({
  url,
  title,
}: {
  url: string;
  title: string;
}) {
  const { copied, flash } = useCopied();

  return (
    <button
      type="button"
      aria-label={copied ? "Link copied" : `Share ${title}`}
      onClick={async () => {
        if (navigator.share) {
          try {
            await navigator.share({ title, url });
            return;
          } catch {
            // Includes the person dismissing the sheet, which is not a
            // failure worth reporting — fall through to the clipboard.
          }
        }

        if (await writeToClipboard(url)) flash();
      }}
      className="flex size-12 shrink-0 items-center justify-center rounded-button bg-surface-2 text-text transition-colors hover:bg-surface-3"
    >
      <Share2 aria-hidden="true" size={20} strokeWidth={2} />
      <span role="status" aria-live="polite" className="sr-only">
        {copied ? "Link copied" : ""}
      </span>
    </button>
  );
}
