"use client";

import { useActionState, useEffect, useState } from "react";
import { AtSign, MessageSquare } from "lucide-react";
import {
  saveHandles,
  type HandlesState,
} from "@/app/(shell)/profile/handles/actions";
import { HANDLE_FIELDS } from "@/lib/matches/handles";

const IDLE: HandlesState = { status: "idle" };

/**
 * The two handle fields.
 *
 * The inputs are controlled, because React resets an uncontrolled form after an
 * action and a field that has just been refused should keep what was typed. On
 * a save the action returns the NORMALISED values, and they replace what is in
 * the boxes: somebody who typed 0803 123 4567 sees +2348031234567 afterwards,
 * which is how they learn what was stored.
 *
 * Both buttons submit the same form. "Clear both" carries intent=clear, which
 * the action reads before it looks at either field, so a half-typed or invalid
 * value cannot block somebody withdrawing their handles.
 */
export function HandlesForm({
  initialWhatsapp,
  initialInstagram,
}: {
  initialWhatsapp: string | null;
  initialInstagram: string | null;
}) {
  const [state, formAction, pending] = useActionState(saveHandles, IDLE);

  const [whatsapp, setWhatsapp] = useState(initialWhatsapp ?? "");
  const [instagram, setInstagram] = useState(initialInstagram ?? "");

  useEffect(() => {
    if (state.status === "saved") {
      setWhatsapp(state.whatsapp ?? "");
      setInstagram(state.instagram ?? "");
    }
  }, [state]);

  const whatsappError =
    state.status === "error" && state.field === "whatsapp" ? state.message : null;
  const instagramError =
    state.status === "error" && state.field === "instagram"
      ? state.message
      : null;
  const formError =
    state.status === "error" && state.field === "form" ? state.message : null;

  return (
    <form action={formAction} className="mt-4">
      <div>
        <label htmlFor="wa" className="block text-sm font-extrabold">
          WhatsApp number
        </label>
        <div
          className={[
            "mt-2 flex h-[52px] items-center gap-2 rounded-input border-2 bg-bg px-3.5",
            whatsappError ? "border-danger" : "border-border",
          ].join(" ")}
        >
          <MessageSquare
            aria-hidden="true"
            size={20}
            strokeWidth={2.2}
            className="shrink-0 text-muted"
          />
          <input
            id="wa"
            name={HANDLE_FIELDS.whatsapp}
            type="tel"
            inputMode="tel"
            autoComplete="tel"
            value={whatsapp}
            onChange={(event) => setWhatsapp(event.target.value)}
            aria-invalid={whatsappError ? true : undefined}
            aria-describedby={whatsappError ? "wa-hint wa-err" : "wa-hint"}
            className="min-w-0 flex-1 bg-transparent text-base font-bold text-text outline-none"
          />
        </div>
        {whatsappError ? (
          <p id="wa-err" role="alert" className="mt-1.5 text-[13px] text-danger">
            {whatsappError}
          </p>
        ) : null}
        <p id="wa-hint" className="mt-1.5 text-xs leading-[1.4] text-muted">
          International format, starting with +. Nigerian numbers start +234,
          and a number starting 0 is changed to match.
        </p>
      </div>

      <div className="mt-4">
        <label htmlFor="ig" className="block text-sm font-extrabold">
          Instagram
        </label>
        <div
          className={[
            "mt-2 flex h-[52px] items-center gap-2 rounded-input border-2 bg-bg px-3.5",
            instagramError ? "border-danger" : "border-border",
          ].join(" ")}
        >
          <AtSign
            aria-hidden="true"
            size={20}
            strokeWidth={2.2}
            className="shrink-0 text-muted"
          />
          <input
            id="ig"
            name={HANDLE_FIELDS.instagram}
            type="text"
            autoComplete="off"
            autoCapitalize="none"
            spellCheck={false}
            value={instagram}
            onChange={(event) => setInstagram(event.target.value)}
            aria-invalid={instagramError ? true : undefined}
            aria-describedby={instagramError ? "ig-hint ig-err" : "ig-hint"}
            className="min-w-0 flex-1 bg-transparent text-base font-bold text-text outline-none"
          />
        </div>
        {instagramError ? (
          <p id="ig-err" role="alert" className="mt-1.5 text-[13px] text-danger">
            {instagramError}
          </p>
        ) : null}
        <p id="ig-hint" className="mt-1.5 text-xs leading-[1.4] text-muted">
          Letters, numbers, dots and underscores. Up to 30.
        </p>
      </div>

      {formError ? (
        <p role="alert" className="mt-4 text-[13px] text-danger">
          {formError}
        </p>
      ) : null}

      {state.status === "saved" ? (
        <p role="status" className="mt-4 text-[13px] font-bold text-accent-text">
          Saved.
        </p>
      ) : null}

      <button
        type="submit"
        disabled={pending}
        className="mt-6 h-[52px] w-full rounded-full bg-accent-fill text-[15px] font-extrabold text-on-accent disabled:opacity-60"
      >
        {pending ? "Saving…" : "Save"}
      </button>

      <button
        type="submit"
        name={HANDLE_FIELDS.intent}
        value="clear"
        disabled={pending}
        className="mx-auto mt-2 flex h-11 items-center px-3 text-sm font-bold text-muted underline disabled:opacity-60"
      >
        Clear both
      </button>
    </form>
  );
}
