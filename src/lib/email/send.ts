import "server-only";

import { emailEnv } from "@/lib/env";
import { logServerError } from "@/lib/log";

/**
 * One transactional email, through Resend's HTTP API.
 *
 * No SDK and no npm package: this is one POST with a JSON body, and a
 * dependency that wraps fetch is a dependency to keep up to date for nothing.
 * The magic links do NOT come through here — Supabase sends those through its
 * own SMTP configuration, which the app never sees.
 *
 * ---- this function never throws -----------------------------------------
 *
 * Every caller sends mail AFTER writing something that cannot be taken back.
 * A thrown error would turn "decided, and the email bounced" into "the whole
 * action failed", which is a lie about the part that matters. So every outcome
 * is a returned value, including an unset API key.
 *
 * ---- what reaches the log -----------------------------------------------
 *
 * The status code, and nothing else. Not the recipient, not the subject, not
 * Resend's response body — their error text sometimes echoes the address back,
 * and docs/SECURITY.md's rule is that emails never reach a log. The rule was
 * written for the rate limiter and it applies in exactly the same way here.
 */

const ENDPOINT = "https://api.resend.com/emails";

/** Long enough for a slow API, short enough that a manager is not left waiting. */
const TIMEOUT_MS = 8000;

export type SendResult =
  | { ok: true }
  | { ok: false; reason: "not_configured" | "refused" | "unreachable" };

/**
 * `replyTo` is where a reply goes. The notices a manager's action sends (a
 * takedown, a suspension, a reversal) set it to APPLICATIONS_NOTIFY_EMAIL, so an
 * owner who writes back reaches a person: the suspended screen says "reply to
 * the email", and a reply to a no-reply sender would go nowhere. Null or absent
 * means no header, which is what the application emails have always done.
 */
export async function sendEmail(
  to: string,
  subject: string,
  text: string,
  replyTo: string | null = null,
): Promise<SendResult> {
  const env = emailEnv();

  if (!env) {
    // Not an error worth a stack trace: a development machine with no key set
    // is the normal case, and the caller says so in its own words.
    return { ok: false, reason: "not_configured" };
  }

  try {
    const response = await fetch(ENDPOINT, {
      method: "POST",
      headers: {
        Authorization: `Bearer ${env.apiKey}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        from: env.from,
        to: [to],
        subject,
        text,
        ...(replyTo ? { reply_to: replyTo } : {}),
      }),
      signal: AbortSignal.timeout(TIMEOUT_MS),
      // Nothing about a POST to a third party should be cached or retried by
      // the framework on our behalf.
      cache: "no-store",
    });

    if (!response.ok) {
      logServerError("email:send", {
        code: String(response.status),
        message: "resend refused the message",
      });
      return { ok: false, reason: "refused" };
    }

    return { ok: true };
  } catch {
    // A timeout, a DNS failure, a dropped connection. The message is
    // deliberately generic: the thrown value can carry the request, and the
    // request carries the address.
    logServerError("email:send", {
      code: "unreachable",
      message: "could not reach the mail API",
    });
    return { ok: false, reason: "unreachable" };
  }
}
