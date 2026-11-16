"use client";

import { useEffect, useRef, useState } from "react";
import {
  CAPTCHA_FIELD,
  captchaRequired,
  turnstileSiteKey,
} from "@/lib/captcha/constants";

/**
 * The Cloudflare Turnstile check, as a field of the form it sits in.
 *
 * It renders the widget, and a hidden input called captcha_token that holds the
 * token while there is one. The server action reads that field and hands it to
 * Supabase, which is what actually verifies it (src/lib/captcha/constants.ts).
 *
 * ---- what the form has to do ------------------------------------------------
 *
 *   * keep its submit button disabled until onReadyChange(true), so nobody sends
 *     a form with no token and then reads an error for something that was still
 *     loading;
 *   * pass its action state as `resetKey`. A token works ONCE and for 300
 *     seconds, so after every submit, success or not, the widget has to hand out
 *     a new one, and a changed resetKey is what tells it to.
 *
 * ---- the three situations ---------------------------------------------------
 *
 *   * Not required (development with no site key): renders nothing and the form
 *     was never waiting for it.
 *   * Required and no site key (production, misconfigured): fails CLOSED. It says
 *     the check is not set up and the form's button stays off. The server action
 *     refuses without a token as well, so this is the explanation and not the
 *     only lock.
 *   * Required with a site key: the widget, in the app's own light or dark.
 *
 * The script is loaded from Cloudflare, never copied or proxied (Cloudflare
 * asks for that), once per page, on the first form that needs it.
 */

type TurnstileOptions = {
  sitekey: string;
  theme: "light" | "dark" | "auto";
  callback: (token: string) => void;
  "error-callback": () => void;
  "expired-callback": () => void;
};

type TurnstileApi = {
  render: (container: HTMLElement, options: TurnstileOptions) => string;
  reset: (widgetId: string) => void;
  remove: (widgetId: string) => void;
};

declare global {
  interface Window {
    turnstile?: TurnstileApi;
  }
}

const SCRIPT_SRC =
  "https://challenges.cloudflare.com/turnstile/v0/api.js?render=explicit";

let loading: Promise<TurnstileApi> | null = null;

function loadTurnstile(): Promise<TurnstileApi> {
  if (window.turnstile) return Promise.resolve(window.turnstile);

  if (!loading) {
    loading = new Promise<TurnstileApi>((resolve, reject) => {
      const script = document.createElement("script");
      script.src = SCRIPT_SRC;
      script.async = true;
      script.defer = true;

      script.onload = () => {
        if (window.turnstile) resolve(window.turnstile);
        else {
          loading = null;
          reject(new Error("turnstile did not initialise"));
        }
      };

      script.onerror = () => {
        loading = null;
        reject(new Error("turnstile did not load"));
      };

      document.head.appendChild(script);
    });
  }

  return loading;
}

/** The app's own theme, which can differ from the device's. */
function pageTheme(): "light" | "dark" | "auto" {
  const attribute = document.documentElement.getAttribute("data-theme");
  return attribute === "dark" || attribute === "light" ? attribute : "auto";
}

export function CaptchaField({
  resetKey,
  onReadyChange,
}: {
  /** Anything that changes after each submit; the action state is the obvious one. */
  resetKey: unknown;
  onReadyChange: (ready: boolean) => void;
}) {
  const siteKey = turnstileSiteKey();
  const required = captchaRequired();

  const container = useRef<HTMLDivElement | null>(null);
  const widgetId = useRef<string | null>(null);
  const firstReset = useRef(true);

  const [token, setToken] = useState("");
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    if (!siteKey || !container.current) return;

    let cancelled = false;
    let id: string | null = null;

    loadTurnstile()
      .then((turnstile) => {
        if (cancelled || !container.current) return;

        id = turnstile.render(container.current, {
          sitekey: siteKey,
          theme: pageTheme(),
          callback: (value) => {
            setToken(value);
            setFailed(false);
            onReadyChange(true);
          },
          "error-callback": () => {
            setToken("");
            setFailed(true);
            onReadyChange(false);
          },
          "expired-callback": () => {
            setToken("");
            onReadyChange(false);
          },
        });

        widgetId.current = id;
      })
      .catch(() => {
        if (cancelled) return;
        setFailed(true);
        onReadyChange(false);
      });

    return () => {
      cancelled = true;
      if (id && window.turnstile) window.turnstile.remove(id);
      widgetId.current = null;
    };
  }, [siteKey, onReadyChange]);

  // A new token after every submit. The first run is the mount, not a submit.
  useEffect(() => {
    if (firstReset.current) {
      firstReset.current = false;
      return;
    }

    const id = widgetId.current;
    if (!id || !window.turnstile) return;

    setToken("");
    onReadyChange(false);
    window.turnstile.reset(id);
  }, [resetKey, onReadyChange]);

  if (!required) return null;

  if (!siteKey) {
    return (
      <p
        role="alert"
        className="mt-4 rounded-input border border-danger px-4 py-3 text-[13px] leading-[1.45] text-danger"
      >
        Sign-in is unavailable right now: the security check is not set up. This
        is a fault on our side, not yours.
      </p>
    );
  }

  return (
    <div className="mt-4">
      <div ref={container} />
      <input type="hidden" name={CAPTCHA_FIELD} value={token} />

      {failed ? (
        <p role="alert" className="mt-2 text-[13px] leading-[1.45] text-danger">
          The security check did not load. Check your connection and reload the
          page.
        </p>
      ) : null}
    </div>
  );
}
