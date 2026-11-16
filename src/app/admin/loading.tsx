import { Bone, FramedSkeleton } from "@/components/skeletons";

/**
 * Every admin screen (team, links, reports, artist requests) is a titled list
 * of cards inside the same frame, so one loading screen covers them all. It
 * sits above the role gate on purpose: it draws no data and no names, so it
 * is the same for somebody who will be refused.
 */
export default function AdminLoading() {
  return (
    <FramedSkeleton titleWidth="w-40">
      <Bone className="mt-1 h-[13px] w-4/5 !rounded-md" />

      <ul aria-hidden="true" className="mt-4 flex flex-col gap-3">
        {Array.from({ length: 4 }, (_, i) => (
          <li key={i} className="rounded-[20px] bg-surface-1 p-4">
            <Bone className="h-4 w-1/2 !rounded-md" />
            <Bone className="mt-2.5 h-3 w-4/5 !rounded-md" />
            <Bone className="mt-4 h-11 !rounded-full" />
          </li>
        ))}
      </ul>
    </FramedSkeleton>
  );
}
