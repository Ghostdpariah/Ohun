import type { Metadata } from "next";
import { ContentPage } from "@/components/content/content-page";

export const metadata: Metadata = {
  title: "Terms",
  description: "The terms of using Ohun.",
  // One of the three pages that may be indexed (everything else is noindex by
  // default, in src/app/layout.tsx).
  robots: { index: true, follow: true },
  alternates: { canonical: "/terms" },
};

export default function TermsPage() {
  return <ContentPage slug="terms" title="Terms" />;
}
