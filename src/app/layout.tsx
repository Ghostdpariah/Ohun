import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "Campus",
  description: "A Next.js app scaffolded in the Campus workspace.",
};

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html lang="en">
      <body className="antialiased">{children}</body>
    </html>
  );
}
