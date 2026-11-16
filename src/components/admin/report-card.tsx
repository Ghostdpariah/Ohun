"use client";

import { useActionState } from "react";
import {
  reportAction,
  type ReportActionState,
} from "@/app/admin/reports/actions";
import { ConfirmButton } from "@/components/admin/confirm-button";
import { firstName, initialOf } from "@/lib/blocks/names";
import {
  REPORT_FIELDS,
  reasonLabel,
  type QueueRow,
  type ReportsTab,
} from "@/lib/reports/constants";

const INITIAL: ReportActionState = { status: "idle" };

/** A photo of the reported person, as the page prepared it: a URL, never a path. */
export type CardPhoto = {
  id: string;
  slot: number;
  /** Null when the photo is taken down (nothing to load) or could not be signed. */
  url: string | null;
  takenDown: boolean;
};

type Props = {
  row: QueueRow;
  /** Person items only. Empty for a track. */
  photos: CardPhoto[];
  /** The artist's cover, for a track. A public URL. */
  coverUrl: string | null;
  tab: ReportsTab;
  /** True when the photos could not be read: said, not left as "no photos". */
  photosFailed: boolean;
};

/**
 * One open item in the queue: a person or a track, with every report on it
 * folded into a count, the reasons, and the words reporters wrote. Never who.
 *
 * ---- what a manager can do from here --------------------------------------
 *
 *   person   take down any one photo shown, suspend, dismiss
 *   track    take down, dismiss
 *
 * Taking a photo down leaves the report OPEN, because there may be more than one
 * to remove, so after the first the second button reads "Done" and closes the
 * reports as actioned, where "Dismiss" would say nobody did anything. The design
 * has no such button; without it a manager who took a photo down could only
 * close the report as dismissed.
 *
 * ---- about_me -------------------------------------------------------------
 *
 * An item about the manager themselves is drawn with its buttons disabled and
 * says why. The database refuses all of it (P0057) whatever this shows.
 *
 * Everything written by a reporter is a JSX text child, which React escapes, and
 * must never become anything else: 0030 limits it to 500 characters and strips
 * control characters, and it is not checked for markup.
 */
export function ReportCard({ row, photos, coverUrl, tab, photosFailed }: Props) {
  const [state, formAction, pending] = useActionState(reportAction, INITIAL);

  const isPerson = row.item_type === "person";
  const first = firstName(row.label);
  const locked = row.about_me;
  const anyTakenDown = photos.some((photo) => photo.takenDown);

  return (
    <li className="rounded-[20px] bg-surface-1 p-4">
      <div className="flex items-center justify-between">
        <span className="text-[11px] font-extrabold uppercase tracking-[0.4px] text-muted">
          {isPerson ? "Person" : "Track"}
        </span>
        <span className="inline-flex h-6 min-w-6 items-center justify-center rounded-full bg-accent-fill px-2 text-xs font-extrabold text-on-accent">
          {row.report_count} {row.report_count === 1 ? "report" : "reports"}
        </span>
      </div>

      {locked ? (
        <>
          <p className="mt-2 text-[15px] font-extrabold">
            {isPerson ? "You" : `Your track “${row.label}”`}
          </p>
          <p className="mt-1 text-[13px] leading-[1.4] text-muted">
            This report is about you, so someone else has to decide it.
          </p>
        </>
      ) : (
        <>
          <div className="mt-2.5 flex items-center gap-3">
            {isPerson ? (
              <div
                aria-hidden="true"
                className="flex size-[52px] shrink-0 items-center justify-center rounded-full bg-accent-fill text-lg font-extrabold text-on-accent"
              >
                {initialOf(row.label)}
              </div>
            ) : coverUrl ? (
              // eslint-disable-next-line @next/next/no-img-element -- public cover URL
              <img
                loading="lazy"
                decoding="async"
                src={coverUrl}
                alt=""
                className="size-12 shrink-0 rounded-[10px] bg-surface-2 object-cover"
              />
            ) : (
              <div
                aria-hidden="true"
                className="size-12 shrink-0 rounded-[10px] bg-surface-3"
              />
            )}

            <div className="min-w-0 flex-1">
              <div className="truncate text-base font-extrabold">{row.label}</div>

              {isPerson ? null : (
                <div className="truncate text-[13px] text-muted">
                  {row.owner_name}
                  {row.track_genre ? ` · ${row.track_genre}` : null}
                </div>
              )}

              <ul className="mt-1.5 flex flex-wrap gap-1.5">
                {row.reasons.map((reason) => (
                  <li
                    key={reason.reason}
                    className="inline-flex rounded-full bg-surface-2 px-2.5 py-1 text-xs font-bold"
                  >
                    {reasonLabel(row.item_type, reason.reason)}
                    {reason.count > 1 ? ` ×${reason.count}` : null}
                  </li>
                ))}
                {row.subject_suspended ? (
                  <li className="inline-flex rounded-full bg-danger px-2.5 py-1 text-xs font-bold text-bg">
                    Suspended
                  </li>
                ) : null}
              </ul>
            </div>
          </div>

          {isPerson ? null : (
            // The listen control. A bare <audio>, not the app's player: /admin is
            // outside the shell the player lives in, and a review play should not
            // become a play count. /api/play reads the track through RLS, which
            // lets a manager through ONLY while a report on it is open (0030).
            <audio
              controls
              preload="none"
              src={`/api/play/${row.track_id}`}
              aria-label={`Listen to ${row.label}`}
              className="mt-3 h-11 w-full"
            />
          )}

          {row.details.length > 0 ? (
            <ul className="mt-3 flex flex-col gap-1.5">
              {row.details.map((detail, index) => (
                <li
                  key={index}
                  className="rounded-xl bg-bg px-3 py-2.5 text-[13px] leading-[1.45]"
                >
                  “{detail}”
                </li>
              ))}
            </ul>
          ) : null}

          {isPerson && photosFailed ? (
            <p className="mt-3 text-[13px] leading-[1.45] text-danger">
              We could not load their photos just now. Reload to try again.
            </p>
          ) : null}
        </>
      )}

      {state.status === "error" ? (
        <div
          role="alert"
          className="mt-3 rounded-input border border-danger px-3 py-2.5"
        >
          <p className="text-[13px] font-bold text-danger">{state.title}</p>
          <p className="mt-0.5 text-[13px] leading-[1.45] text-danger">
            {state.message}
          </p>
        </div>
      ) : null}

      <form action={formAction}>
        <input type="hidden" name={REPORT_FIELDS.tab} value={tab} />
        <input type="hidden" name={REPORT_FIELDS.itemType} value={row.item_type} />
        <input type="hidden" name={REPORT_FIELDS.subjectId} value={row.subject_id} />
        <input type="hidden" name={REPORT_FIELDS.trackId} value={row.track_id ?? ""} />

        {isPerson && !locked && photos.length > 0 ? (
          <>
            <h3 className="mt-3.5 text-[13px] font-extrabold text-muted">
              {first}’s photos
            </h3>
            <ul className="mt-2 flex flex-wrap gap-2">
              {photos.map((photo) => (
                <li key={photo.id} className="w-24">
                  {photo.url ? (
                    // eslint-disable-next-line @next/next/no-img-element -- signed, expiring URL
                    <img
                      loading="lazy"
                      decoding="async"
                      src={photo.url}
                      alt={`${row.label} photo ${photo.slot}`}
                      className="h-[116px] w-24 rounded-[10px] bg-surface-2 object-cover"
                    />
                  ) : (
                    <div
                      className="flex h-[116px] w-24 items-center justify-center rounded-[10px] bg-surface-2 px-1 text-center text-xs font-bold text-muted"
                      role="img"
                      aria-label={`${row.label} photo ${photo.slot}`}
                    >
                      {photo.takenDown ? "Taken down" : "Could not load"}
                    </div>
                  )}

                  {photo.takenDown ? (
                    <p className="mt-1.5 h-11 text-center text-xs font-bold leading-[44px] text-muted">
                      Taken down
                    </p>
                  ) : (
                    <ConfirmButton
                      variant="quiet"
                      name={REPORT_FIELDS.intent}
                      value={`take_down_photo:${photo.id}`}
                      label="Take down"
                      armedLabel="Tap again"
                      disabled={pending}
                    />
                  )}
                </li>
              ))}
            </ul>
          </>
        ) : null}

        <div className="mt-3 flex gap-2">
          {locked ? (
            <>
              <button
                type="button"
                disabled
                aria-disabled="true"
                className="h-11 flex-1 rounded-full bg-danger text-sm font-extrabold text-bg opacity-45"
              >
                {isPerson ? `Suspend` : "Take down track"}
              </button>
              <button
                type="button"
                disabled
                aria-disabled="true"
                className="h-11 flex-1 rounded-full border-2 border-border bg-bg text-sm font-bold text-text opacity-45"
              >
                Dismiss
              </button>
            </>
          ) : (
            <>
              {isPerson ? (
                <ConfirmButton
                  name={REPORT_FIELDS.intent}
                  value="suspend"
                  label={`Suspend ${first}`}
                  armedLabel={`Tap again to suspend ${first}`}
                  disabled={pending}
                />
              ) : (
                <ConfirmButton
                  name={REPORT_FIELDS.intent}
                  value="take_down_track"
                  label="Take down track"
                  armedLabel="Tap again to take it down"
                  disabled={pending}
                />
              )}

              <button
                type="submit"
                name={REPORT_FIELDS.intent}
                value={anyTakenDown ? "finish" : "dismiss"}
                disabled={pending}
                className="h-11 flex-1 rounded-full border-2 border-border bg-bg text-sm font-bold text-text transition-opacity disabled:opacity-60"
              >
                {pending ? "Working…" : anyTakenDown ? "Done" : "Dismiss"}
              </button>
            </>
          )}
        </div>
      </form>
    </li>
  );
}
