"use server";

import { revalidatePath } from "next/cache";
import { redirect } from "next/navigation";
import { sendEmail } from "@/lib/email/send";
import { oauCodeEmail } from "@/lib/email/templates";
import { isEmailConfigured, notifyRecipientsKey } from "@/lib/env";
import { logServerError } from "@/lib/log";
import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/supabase/user";
import {
  EMAIL_CODE_LIMIT,
  MEMBER_CODE_LIMIT,
  VERIFY_FIELDS,
  VERIFY_PATH,
  isVerifyStatus,
} from "@/lib/verification/constants";
import {
  hashCode,
  hashStudentEmail,
  memberLimitKey,
  newCode,
} from "@/lib/verification/crypto";
import { maskStudentEmail, normaliseStudentEmail } from "@/lib/verification/email";
import {
  CODE_MESSAGES,
  EMAIL_MESSAGES,
  REQUEST_MESSAGES,
  wrongCodeMessage,
  type VerifyMessage,
} from "@/lib/verification/messages";

/**
 * The two writes behind /profile/verify: ask for a code, and hand one back.
 *
 * ---- what is trusted, and by whom ---------------------------------------------------
 *
 * The database cannot see an address, so THIS is where the rules are: exactly
 * @student.oauife.edu.ng, no "+" in the part before the @ (so one student cannot be many),
 * lowercased and trimmed before hashing, and the two rate limits (5 codes an hour per member,
 * 3 an hour per student email). request_oau_code() then answers only to the server key
 * (NOTIFY_RECIPIENTS_KEY), so nobody can reach it from a browser with invented hashes (0037,
 * header, section 2).
 *
 * The student email exists in this function's memory and in the one email sent to it, and
 * nowhere else: not in the database (only its HMAC and a mask), not in a cookie, not in a
 * log, not in a redirect, not in the returned state. The code is the same. Which is why
 * "send a new code" asks for the address again: there is nothing to look it up in.
 *
 * ---- order, and what a failure leaves --------------------------------------------------
 *
 * The code is stored BEFORE it is emailed. If the email then fails, the member has a pending
 * code they cannot read and a 60-second wait; the message says nothing was sent. The other
 * order would email a code the database might then refuse to accept (a cooldown), which is
 * how a member ends up with a code that never works.
 *
 * "use server": only async functions are exported; every closed set is in
 * @/lib/verification/constants.
 */

export type VerifyFormState =
  | { status: "idle" }
  | {
      status: "error";
      title: string;
      message: string;
      field?: "email" | "code";
    };

function refuse(copy: VerifyMessage, field?: "email" | "code"): VerifyFormState {
  return { status: "error", title: copy.title, message: copy.body, field };
}

type LimitSpec = { bucket: string; limit: number; windowSeconds: number };

/** "ok", "over", or "unknown" when the limiter could not answer. */
async function underLimit(
  supabase: Awaited<ReturnType<typeof createClient>>,
  spec: LimitSpec,
  keyHash: string,
): Promise<"ok" | "over" | "unknown"> {
  const { data, error } = await supabase.rpc("check_rate_limit", {
    p_bucket: spec.bucket,
    p_key_hash: keyHash,
    p_limit: spec.limit,
    p_window_seconds: spec.windowSeconds,
  });

  if (error) {
    // 22023: the bucket is not on the list, which is 0037 not applied yet.
    logServerError("verify:check_rate_limit", error);
    return "unknown";
  }

  return data === true ? "ok" : "over";
}

export async function requestCode(
  _previous: VerifyFormState,
  formData: FormData,
): Promise<VerifyFormState> {
  const user = await getCurrentUser();

  if (!user) redirect("/signup");

  const parsed = normaliseStudentEmail(
    String(formData.get(VERIFY_FIELDS.email) ?? ""),
  );

  if (!parsed.ok) return refuse(EMAIL_MESSAGES[parsed.reason], "email");

  const email = parsed.email;

  // Everything that must be in place before anything is stored or sent. A missing piece is
  // "not available", and says nothing about which piece.
  const key = notifyRecipientsKey();
  const emailHash = hashStudentEmail(email);

  if (!key || !emailHash || !isEmailConfigured()) {
    return refuse(REQUEST_MESSAGES.not_set_up);
  }

  let memberKey: string;

  try {
    memberKey = memberLimitKey(user.id);
  } catch {
    return refuse(REQUEST_MESSAGES.not_set_up);
  }

  const supabase = await createClient();

  // The limits fail CLOSED: a verification that cannot be counted does not start.
  const member = await underLimit(supabase, MEMBER_CODE_LIMIT, memberKey);

  if (member === "unknown") return refuse(REQUEST_MESSAGES.not_set_up);
  if (member === "over") return refuse(REQUEST_MESSAGES.limit_member);

  const perEmail = await underLimit(supabase, EMAIL_CODE_LIMIT, emailHash);

  if (perEmail === "unknown") return refuse(REQUEST_MESSAGES.not_set_up);
  if (perEmail === "over") return refuse(REQUEST_MESSAGES.limit_email);

  const code = newCode();

  const stored = await supabase.rpc("request_oau_code", {
    p_key: key,
    p_email_hash: emailHash,
    p_code_hash: hashCode(user.id, code),
    p_email_hint: maskStudentEmail(email),
  });

  if (stored.error) {
    const name = stored.error.message?.trim();

    if (stored.error.code === "P0075" || name === "oau_cooldown") {
      return refuse(REQUEST_MESSAGES.cooldown);
    }

    // Verified already: the screen shows that.
    if (stored.error.code === "P0074" || name === "already_verified") {
      revalidatePath(VERIFY_PATH);
      redirect(VERIFY_PATH);
    }

    if (stored.error.code === "P0031" || name === "not_a_member") {
      return refuse(REQUEST_MESSAGES.not_member);
    }

    logServerError("verify:request_oau_code", stored.error);

    return refuse(
      stored.error.code === "P0073" || stored.error.code === "PGRST202"
        ? REQUEST_MESSAGES.not_set_up
        : REQUEST_MESSAGES.unknown,
    );
  }

  const message = oauCodeEmail(code);
  const sent = await sendEmail(email, message.subject, message.text);

  if (!sent.ok) return refuse(REQUEST_MESSAGES.send_failed);

  revalidatePath(VERIFY_PATH);

  // Last statement, in no try block: redirect() works by throwing.
  redirect(VERIFY_PATH);
}

/** Notes the start screen can show after a code stops being usable: a closed set. */
const TERMINAL = new Set(["locked", "expired", "taken", "no_pending"]);

export async function verifyCode(
  _previous: VerifyFormState,
  formData: FormData,
): Promise<VerifyFormState> {
  const user = await getCurrentUser();

  if (!user) redirect("/signup");

  const code = String(formData.get(VERIFY_FIELDS.code) ?? "").replace(/\s/g, "");

  if (!/^\d{6}$/.test(code)) return refuse(CODE_MESSAGES.bad_shape, "code");

  let codeHash: string;

  try {
    codeHash = hashCode(user.id, code);
  } catch {
    return refuse(REQUEST_MESSAGES.not_set_up);
  }

  const supabase = await createClient();
  const { data, error } = await supabase.rpc("verify_oau_code", {
    p_code_hash: codeHash,
  });

  if (error) {
    if (error.code === "P0031" || error.message === "not_a_member") {
      return refuse(REQUEST_MESSAGES.not_member);
    }

    logServerError("verify:verify_oau_code", error);

    return refuse(
      error.code === "PGRST202" ? REQUEST_MESSAGES.not_set_up : CODE_MESSAGES.unknown,
    );
  }

  const row = (Array.isArray(data) ? data[0] : data) as
    | { status?: unknown; attempts_left?: unknown }
    | undefined;

  const status = row?.status;

  if (!isVerifyStatus(status)) return refuse(CODE_MESSAGES.unknown);

  if (status === "wrong") {
    const left =
      typeof row?.attempts_left === "number" ? row.attempts_left : 0;

    return refuse(wrongCodeMessage(left), "code");
  }

  if (status === "verified" || status === "already_verified") {
    // The badge appears on the profile, in matches and on the artist page.
    revalidatePath(VERIFY_PATH);
    revalidatePath("/profile");
    revalidatePath("/matches");

    redirect(VERIFY_PATH);
  }

  if (TERMINAL.has(status)) {
    // The pending code is gone or dead: the start screen says why, by a closed key.
    revalidatePath(VERIFY_PATH);
    redirect(`${VERIFY_PATH}?note=${status}`);
  }

  return refuse(CODE_MESSAGES.unknown);
}
