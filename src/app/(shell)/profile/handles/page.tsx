import type { Metadata } from "next";
import Link from "next/link";
import { ChevronLeft, ShieldCheck } from "lucide-react";
import { DatabaseError } from "@/components/database-error";
import { HandlesForm } from "@/components/profile/handles-form";
import { getMyHandles } from "@/lib/matches/queries";

export const metadata: Metadata = {
  title: "How matches reach you — Ohun",
};

/**
 * /profile/handles: where a member says how a match can reach them.
 *
 * Built from the profile-handles screen. The handles are shown to somebody
 * else in exactly one case, when you BOTH said hi, and through exactly two
 * doors, the mutual screen and Connections (0027). Nothing here can make them
 * visible sooner, which is what the line at the top promises.
 */
export default async function HandlesPage() {
  const handles = await getMyHandles();

  if (handles.status === "error") {
    return <DatabaseError table="profiles" error={handles.error} />;
  }

  return (
    <div className="px-5 pb-6">
      <header className="flex h-16 items-center gap-2 pt-3">
        <Link
          href="/profile"
          aria-label="Back to profile"
          className="-ml-2.5 flex size-11 items-center justify-center rounded-full text-text"
        >
          <ChevronLeft aria-hidden="true" size={22} strokeWidth={2.2} />
        </Link>
        <h1 className="text-[22px] font-extrabold">How matches reach you</h1>
      </header>

      <div className="mt-2 flex gap-2.5 rounded-2xl bg-surface-1 px-4 py-3.5 text-[13px] leading-[1.45] text-muted">
        <ShieldCheck
          aria-hidden="true"
          size={20}
          strokeWidth={2}
          className="shrink-0 text-accent-text"
        />
        <span>
          Only people you both said hi to see these. Add at least one, or a
          match has no way to reach you.
        </span>
      </div>

      <HandlesForm
        initialWhatsapp={handles.whatsapp}
        initialInstagram={handles.instagram}
      />
    </div>
  );
}
