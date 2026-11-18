import type { Metadata } from "next";
import { ContentPage } from "@/components/content/content-page";
import { CAMPUS_CITY, CAMPUS_FULL } from "@/lib/brand";

const TITLE = `Privacy at ${CAMPUS_FULL}`;
const DESCRIPTION = `How Ohun handles your information, a closed beta at ${CAMPUS_FULL}, ${CAMPUS_CITY}.`;

export const metadata: Metadata = {
  title: TITLE,
  description: DESCRIPTION,
  openGraph: { type: "website", siteName: "Ohun", locale: "en_NG", title: TITLE, description: DESCRIPTION },
  twitter: { card: "summary_large_image", title: TITLE, description: DESCRIPTION },
  // One of the three pages that may be indexed (everything else is noindex by
  // default, in src/app/layout.tsx).
  robots: { index: true, follow: true },
  alternates: { canonical: "/privacy" },
};

export default function PrivacyPage() {
  return (
    <ContentPage
      slug="privacy"
      title="Privacy Policy"
      subtitle={`Ohun at ${CAMPUS_FULL}, ${CAMPUS_CITY}`}
    />
  );
}
