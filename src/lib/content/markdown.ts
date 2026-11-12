/**
 * A small Markdown subset, parsed into a tree of plain objects.
 *
 * ---------------------------------------------------------------------------
 * WHY THIS DOES NOT PRODUCE HTML
 *
 * The instruction for this renderer was to HTML-escape the source before the
 * Markdown transform. This goes further and never builds an HTML string at
 * all: the parser emits a typed tree, and the component in
 * src/components/content/markdown.tsx renders it as JSX children, which React
 * escapes on the way to the DOM. There is no dangerouslySetInnerHTML anywhere
 * in the path.
 *
 * That is strictly stronger than escaping first. Escape-then-transform leaves
 * one live question — does every branch of the transform preserve the escaping
 * it was handed? — and answers it by review. This removes the question: a `<`
 * in content/terms.md ends up inside a text node, because a text node is the
 * only thing a text run can become.
 *
 * It also means raw HTML in a content file renders as visible characters
 * rather than as markup, which is the right behaviour for legal text nobody
 * should be smuggling a <script> into.
 *
 * If this is ever swapped for a real Markdown library that emits an HTML
 * string, the original rule applies again and applies hard: escape the source
 * before the transform, and never trust the library to do it.
 * ---------------------------------------------------------------------------
 *
 * The subset is: `#`/`##`/`###` headings, paragraphs, `-` or `*` bullet lists,
 * `---` rules, `**bold**`, and `[label](href)`. No images, no tables, no code
 * blocks, no italics — the two files this renders are a terms page and a
 * privacy page, and every one of those would be a feature nobody asked for.
 *
 * No "server-only": this is pure string handling with no imports, so the
 * renderer can be a client component later without anything moving.
 */

export type Inline =
  | { type: "text"; value: string }
  | { type: "strong"; value: string }
  | { type: "link"; value: string; href: string };

export type Block =
  | { type: "heading"; level: 1 | 2 | 3; children: Inline[] }
  | { type: "paragraph"; children: Inline[] }
  | { type: "list"; items: Inline[][] }
  | { type: "rule" };

const HEADING = /^(#{1,3})\s+(.*)$/;
const BULLET = /^[-*]\s+/;
const RULE = /^-{3,}$/;

/**
 * `**bold**` or `[label](href)`, whichever comes first.
 *
 * The destination runs to the first `)`, so a URL containing one —
 * `[x](https://e.g/a(b))` — is not supported: the href would be cut short,
 * safeHref would refuse it, and the leftover bracket would show up as text.
 * Balanced-paren matching is what a real Markdown parser is for, and no legal
 * document needs it. Percent-encode the parenthesis if it ever comes up.
 */
const INLINE = /\*\*([^*]+)\*\*|\[([^\]]+)\]\(([^)\s]+)\)/g;

/**
 * The destinations a content file may link to.
 *
 * Three shapes, and everything else is refused:
 *
 *   * a same-site path — but NOT one starting `//`, which is a
 *     protocol-relative URL to another host wearing a path's clothing;
 *   * an https URL. Plain http is refused: these pages are linked from a
 *     consent flow, and a downgrade in a document about privacy is not a
 *     detail;
 *   * a mailto address.
 *
 * `javascript:`, `data:` and friends fall through to null. React's own href
 * sanitising is NOT what this relies on — it warns in some versions and the
 * behaviour has changed between them, so the check is explicit here.
 *
 * A refused destination is not dropped silently: parseInline renders the label
 * as plain text, so the words survive and no href is produced from them.
 */
export function safeHref(raw: string): string | null {
  const href = raw.trim();

  if (href.length === 0 || href.length > 300) return null;
  if (href.startsWith("//")) return null;
  if (href.startsWith("/")) return href;
  if (/^https:\/\/\S+$/i.test(href)) return href;
  if (/^mailto:\S+@\S+$/i.test(href)) return href;

  return null;
}

export function parseInline(text: string): Inline[] {
  const out: Inline[] = [];
  let last = 0;

  for (const match of text.matchAll(INLINE)) {
    const start = match.index;

    if (start > last) {
      out.push({ type: "text", value: text.slice(last, start) });
    }

    if (match[1] !== undefined) {
      out.push({ type: "strong", value: match[1] });
    } else {
      const label = match[2] ?? "";
      const href = safeHref(match[3] ?? "");

      out.push(
        href === null
          ? { type: "text", value: label }
          : { type: "link", value: label, href },
      );
    }

    last = start + match[0].length;
  }

  if (last < text.length) {
    out.push({ type: "text", value: text.slice(last) });
  }

  return out;
}

export function parseMarkdown(source: string): Block[] {
  const blocks: Block[] = [];

  // Normalised first, so a file saved with CRLF does not leave a \r on the end
  // of every heading and list item.
  const lines = source.replace(/\r\n?/g, "\n").split("\n");

  let index = 0;

  while (index < lines.length) {
    const line = lines[index] ?? "";
    const trimmed = line.trim();

    if (trimmed === "") {
      index += 1;
      continue;
    }

    // Checked before the bullet rule: BULLET needs whitespace after the dash,
    // so "---" cannot match it, but the order makes that independent of the
    // pattern staying that way.
    if (RULE.test(trimmed)) {
      blocks.push({ type: "rule" });
      index += 1;
      continue;
    }

    const heading = HEADING.exec(line);

    if (heading) {
      blocks.push({
        type: "heading",
        level: (heading[1] ?? "#").length as 1 | 2 | 3,
        children: parseInline((heading[2] ?? "").trim()),
      });
      index += 1;
      continue;
    }

    if (BULLET.test(line)) {
      const items: Inline[][] = [];

      // A wrapped bullet — a continuation line indented under its item — joins
      // the item above rather than starting a paragraph, because that is how
      // the two content files are written.
      while (index < lines.length) {
        const current = lines[index] ?? "";

        if (BULLET.test(current)) {
          items.push(parseInline(current.replace(BULLET, "").trim()));
          index += 1;
          continue;
        }

        if (current.trim() !== "" && /^\s/.test(current) && items.length > 0) {
          const last = items[items.length - 1];
          if (last) last.push(...parseInline(` ${current.trim()}`));
          index += 1;
          continue;
        }

        break;
      }

      blocks.push({ type: "list", items });
      continue;
    }

    // A paragraph runs to the next blank line or block start, with single
    // newlines collapsed to spaces the way Markdown does it.
    const paragraph: string[] = [];

    while (index < lines.length) {
      const current = lines[index] ?? "";
      const currentTrimmed = current.trim();

      if (
        currentTrimmed === "" ||
        RULE.test(currentTrimmed) ||
        HEADING.test(current) ||
        BULLET.test(current)
      ) {
        break;
      }

      paragraph.push(currentTrimmed);
      index += 1;
    }

    blocks.push({
      type: "paragraph",
      children: parseInline(paragraph.join(" ")),
    });
  }

  return blocks;
}
