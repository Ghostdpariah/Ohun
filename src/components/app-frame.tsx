import qrcode from "qrcode-generator";
import { CAMPUS_SHORT } from "@/lib/brand";
import { siteUrl } from "@/lib/env";
import { Wordmark } from "@/components/wordmark";

/**
 * The frame every screen sits in.
 *
 * On a phone (768 px and narrower) it is invisible: both wrappers are
 * `display: contents`, so nothing about a page changes. Wider than that, the app
 * is still the one centred 480 px column, now drawn as a phone-shaped card with
 * rounded corners and a soft shadow on a navy backdrop, and from 900 px up the
 * space to its left says what Ohun is and offers a QR code to open it on a
 * phone. The rules are in globals.css, under "Desktop backdrop".
 *
 * Inside the card, `h-dvh` and `min-h-dvh` mean the CARD'S height, not the
 * window's (a container-query unit, globals.css), so a screen that fills the
 * phone fills the card and does not overflow it.
 */
export function AppFrame({ children }: { children: React.ReactNode }) {
  return (
    <div className="app-frame">
      <AppAside />
      <div className="app-card">{children}</div>
    </div>
  );
}

/** The site address as one path of square modules, or null if there is none. */
function qrPath(url: string): { size: number; d: string } | null {
  try {
    const code = qrcode(0, "M");
    code.addData(url);
    code.make();

    const size = code.getModuleCount();
    let d = "";

    for (let row = 0; row < size; row += 1) {
      for (let col = 0; col < size; col += 1) {
        if (code.isDark(row, col)) d += `M${col} ${row}h1v1h-1z`;
      }
    }

    return { size, d };
  } catch {
    return null;
  }
}

function AppAside() {
  // siteUrl() throws in production when NEXT_PUBLIC_SITE_URL is unset, which is a
  // configuration fault that every other screen reports in its own way. The aside
  // is decoration, so it just leaves the code out.
  let target: string | null = null;
  try {
    target = siteUrl();
  } catch {
    target = null;
  }

  const qr = target ? qrPath(target) : null;

  return (
    <aside aria-label="About Ohun" className="app-aside">
      <div className="flex items-center gap-2.5">
        <Wordmark className="text-[44px] leading-none tracking-[-1px] text-white" />
        {/* Plain text pill: no official OAU logo. */}
        <span className="rounded-full bg-accent-fill px-2.5 py-1 text-xs font-extrabold text-on-accent">
          {CAMPUS_SHORT}
        </span>
      </div>

      <p className="mt-3 text-lg font-bold leading-[1.3] text-white/80">
        Your campus, your sound.
      </p>

      {qr ? (
        <div className="mt-9">
          <div className="inline-block rounded-2xl bg-white p-3">
            <svg
              role="img"
              aria-label={`QR code for ${target}`}
              viewBox={`0 0 ${qr.size} ${qr.size}`}
              shapeRendering="crispEdges"
              className="block size-[148px] text-on-accent"
            >
              <path d={qr.d} fill="currentColor" />
            </svg>
          </div>
          <p className="mt-3 text-sm font-bold text-white">
            Open Ohun on your phone
          </p>
        </div>
      ) : null}
    </aside>
  );
}
