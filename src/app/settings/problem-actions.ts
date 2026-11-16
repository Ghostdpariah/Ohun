"use server";

import { headers } from "next/headers";
import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/supabase/user";
import { applicationsNotifyEmail } from "@/lib/env";
import { sendEmail } from "@/lib/email/send";
import { logServerError } from "@/lib/log";
import { selectList } from "@/lib/schema-contract";
import {
  PROBLEM_MAX,
  TRAIL_PATH,
  type ProblemInput,
  type ProblemResult,
} from "@/lib/support/constants";

/**
 * "Report a problem": one email to APPLICATIONS_NOTIFY_EMAIL, and nothing else.
 *
 * No table, no SQL, nothing stored: the message exists in that inbox and in
 * Resend's logs. It never throws. Every way it can fail, a bad shape, a caller
 * who is not a member, no address configured, Resend refusing, comes back as
 * { ok: false } and the sheet says "Couldn't send, try again".
 *
 * ---- who may call it ----------------------------------------------------------
 *
 * Members only, checked here with is_member() (a suspended member is not one) and
 * not by the page: the anon key is public and an action is reachable by id. There
 * is no rate limit. A member can send as many as they like, which costs the inbox
 * and nothing else; docs/POST_BETA.md lists it with the missing report limits.
 *
 * ---- what the email carries -----------------------------------------------------
 *
 * Their message, their display name, the page they came from and the page they
 * were on, the time in Lagos, their browser and device string, and the app version
 * (the git commit baked in at build). NOT their email address, NOT an id and no
 * reply-to: the team writes back through the member's own details only if they
 * decide to look the member up. Everything in it is plain text, so nothing a
 * member types can become markup.
 */

const CONTROL = /[\u0000-\u001F\u007F]/g;

/** One line, no control characters, no longer than `max`: for headers and fields. */
function oneLine(value: string, max: number): string {
  return value.replace(CONTROL, " ").replace(/\s+/g, " ").trim().slice(0, max);
}

function pathOrUnknown(value: string | null): string {
  return value !== null && TRAIL_PATH.test(value) ? value : "(not known)";
}

function lagosTime(now: Date): string {
  return `${new Intl.DateTimeFormat("en-GB", {
    timeZone: "Africa/Lagos",
    dateStyle: "medium",
    timeStyle: "medium",
  }).format(now)} (Lagos)`;
}

export async function sendProblemReport(
  input: ProblemInput,
): Promise<ProblemResult> {
  try {
    const message =
      typeof input?.message === "string" ? input.message.trim() : "";

    if (message.length === 0 || message.length > PROBLEM_MAX) {
      return { ok: false };
    }

    const to = applicationsNotifyEmail();
    if (to === null) return { ok: false };

    const supabase = await createClient();

    const user = await getCurrentUser();

    if (!user) return { ok: false };

    const member = await supabase.rpc("is_member");
    if (member.error || member.data !== true) return { ok: false };

    // Their own row, through the contract's column list. A name derived from an
    // email address is never shown anywhere (display_name_set), including here.
    const profile = await supabase
      .from("profiles")
      .select(selectList("profiles"))
      .eq("id", user.id)
      .maybeSingle();

    const row = profile.data as {
      display_name?: string;
      display_name_set?: boolean;
    } | null;

    const name =
      row?.display_name_set === true && typeof row.display_name === "string"
        ? oneLine(row.display_name, 60)
        : "(name not set)";

    const requestHeaders = await headers();
    const userAgent = oneLine(requestHeaders.get("user-agent") ?? "", 300);

    const version = oneLine(process.env.NEXT_PUBLIC_APP_COMMIT ?? "", 40);

    const text = [
      "A member sent a problem report from Settings.",
      "",
      `Name: ${name}`,
      `Came from: ${pathOrUnknown(input.previousPath ?? null)}`,
      `Sent from: ${pathOrUnknown(input.currentPath ?? null)}`,
      `Time: ${lagosTime(new Date())}`,
      `Device: ${userAgent || "(not known)"}`,
      `App version: ${version || "(not known)"}`,
      "",
      "Message:",
      message,
    ].join("\n");

    const result = await sendEmail(
      to,
      `Ohun problem report from ${name}`,
      text,
    );

    if (!result.ok) {
      logServerError("support:problem", { message: `email ${result.reason}` });
      return { ok: false };
    }

    return { ok: true };
  } catch (error) {
    // Never the message, never the name: only what kind of error it was.
    logServerError("support:problem", {
      message: error instanceof Error ? error.name : "unknown error",
    });
    return { ok: false };
  }
}
