import type { Metadata } from "next";
import { CAMPUS_SHORT } from "@/lib/brand";
import Link from "next/link";
import { redirect } from "next/navigation";
import { DatabaseError } from "@/components/database-error";
import { SignupArt } from "@/components/signup/signup-art";
import { SignupForm } from "@/components/signup/signup-form";
import { isSupabaseConfigured } from "@/lib/env";
import { logServerError } from "@/lib/log";
import { selectList } from "@/lib/schema-contract";
import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/supabase/user";
import { safeNext } from "@/lib/auth/finish-sign-in";
import { Wordmark } from "@/components/wordmark";

export const metadata: Metadata = {
  title: "Sign up",
};

export default async function SignupPage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string; next?: string; signed_out?: string }>;
}) {
  const { error, next, signed_out: signedOut } = await searchParams;

  if (isSupabaseConfigured()) {
    const supabase = await createClient();
    const user = await getCurrentUser();

    // signed_out=1 means we have already tried to clear the session once. If it
    // is still here, render the form instead of bouncing again — a failed
    // sign-out must not become an infinite redirect.
    if (user && !signedOut) {
      // "Readable" means the query succeeded *and* returned a row. A session
      // without one is not a member: sending them to /feed would bounce
      // straight back here from the proxy, forever.
      const { data: profile, error: profileError } = await supabase
        .from("profiles")
        .select(selectList("profiles"))
        .eq("id", user.id)
        .maybeSingle();

      if (profileError) {
        // A failed lookup is not an absent profile. Signing out here would
        // punish the person for a schema fault, so log it and surface the
        // error instead — in development with its code and message.
        logServerError("signup:profiles", profileError);

        if (process.env.NODE_ENV !== "production") {
          return (
            <DatabaseError
              table="profiles"
              error={{
                code: profileError.code ?? "unknown",
                message: profileError.message ?? "no message",
              }}
            />
          );
        }
      } else if (profile) {
        redirect(safeNext(next));
      } else {
        // Signed in but not a member. Signing out has to happen where cookies
        // are writable, so hand off to the route handler rather than calling
        // signOut() here, where it would silently fail to clear the session.
        redirect("/auth/sign-out");
      }
    }
  }

  return (
    <main className="mx-auto flex min-h-dvh w-full max-w-[480px] flex-col px-6 pb-[env(safe-area-inset-bottom)] pt-[env(safe-area-inset-top)]">
      <header className="flex h-[72px] items-center gap-2 pt-4">
        <Wordmark className="text-[26px] tracking-[-0.5px]" />
        {/* Plain text pill: no official OAU logo or crest. */}
        <span className="rounded-full bg-accent-fill px-2 py-[3px] text-xs font-extrabold text-on-accent">
          {CAMPUS_SHORT}
        </span>
      </header>

      <SignupArt />

      <h1 className="mt-5 text-[34px] font-extrabold leading-[1.1] tracking-[-1px]">
        Your campus, your sound.
      </h1>
      <p className="mt-2.5 text-[15px] leading-[1.5] text-muted">
        Hear {CAMPUS_SHORT} artists and meet people who share your taste.
      </p>

      <SignupForm initialError={error} />

      <footer className="mt-auto pb-7 pt-10 text-center">
        {/*
          Invite links replaced per-person codes, so the thing to ask for is a
          link rather than a code. There is deliberately nothing to click here:
          we cannot hand out a link, and a button that only explains itself is
          worse than a sentence that already has.
        */}
        <p className="text-sm font-bold">
          New here? Ask a friend for their invite link.
        </p>
        <p className="mt-2 text-xs leading-[1.45] text-muted">
          By continuing you agree to the{" "}
          <Link href="/terms" className="text-accent-text underline">
            Terms
          </Link>{" "}
          and{" "}
          <Link href="/privacy" className="text-accent-text underline">
            Privacy Policy
          </Link>
          .
        </p>
      </footer>
    </main>
  );
}
