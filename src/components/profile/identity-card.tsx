"use client";

import { useActionState, useEffect, useState } from "react";
import { updateDisplayName, type FormState } from "@/app/(shell)/profile/actions";
import { Avatar } from "@/components/avatar";
import { VerifiedBadge } from "@/components/profile/verified-badge";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { MAX_DISPLAY_NAME } from "@/lib/profile/constants";

const INITIAL: FormState = { status: "idle" };

type IdentityCardProps = {
  displayName: string;
  photoUrl: string | null;
  /** Fresh profile with the generated name: open the editor immediately. */
  startEditing: boolean;
};

export function IdentityCard({
  displayName,
  photoUrl,
  startEditing,
}: IdentityCardProps) {
  const [editing, setEditing] = useState(startEditing);
  const [state, formAction, pending] = useActionState(
    updateDisplayName,
    INITIAL,
  );

  // Close the editor once the server confirms the new name.
  useEffect(() => {
    if (state.status === "saved") setEditing(false);
  }, [state]);

  return (
    <section className="mt-2 flex items-start gap-3.5 rounded-[20px] bg-surface-1 p-4">
      <Avatar
        name={displayName}
        src={photoUrl}
        size={64}
        className="bg-accent-fill text-on-accent"
      />

      {editing ? (
        <form action={formAction} className="min-w-0 flex-1">
          <label htmlFor="display_name" className="sr-only">
            Display name
          </label>
          <Input
            id="display_name"
            name="display_name"
            defaultValue={displayName}
            maxLength={MAX_DISPLAY_NAME}
            autoComplete="nickname"
            className="h-11 text-[15px] font-bold"
            aria-invalid={state.status === "error" || undefined}
          />

          {state.status === "error" ? (
            <p className="mt-1.5 text-[13px] leading-[1.4] text-danger">
              {state.message}
            </p>
          ) : null}

          <div className="mt-2 flex gap-2">
            <Button type="submit" size="sm" disabled={pending}>
              {pending ? "Saving…" : "Save"}
            </Button>
            <Button
              type="button"
              size="sm"
              variant="ghost"
              onClick={() => setEditing(false)}
              disabled={pending}
            >
              Cancel
            </Button>
          </div>
        </form>
      ) : (
        <>
          <div className="min-w-0 flex-1">
            <p className="truncate text-lg font-extrabold">{displayName}</p>
            <p className="mt-1 flex items-center gap-1.5 text-[12px] font-extrabold tracking-[0.3px] text-accent-text">
              <VerifiedBadge />
              OAU verified
            </p>
          </div>

          <button
            type="button"
            onClick={() => setEditing(true)}
            className="h-11 shrink-0 rounded-full bg-surface-2 px-4 text-sm font-bold text-text transition-colors hover:bg-surface-3"
          >
            Edit
          </button>
        </>
      )}
    </section>
  );
}
