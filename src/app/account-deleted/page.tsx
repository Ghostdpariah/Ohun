import type { Metadata } from "next";
import Link from "next/link";

export const metadata: Metadata = {
  title: "Account deleted",
  robots: { index: false },
};

/**
 * Where a member lands after deleting their account. Public, because by then they have
 * no session (src/proxy.ts lists it). It reads nothing and says only what is now true.
 */
export default function AccountDeletedPage() {
  return (
    <div className="mx-auto flex min-h-dvh w-full max-w-[480px] flex-col justify-center bg-bg px-5 pb-[max(2.5rem,env(safe-area-inset-bottom))] pt-[env(safe-area-inset-top)]">
      <h1 className="text-[26px] font-extrabold leading-[1.15] tracking-[-0.5px]">
        Your account has been deleted
      </h1>

      <p className="mt-3 text-[15px] leading-[1.5] text-muted">
        Your profile and everything you added to Ohun are gone. If you uploaded
        music, that is gone too.
      </p>

      <p className="mt-3 text-[15px] leading-[1.5] text-muted">
        You are welcome back any time with an invite link.
      </p>

      <Link
        href="/signup"
        className="mt-8 flex h-[var(--h-button-lg)] w-full items-center justify-center rounded-full border-2 border-border bg-bg text-[15px] font-bold text-text"
      >
        Back to sign in
      </Link>
    </div>
  );
}
