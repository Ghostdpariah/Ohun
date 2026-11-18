import { ImageResponse } from "next/og";
import {
  BRAND,
  JOIN_DESCRIPTION,
  JOIN_INVITED_TITLE,
  OG_SMALL_LINE,
  TAGLINE,
  joinArtistTitle,
} from "@/lib/brand";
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

// The ring that stands in for the "O" of the wordmark, as fractions of the font
// size (height and gap) and of the ring's own height (stroke).
const RING_HEIGHT = 0.76;
const RING_STROKE = 0.2;
const RING_GAP = 0.03;
// Where the top of the letters sits inside a line box of height 1 (the top of the
// capital O, and of the "h", measured from the top of the box), as a fraction of
// the font size. The ring is placed by this rather than by baseline alignment,
// because an empty box has no baseline and flexbox invents one for it.
const RING_TOP = 0.164;

/**
 * The wordmark: the gold ring IS the "O" of "Ohun", so it reads Ohun and not
 * "O Ohun". The ring is the same drawing as the app icon, sized to the letter it
 * replaces (the capital O of Plus Jakarta Sans ExtraBold measures about 0.76 of the
 * font size tall and 0.78 wide, with a stroke of 0.15) and with its top and bottom on the same lines as the letters beside it.
 *
 * `size` is the FONT size of the word, not the ring's.
 */
function Wordmark({ size }: { size: number }) {
  const ring = Math.round(size * RING_HEIGHT);

  return (
    <div
      style={{
        display: "flex",
        alignItems: "flex-start",
        fontSize: size,
        fontWeight: 800,
        lineHeight: 1,
        color: BRAND.text,
        letterSpacing: -size * 0.02,
      }}
    >
      <div
        style={{
          width: ring,
          height: ring,
          boxSizing: "border-box",
          borderRadius: 9999,
          border: `${Math.round(ring * RING_STROKE)}px solid ${BRAND.gold}`,
          marginTop: Math.round(size * RING_TOP),
          marginRight: Math.round(size * RING_GAP),
        }}
      />
      <div style={{ display: "flex" }}>hun</div>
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
      <Wordmark size={125} />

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
            fontSize: 36,
            fontWeight: 800,
            color: BRAND.muted,
          }}
        >
          {OG_SMALL_LINE}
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
  // A campaign or member link is an invitation; an artist link names the artist, which is
  // already public. Nothing else is ever drawn.
  const headline =
    preview.kind === "artist"
      ? joinArtistTitle(preview.name)
      : JOIN_INVITED_TITLE;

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
      <Wordmark size={72} />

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
          Invite only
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
        {JOIN_DESCRIPTION}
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
