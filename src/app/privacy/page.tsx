import type { Metadata } from "next";
import { ContentPage } from "@/components/content/content-page";

export const metadata: Metadata = {
  title: "Privacy",
  description: "How Ohun handles your information.",
  // One of the three pages that may be indexed (everything else is noindex by
  // default, in src/app/layout.tsx).
  robots: { index: true, follow: true },
  alternates: { canonical: "/privacy" },
};

export default function PrivacyPage() {
  return <ContentPage slug="privacy" title="Privacy Policy" />;
}
