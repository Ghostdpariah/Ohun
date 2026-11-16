import { OG_CONTENT_TYPE, OG_SIZE } from "@/lib/og/render";
import { joinImage } from "./join-image";

export const alt = "An invitation to join Ohun";
export const size = OG_SIZE;
export const contentType = OG_CONTENT_TYPE;

export default async function Image({
  params,
}: {
  params: Promise<{ slug: string }>;
}) {
  const { slug } = await params;
  return joinImage(slug);
}
