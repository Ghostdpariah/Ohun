"use client";

import { useActionState, useState } from "react";
import { Lock } from "lucide-react";
import { saveIntents, type FormState } from "@/app/(shell)/profile/actions";
import { Button } from "@/components/ui/button";
import { chipClass } from "@/lib/profile/chip";
import {
  INTENTS,
  INTENT_LABELS,
  MAX_INTENTS,
  MUTUAL_ONLY_INTENT,
  type Intent,
} from "@/lib/profile/constants";

const INITIAL: FormState = { status: "idle" };

/**
 * The only thing shown once somebody has a name but has chosen no intents.
 *
 * The second of the three states /profile can be in, and the same shape as
 * NameStep: it replaces the page rather than sitting on it, because the gate
 * in src/proxy.ts has just sent the person here to do one thing and a full
 * profile screen does not say what that thing is.
 *
 * ---- why this holds a selection instead of writing per tap ----------------
 *
 * TasteChips writes on every tap, which is right for an editor and wrong
 * here: the first tap would make intents non-empty, /profile would re-render
 * into its third state, and the step would disappear halfway through
 * choosing. So the picks live in component state and one submit writes them.
 *
 * That makes this the one part of the taste UI that needs JavaScript. It is a
 * fair trade for a screen nobody sees twice, and the server validates the
 * whole array again regardless — the client cannot write anything by holding
 * state.
 */
export function IntentStep() {
  const [state, formAction, pending] = useActionState(saveIntents, INITIAL);
  const [picked, setPicked] = useState<Intent[]>([]);

  const atMax = picked.length >= MAX_INTENTS;

  function toggle(intent: Intent) {
    setPicked((current) => {
      if (current.includes(intent)) {
        return current.filter((item) => item !== intent);
      }

      // Belt for the disabled attribute below. Nothing is lost by refusing
      // here too, and a tap that silently did nothing would be worse than a
      // chip that visibly cannot be tapped.
      return current.length >= MAX_INTENTS ? current : [...current, intent];
    });
  }

  return (
    <section className="mt-2 rounded-[20px] bg-surface-1 p-4">
      <h2 className="text-lg font-extrabold">What are you here for?</h2>

      <div className="mt-3 flex items-baseline justify-between">
        <p className="text-[13px] text-muted">Pick what fits.</p>
        <span className="text-[13px] text-muted">
          {picked.length} of {MAX_INTENTS}
        </span>
      </div>

      <form action={formAction} className="mt-2.5">
        <div className="flex flex-wrap gap-2">
          {INTENTS.map((intent) => {
            const selected = picked.includes(intent);
            const blocked = !selected && atMax;

            return (
              <button
                key={intent}
                type="button"
                onClick={() => toggle(intent)}
                aria-pressed={selected}
                disabled={blocked}
                className={chipClass(selected, blocked)}
              >
                {intent === MUTUAL_ONLY_INTENT ? (
                  <Lock aria-hidden="true" size={16} strokeWidth={2.5} />
                ) : null}
                {INTENT_LABELS[intent]}
              </button>
            );
          })}
        </div>

        {/*
          The padlock needs a sentence or it is a mystery glyph, and this is
          the screen where it matters most: it is the moment somebody decides
          whether to pick that one at all.
        */}
        <p className="mt-3 text-[13px] leading-[1.45] text-muted">
          “{INTENT_LABELS[MUTUAL_ONLY_INTENT]}” stays hidden unless the other
          person picks it too. The rest are shown on your profile.
        </p>

        {/*
          The selection travels as hidden fields rather than as checkboxes, so
          the chips keep the look they have on the profile screen. The server
          reads them with getAll and validates every one against INTENTS.
        */}
        {picked.map((intent) => (
          <input key={intent} type="hidden" name="intent" value={intent} />
        ))}

        {state.status === "error" ? (
          <p
            role="alert"
            className="mt-3 text-[13px] leading-[1.4] text-danger"
          >
            {state.message}
          </p>
        ) : null}

        <Button
          type="submit"
          size="lg"
          className="mt-4 w-full"
          disabled={pending || picked.length === 0}
        >
          {pending ? "Saving…" : "Continue"}
        </Button>
      </form>

      <p className="mt-2.5 text-center text-[13px] text-muted">
        You can change these any time.
      </p>
    </section>
  );
}
