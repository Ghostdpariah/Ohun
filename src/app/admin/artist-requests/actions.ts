"use server";

import { redirect } from "next/navigation";
import { revalidatePath } from "next/cache";
import { decideApplication, type Decision } from "@/lib/artists/admin";
import { DECIDE_FIELDS, type DecisionOutcome } from "@/lib/artists/constants";
import { approvalEmail, declineEmail } from "@/lib/email/templates";
import { sendEmail } from "@/lib/email/send";
import { siteUrl } from "@/lib/env";
import { logServerError } from "@/lib/log";
import { UUID_PATTERN } from "@/lib/referrals/constants";
import { REFERRAL_ERRORS, referralMessage } from "@/lib/referrals/messages";

/**
 * The one write behind /admin/artist-requests.
 *
 * It does NOT re-check the caller's role. decide_application() raises
 * manager_only (P0026) itself, and own_application (P0043) for a manager who
 * is not an admin deciding their own — both against profiles rows the caller
 * cannot read. Checking here first would add a round trip and a second place
 * for the rules to drift, and it would still not be the boundary.
 *
 * ---- why this redirects instead of returning "saved" --------------------
 *
 * A decided application leaves the queue, so the row that submitted the form
 * unmounts and any message it returned goes with it. That is fine for a
 * failure — the row stays and shows it — but on success the manager would see
 * only a shorter list, which cannot say WHICH way the decision went. Approving
 * creates an artist and declining does not, and a misclick has no undo.
 *
 * So success lands back on the page with ?done=approved or ?done=declined, and
 * the page turns that into one fixed sentence. The value is a closed set and
 * nothing from it is echoed: docs/SECURITY.md's rule about never showing free
 * text from a URL applies to a confirmation exactly as it does to an error.
 *
 * DecisionOutcome is that set, and it lives in @/lib/artists/constants because
 * a "use server" module may only export async functions. Typing the value
 * written below against it is what keeps this half and the reader in step now
 * that they are no longer in the same file.
 *
 * &mail=0 rides along when the applicant could not be told, for the same
 * reason: the manager is the only person who can pass the message on instead,
 * and they can only do that if they know the email did not go.
 */

export type DecideState =
  | { status: "idle" }
  | { status: "error"; title: string; message: string };

const PATH = "/admin/artist-requests";

function refuse(key: keyof typeof REFERRAL_ERRORS): DecideState {
  return {
    status: "error",
    title: REFERRAL_ERRORS[key].title,
    message: REFERRAL_ERRORS[key].body,
  };
}

/**
 * Tell the applicant, and say whether it worked.
 *
 * The address (0025) exists only inside this module. It goes to the mail API
 * and nowhere else: not into the returned state, not into the redirect, not
 * into a log. sendEmail() logs a status code and never a recipient.
 *
 * Nothing in here may throw. The decision is already written and cannot be
 * taken back, so every failure — no address because the auth row has gone, an
 * unset NEXT_PUBLIC_SITE_URL in production, a refusal from Resend — has to
 * come back as false and let the manager be told to pass the message on
 * themselves. sendEmail() is built the same way; this catch is for siteUrl(),
 * which throws by design.
 */
async function notify(approved: boolean, decision: Decision): Promise<boolean> {
  if (!decision.applicant_email) return false;

  try {
    const message = approved
      ? approvalEmail(decision.artist_name, `${siteUrl()}/upload`)
      : declineEmail(decision.artist_name);

    const sent = await sendEmail(
      decision.applicant_email,
      message.subject,
      message.text,
    );

    return sent.ok;
  } catch {
    logServerError("applications:notify", {
      code: "unsent",
      message: "could not build the message",
    });
    return false;
  }
}

export async function decide(
  _previous: DecideState,
  formData: FormData,
): Promise<DecideState> {
  const id = String(formData.get(DECIDE_FIELDS.applicationId) ?? "").trim();

  // A malformed id would otherwise reach PostgREST and come back as 22P02,
  // which has no sentence. The honest answer is the one a stale row gets.
  if (!UUID_PATTERN.test(id)) return refuse("application_not_open");

  /*
    "1" or "0", never presence. A checkbox is absent from the payload when
    unticked, which cannot express "decline" — and these are two buttons in one
    form that have to send opposite values.
  */
  const raw = String(formData.get(DECIDE_FIELDS.approved) ?? "");
  if (raw !== "1" && raw !== "0") return refuse("unknown");

  const approved = raw === "1";

  const result = await decideApplication(id, approved);

  if (result.status === "error") {
    const copy = referralMessage(result.error);
    return { status: "error", title: copy.title, message: copy.body };
  }

  revalidatePath(PATH);

  // After the decision, never before it, and it cannot undo one.
  const mailed = result.data ? await notify(approved, result.data) : false;

  // Annotated, not inferred: this is the one place the queue's ?done= value is
  // produced, and the annotation makes a typo here a type error rather than a
  // confirmation the page silently ignores.
  const outcome: DecisionOutcome = approved ? "approved" : "declined";

  // Last statement, in no try block: redirect() works by throwing. Both
  // parameters are closed sets and neither is echoed — the page turns them
  // into fixed sentences.
  redirect(`${PATH}?done=${outcome}${mailed ? "" : "&mail=0"}`);
}
