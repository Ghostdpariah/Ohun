import type { Metadata } from "next";
import { signOut } from "@/app/settings/actions";

export const metadata: Metadata = {
  title: "Account suspended",
};

/**
 * What a suspended member sees, and the only screen they can reach (the gate is
 * in src/proxy.ts).
 *
 * It states THE FACT and nothing else. No reason, no mention of a report, no
 * who and no when: the ruling (docs/DECISIONS.md, Safety (M5) 11) is that a
 * suspended member is told they are suspended and how to contest it, and a
 * reason on a screen is a reason somebody will argue with on a screen. The way
 * to contest is the reply-to of the email, which is why the copy points there.
 *
 * It reads nothing from the database. A suspended member is not is_member()
 * (0030), so a call from here would be refused, and a page that calls the very
 * thing that is refusing them is a page that cannot say so. Sign out is the one
 * action: it clears the session and does not need a profile.
 */
export default function SuspendedPage() {
  return (
    <div className="mx-auto flex min-h-dvh w-full max-w-[480px] flex-col justify-center bg-bg px-5 pb-[max(2.5rem,env(safe-area-inset-bottom))] pt-[env(safe-area-inset-top)]">
      <h1 className="text-[26px] font-extrabold leading-[1.15] tracking-[-0.5px]">
        Your account is suspended
      </h1>

      <p className="mt-3 text-[15px] leading-[1.5] text-muted">
        While it’s suspended, nobody on Ohun can see your profile, photos or
        music.
      </p>

      <p className="mt-3 text-[15px] leading-[1.5] text-muted">
        We emailed the address you sign in with. Reply to that email if you
        think this is a mistake.
      </p>

      <p className="mt-3 text-[15px] leading-[1.5] text-muted">
        To request account deletion, reply to the suspension email.
      </p>

      <form action={signOut} className="mt-8">
        <button
          type="submit"
          className="h-[var(--h-button-lg)] w-full rounded-full border-2 border-border bg-bg text-[15px] font-bold text-text"
        >
          Sign out
        </button>
      </form>
    </div>
  );
}
