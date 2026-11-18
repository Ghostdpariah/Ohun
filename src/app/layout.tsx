import type { Metadata, Viewport } from "next";
import { Plus_Jakarta_Sans } from "next/font/google";
import "./globals.css";
import { AppFrame } from "@/components/app-frame";
import { PageTrail } from "@/components/page-trail";
import { BRAND, DESCRIPTION, SITE_TITLE } from "@/lib/brand";
import { metadataBase } from "@/lib/site";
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

/**
 * Site-wide metadata. Page titles are written WITHOUT the site name ("Terms"):
 * the template adds " · Ohun", and the default is used where a page sets none.
 *
 * `robots` is noindex for EVERY page by default. Only the landing page, /terms
 * and /privacy say otherwise, in their own metadata, so a new route is private
 * until somebody decides it should not be. The Open Graph and Twitter pictures
 * come from the opengraph-image and twitter-image files (src/app/*-image.tsx,
 * src/app/join/[slug]/*-image.tsx); the icons from icon.svg, favicon.ico and
 * apple-icon.png beside this file and the manifest.
 */
export const metadata: Metadata = {
  metadataBase: metadataBase(),
  title: { default: SITE_TITLE, template: "%s \u00b7 Ohun" },
  description: DESCRIPTION,
  applicationName: "Ohun",
  appleWebApp: { capable: true, title: "Ohun", statusBarStyle: "default" },
  formatDetection: { telephone: false },
  robots: { index: false, follow: false },
  // The site's own preview title and description. A page that has something of its
  // own to say (a join link, the terms, the privacy page) sets its own openGraph and
  // twitter, which replace these; everything else is noindex and private anyway.
  openGraph: {
    type: "website",
    siteName: "Ohun",
    locale: "en_NG",
    title: SITE_TITLE,
    description: DESCRIPTION,
  },
  twitter: {
    card: "summary_large_image",
    title: SITE_TITLE,
    description: DESCRIPTION,
  },
};

export const viewport: Viewport = {
  width: "device-width",
  initialScale: 1,
  viewportFit: "cover",
  // The browser's own bar. The app can be set to Light or Dark in Settings, which
  // a meta tag cannot follow, so this follows the device, like the default theme.
  themeColor: [
    { media: "(prefers-color-scheme: light)", color: BRAND.white },
    { media: "(prefers-color-scheme: dark)", color: BRAND.navy },
  ],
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
