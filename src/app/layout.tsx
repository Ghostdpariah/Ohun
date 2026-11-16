import type { Metadata, Viewport } from "next";
import { Plus_Jakarta_Sans } from "next/font/google";
import "./globals.css";
import { AppFrame } from "@/components/app-frame";
import { PageTrail } from "@/components/page-trail";
import { ThemeProvider } from "@/components/theme-provider";
import { themeInitScript } from "@/lib/theme";

// No `weight` list: Plus Jakarta Sans is a variable font, so leaving it out
// downloads ONE file that covers every weight, where four weights were four
// files, each preloaded in front of the first paint. display: "swap" keeps text
// visible while it loads, and next/font sizes the fallback to match so nothing
// jumps when the real face arrives.
const jakarta = Plus_Jakarta_Sans({
  subsets: ["latin"],
  variable: "--font-plus-jakarta",
  display: "swap",
});

export const metadata: Metadata = {
  title: "Ohun",
  description: "A campus-only music and creative platform.",
};

export const viewport: Viewport = {
  width: "device-width",
  initialScale: 1,
  viewportFit: "cover",
};

export default function RootLayout({
  children,
}: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en" className={jakarta.variable} suppressHydrationWarning>
      <body>
        {/* Runs before the rest of the body paints, so a dark-mode visitor
            never sees a white flash. Kept inline on purpose. */}
        <script dangerouslySetInnerHTML={{ __html: themeInitScript }} />
        <ThemeProvider>
          <PageTrail />
          <AppFrame>{children}</AppFrame>
        </ThemeProvider>
      </body>
    </html>
  );
}
