import type { Metadata } from "next";
import { ContentPage } from "@/components/content/content-page";

export const metadata: Metadata = {
  title: "Privacy — Ohun",
};

export default function PrivacyPage() {
  return <ContentPage slug="privacy" title="Privacy Policy" />;
}
