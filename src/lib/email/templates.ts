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

export function approvalEmail(artistName: string, uploadUrl: string): Email {
  return {
    subject: "You are an artist on Ohun",
    text: [
      `You are an artist on Ohun, as ${artistName}.`,
      "",
      `Upload your first track: ${uploadUrl}`,
      "",
      "Five tracks each, up to 10 MB a track. You also have a page people can follow, and a link of your own to share.",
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
