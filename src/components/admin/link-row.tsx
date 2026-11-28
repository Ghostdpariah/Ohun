"use client";

import { useActionState } from "react";
import { ShareControls } from "@/components/share/share-controls";
import {
  changeCap,
  toggleActive,
  type AdminState,
} from "@/app/admin/links/actions";
import {
  ADMIN_FIELDS,
  CAP_MAX,
  CAP_MIN,
  LINK_KIND_LABELS,
  type AdminLinkRow,
} from "@/lib/referrals/constants";
import { cn } from "@/lib/utils";

const INITIAL: AdminState = { status: "idle" };

/**
 * One link on the manager screen: its counts, its switch, and its cap.
 *
 * Two forms, two useActionState hooks, and each reports next to itself. The
 * alternative — plain actions redirecting with ?error=, the pattern the profile
 * toggles use — would put "a cap is 1 to 5000" in a banner at the top of a list
 * of twenty rows with no way to tell which row it came from.
 *
 * The cap editor is always open rather than behind a disclosure. A manager on
 * this screen is here to change something, and a disclosure would cost a tap
 * and a round trip before they could.
 */
export function LinkRow({
  link,
  displayUrl,
  changedOn,
  shareUrl,
  whatsAppUrl,
  shareText,
  signupsPaused,
}: {
  link: AdminLinkRow;
  /**
   * "ohun.ng/join/<slug>", built on the server. Null for a member link, whose
   * URL belongs to the member and is not a manager's to hand out — and whose
   * slug is already the heading.
   */
  displayUrl: string | null;
  /**
   * updated_at, already formatted. Null when nobody has touched the link.
   *
   * Formatted by the page rather than here: Intl in a client component has to
   * produce byte-identical output on the server and in the browser or React
   * reports a hydration mismatch, and nothing about a date makes that worth
   * risking.
   */
  changedOn: string | null;
  /** The full https address: what Copy copies and the share sheet sends. */
  shareUrl: string;
  /** wa.me with the message and the address in it. */
  whatsAppUrl: string;
  /** The message without the address, for the share sheet. */
  shareText: string;
  /** True while sign-ups are paused for everybody: every link is dead then. */
  signupsPaused: boolean;
}) {
  const [switchState, switchAction, switchPending] = useActionState(
    toggleActive,
    INITIAL,
  );
  const [capState, capAction, capPending] = useActionState(changeCap, INITIAL);

  /*
    A member link's label is the literal word "Member" (0016) — the name is
    deliberately kept out of the row so it cannot leak — so the slug is the only
    thing that identifies it here. An artist link's label is the artist's name,
    which 0009 checks for control characters and length and NOT for markup: it
    is rendered as a JSX text child, which React escapes.
  */
  const heading = link.kind === "member" ? link.slug : link.label;

  const used = Math.min(link.joins, link.max_joins);
  const percent =
    link.max_joins > 0 ? Math.round((used / link.max_joins) * 100) : 0;
  const full = link.joins >= link.max_joins;

  // Why a link would not take a join right now. Said above the share buttons so
  // that nobody shares a dead link without knowing; the buttons stay, because a
  // link that is switched on again in a minute is still the one to send.
  const deadReasons = [
    !link.active ? "It is switched off." : null,
    full ? "All its places are taken." : null,
    signupsPaused ? "Sign-ups are paused for everybody." : null,
  ].filter((reason): reason is string => reason !== null);

  const share = (
    <div className="mt-3">
      {deadReasons.length > 0 ? (
        <p className="mb-2 rounded-input border border-danger px-3 py-2 text-[13px] leading-[1.45] text-danger">
          <span className="font-bold">
            This link isn&rsquo;t taking joins right now.
          </span>{" "}
          {deadReasons.join(" ")}
        </p>
      ) : null}
      <ShareControls
        url={shareUrl}
        whatsAppUrl={whatsAppUrl}
        title={heading}
        text={shareText}
        prominent={link.kind === "campaign"}
      />
    </div>
  );

  const capInvalid =
    capState.status === "error" && capState.field === ADMIN_FIELDS.maxJoins;

  return (
    <div className="mt-3 rounded-[20px] bg-surface-1 p-4">
      <div className="flex items-center gap-2.5">
        <div className="min-w-0 flex-1">
          <div className="flex items-center gap-2">
            <span className="truncate text-base font-extrabold">{heading}</span>
            <span className="shrink-0 rounded-full bg-surface-2 px-2.5 py-[3px] text-xs font-bold">
              {LINK_KIND_LABELS[link.kind]}
            </span>
          </div>

          <p className="mt-1 text-[13px] text-muted">
            {link.joins} joined · {link.active_7d} active this week
          </p>

          {/* A campaign link has no owner, so only a member or an artist is
              kept from inviting anyone when theirs is off. */}
          {!link.active && link.kind !== "campaign" ? (
            <p className="mt-1 text-[13px] leading-[1.45] text-muted">
              This person can&rsquo;t invite anyone while it&rsquo;s off.
            </p>
          ) : null}

          {displayUrl ? (
            <p className="mt-1 break-all text-xs text-muted">{displayUrl}</p>
          ) : null}
        </div>

        {/*
          The switch sends the value it wants, not a checkbox's presence: an
          unticked checkbox is absent from the payload and so cannot say "off".
          The button is 44px tall around a 28px track, which is the design's
          switch inside the minimum touch target.
        */}
        <form action={switchAction} className="shrink-0">
          <input type="hidden" name={ADMIN_FIELDS.linkId} value={link.id} />
          <input
            type="hidden"
            name={ADMIN_FIELDS.active}
            value={link.active ? "0" : "1"}
          />
          <button
            type="submit"
            role="switch"
            aria-checked={link.active}
            aria-label={`${heading}: ${link.active ? "active" : "switched off"}`}
            disabled={switchPending}
            className="flex h-11 w-12 items-center justify-center disabled:opacity-50"
          >
            <span
              aria-hidden="true"
              className={cn(
                "relative block h-7 w-12 rounded-full transition-colors",
                link.active ? "bg-accent-fill" : "bg-surface-3",
              )}
            >
              <span
                className={cn(
                  "absolute top-[3px] size-[22px] rounded-full transition-all",
                  link.active
                    ? "right-[3px] bg-on-accent"
                    : "left-[3px] bg-muted",
                )}
              />
            </span>
          </button>
        </form>
      </div>

      {/* A campaign link exists to be handed out, so its buttons come first. */}
      {link.kind === "campaign" ? share : null}

      <div className="mt-3">
        <div
          role="progressbar"
          aria-valuenow={used}
          aria-valuemin={0}
          aria-valuemax={link.max_joins}
          aria-label={`${heading}: places used`}
          className="h-2 overflow-hidden rounded-full bg-surface-3"
        >
          <div
            className="h-2 rounded-full bg-accent-fill"
            style={{ width: `${percent}%` }}
          />
        </div>
        <p className="mt-1.5 text-xs text-muted">
          {link.joins} of {link.max_joins} places
          {full ? " — full" : null}
        </p>
      </div>

      <form action={capAction} className="mt-3 flex items-end gap-2">
        <input type="hidden" name={ADMIN_FIELDS.linkId} value={link.id} />

        <div className="flex-1">
          <label
            htmlFor={`cap-${link.id}`}
            className="mb-1.5 block text-xs font-bold text-muted"
          >
            Places
          </label>
          {/*
            Not the shared Input: that one is 56px tall for a signup field, and
            five of them down a list of links is a different screen. 44px keeps
            the minimum touch target.
          */}
          <input
            id={`cap-${link.id}`}
            name={ADMIN_FIELDS.maxJoins}
            type="number"
            inputMode="numeric"
            min={CAP_MIN}
            max={CAP_MAX}
            step={1}
            defaultValue={link.max_joins}
            aria-invalid={capInvalid || undefined}
            aria-describedby={capInvalid ? `cap-${link.id}-error` : undefined}
            className="h-11 w-full rounded-input border-2 border-border bg-surface-1 px-3 text-base font-bold text-text outline-none transition-colors focus-visible:border-accent-text aria-invalid:border-danger"
          />
        </div>

        <button
          type="submit"
          disabled={capPending}
          className="h-11 shrink-0 rounded-button bg-surface-2 px-5 text-sm font-extrabold text-text transition-colors hover:bg-surface-3 disabled:opacity-50"
        >
          {capPending ? "Saving…" : "Set"}
        </button>
      </form>

      <Feedback state={capState} id={`cap-${link.id}-error`} />
      <Feedback state={switchState} />

      {link.kind !== "campaign" ? share : null}

      {changedOn ? (
        <p className="mt-2 text-xs text-muted">Last changed {changedOn}.</p>
      ) : null}
    </div>
  );
}

/** One line of result, in the row that produced it. */
function Feedback({ state, id }: { state: AdminState; id?: string }) {
  if (state.status === "error") {
    return (
      <p id={id} role="alert" className="mt-2 text-[13px] leading-[1.45] text-danger">
        {state.title ? <span className="font-bold">{state.title}. </span> : null}
        {state.message}
      </p>
    );
  }

  if (state.status === "saved") {
    return (
      <p role="status" className="mt-2 text-[13px] leading-[1.45] text-muted">
        {state.message}
      </p>
    );
  }

  return null;
}
