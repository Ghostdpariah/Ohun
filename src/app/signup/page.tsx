import type { Metadata } from "next";
import { redirect } from "next/navigation";
import { SignupArt } from "@/components/signup/signup-art";
import { SignupForm } from "@/components/signup/signup-form";
import { isSupabaseConfigured } from "@/lib/env";
import { createClient } from "@/lib/supabase/server";

export const metadata: Metadata = {
  title: "Sign up — Ohun",
};

function safeNext(value: string | undefined): string {
  if (!value || !value.startsWith("/") || value.startsWith("//")) {
    return "/feed";
  }
  return value;
}

export default async function SignupPage({
  searchParams,
}: {
  searchParams: Promise<{ error?: string; next?: string }>;
}) {
  const { error, next } = await searchParams;

  // Already signed in with a profile? There is nothing to do here.
  if (isSupabaseConfigured()) {
    const supabase = await createClient();
    const {
      data: { user },
    } = await supabase.auth.getUser();

    if (user) {
      const { data: profile } = await supabase
        .from("profiles")
        .select("id")
        .eq("id", user.id)
        .maybeSingle();

      if (profile) redirect(safeNext(next));
    }
  }

  return (
    <main className="mx-auto flex min-h-dvh w-full max-w-[430px] flex-col px-6">
      <header className="flex h-[72px] items-center gap-2 pt-4">
        <span className="text-[26px] font-extrabold tracking-[-0.5px]">
          Ohun
        </span>
        {/* Plain text pill: no official OAU logo or crest. */}
        <span className="rounded-full bg-accent-fill px-2 py-[3px] text-xs font-extrabold text-on-accent">
          OAU
        </span>
      </header>

      <SignupArt />

      <h1 className="mt-5 text-[34px] font-extrabold leading-[1.1] tracking-[-1px]">
        Your campus, your sound.
      </h1>
      <p className="mt-2.5 text-[15px] leading-[1.5] text-muted">
        Hear OAU artists and meet people who share your taste.
      </p>

      <SignupForm initialError={error} />

      <footer className="mt-auto pb-7 pt-10 text-center">
        <p className="text-sm font-bold">
          No code? Ask a friend who’s already in.
        </p>
        <p className="mt-2 text-xs leading-[1.45] text-muted">
          By continuing you agree to the{" "}
          {/* Terms and Privacy screens are not in /design yet. */}
          <span className="text-accent-text underline">Terms</span> and{" "}
          <span className="text-accent-text underline">Privacy Policy</span>.
        </p>
      </footer>
    </main>
  );
}
