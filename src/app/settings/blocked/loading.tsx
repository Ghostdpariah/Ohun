import { Bone, FramedSkeleton } from "@/components/skeletons";

/** Blocked people: a line of explanation and the list. */
export default function BlockedLoading() {
  return (
    <FramedSkeleton titleWidth="w-40">
      <Bone className="mt-1 h-[13px] w-4/5 !rounded-md" />

      <ul aria-hidden="true" className="mt-4 flex flex-col gap-2.5">
        {Array.from({ length: 3 }, (_, i) => (
          <li
            key={i}
            className="flex items-center gap-3 rounded-[20px] bg-surface-1 p-3"
          >
            <Bone className="size-[52px] shrink-0 !rounded-full" />
            <Bone className="h-4 w-2/5 !rounded-md" />
            <Bone className="ml-auto h-9 w-20 !rounded-full" />
          </li>
        ))}
      </ul>
    </FramedSkeleton>
  );
}
