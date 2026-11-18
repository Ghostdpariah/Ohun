import type { Metadata } from "next";
import { OauBadge } from "@/components/verify/oau-badge";
import Link from "next/link";
import { ChevronLeft, MessageSquare } from "lucide-react";
import { DatabaseError } from "@/components/database-error";
import { ConnectionRow } from "@/components/matches/connection-row";
import { HandleLink } from "@/components/matches/handle-link";
import { getConnections } from "@/lib/matches/queries";
import { instagramUrl, whatsappUrl } from "@/lib/matches/handles";
import { timeAgo } from "@/lib/time";

export const metadata: Metadata = {
  title: "Connections",
};

/**
 * /matches/connections: the people you and they both said hi to.
 *
 * This is the only place, outside the mutual screen, where anybody's handle
 * appears, and my_connections() (0027) returns a row only for a MUTUAL pair.
 * There is no way to reach this list with a handle that was not given.
 *
 * It is a server component: the handles become plain links here and are never
 * handed to client code as props. Each link is built from a value the
 * database's own pattern has already accepted, so nothing can break out of the
 * URL. The one client piece is ConnectionRow, which wraps a row's server-
 * rendered contents to add the ⋯ and the block sheets (0029) and receives no
 * handle: only the connection id and the name.
 *
 * The line under each name says when the pair connected, not what they share:
 * a connection's shared music is not in my_connections(), and the design was
 * trimmed to what the schema supports rather than the schema growing for it.
 */

function connectedLabel(value: string): string {
  const ago = timeAgo(value);

  // timeAgo() says "in the last hour", which does not follow "Connected".
  if (ago === null) return "Connected";
  if (ago === "in the last hour") return "Connected just now";

  return `Connected ${ago}`;
}

export default async function ConnectionsPage() {
  const result = await getConnections();

  if (result.status === "error") {
    return <DatabaseError table="my_connections" error={result.error} />;
  }

  const { connections } = result;

  return (
    <div className="px-5 pb-6">
      <header className="flex h-16 items-center gap-2 pt-3">
        <Link
          href="/matches"
          aria-label="Back to matches"
          className="-ml-2.5 flex size-11 items-center justify-center rounded-full text-text"
        >
          <ChevronLeft aria-hidden="true" size={22} strokeWidth={2.2} />
        </Link>
        <h1 className="text-[26px] font-extrabold tracking-[-0.5px]">
          Connections
        </h1>
      </header>

      <p className="mt-1 text-[13px] leading-[1.45] text-muted">
        People you matched with, newest first. Their handles show only here.
      </p>

      {connections.length === 0 ? (
        <div className="mt-4 rounded-[20px] bg-surface-1 p-6">
          <h2 className="text-lg font-extrabold">No connections yet</h2>
          <p className="mt-1.5 text-[13px] leading-[1.5] text-muted">
            When you and somebody match, they show up here with the
            handles they have shared.
          </p>
        </div>
      ) : (
        <ul className="mt-4 flex flex-col gap-2.5">
          {connections.map((connection) => {
            const whatsappLink = whatsappUrl(connection.whatsapp);
            const instagramLink = instagramUrl(connection.instagram);

            return (
              <ConnectionRow
                key={connection.connectionId}
                connectionId={connection.connectionId}
                displayName={connection.displayName}
              >
                <div className="size-[52px] shrink-0 overflow-hidden rounded-full">
                  {connection.photoUrl ? (
                    // eslint-disable-next-line @next/next/no-img-element -- signed, expiring URL
                    <img
                      loading="lazy"
                      decoding="async"
                      src={connection.photoUrl}
                      alt={`Photo of ${connection.displayName}`}
                      className="size-full object-cover"
                    />
                  ) : (
                    <div
                      aria-hidden="true"
                      className="flex size-full items-center justify-center bg-accent-fill text-lg font-extrabold text-on-accent"
                    >
                      {connection.displayName.slice(0, 1).toUpperCase()}
                    </div>
                  )}
                </div>

                <div className="min-w-0 flex-1">
                  <div className="truncate text-base font-extrabold">
                    {connection.displayName}
                  </div>
                  {/* 0037: only where my_connections() said the person is verified. */}
                  {connection.verified ? <OauBadge className="mt-1" /> : null}
                  <div className="mt-0.5 text-[13px] leading-[1.35] text-muted">
                    {whatsappLink || instagramLink
                      ? connectedLabel(connection.connectedAt)
                      : `${connection.displayName} hasn’t added a handle yet`}
                  </div>
                </div>

                <div className="flex gap-2">
                  {whatsappLink ? (
                    <HandleLink
                      platform="whatsapp"
                      href={whatsappLink}
                      ariaLabel={`WhatsApp ${connection.displayName}`}
                      className="flex size-11 items-center justify-center rounded-full bg-accent-fill text-on-accent"
                    >
                      <MessageSquare aria-hidden="true" size={20} strokeWidth={2.2} />
                    </HandleLink>
                  ) : null}

                  {instagramLink ? (
                    <HandleLink
                      platform="instagram"
                      href={instagramLink}
                      ariaLabel={`${connection.displayName} on Instagram`}
                      className="flex size-11 items-center justify-center rounded-full bg-surface-2 text-text"
                    >
                      <InstagramGlyph />
                    </HandleLink>
                  ) : null}
                </div>
              </ConnectionRow>
            );
          })}
        </ul>
      )}
    </div>
  );
}

function InstagramGlyph() {
  return (
    <svg
      width="20"
      height="20"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2.2"
      aria-hidden="true"
    >
      <rect x="3.5" y="3.5" width="17" height="17" rx="5" />
      <circle cx="12" cy="12" r="4" />
      <circle cx="17.3" cy="6.7" r="1" fill="currentColor" />
    </svg>
  );
}
