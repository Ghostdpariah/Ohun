import "server-only";

import type { createClient } from "@/lib/supabase/server";
import { applicationsNotifyEmail, notifyRecipientsKey } from "@/lib/env";
import { logServerError } from "@/lib/log";
import { sendEmail } from "@/lib/email/send";

/**
 * Who is told when an artist application or a new report arrives.
 *
 * Every manager and admin who has not been switched off at /admin/team, read through
 * notification_recipients() (0035). That function answers only to a server-held key
 * (NOTIFY_RECIPIENTS_KEY), because the caller here is the APPLICANT or the REPORTER,
 * an ordinary member, and the addresses are the one thing an ordinary member must
 * never be able to read: without the key, anybody holding the public anon key could
 * call the same function and list every manager's email.
 *
 * The fallback is APPLICATIONS_NOTIFY_EMAIL, used when
 *   * the key is not configured (a development machine, or before the setup), or
 *   * the call fails (the migration is not applied, the key does not match the stored
 *     hash, the database is slow), or
 *   * nobody is switched on,
 * so an arrival is never silently unannounced. `source` says which of those happened,
 * for the Team page's status line; the arrival emails themselves do not care.
 *
 * Nothing here throws, and nothing here logs an address. A failed call logs the
 * database's own error, which names the refusal and never the arguments.
 *
 * The owner emails (takedown, suspension, reversal) do NOT come through here: they go
 * to the owner, and only their reply-to is APPLICATIONS_NOTIFY_EMAIL.
 */

type ServerClient = Awaited<ReturnType<typeof createClient>>;

export type NoticeRecipients = {
  to: string[];
  /**
   * team      at least one person is switched on and the call worked
   * fallback  the fallback address, for the reason in `why`
   * none      nobody is switched on and no fallback address is set
   */
  source: "team" | "fallback" | "none";
  why: "ok" | "key_missing" | "call_failed" | "nobody_on";
};

export async function noticeRecipients(
  supabase: ServerClient,
): Promise<NoticeRecipients> {
  const key = notifyRecipientsKey();
  const fallback = applicationsNotifyEmail();

  const useFallback = (why: NoticeRecipients["why"]): NoticeRecipients =>
    fallback
      ? { to: [fallback], source: "fallback", why }
      : { to: [], source: "none", why };

  if (!key) return useFallback("key_missing");

  try {
    const { data, error } = await supabase.rpc("notification_recipients", {
      p_key: key,
    });

    if (error) {
      logServerError("notify:recipients", error);
      return useFallback("call_failed");
    }

    const team = ((data ?? []) as Array<{ email?: unknown }>)
      .map((row) => row.email)
      .filter((email): email is string => typeof email === "string" && email !== "");

    if (team.length === 0) return useFallback("nobody_on");

    return { to: [...new Set(team)], source: "team", why: "ok" };
  } catch {
    logServerError("notify:recipients", {
      code: "unreachable",
      message: "could not read the recipients",
    });
    return useFallback("call_failed");
  }
}

/**
 * One email per person, never one email with everybody on it: the recipients are
 * colleagues, not each other's business, and a shared To line would hand every address
 * to every manager. sendEmail() never throws, so neither does this.
 */
export async function sendNotice(
  to: string[],
  subject: string,
  text: string,
): Promise<void> {
  await Promise.all(to.map((address) => sendEmail(address, subject, text)));
}
