import Link from "next/link";
import type { Block, Inline } from "@/lib/content/markdown";

/**
 * Renders a parsed Markdown tree as JSX children.
 *
 * Every text run becomes a JSX text child, which React escapes on its way to
 * the DOM, so a `<` or a `&` in a content file renders as that character. There
 * is no dangerouslySetInnerHTML here and there must never be one: see the note
 * at the top of src/lib/content/markdown.ts for why this is the whole point.
 *
 * Headings shift down one level. A `##` in the file becomes an `<h3>`, because
 * the page around this supplies the `<h1>` — rendering the file's own headings
 * at face value would put two `<h1>`s on the page and break the outline for
 * anybody navigating it by heading.
 *
 * The array index is the key. These lists are parsed from a file at build time
 * and never reordered, inserted into or filtered, which is the one case where
 * an index key costs nothing.
 */
export function Markdown({ blocks }: { blocks: Block[] }) {
  return (
    <div className="mt-5">
      {blocks.map((block, index) => (
        <BlockView key={index} block={block} />
      ))}
    </div>
  );
}

function BlockView({ block }: { block: Block }) {
  if (block.type === "rule") {
    return <hr className="my-6 border-t border-border" />;
  }

  if (block.type === "heading") {
    const children = <InlineRun inlines={block.children} />;

    if (block.level === 1) {
      return (
        <h2 className="mt-7 text-[22px] font-extrabold leading-[1.2] tracking-[-0.4px] first:mt-0">
          {children}
        </h2>
      );
    }

    if (block.level === 2) {
      return (
        <h3 className="mt-6 text-lg font-extrabold leading-[1.25] first:mt-0">
          {children}
        </h3>
      );
    }

    return (
      <h4 className="mt-5 text-[15px] font-extrabold leading-[1.3] first:mt-0">
        {children}
      </h4>
    );
  }

  if (block.type === "list") {
    return (
      <ul className="mt-3 flex flex-col gap-2">
        {block.items.map((item, index) => (
          <li
            key={index}
            className="relative pl-5 text-[15px] leading-[1.55] text-muted"
          >
            <span
              aria-hidden="true"
              className="absolute left-0 top-[9px] size-1.5 rounded-full bg-accent-fill"
            />
            <InlineRun inlines={item} />
          </li>
        ))}
      </ul>
    );
  }

  return (
    <p className="mt-3 text-[15px] leading-[1.55] text-muted first:mt-0">
      <InlineRun inlines={block.children} />
    </p>
  );
}

function InlineRun({ inlines }: { inlines: Inline[] }) {
  return (
    <>
      {inlines.map((inline, index) => {
        if (inline.type === "strong") {
          return (
            <strong key={index} className="font-bold text-text">
              {inline.value}
            </strong>
          );
        }

        if (inline.type === "link") {
          // A same-site path goes through next/link; anything else is a plain
          // anchor, because next/link prefetching an external URL is pointless
          // and mailto: is not a route.
          if (inline.href.startsWith("/")) {
            return (
              <Link
                key={index}
                href={inline.href}
                className="font-bold text-accent-text underline"
              >
                {inline.value}
              </Link>
            );
          }

          return (
            <a
              key={index}
              href={inline.href}
              target="_blank"
              rel="noopener noreferrer"
              className="font-bold text-accent-text underline"
            >
              {inline.value}
            </a>
          );
        }

        return <span key={index}>{inline.value}</span>;
      })}
    </>
  );
}
