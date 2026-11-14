"use client";

import { useActionState, useState } from "react";
import { AtSign, MessageSquare } from "lucide-react";
import {
  saveHandles,
  type HandlesState,
} from "@/app/(shell)/profile/handles/actions";
import {
  HANDLE_FIELDS,
  HANDLES_FROM_MATCHES,
} from "@/lib/matches/handles";

const IDLE: HandlesState = { status: "idle" };

/**
 * The two handle fields.
 *
 * The inputs are controlled, because React resets an uncontrolled form after an
 * action and a field that has just been refused should keep what was typed.
 *
 * A SUCCESSFUL save does not come back here at all: the action redirects to
 * where the member came from. Only a refusal returns, with the message under the
 * field and the typed values still in the boxes.
 *
 * `from` says where that was. It is passed through as a hidden field and the
 * action only ever compares it, so it cannot choose a destination.
 *
 * Both buttons submit the same form. "Clear both" carries intent=clear, which
 * the action reads before it looks at either field, so a half-typed or invalid
 * value cannot block somebody withdrawing their handles.
 */
export function HandlesForm({
  initialWhatsapp,
  initialInstagram,
  from,
}: {
  initialWhatsapp: string | null;
  initialInstagram: string | null;
  /** "matches" when the member arrived from /matches, otherwise null. */
  from: typeof HANDLES_FROM_MATCHES | null;
}) {
  const [state, formAction, pending] = useActionState(saveHandles, IDLE);

  const [whatsapp, setWhatsapp] = useState(initialWhatsapp ?? "");
  const [instagram, setInstagram] = useState(initialInstagram ?? "");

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
      {from ? (
        <input type="hidden" name={HANDLE_FIELDS.from} value={from} />
      ) : null}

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
