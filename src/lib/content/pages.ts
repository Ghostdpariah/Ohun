import "server-only";

import { readFile } from "node:fs/promises";
import { join } from "node:path";
import { cache } from "react";
import { logServerError } from "@/lib/log";
import { parseMarkdown, type Block } from "@/lib/content/markdown";

/**
 * The two documents in content/, read from disk and parsed.
 *
 * They are files rather than strings in a module so the final text — which
 * comes back from a lawyer as prose — can be pasted in without touching any
 * TypeScript.
 *
 * WHEN THIS RUNS. Both routes prerender as static, so in a production build
 * each file is read once, at build time, and the parsed blocks are baked into
 * the HTML. Changing the legal text therefore needs a rebuild, which is right
 * for text that consent is recorded against: what a member agreed to should
 * not be able to change under them between two requests. In development every
 * request re-reads, so an edit shows up on reload.
 *
 * ONE CONSEQUENCE WORTH KNOWING. Because the read happens during prerender,
 * a missing or unreadable file does not fail the build — the catch below
 * returns the missing state and Next bakes THAT into the static page. The
 * logServerError call is the only signal, and it lands in the build output.
 * Worth a glance there if either page ever looks wrong after a deploy.
 */

export type ContentSlug = "terms" | "privacy";

export type ContentResult =
  | { status: "ok"; blocks: Block[] }
  | { status: "missing" };

/** cache() dedupes within one render pass; it is not a cross-request cache. */
export const readContent = cache(
  async (slug: ContentSlug): Promise<ContentResult> => {
    /*
      The slug is a member of this module's own union, supplied by one of the
      two routes as a literal. It never comes from a URL segment, a search
      param or a form, so there is nothing here to traverse out of content/ —
      and no sanitising to get wrong.
    */
    const path = join(process.cwd(), "content", `${slug}.md`);

    try {
      const source = await readFile(path, "utf8");
      return { status: "ok", blocks: parseMarkdown(source) };
    } catch (error) {
      // Always logged, not dev-only: a deployment missing its legal text is a
      // configuration fault that has to be visible in production logs. The
      // page says so rather than rendering an empty document.
      const fault = error as { code?: string; message?: string };

      logServerError(`content:${slug}`, {
        code: fault.code ?? null,
        message: fault.message ?? null,
      });

      return { status: "missing" };
    }
  },
);
