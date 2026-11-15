import type { Metadata } from "next";
import Link from "next/link";
import { AdminFrame, AdminRefusal } from "@/components/admin/admin-frame";
import { ReportActionRow } from "@/components/admin/report-action-row";
import { ReportCard, type CardPhoto } from "@/components/admin/report-card";
import { DatabaseError } from "@/components/database-error";
import { cachedMyRoles } from "@/lib/artists/applications";
import { signedAvatarUrls } from "@/lib/profile/photo";
import {
  getPersonPhotos,
  getReportsQueue,
  getSuspendedMembers,
  getTakedowns,
} from "@/lib/reports/admin";
import {
  isReportDone,
  isReportsTab,
  reasonLabel,
  type PersonPhoto,
  type QueueRow,
  type ReportDone,
} from "@/lib/reports/constants";
import { timeAgo } from "@/lib/time";
import { coverPublicUrl } from "@/lib/tracks/storage";

export const metadata: Metadata = {
  title: "Reports — Ohun",
};

/**
 * /admin/reports: the queue of what members have reported.
 *
 * Managers and admins. Like the other /admin screens this is not the boundary:
 * every function behind it raises manager_only or admin_only in Postgres (0030),
 * and this gate decides what to RENDER.
 *
 * ---- what a manager sees, and what they never do --------------------------
 *
 * Reports are grouped by ITEM, with a count, the reasons and the words that were
 * written. WHO reported is not here and cannot be: no function returns it (test
 * 16 asserts that against the catalog). A manager reaches a reported person's
 * photos and a reported track only THROUGH the open report, and the database
 * stops letting them the moment it closes.
 *
 * ---- the photos -----------------------------------------------------------
 *
 * A photo is taken down from its owner's report: there is no separate photo
 * report. report_person_photos() returns the Everyone and Matches-only photos,
 * never Hidden ones, and a photo already taken down comes back with no path. The
 * paths are signed here, on the server, and never reach a client component.
 *
 * ---- Open and Closed ------------------------------------------------------
 *
 * Open is every item with an open report. Closed is every item with none left.
 * Admins see two more lists under Closed (photos taken down, and members
 * suspended) because they are the only people who can undo either, and the
 * design has no screen for it.
 */

const DONE_COPY: Record<ReportDone, { title: string; body: string; mails: boolean }> = {
  track_down: {
    title: "Track taken down.",
    body: "It is hidden from everyone else, and the owner can neither edit nor remove it.",
    mails: true,
  },
  photo_down: {
    title: "Photo taken down.",
    body: "The report is still open, so you can take down another. Press Done when you are finished.",
    mails: true,
  },
  suspended: {
    title: "Suspended.",
    body: "They are hidden from everyone, and their open reports are closed.",
    mails: true,
  },
  dismissed: {
    title: "Dismissed.",
    body: "The reports are closed with no action, and nobody is told.",
    mails: false,
  },
  finished: {
    title: "Done.",
    body: "The reports are closed as actioned.",
    mails: false,
  },
  reversed: {
    title: "Takedown reversed.",
    body: "It is back as it was before.",
    mails: true,
  },
  lifted: {
    title: "Suspension lifted.",
    body: "Everything is back as they left it.",
    mails: true,
  },
};

function closedLabel(row: QueueRow): string {
  const when = timeAgo(row.closed_at);
  const what =
    row.outcome === "dismissed"
      ? "dismissed"
      : row.takedown_id
        ? "taken down"
        : "actioned";

  return `${row.item_type === "person" ? "Person" : "Track"} · ${what}${when ? ` ${when}` : ""}`;
}

export default async function ReportsPage({
  searchParams,
}: {
  searchParams: Promise<{ tab?: string; done?: string; mail?: string }>;
}) {
  const params = await searchParams;

  // Closed sets: nothing from the URL is echoed, and a value that is not one of
  // them is the default.
  const tab = isReportsTab(params.tab) ? params.tab : "open";
  const done = isReportDone(params.done) ? params.done : null;
  const unsent = done !== null && params.mail === "0";

  // Awaited alone, before anything else: nothing here should be fetched for
  // somebody who may not see any of it. One call answers manager AND admin.
  const roles = await cachedMyRoles();

  if (roles.status === "error") {
    return (
      <AdminFrame title="Reports">
        <DatabaseError table="my_roles" error={roles.error} />
      </AdminFrame>
    );
  }

  if (!roles.data.isManager) {
    return (
      <AdminFrame title="Reports">
        <AdminRefusal reason="manager_only" />
      </AdminFrame>
    );
  }

  const isAdmin = roles.data.isAdmin;

  const open = await getReportsQueue("open");

  // The queue IS the screen. A failure takes the page down with its code rather
  // than rendering an empty list that reads as "nobody has reported anything".
  if (open.status === "error") {
    return (
      <AdminFrame title="Reports">
        <DatabaseError table="admin_reports_queue" error={open.error} />
      </AdminFrame>
    );
  }

  const closed = tab === "closed" ? await getReportsQueue("closed") : null;

  if (closed && closed.status === "error") {
    return (
      <AdminFrame title="Reports">
        <DatabaseError table="admin_reports_queue" error={closed.error} />
      </AdminFrame>
    );
  }

  // ---- the photos of every open PERSON item ----------------------------------
  // One call each, in parallel. An item about the manager themselves is skipped:
  // the database refuses it (P0057), and the card says why instead.
  const personRows =
    tab === "open"
      ? open.data.filter((row) => row.item_type === "person" && !row.about_me)
      : [];

  const photoResults = await Promise.all(
    personRows.map((row) => getPersonPhotos(row.subject_id)),
  );

  const photosBySubject = new Map<string, PersonPhoto[] | "failed">();
  personRows.forEach((row, index) => {
    const result = photoResults[index];
    photosBySubject.set(
      row.subject_id,
      result.status === "ok" ? result.data : "failed",
    );
  });

  const toSign: string[] = [];
  for (const photos of photosBySubject.values()) {
    if (photos === "failed") continue;
    for (const photo of photos) if (photo.path) toSign.push(photo.path);
  }

  const urls = await signedAvatarUrls(toSign);

  // ---- admin-only lists under Closed ------------------------------------------
  const takedowns = tab === "closed" && isAdmin ? await getTakedowns() : null;
  const suspended = tab === "closed" && isAdmin ? await getSuspendedMembers() : null;

  const photoTakedowns =
    takedowns && takedowns.status === "ok"
      ? takedowns.data.filter((row) => row.item_type === "photo")
      : [];

  const copy = done ? DONE_COPY[done] : null;

  return (
    <AdminFrame title="Reports">
      <p className="text-[13px] leading-[1.45] text-muted">
        Grouped by who or what was reported. You never see who reported. A photo
        is taken down from its owner’s report.
      </p>

      {copy ? (
        <div
          role="status"
          className="mt-3 rounded-[20px] bg-surface-1 p-4 text-[13px] leading-[1.45]"
        >
          <p>
            <span className="font-bold">{copy.title}</span> {copy.body}
          </p>

          {/* The action is already written either way. This is only about
              whether the owner heard, and the manager is the one person who can
              do anything about that. */}
          {copy.mails && unsent ? (
            <p className="mt-2 text-danger">
              We could not email them, so they do not know yet. Tell them
              yourself if you can.
            </p>
          ) : null}
        </div>
      ) : null}

      <nav
        aria-label="Report lists"
        className="mt-3.5 flex gap-1 rounded-full bg-surface-2 p-1"
      >
        <Link
          href="/admin/reports"
          aria-current={tab === "open" ? "page" : undefined}
          className={[
            "flex h-11 flex-1 items-center justify-center rounded-full text-sm",
            tab === "open"
              ? "bg-accent-fill font-extrabold text-on-accent"
              : "font-bold text-text",
          ].join(" ")}
        >
          Open ({open.data.length})
        </Link>
        <Link
          href="/admin/reports?tab=closed"
          aria-current={tab === "closed" ? "page" : undefined}
          className={[
            "flex h-11 flex-1 items-center justify-center rounded-full text-sm",
            tab === "closed"
              ? "bg-accent-fill font-extrabold text-on-accent"
              : "font-bold text-text",
          ].join(" ")}
        >
          Closed
        </Link>
      </nav>

      {tab === "open" ? (
        open.data.length === 0 ? (
          <div className="mt-4 rounded-[20px] bg-surface-1 p-6">
            <h2 className="text-lg font-extrabold">Nothing reported</h2>
            <p className="mt-1.5 text-[13px] leading-[1.5] text-muted">
              Reports land here as members send them. There is nothing to do
              until one does.
            </p>
          </div>
        ) : (
          <ul className="mt-4 flex flex-col gap-3">
            {open.data.map((row) => {
              const photos = photosBySubject.get(row.subject_id);

              const cardPhotos: CardPhoto[] =
                photos && photos !== "failed"
                  ? photos.map((photo) => ({
                      id: photo.photo_id,
                      slot: photo.slot,
                      url: photo.path ? (urls.get(photo.path) ?? null) : null,
                      takenDown: photo.visibility === "taken_down",
                    }))
                  : [];

              return (
                <ReportCard
                  key={`${row.item_type}:${row.track_id ?? row.subject_id}`}
                  row={row}
                  photos={cardPhotos}
                  coverUrl={coverPublicUrl(row.cover_thumb_path)}
                  tab={tab}
                  photosFailed={photos === "failed"}
                />
              );
            })}
          </ul>
        )
      ) : null}

      {tab === "open" && open.data.length > 0 ? (
        <p className="mt-3 text-xs leading-[1.5] text-muted">
          Most reported first, up to 200. Taking something down or suspending
          somebody cannot be undone by a manager: only an admin reverses either.
          You cannot act on a report about yourself.
        </p>
      ) : null}

      {closed && closed.status === "ok" ? (
        <>
          {closed.data.length === 0 ? (
            <div className="mt-4 rounded-[20px] bg-surface-1 p-6">
              <h2 className="text-lg font-extrabold">Nothing closed yet</h2>
              <p className="mt-1.5 text-[13px] leading-[1.5] text-muted">
                Reports you dismiss or act on move here.
              </p>
            </div>
          ) : (
            <ul className="mt-4 flex flex-col gap-3">
              {closed.data.map((row) => {
                const key = `${row.item_type}:${row.track_id ?? row.subject_id}`;
                const heading =
                  row.item_type === "track"
                    ? `“${row.label}” by ${row.owner_name ?? "an artist"}`
                    : row.label;

                // The design's Reverse: a closed TRACK with a takedown still in
                // force. Admins only; a manager sees the row and no button.
                if (isAdmin && row.takedown_id) {
                  return (
                    <ReportActionRow
                      key={key}
                      title={heading}
                      subtitle={closedLabel(row)}
                      buttonLabel="Reverse takedown"
                      intent="reverse"
                      takedownId={row.takedown_id}
                      itemType="track"
                      tab={tab}
                      note="Admins only. The owner is emailed either way."
                    />
                  );
                }

                return (
                  <li key={key} className="rounded-[20px] bg-surface-1 p-4">
                    <p className="text-[11px] font-extrabold uppercase tracking-[0.4px] text-muted">
                      {closedLabel(row)}
                    </p>
                    <p className="mt-2 text-[15px] font-extrabold">{heading}</p>
                    <p className="mt-1 text-[13px] leading-[1.4] text-muted">
                      {row.report_count}{" "}
                      {row.report_count === 1 ? "report" : "reports"}
                      {row.reasons.length > 0
                        ? ` · ${row.reasons
                            .map((reason) =>
                              reasonLabel(row.item_type, reason.reason),
                            )
                            .join(", ")}`
                        : null}
                      {row.subject_suspended ? " · suspended" : null}
                    </p>
                  </li>
                );
              })}
            </ul>
          )}

          {isAdmin ? (
            <>
              <h2 className="mt-7 text-[13px] font-extrabold uppercase tracking-[0.4px] text-muted">
                Photos taken down
              </h2>
              {takedowns && takedowns.status === "error" ? (
                <p role="alert" className="mt-2 text-[13px] text-danger">
                  We could not load this list. Reload to try again.
                </p>
              ) : photoTakedowns.length === 0 ? (
                <p className="mt-2 text-[13px] text-muted">None in force.</p>
              ) : (
                <ul className="mt-2.5 flex flex-col gap-3">
                  {photoTakedowns.map((row) => (
                    <ReportActionRow
                      key={row.takedown_id}
                      title={`${row.owner_name} · ${row.item_label}`}
                      subtitle={`Taken down${timeAgo(row.taken_down_at) ? ` ${timeAgo(row.taken_down_at)}` : ""}`}
                      buttonLabel="Reverse takedown"
                      intent="reverse"
                      takedownId={row.takedown_id}
                      itemType="photo"
                      tab={tab}
                      note="Admins only. The owner is emailed either way."
                    />
                  ))}
                </ul>
              )}

              <h2 className="mt-7 text-[13px] font-extrabold uppercase tracking-[0.4px] text-muted">
                Suspended
              </h2>
              {suspended && suspended.status === "error" ? (
                <p role="alert" className="mt-2 text-[13px] text-danger">
                  We could not load this list. Reload to try again.
                </p>
              ) : !suspended || suspended.data.length === 0 ? (
                <p className="mt-2 text-[13px] text-muted">Nobody is suspended.</p>
              ) : (
                <ul className="mt-2.5 flex flex-col gap-3">
                  {suspended.data.map((member) => (
                    <ReportActionRow
                      key={member.member_id}
                      title={member.display_name}
                      subtitle={`Suspended${timeAgo(member.suspended_at) ? ` ${timeAgo(member.suspended_at)}` : ""}`}
                      buttonLabel="Lift suspension"
                      intent="lift"
                      subjectId={member.member_id}
                      tab={tab}
                      note="Admins only. They are emailed that it is lifted."
                    />
                  ))}
                </ul>
              )}
            </>
          ) : null}
        </>
      ) : null}
    </AdminFrame>
  );
}
