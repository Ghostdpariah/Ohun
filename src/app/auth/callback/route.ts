import { NextResponse } from "next/server";
import { createClient } from "@/lib/supabase/server";
import { finishSignIn, safeNext } from "@/lib/auth/finish-sign-in";

/**
 * Development path, and the fallback for Supabase's default email template.
 *
 * Exchanges the PKCE code for a session, then runs the same onboarding tail as
 * /auth/confirm. Production uses /auth/confirm with a token hash; this route
 * stays so the stock template keeps working without editing it.
 */

export async function GET(request: Request) {
  const { searchParams, origin } = new URL(request.url);
  const code = searchParams.get("code");
  const next = safeNext(searchParams.get("next"));

  if (!code) {
    return NextResponse.redirect(`${origin}/signup?error=link_invalid`);
  }

  const supabase = await createClient();

  const { error: exchangeError } =
    await supabase.auth.exchangeCodeForSession(code);

  if (exchangeError) {
    return NextResponse.redirect(`${origin}/signup?error=link_invalid`);
  }

  const {
    data: { user },
  } = await supabase.auth.getUser();

  if (!user) {
    return NextResponse.redirect(`${origin}/signup?error=link_invalid`);
  }

  const result = await finishSignIn(supabase, user, next);

  if (!result.ok) {
    return NextResponse.redirect(`${origin}/signup?error=${result.errorKey}`);
  }

  return NextResponse.redirect(`${origin}${result.path}`);
}
