"use server";

import { after } from "next/server";
import { noticeRecipients, sendNotice } from "@/lib/email/recipients";
import { reportNoticeEmail } from "@/lib/email/templates";
import { siteUrl } from "@/lib/env";
import { logServerError } from "@/lib/log";
import { UUID_PATTERN } from "@/lib/referrals/constants";
import {
  PERSON_REASON_KEYS,
  REPORTS_PATH,
  REPORT_DETAILS_MAX,
  TRACK_REASON_KEYS,
  isReportSource,
  reasonLabel,
  type ReportInput,
  type ReportSubmitResult,
} from "@/lib/reports/constants";
import { reportAllowance } from "@/lib/reports/limit";
import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/supabase/user";

/**
 * Files a report, with the member's own session, and tells us it arrived.
 *
 * ---- why this is a server action and block is not -------------------------
 *
 * block_member() is called straight from the browser: the answer is small and a
 * tap on it should not queue behind anything. A report has a second job that
 * cannot live in the browser, which is the email to the team (every manager and
 * admin who is switched on, else APPLICATIONS_NOTIFY_EMAIL: src/lib/email/
 * recipients.ts). A server action that sent that email on request from a client
 * would be a way for anybody to mail the team, so the email is sent HERE, after
 * this action has filed the report itself, and only on success.
 *
 * ---- what it checks, and what it leaves to the database -------------------
 *
 * Shape, and nothing about who may report what. The source and the reason are
 * checked against closed sets so junk never reaches Postgres, and the ids are
 * checked for shape. file_report() (0030) is the authority: it refuses a
 * stranger's offer, a track that is not live, a person who is blocked or
 * suspended, oneself, and every value outside its lists, and it does so again
 * for everything checked here.
 *
 * ---- the email -------------------------------------------------------------
 *
 * Sent with after(), once the response has gone: a slow mail API must not hold a
 * sheet open on somebody's phone, and the report is already written whatever the
 * email does. It names the kind and the reason and links the queue. It never
 * says who reported and never repeats what they wrote. The recipients are read
 * BEFORE after() runs, in this request, while the member's session is in hand (one
 * extra call, and it never throws or delays the answer past that); the sending is
 * what waits for after(). A repeat report of the
 * same item by the same member returns the first report (0030), and this cannot
 * tell the difference, so it sends again.
 *
 * ---- the limit (0038) -----------------------------------------------------
 *
 * Ten reports an hour per member, counted BEFORE file_report() (src/lib/reports/
 * limit.ts). Every report emails up to 50 managers, so unlimited reports could use
 * up the day's email quota and block sign-in emails; a repeat of the same item
 * counts too, which is what bounds the repeat email above. Over the limit, nothing is
 * filed and nothing is sent, and the sheet says so. If the counter cannot answer the
 * report is filed anyway: a report must never be lost to a broken limiter.
 *
 * "use server": this file may export only async functions. Every closed set and
 * type it uses is in @/lib/reports/constants.
 */

type RpcError = { code?: string | null; message?: string | null };

function toResult(error: RpcError): ReportSubmitResult {
  const code = error.code ?? "";
  const message = error.message ?? "";

  if (code === "P0053" || message === "report_target_not_found") {
    return { status: "gone" };
  }

  if (code === "P0055" || message === "report_details_required") {
    return { status: "invalid", field: "details" };
  }

  if (code === "22023") {
    return {
      status: "invalid",
      field: message === "report_details_too_long" ? "details" : "reason",
    };
  }

  if (code === "P0031" || message === "not_a_member") {
    return { status: "signed_out" };
  }

  return { status: "error" };
}

export async function submitReport(
  input: ReportInput,
): Promise<ReportSubmitResult> {
  if (
    !input ||
    !isReportSource(input.source) ||
    typeof input.ref !== "string" ||
    !UUID_PATTERN.test(input.ref) ||
    typeof input.reason !== "string" ||
    typeof input.details !== "string"
  ) {
    return { status: "error" };
  }

  const kind = input.source === "track" ? "track" : "person";
  const reasons = kind === "track" ? TRACK_REASON_KEYS : PERSON_REASON_KEYS;

  if (!reasons.includes(input.reason)) {
    return { status: "invalid", field: "reason" };
  }

  const details = input.details.trim();

  if (details.length > REPORT_DETAILS_MAX) {
    return { status: "invalid", field: "details" };
  }

  if (input.reason === "other" && details === "") {
    return { status: "invalid", field: "details" };
  }

  let supabase: Awaited<ReturnType<typeof createClient>>;

  try {
    supabase = await createClient();

    // No session is file_report()'s P0031 answer too, but there is nobody to count.
    const user = await getCurrentUser();

    if (!user) return { status: "signed_out" };

    if ((await reportAllowance(supabase, user.id)) === "over") {
      return { status: "limited" };
    }

    const { error } = await supabase.rpc("file_report", {
      p_source: input.source,
      p_ref: input.ref,
      p_reason: input.reason,
      p_details: details === "" ? null : details,
      p_also_block: input.alsoBlock === true,
    });

    if (error) {
      const result = toResult(error);

      // Only the unexpected is a fault worth a log line. A stale handle, a bad
      // reason and a signed-out session are ordinary answers.
      if (result.status === "error") logServerError("reports:file_report", error);

      return result;
    }
  } catch {
    return { status: "error" };
  }

  const recipients = await noticeRecipients(supabase);

  if (recipients.to.length > 0) {
    const label = reasonLabel(kind, input.reason);

    after(async () => {
      try {
        const message = reportNoticeEmail(
          kind,
          label,
          `${siteUrl()}${REPORTS_PATH}`,
        );

        await sendNotice(recipients.to, message.subject, message.text);
      } catch {
        // siteUrl() throws by design when it is unset in production. The report
        // is filed either way; the queue is where it will be found.
        logServerError("reports:notice", {
          code: "unsent",
          message: "could not build the new-report email",
        });
      }
    });
  }

  return { status: "ok" };
}
