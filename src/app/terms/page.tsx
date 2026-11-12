import type { Metadata } from "next";
import { ContentPage } from "@/components/content/content-page";

export const metadata: Metadata = {
  title: "Terms — Ohun",
};

export default function TermsPage() {
  return <ContentPage slug="terms" title="Terms" />;
}
