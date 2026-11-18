import type { Metadata } from "next";
import Link from "next/link";
import { ChevronLeft } from "lucide-react";
import { AboutForm } from "@/components/profile/about-form";
import { DatabaseError } from "@/components/database-error";
import { getMyProfileSummary } from "@/lib/profile/about";

export const metadata: Metadata = {
  title: "About you",
};

/**
 * /profile/about: course, level, music skills and one prompt, all optional, all shown on the
 * member's match card. Built from the profile-about screen, with the label "Course" where the
 * design says "Department" (docs/DECISIONS.md, "OAU verification and the richer profile").
 *
 * If the database has no About-you columns yet (0037 not applied) the page says so instead of
 * offering a form that cannot save.
 */
export default async function AboutPage() {
  const summary = await getMyProfileSummary();

  if (summary.status === "error") {
    return (
      <DatabaseError
        table="profiles"
        error={{ code: "unknown", message: "could not read your profile" }}
      />
    );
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
        <h1 className="text-[22px] font-extrabold">About you</h1>
      </header>

      {summary.available ? (
        <AboutForm
          initialCourse={summary.course}
          initialLevel={summary.level}
          initialSkills={summary.musicSkills}
          initialPromptKey={summary.promptKey}
          initialPromptAnswer={summary.promptAnswer}
        />
      ) : (
        <p className="mt-4 text-[15px] leading-[1.5] text-muted">
          About you is not available right now. Please try again later.
        </p>
      )}
    </div>
  );
}
