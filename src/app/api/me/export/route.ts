import { NextResponse } from "next/server";
import { createClient } from "@/lib/supabase/server";
import { getCurrentUser } from "@/lib/supabase/user";
import { logServerError } from "@/lib/log";

/**
 * GET /api/me/export: "Download my data" in Settings, a JSON file of the caller's own
 * rows.
 *
 * Everything is decided by export_my_data() (0036). It takes no argument and reads
 * auth.uid(), so there is nothing here to point at somebody else; other people appear
 * in it only as a display name (connections and blocks), never an id, email, handle or
 * photo, and the free text of a report is not in it. This route adds nothing to it and
 * removes nothing from it.
 *
 * Signed-in members only: the proxy sends everybody else away before this runs, the
 * session is checked again here, and the function raises not_a_member (P0031) for a
 * suspended member or a visitor with no profile, which is a 403.
 *
 * A GET because it is a download link. A page on another site can make a signed-in
 * member's browser fetch it, but cannot read the answer (no CORS headers are sent), and
 * all it would do is offer the member a file of their own data. It is never cached by
 * a browser or a shared cache.
 *
 * What it uses: the function export_my_data() (0036) and nothing else. No table or
 * column is read directly.
 */

export async function GET() {
  const user = await getCurrentUser();

  if (!user) {
    return new NextResponse(null, { status: 401 });
  }

  const supabase = await createClient();
  const { data, error } = await supabase.rpc("export_my_data");

  if (error) {
    if (error.code === "P0031" || error.message === "not_a_member") {
      return new NextResponse(null, { status: 403 });
    }

    logServerError("account:export", error);

    return new NextResponse(null, { status: 500 });
  }

  // Lagos is UTC+1 all year; the date in the file name is for a person's folder, not
  // for a record, so the UTC date is fine and needs no time zone code.
  const day = new Date().toISOString().slice(0, 10);

  return new NextResponse(JSON.stringify(data, null, 2), {
    status: 200,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Content-Disposition": `attachment; filename="ohun-my-data-${day}.json"`,
      "Cache-Control": "private, no-store",
      "X-Content-Type-Options": "nosniff",
    },
  });
}
