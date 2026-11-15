"use server";

import { redirect } from "next/navigation";
import { revalidatePath } from "next/cache";
import {
  closeReports,
  liftSuspension,
  reverseTakedown,
  suspendMember,
  takeDownPhoto,
  takeDownTrack,
} from "@/lib/reports/admin";
import {
  REPORTS_PATH,
  REPORT_FIELDS,
  isReportIntent,
  isReportsTab,
  reportsHref,
  type OwnerNotice,
  type ReportDone,
  type ReportsTab,
} from "@/lib/reports/constants";
import { reportMessage } from "@/lib/reports/messages";
import {
  photoRestoredEmail,
  photoTakedownEmail,
  suspensionEmail,
  suspensionLiftedEmail,
  trackRestoredEmail,
  trackTakedownEmail,
  type Email,
} from "@/lib/email/templates";
import { sendEmail } from "@/lib/email/send";
import { applicationsNotifyEmail } from "@/lib/env";
import { logServerError } from "@/lib/log";
import { UUID_PATTERN } from "@/lib/referrals/constants";
import { REFERRAL_ERRORS } from "@/lib/referrals/messages";

/**
 * The one write behind /admin/reports: every button on every card.
 *
 * It does NOT re-check the caller's role. Every function it calls raises
 * manager_only or admin_only in Postgres itself (0030), and a second check here
 * would be a second place for the rules to drift, and still not the boundary.
 * The anon key is public, so this action is as reachable as any page.
 *
 * ---- one action, a closed set of intents ---------------------------------
 *
 * A card has up to a dozen buttons (one Take down per photo, Suspend, Dismiss),
 * and a useActionState per button would be a dozen hooks. They are all
 * submitters of one form with `intent` as their name, and this switches on it.
 * `take_down_photo` carries its photo as `take_down_photo:<uuid>`, so one button
 * is one photo. Nothing else from the form is trusted: every id is checked for
 * shape, and the database checks it again.
 *
 * ---- why success redirects ----------------------------------------------
 *
 * A closed item leaves the open list, so the card that submitted the form
 * unmounts and anything it returned goes with it. A failure stays on the card
 * (the card is still there); a success lands on the page with ?done=<word>, a
 * closed set the page turns into one fixed sentence. Nothing from the URL is
 * echoed. `mail=0` rides along when the OWNER could not be told, because the
 * action is already written and the manager is the one person who can pass the
 * message on.
 *
 * ---- the owner's address --------------------------------------------------
 *
 * The acting functions return it so the owner can be told (0030), and it lives
 * only inside this module: not in a returned state, not in the redirect, not in
 * a log. sendEmail() logs a status code and never a recipient. Nothing here ever
 * names, or can name, who reported.
 *
 * "use server": this file may export only async functions. The state type is
 * erased before the bundler looks; the closed sets are in
 * @/lib/reports/constants for exactly that reason.
 */

export type ReportActionState =
  | { status: "idle" }
  | { status: "error"; title: string; message: string };

function refuse(key: keyof typeof REFERRAL_ERRORS): ReportActionState {
  return {
    status: "error",
    title: REFERRAL_ERRORS[key].title,
    message: REFERRAL_ERRORS[key].body,
  };
}

/**
 * Tell the owner, and say whether it worked. Nothing in here may throw: the
 * action is already written and cannot be taken back, so every failure (no
 * address because the auth row has gone, a refusal from Resend) comes back as
 * false and the manager is told to pass it on themselves.
 */
async function notify(
  notice: OwnerNotice | null,
  build: (notice: OwnerNotice) => Email,
): Promise<boolean> {
  if (!notice || !notice.owner_email) return false;

  try {
    const message = build(notice);

    const sent = await sendEmail(
      notice.owner_email,
      message.subject,
      message.text,
      applicationsNotifyEmail(),
    );

    return sent.ok;
  } catch {
    logServerError("reports:notify", {
      code: "unsent",
      message: "could not build the message",
    });
    return false;
  }
}

/** A refusal from the database, as the words the card shows beside the button. */
function refused(error: {
  code: string;
  message: string;
}): ReportActionState {
  const copy = reportMessage(error);

  return { status: "error", title: copy.title, message: copy.body };
}

function field(formData: FormData, name: string): string {
  return String(formData.get(name) ?? "").trim();
}

export async function reportAction(
  _previous: ReportActionState,
  formData: FormData,
): Promise<ReportActionState> {
  const tab: ReportsTab = isReportsTab(field(formData, REPORT_FIELDS.tab))
    ? (field(formData, REPORT_FIELDS.tab) as ReportsTab)
    : "open";

  // `kind` or `kind:argument`. split(":", 2) keeps a malformed value from
  // smuggling a third part in.
  const [kind, argument = ""] = field(formData, REPORT_FIELDS.intent).split(
    ":",
    2,
  );

  if (!isReportIntent(kind)) return refuse("unknown");

  const subjectId = field(formData, REPORT_FIELDS.subjectId);
  const trackId = field(formData, REPORT_FIELDS.trackId);
  const takedownId = field(formData, REPORT_FIELDS.takedownId);
  const itemType = field(formData, REPORT_FIELDS.itemType);

  // A malformed id would otherwise reach PostgREST and come back as 22P02, which
  // has no sentence. The honest answer is the one a stale card gets.
  const stale = (value: string) =>
    !UUID_PATTERN.test(value) ? refuse("unknown") : null;

  let done: ReportDone;
  let mailed: boolean | undefined;

  switch (kind) {
    case "take_down_track": {
      const bad = stale(trackId);
      if (bad) return bad;

      const result = await takeDownTrack(trackId);
      if (result.status === "error") return refused(result.error);

      mailed = await notify(result.data, (notice) =>
        trackTakedownEmail(notice.item_label ?? "your track"),
      );
      done = "track_down";
      break;
    }

    case "take_down_photo": {
      const bad = stale(argument);
      if (bad) return bad;

      const result = await takeDownPhoto(argument);
      if (result.status === "error") return refused(result.error);

      mailed = await notify(result.data, (notice) =>
        photoTakedownEmail(notice.item_label ?? "photo"),
      );
      done = "photo_down";
      break;
    }

    case "suspend": {
      const bad = stale(subjectId);
      if (bad) return bad;

      const result = await suspendMember(subjectId);
      if (result.status === "error") return refused(result.error);

      mailed = await notify(result.data, () => suspensionEmail());
      done = "suspended";
      break;
    }

    case "dismiss":
    case "finish": {
      // The person's id for a person item, the track's for a track item: the
      // same two values the queue hands out.
      const person = itemType === "person";
      const id = person ? subjectId : trackId;

      if (itemType !== "person" && itemType !== "track") return refuse("unknown");

      const bad = stale(id);
      if (bad) return bad;

      const result = await closeReports(
        itemType,
        id,
        kind === "dismiss" ? "dismissed" : "actioned",
      );
      if (result.status === "error") return refused(result.error);

      done = kind === "dismiss" ? "dismissed" : "finished";
      break;
    }

    case "reverse": {
      const bad = stale(takedownId);
      if (bad) return bad;

      const result = await reverseTakedown(takedownId);
      if (result.status === "error") return refused(result.error);

      // A photo's label is "photo N"; anything else is a track title.
      mailed = await notify(result.data, (notice) =>
        itemType === "photo"
          ? photoRestoredEmail(notice.item_label ?? "photo")
          : trackRestoredEmail(notice.item_label ?? "your track"),
      );
      done = "reversed";
      break;
    }

    case "lift": {
      const bad = stale(subjectId);
      if (bad) return bad;

      const result = await liftSuspension(subjectId);
      if (result.status === "error") return refused(result.error);

      mailed = await notify(result.data, () => suspensionLiftedEmail());
      done = "lifted";
      break;
    }
  }

  revalidatePath(REPORTS_PATH);

  // Last statement, in no try block: redirect() works by throwing. Every
  // parameter is a closed set and none is echoed.
  redirect(reportsHref(tab, done, mailed));
}
