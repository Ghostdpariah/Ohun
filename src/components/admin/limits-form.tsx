"use client";

import { useActionState } from "react";
import { saveLimits, saveTermsVersion } from "@/app/admin/limits/actions";
import type { AdminState } from "@/lib/referrals/admin-form";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import {
  ADMIN_FIELDS,
  LIMIT_RANGES,
  TERMS_VERSION_MAX_LENGTH,
  type AdminFieldName,
  type AppLimits,
} from "@/lib/referrals/constants";

const INITIAL: AdminState = { status: "idle" };

/**
 * The two admin-only writes, as two forms.
 *
 * They are separate because the functions behind them are separate, and that
 * separation is the point: set_terms_version() sends every member back through
 * the consent interstitial, which is not something to do by accident while
 * raising a cap. Keeping them in one form would undo in the UI what 0018 was
 * careful to split in the database.
 *
 * Neither form is a permission check. update_limits() and set_terms_version()
 * both raise admin_only, so a manager who reached these inputs some other way
 * gets the same refusal rendered as copy.
 */

export function LimitsForm({ limits }: { limits: AppLimits }) {
  const [state, formAction, pending] = useActionState(saveLimits, INITIAL);

  const field = state.status === "error" ? state.field : undefined;

  return (
    <form action={formAction} noValidate className="mt-4">
      <Result state={state} />

      {/*
        Prefilled from get_limits() and submitted whole, including the switch.
        update_limits() accepts null for p_signups_open to mean "leave it
        alone", and this form has no use for that: it is showing every value and
        sending every value back.
      */}
      <label className="flex items-start gap-3 py-2">
        <input
          type="checkbox"
          name={ADMIN_FIELDS.signupsOpen}
          value="1"
          defaultChecked={limits.signups_open}
          className="mt-0.5 size-7 shrink-0 rounded-lg accent-accent-fill"
        />
        <span className="text-sm leading-[1.5]">
          <span className="font-bold">Sign-ups are open</span>
          <span className="mt-0.5 block text-[13px] text-muted">
            Unticked, no link lets anybody in — every join is refused with
            signups_closed.
          </span>
        </span>
      </label>

      <NumberField
        id="limit-members"
        name={ADMIN_FIELDS.maxMembers}
        label="Members"
        hint="The whole campus. A join is refused once this many profiles exist."
        value={limits.max_members}
        range={LIMIT_RANGES.maxMembers}
        state={state}
        invalid={field === ADMIN_FIELDS.maxMembers}
      />

      <NumberField
        id="limit-per-day"
        name={ADMIN_FIELDS.maxJoinsPerDay}
        label="Joins per day"
        hint="Counted from midnight in Lagos, across every link."
        value={limits.max_joins_per_day}
        range={LIMIT_RANGES.maxJoinsPerDay}
        state={state}
        invalid={field === ADMIN_FIELDS.maxJoinsPerDay}
      />

      <NumberField
        id="limit-member-default"
        name={ADMIN_FIELDS.memberLinkMaxJoins}
        label="Member link default"
        hint="Places on each member's own link."
        value={limits.member_link_max_joins}
        range={LIMIT_RANGES.memberLinkMaxJoins}
        state={state}
        invalid={field === ADMIN_FIELDS.memberLinkMaxJoins}
      />

      <NumberField
        id="limit-artist-default"
        name={ADMIN_FIELDS.artistLinkMaxJoins}
        label="Artist link default"
        hint="Places on each artist's link."
        value={limits.artist_link_max_joins}
        range={LIMIT_RANGES.artistLinkMaxJoins}
        state={state}
        invalid={field === ADMIN_FIELDS.artistLinkMaxJoins}
      />

      <NumberField
        id="limit-campaign-default"
        name={ADMIN_FIELDS.campaignDefaultMaxJoins}
        label="Campaign default"
        hint="What a new campaign link starts at. Existing ones are never changed."
        value={limits.campaign_default_max_joins}
        range={LIMIT_RANGES.campaignDefaultMaxJoins}
        state={state}
        invalid={field === ADMIN_FIELDS.campaignDefaultMaxJoins}
      />

      {/*
        The propagation rule is the one thing here nobody guesses, so it is
        stated rather than left in the migration.
      */}
      <p className="mt-4 text-xs leading-[1.5] text-muted">
        Changing the member or artist default also rewrites every link of that
        kind still sitting on the old number. Links whose places you set by hand
        keep them, and campaign links are never touched.
      </p>

      <Button type="submit" size="lg" disabled={pending} className="mt-4 w-full">
        {pending ? "Saving…" : "Save limits"}
      </Button>
    </form>
  );
}

export function TermsVersionForm({ current }: { current: string }) {
  const [state, formAction, pending] = useActionState(
    saveTermsVersion,
    INITIAL,
  );

  const invalid =
    state.status === "error" && state.field === ADMIN_FIELDS.termsVersion;

  return (
    <form action={formAction} noValidate className="mt-6 border-t border-border pt-5">
      <h3 className="text-base font-extrabold">Terms version</h3>
      <p className="mt-1 text-[13px] leading-[1.45] text-muted">
        Publishing a new version asks every member to agree again the next time
        they open Ohun. Change it only when the wording at /terms has actually
        changed — the version is what their consent is recorded against.
      </p>

      <Result state={state} />

      {/*
        The current version travels as a hidden field so the action can refuse a
        publish that changes nothing. Client-supplied, like every field: it
        stops a pointless write, it does not guard anything.
      */}
      <input
        type="hidden"
        name={ADMIN_FIELDS.currentTermsVersion}
        value={current}
      />

      <div className="mt-4">
        <Label htmlFor="terms-version">New version</Label>
        <Input
          id="terms-version"
          name={ADMIN_FIELDS.termsVersion}
          type="text"
          autoComplete="off"
          spellCheck={false}
          maxLength={TERMS_VERSION_MAX_LENGTH}
          defaultValue={current}
          aria-invalid={invalid || undefined}
          aria-describedby={invalid ? "terms-version-error" : undefined}
          className="font-bold"
          required
        />
        {invalid && state.status === "error" ? (
          <p id="terms-version-error" className="mt-1.5 text-[13px] text-danger">
            {state.message}
          </p>
        ) : null}
        <p className="mt-1.5 text-xs leading-[1.45] text-muted">
          Currently {current}.
        </p>
      </div>

      <Button
        type="submit"
        size="lg"
        variant="outline"
        disabled={pending}
        className="mt-4 w-full"
      >
        {pending ? "Publishing…" : "Publish new version"}
      </Button>
    </form>
  );
}

function NumberField({
  id,
  name,
  label,
  hint,
  value,
  range,
  state,
  invalid,
}: {
  id: string;
  name: AdminFieldName;
  label: string;
  hint: string;
  value: number;
  range: { min: number; max: number };
  state: AdminState;
  invalid: boolean;
}) {
  return (
    <div className="mt-4">
      <Label htmlFor={id}>{label}</Label>
      <Input
        id={id}
        name={name}
        type="number"
        inputMode="numeric"
        min={range.min}
        max={range.max}
        step={1}
        defaultValue={value}
        aria-invalid={invalid || undefined}
        aria-describedby={invalid ? `${id}-error` : undefined}
        className="font-bold"
        required
      />
      {invalid && state.status === "error" ? (
        <p id={`${id}-error`} className="mt-1.5 text-[13px] text-danger">
          {state.message}
        </p>
      ) : null}
      <p className="mt-1.5 text-xs leading-[1.45] text-muted">{hint}</p>
    </div>
  );
}

/** A form's own result. Field refusals render under their field instead. */
function Result({ state }: { state: AdminState }) {
  if (state.status === "error" && !state.field) {
    return (
      <div
        role="alert"
        className="mt-4 rounded-input border border-danger px-4 py-3"
      >
        {state.title ? (
          <p className="text-sm font-bold text-danger">{state.title}</p>
        ) : null}
        <p className="text-[13px] leading-[1.45] text-danger">
          {state.message}
        </p>
      </div>
    );
  }

  if (state.status === "saved") {
    return (
      <div role="status" className="mt-4 rounded-input bg-surface-2 px-4 py-3">
        <p className="text-[13px] leading-[1.45]">{state.message}</p>
      </div>
    );
  }

  return null;
}
