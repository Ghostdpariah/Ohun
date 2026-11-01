"use client";

import { useActionState } from "react";
import {
  updateDisplayName,
  type FormState,
} from "@/app/(shell)/profile/actions";
import { Button } from "@/components/ui/button";
import { Input } from "@/components/ui/input";
import { MAX_DISPLAY_NAME } from "@/lib/profile/constants";

const INITIAL: FormState = { status: "idle" };

/**
 * The only thing shown until the person picks a name.
 *
 * The field is deliberately empty: the name generated at sign-up is derived
 * from their email address and must never be displayed, not even as a
 * pre-filled value they might keep by tapping Save.
 */
export function NameStep() {
  const [state, formAction, pending] = useActionState(
    updateDisplayName,
    INITIAL,
  );

  return (
    <section className="mt-2 rounded-[20px] bg-surface-1 p-4">
      <h2 className="text-lg font-extrabold">What should we call you?</h2>
      <p className="mt-1 text-[13px] leading-[1.45] text-muted">
        This is the name other students see. You can change it later.
      </p>

      <form action={formAction} className="mt-3">
        <label htmlFor="display_name" className="sr-only">
          Display name
        </label>
        <Input
          id="display_name"
          name="display_name"
          placeholder="Your name"
          maxLength={MAX_DISPLAY_NAME}
          autoComplete="nickname"
          autoFocus
          aria-invalid={state.status === "error" || undefined}
          aria-describedby={state.status === "error" ? "name-error" : undefined}
          className="text-[15px] font-bold"
        />

        {state.status === "error" ? (
          <p
            id="name-error"
            role="alert"
            className="mt-1.5 text-[13px] leading-[1.4] text-danger"
          >
            {state.message}
          </p>
        ) : null}

        <Button
          type="submit"
          size="lg"
          className="mt-3 w-full"
          disabled={pending}
        >
          {pending ? "Saving…" : "Save my name"}
        </Button>
      </form>
    </section>
  );
}
