import type { Metadata } from "next";
import { ContentPage } from "@/components/content/content-page";
import { CAMPUS_CITY, CAMPUS_FULL } from "@/lib/brand";

const TITLE = `Terms for Ohun at ${CAMPUS_FULL}`;
const DESCRIPTION = `The terms of using Ohun, a closed beta at ${CAMPUS_FULL}, ${CAMPUS_CITY}.`;

export const metadata: Metadata = {
  title: TITLE,
  description: DESCRIPTION,
  openGraph: { type: "website", siteName: "Ohun", locale: "en_NG", title: TITLE, description: DESCRIPTION },
  twitter: { card: "summary_large_image", title: TITLE, description: DESCRIPTION },
  // One of the three pages that may be indexed (everything else is noindex by
  // default, in src/app/layout.tsx).
  robots: { index: true, follow: true },
  alternates: { canonical: "/terms" },
};

export default function TermsPage() {
  return (
    <ContentPage
      slug="terms"
      title="Terms"
      subtitle={`Ohun at ${CAMPUS_FULL}, ${CAMPUS_CITY}`}
    />
  );
}
