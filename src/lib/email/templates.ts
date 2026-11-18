/**
 * The two emails an artist application can produce.
 *
 * Plain text, no HTML. There is no template engine, no layout and nothing to
 * escape, which is the same reasoning docs/SECURITY.md gives for never
 * building an HTML string: the whole class of injection is unreachable when
 * there is no markup to inject into.
 *
 * The artist name is the only value that comes from a person, and it reaches
 * the SUBJECT line as well as the body. That is safe for a specific reason:
 * artist_applications_name_no_control (0024) refuses control characters, so a
 * newline cannot get in, and the message goes as JSON to an HTTP API rather
 * than as SMTP headers we assemble ourselves.
 *
 * Neither message claims anybody checked anything. We do not verify who owns
 * what, and the decline deliberately gives no reason — a manager declines for
 * reasons that are theirs, and inventing one here would put words in their
 * mouth.
 */

export type Email = { subject: string; text: string };

/**
 * The six-digit OAU verification code, sent to the student's own address.
 *
 * It says what to do and what to ignore, and nothing about who the person is: it is sent to
 * an address the member typed, which may not be theirs, so it names no one. It is never
 * logged and never repeated anywhere (src/lib/verification/crypto.ts hashes it).
 */
export function oauCodeEmail(code: string): Email {
  return {
    subject: "Your Ohun verification code",
    text: [
      `Your Ohun verification code is ${code}.`,
      "",
      "It works for 10 minutes. Enter it on the verification screen in Ohun.",
      "",
      "If you did not ask for it, ignore this email. Nothing happens unless the code is used, and nobody at Ohun will ever ask you for it.",
      "",
      "— Ohun",
    ].join("\n"),
  };
}

export function approvalEmail(artistName: string, uploadUrl: string): Email {
  return {
    subject: "You are an artist on Ohun",
    text: [
      `You are an artist on Ohun, as ${artistName}.`,
      "",
      `Upload your first track: ${uploadUrl}`,
      "",
      "Up to 10 MB a track. You also have a page people can follow, and a link of your own to share.",
      "",
      "If somebody tells us a track is not yours, we take it down and ask you about it.",
      "",
      "— Ohun",
    ].join("\n"),
  };
}

/**
 * The only message here that goes to US rather than to a member.
 *
 * It carries the artist name and nothing about the person behind it. The
 * queue is where a decision gets made and it shows the applicant's display
 * name there; an email sitting in an inbox does not need to.
 */
export function applicationNoticeEmail(
  artistName: string,
  queueUrl: string,
): Email {
  return {
    subject: `New artist application: ${artistName}`,
    text: [
      `Somebody applied to be an artist on Ohun, as ${artistName}.`,
      "",
      `Approve or decline: ${queueUrl}`,
      "",
      "Whoever gets there first decides — the queue only shows what is still open.",
      "",
      "— Ohun",
    ].join("\n"),
  };
}

export function declineEmail(artistName: string): Email {
  return {
    subject: "About your Ohun artist application",
    text: [
      `We did not take ${artistName} on this time.`,
      "",
      "You can apply again, with a different name if you want to, and there is no limit on how often.",
      "",
      "— Ohun",
    ].join("\n"),
  };
}

// ---------------------------------------------------------------------------
// What an OWNER is told when a manager or an admin acts on a report (0030)
//
// Six plain-text notices, sent by the /admin/reports action with a reply-to of
// APPLICATIONS_NOTIFY_EMAIL. They name the ITEM and never the reporter, the
// report, what it said or how many there were: the owner is told what happened
// to their thing and how to contest it, and that is all.
//
// The subject lines are fixed. The track title is the only value a person
// chose, and it goes in the body: tracks_title_no_control (0009) refuses control
// characters, and the message goes as JSON to an HTTP API, so there is no header
// to inject into either way.
// ---------------------------------------------------------------------------

const CONTEST =
  "If you think this is a mistake, reply to this email and tell us why.";

export function trackTakedownEmail(title: string): Email {
  return {
    subject: "One of your Ohun tracks was taken down",
    text: [
      `Your track "${title}" was taken down after a report.`,
      "",
      "It is hidden from everyone else for now, and you cannot edit or remove it while it is down.",
      "",
      CONTEST,
      "",
      "— Ohun",
    ].join("\n"),
  };
}

/** `label` is "photo 2": the slot, as the app numbers them. */
export function photoTakedownEmail(label: string): Email {
  return {
    subject: "One of your Ohun photos was removed",
    text: [
      `Your ${label} was removed after a report.`,
      "",
      "Nobody else can see it, and you cannot change that slot while it is removed.",
      "",
      CONTEST,
      "",
      "— Ohun",
    ].join("\n"),
  };
}

/** The fact, and how to contest it. No reason is given or implied. */
export function suspensionEmail(): Email {
  return {
    subject: "Your Ohun account is suspended",
    text: [
      "Your Ohun account is suspended.",
      "",
      "While it is suspended, nobody on Ohun can see your profile, photos or music.",
      "",
      "Reply to this email if you think this is a mistake.",
      "",
      "— Ohun",
    ].join("\n"),
  };
}

export function trackRestoredEmail(title: string): Email {
  return {
    subject: "Your Ohun track is back",
    text: [
      `Your track "${title}" is back. Everyone can see it again.`,
      "",
      "— Ohun",
    ].join("\n"),
  };
}

export function photoRestoredEmail(label: string): Email {
  return {
    subject: "Your Ohun photo is back",
    text: [
      `Your ${label} is back, and it is visible to the people it was before.`,
      "",
      "— Ohun",
    ].join("\n"),
  };
}

export function suspensionLiftedEmail(): Email {
  return {
    subject: "Your Ohun account is active again",
    text: [
      "Your Ohun account is active again. Everything is as you left it.",
      "",
      "— Ohun",
    ].join("\n"),
  };
}

/**
 * Goes to US, like applicationNoticeEmail(): a new report has landed.
 *
 * It carries the KIND of thing and the reason a reporter chose from a closed
 * list, and a link to the queue. It never carries who reported, and never what
 * they wrote: that text is up to 500 characters of somebody's worst day, and an
 * inbox is the wrong place for it. The queue shows it to the people allowed to
 * read it.
 */
export function reportNoticeEmail(
  kind: "person" | "track",
  reasonLabel: string,
  queueUrl: string,
): Email {
  return {
    subject: `New report on Ohun: a ${kind}`,
    text: [
      `A member reported a ${kind} on Ohun: ${reasonLabel}.`,
      "",
      `Review it: ${queueUrl}`,
      "",
      "— Ohun",
    ].join("\n"),
  };
}
