"use client";

import {
  useCallback,
  useEffect,
  useRef,
  useState,
  useSyncExternalStore,
} from "react";
import { Copy, MessageCircle, Share2 } from "lucide-react";

/**
 * The ways a link gets shared, and the clipboard handling they share:
 *
 *   CopyAndWhatsApp  Copy and WhatsApp, for /invite and the studio card
 *   ShareControls    Share (where the device has a share sheet), Copy and
 *                    WhatsApp, for the cards on /admin/links
 *   ShareIconButton  icon-only share on the artist page, with WhatsApp beside it
 *                    on a device that has no share sheet (a laptop)
 *
 * WhatsApp is a plain link to wa.me with the message already in it, so it works
 * on a laptop, where there is no phone share sheet to hand the link to.
 *
 * Both take the URL as a PROP rather than building it. joinUrl() calls
 * siteUrl(), which throws when NEXT_PUBLIC_SITE_URL is unset in production —
 * correct on a server, and a render-time crash in a browser bundle. The page
 * builds the string where that throw is useful and passes it down.
 */

/** How long "Copied" stays on screen. */
const COPIED_MS = 2000;

/** "Copied" for two seconds, then back. Cleared on unmount so a fast navigation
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
    timer.current = setTimeout(() => setCopied(false), COPIED_MS);
  }, []);

  return { copied, flash };
}

/**
 * Whether this device has a share sheet (navigator.share): phones do, most
 * laptops do not. The server and the first client render both answer "yes", so a
 * phone never flashes a control it does not need and nothing mismatches on
 * hydration; a device without one then re-renders with the answer "no".
 */
function useHasShareSheet(): boolean {
  return useSyncExternalStore(
    () => () => {},
    () => typeof navigator !== "undefined" && typeof navigator.share === "function",
    () => true,
  );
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
 * and that sheet is what people expect — and falls back to the clipboard. The
 * fallback says "Copied" in a small label above the button for two seconds, and
 * to a screen reader through the live region.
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
    <div className="relative shrink-0">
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
        className="flex size-12 items-center justify-center rounded-button bg-surface-2 text-text transition-colors hover:bg-surface-3"
      >
        <Share2 aria-hidden="true" size={20} strokeWidth={2} />
      </button>

      {copied ? (
        <span
          aria-hidden="true"
          className="pointer-events-none absolute -top-9 right-0 rounded-full bg-text px-3 py-1 text-xs font-extrabold text-bg"
        >
          Copied
        </span>
      ) : null}

      <span role="status" aria-live="polite" className="sr-only">
        {copied ? "Link copied" : ""}
      </span>
    </div>
  );
}

/**
 * WhatsApp beside the share button on the artist page, ONLY on a device with no
 * share sheet. A phone's sheet already offers WhatsApp, and a fourth 48px button
 * would not fit the row at 390px; a laptop has no sheet at all, which is where
 * this matters.
 */
export function WhatsAppIconButton({
  whatsAppUrl,
  title,
}: {
  whatsAppUrl: string;
  title: string;
}) {
  const hasShareSheet = useHasShareSheet();

  if (hasShareSheet) return null;

  return (
    <a
      href={whatsAppUrl}
      target="_blank"
      rel="noopener noreferrer"
      aria-label={`Share ${title} on WhatsApp`}
      title="Share on WhatsApp"
      className="flex size-12 shrink-0 items-center justify-center rounded-button bg-accent-fill text-on-accent"
    >
      <MessageCircle aria-hidden="true" size={20} strokeWidth={2} />
    </a>
  );
}

/**
 * Share, Copy and WhatsApp for one link, as a row that wraps. Used on every card
 * of /admin/links.
 *
 *   Share     the device's share sheet. Only drawn where there is one: on a
 *             laptop it would be a button that does nothing.
 *   Copy      the FULL https address, never the bare slug, with "Copied" for two
 *             seconds and a live-region announcement.
 *   WhatsApp  wa.me with the message and the link already in it.
 *
 * The three addresses and the message come from the page, which builds them
 * where a missing NEXT_PUBLIC_SITE_URL is a useful error and not a browser crash.
 * `prominent` is for a campaign link, whose whole job is to be shared: taller
 * buttons, WhatsApp filled.
 */
export function ShareControls({
  url,
  whatsAppUrl,
  title,
  text,
  prominent = false,
}: {
  /** The full https address. */
  url: string;
  whatsAppUrl: string;
  /** What the share sheet calls it. */
  title: string;
  /** The message, without the address (the sheet adds it). */
  text: string;
  prominent?: boolean;
}) {
  const { copied, flash } = useCopied();
  const [failed, setFailed] = useState(false);
  const hasShareSheet = useHasShareSheet();

  const size = prominent ? "h-12" : "h-11";
  const base = `flex ${size} min-w-[96px] flex-1 items-center justify-center gap-2 rounded-button px-3 text-sm font-extrabold transition-colors`;

  return (
    <div>
      <div className="flex flex-wrap gap-2">
        {hasShareSheet ? (
          <button
            type="button"
            onClick={async () => {
              try {
                await navigator.share({ title, text, url });
              } catch {
                // The person closing the sheet is not an error.
              }
            }}
            className={`${base} bg-surface-2 text-text hover:bg-surface-3`}
          >
            <Share2 aria-hidden="true" size={18} strokeWidth={2} />
            Share
          </button>
        ) : null}

        <button
          type="button"
          onClick={async () => {
            const ok = await writeToClipboard(url);
            setFailed(!ok);
            if (ok) flash();
          }}
          className={`${base} border-2 border-accent-text text-accent-text hover:bg-surface-2`}
        >
          <Copy aria-hidden="true" size={18} strokeWidth={2} />
          {copied ? "Copied" : "Copy"}
        </button>

        <a
          href={whatsAppUrl}
          target="_blank"
          rel="noopener noreferrer"
          className={`${base} ${
            prominent
              ? "bg-accent-fill text-on-accent"
              : "bg-surface-2 text-text hover:bg-surface-3"
          }`}
        >
          <MessageCircle aria-hidden="true" size={18} strokeWidth={2} />
          WhatsApp
        </a>
      </div>

      {/* A live region, so the confirmation reaches a screen reader too. */}
      <p role="status" aria-live="polite" className="sr-only">
        {copied ? "Link copied" : ""}
      </p>

      {failed ? (
        <p className="mt-2 text-[13px] leading-[1.45] text-muted">
          Your browser would not let us copy. Select the link and copy it by
          hand.
        </p>
      ) : null}
    </div>
  );
}
