"use client";

import { useActionState } from "react";
import {
  createCampaign,
  type AdminState,
} from "@/app/admin/links/actions";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import {
  ADMIN_FIELDS,
  CAP_MAX,
  CAP_MIN,
  LABEL_MAX_LENGTH,
  SLUG_MAX_LENGTH,
} from "@/lib/referrals/constants";

const INITIAL: AdminState = { status: "idle" };

/**
 * A new campaign link.
 *
 * Only campaign links are made here. Member and artist links come from the
 * triggers in 0016 — every profile gets one, every artist gets one — and
 * create_campaign_link() is the only creating function the app can call.
 *
 * The slug is typed, not generated. A campaign link is meant to be readable in
 * a poster or a WhatsApp forward, and a reserved word is refused rather than
 * suffixed: an artist never chose their slug, so quietly appending characters
 * is kind, but a manager typed this one deliberately and needs to be told.
 */
export function NewLinkForm({ defaultCap }: { defaultCap: number | null }) {
  const [state, formAction, pending] = useActionState(createCampaign, INITIAL);

  const field = state.status === "error" ? state.field : undefined;

  return (
    <div className="mt-4 rounded-[20px] bg-surface-1 p-4">
      <h2 className="text-lg font-extrabold">New campaign link</h2>
      <p className="mt-1 text-[13px] leading-[1.45] text-muted">
        A campaign link belongs to the campus, not to you. Anyone holding the
        URL can join through it until its places run out or you switch it off.
      </p>

      {/*
        The banner carries only the refusals that belong to no single field —
        a reserved slug, a duplicate, manager_only. A field's own message is
        rendered under that field, and showing it in both places would read as
        two separate problems.
      */}
      {state.status === "error" && !state.field ? (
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
      ) : null}

      {state.status === "saved" ? (
        <div
          role="status"
          className="mt-4 rounded-input bg-surface-2 px-4 py-3"
        >
          <p className="text-[13px] leading-[1.45]">{state.message}</p>
        </div>
      ) : null}

      <form action={formAction} noValidate className="mt-4">
        <Label htmlFor="link-label">Name</Label>
        <Input
          id="link-label"
          name={ADMIN_FIELDS.label}
          type="text"
          placeholder="e.g. Freshers week"
          autoComplete="off"
          maxLength={LABEL_MAX_LENGTH}
          aria-invalid={field === ADMIN_FIELDS.label || undefined}
          aria-describedby={
            field === ADMIN_FIELDS.label ? "link-label-error" : undefined
          }
          className="font-medium"
          required
        />
        <FieldError
          id="link-label-error"
          show={field === ADMIN_FIELDS.label}
          state={state}
        />
        <p className="mt-1.5 text-xs leading-[1.45] text-muted">
          For you, on this screen. Nobody joining sees it.
        </p>

        <div className="mt-4">
          <Label htmlFor="link-slug">Slug</Label>
          <Input
            id="link-slug"
            name={ADMIN_FIELDS.slug}
            type="text"
            placeholder="e.g. freshers"
            autoComplete="off"
            autoCapitalize="none"
            spellCheck={false}
            maxLength={SLUG_MAX_LENGTH}
            aria-invalid={field === ADMIN_FIELDS.slug || undefined}
            aria-describedby={
              field === ADMIN_FIELDS.slug ? "link-slug-error" : undefined
            }
            className="font-bold lowercase"
            required
          />
          <FieldError
            id="link-slug-error"
            show={field === ADMIN_FIELDS.slug}
            state={state}
          />
          <p className="mt-1.5 text-xs leading-[1.45] text-muted">
            The end of the URL people open. Lowercase letters, numbers and
            hyphens.
          </p>
        </div>

        <div className="mt-4">
          <Label htmlFor="link-cap">Places</Label>
          <Input
            id="link-cap"
            name={ADMIN_FIELDS.maxJoins}
            type="number"
            inputMode="numeric"
            min={CAP_MIN}
            max={CAP_MAX}
            step={1}
            placeholder={defaultCap === null ? "" : String(defaultCap)}
            aria-invalid={field === ADMIN_FIELDS.maxJoins || undefined}
            aria-describedby={
              field === ADMIN_FIELDS.maxJoins ? "link-cap-error" : undefined
            }
            className="font-bold"
          />
          <FieldError
            id="link-cap-error"
            show={field === ADMIN_FIELDS.maxJoins}
            state={state}
          />
          <p className="mt-1.5 text-xs leading-[1.45] text-muted">
            {defaultCap === null
              ? "Leave blank for the campaign default."
              : `Leave blank for the campaign default of ${defaultCap}.`}
          </p>
        </div>

        <Button type="submit" size="lg" disabled={pending} className="mt-5 w-full">
          {pending ? "Creating…" : "Create link"}
        </Button>
      </form>
    </div>
  );
}

function FieldError({
  id,
  show,
  state,
}: {
  id: string;
  show: boolean;
  state: AdminState;
}) {
  if (!show || state.status !== "error") return null;

  return (
    <p id={id} className="mt-1.5 text-[13px] text-danger">
      {state.message}
    </p>
  );
}
