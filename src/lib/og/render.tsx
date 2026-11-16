import { ImageResponse } from "next/og";
import { BRAND, TAGLINE } from "@/lib/brand";
import { loadBrandFont } from "@/lib/og/font";
import type { JoinPreview } from "@/lib/og/join-preview";

/**
 * The link-preview pictures, drawn with ImageResponse (JSX turned into a PNG).
 *
 * This renderer has no stylesheet and no CSS variables, so the colours come from
 * src/lib/brand.ts, and every box that holds more than one child must say
 * `display: flex`. Everything is plain text and shapes: nothing is fetched except
 * the font (src/lib/og/font.ts), and nothing is ever read from a person.
 *
 * 1200 x 630 is what Facebook, LinkedIn, WhatsApp and X all want.
 */
export const OG_SIZE = { width: 1200, height: 630 } as const;
export const OG_CONTENT_TYPE = "image/png";

const FONT = "Plus Jakarta Sans";

/** The "O" mark: a gold ring, the same drawing as the app icon. */
function Ring({ size }: { size: number }) {
  return (
    <div
      style={{
        width: size,
        height: size,
        boxSizing: "border-box",
        borderRadius: 9999,
        border: `${Math.round(size * 0.205)}px solid ${BRAND.gold}`,
      }}
    />
  );
}

function Wordmark({ size }: { size: number }) {
  return (
    <div style={{ display: "flex", alignItems: "center", gap: size * 0.2 }}>
      <Ring size={size} />
      <div
        style={{
          display: "flex",
          fontSize: size * 0.95,
          fontWeight: 800,
          color: BRAND.text,
          letterSpacing: -size * 0.02,
        }}
      >
        Ohun
      </div>
    </div>
  );
}

/** The site's own picture: wordmark, tagline, a gold rule. */
function DefaultCard() {
  return (
    <div
      style={{
        width: "100%",
        height: "100%",
        display: "flex",
        flexDirection: "column",
        justifyContent: "space-between",
        background: BRAND.navy,
        padding: "76px 84px",
        fontFamily: `"${FONT}"`,
      }}
    >
      <Wordmark size={132} />

      <div style={{ display: "flex", flexDirection: "column", gap: 36 }}>
        <div
          style={{
            display: "flex",
            fontSize: 58,
            fontWeight: 800,
            lineHeight: 1.18,
            color: BRAND.text,
            maxWidth: 960,
          }}
        >
          {TAGLINE}
        </div>
        <div
          style={{
            display: "flex",
            width: 168,
            height: 10,
            borderRadius: 5,
            background: BRAND.gold,
          }}
        />
      </div>
    </div>
  );
}

/** A size that keeps a headline inside the picture whatever its length. */
function headlineSize(text: string): number {
  if (text.length <= 18) return 104;
  if (text.length <= 34) return 82;
  if (text.length <= 56) return 64;
  return 52;
}

/** The /join/[slug] picture: who is inviting, in the same frame. */
function JoinCard({ preview }: { preview: Exclude<JoinPreview, { kind: "default" }> }) {
  const headline =
    preview.kind === "label" ? preview.label : "You’re invited to Ohun";

  return (
    <div
      style={{
        width: "100%",
        height: "100%",
        display: "flex",
        flexDirection: "column",
        justifyContent: "space-between",
        background: BRAND.navy,
        padding: "76px 84px",
        fontFamily: `"${FONT}"`,
      }}
    >
      <Wordmark size={76} />

      <div style={{ display: "flex", flexDirection: "column", gap: 28 }}>
        <div
          style={{
            display: "flex",
            fontSize: 40,
            fontWeight: 800,
            letterSpacing: 4,
            textTransform: "uppercase",
            color: BRAND.gold,
          }}
        >
          {preview.kind === "label" ? "You’re invited" : "Join us"}
        </div>
        <div
          style={{
            display: "flex",
            fontSize: headlineSize(headline),
            fontWeight: 800,
            lineHeight: 1.08,
            color: BRAND.text,
            maxWidth: 1030,
            maxHeight: 300,
            overflow: "hidden",
          }}
        >
          {headline}
        </div>
      </div>

      <div
        style={{
          display: "flex",
          fontSize: 34,
          fontWeight: 800,
          color: BRAND.muted,
        }}
      >
        {TAGLINE}
      </div>
    </div>
  );
}

async function render(card: React.ReactElement): Promise<ImageResponse> {
  const font = await loadBrandFont();

  return new ImageResponse(card, {
    ...OG_SIZE,
    // Without the font the renderer falls back to its own, which is fine.
    fonts: font
      ? [{ name: FONT, data: font, weight: 800, style: "normal" }]
      : undefined,
  });
}

export function renderDefaultImage(): Promise<ImageResponse> {
  return render(<DefaultCard />);
}

/** A "default" preview is the site's own picture, never a different one. */
export function renderJoinImage(preview: JoinPreview): Promise<ImageResponse> {
  if (preview.kind === "default") return renderDefaultImage();
  return render(<JoinCard preview={preview} />);
}
