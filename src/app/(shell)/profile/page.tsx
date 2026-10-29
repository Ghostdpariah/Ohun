import { Avatar } from "@/components/avatar";
import { isSupabaseConfigured } from "@/lib/env";
import { createClient } from "@/lib/supabase/server";

/**
 * Placeholder profile. M2 replaces this with the taste profile screen; for now
 * it proves the session works and that the avatar falls back to an initial.
 */
export default async function ProfilePage() {
  if (!isSupabaseConfigured()) {
    return (
      <div className="px-5 pt-8">
        <h1 className="text-[22px] font-extrabold tracking-[-0.4px]">
          Profile
        </h1>
        <p className="mt-2 text-sm text-muted">
          This screen is built in M2.
        </p>
      </div>
    );
  }

  const supabase = await createClient();
  const {
    data: { user },
  } = await supabase.auth.getUser();

  const { data: profile } = user
    ? await supabase
        .from("profiles")
        .select("display_name, photo_url")
        .eq("id", user.id)
        .maybeSingle()
    : { data: null };

  return (
    <div className="px-5 pt-8">
      <h1 className="text-[22px] font-extrabold tracking-[-0.4px]">Profile</h1>

      <div className="mt-6 flex items-center gap-3">
        <Avatar
          name={profile?.display_name}
          src={profile?.photo_url}
          size={56}
        />
        <div className="min-w-0">
          <p className="truncate text-base font-bold">
            {profile?.display_name ?? "New listener"}
          </p>
          <p className="text-[13px] text-muted">
            You’re in. Taste and settings arrive in M2.
          </p>
        </div>
      </div>
    </div>
  );
}
