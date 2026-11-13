"use client";

import { useActionState } from "react";
import { applyToBeArtist, type ApplyState } from "@/app/become-artist/actions";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { APPLY_FIELDS, MAX_ARTIST_NAME } from "@/lib/artists/constants";

const INITIAL: ApplyState = { status: "idle" };

/**
 * Name, one confirmation, one button.
 *
 * The field is deliberately empty for somebody applying again. A declined
 * application is quite often declined BECAUSE of the name, and a pre-filled
 * value is an invitation to send the same one back. The page says what they
 * asked for last time, just above this.
 *
 * The confirmation is not a verification of anything. It records what the
 * person told us about their own rights, which is all a form can do — nothing
 * in Ohun checks it, and nothing in the copy claims otherwise.
 */
export function ApplyForm({ again = false }: { again?: boolean }) {
  const [state, formAction, pending] = useActionState(
    applyToBeArtist,
    INITIAL,
  );

  const error = state.status === "error" ? state : null;

  return (
    <form action={formAction} noValidate className="mt-5">
      <label
        htmlFor={APPLY_FIELDS.artistName}
        className="block text-sm font-bold"
      >
        Your artist name
      </label>
      <p className="mt-1 text-[13px] leading-[1.45] text-muted">
        What goes above your tracks. It does not have to be your real name.
      </p>

      <Input
        id={APPLY_FIELDS.artistName}
        name={APPLY_FIELDS.artistName}
        placeholder="e.g. Kemi O."
        maxLength={MAX_ARTIST_NAME}
        autoComplete="off"
        aria-invalid={error?.field === "name" || undefined}
        aria-describedby={error ? "apply-error" : undefined}
        className="mt-2 text-[15px] font-bold"
      />

      <label className="mt-4 flex items-start gap-3 py-2">
        <input
          type="checkbox"
          name={APPLY_FIELDS.rightsConfirmed}
          value="1"
          aria-invalid={error?.field === "consent" || undefined}
          className="mt-0.5 size-7 shrink-0 rounded-lg accent-accent-fill"
        />
        <span className="text-sm leading-[1.5]">
          I made the music I will upload, or I have permission from whoever
          did.
        </span>
      </label>

      {error ? (
        <div
          id="apply-error"
          role="alert"
          className="mt-3 rounded-input border border-danger px-4 py-3"
        >
          <p className="text-sm font-bold text-danger">{error.title}</p>
          <p className="mt-0.5 text-[13px] leading-[1.45] text-danger">
            {error.message}
          </p>
        </div>
      ) : null}

      <Button type="submit" size="lg" disabled={pending} className="mt-5 w-full">
        {pending ? "Sending…" : again ? "Apply again" : "Apply"}
      </Button>
    </form>
  );
}
