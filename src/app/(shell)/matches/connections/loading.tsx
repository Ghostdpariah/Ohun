import { Bone, RoundBone, SkeletonRoot } from "@/components/skeletons";

/** Connections: back button and title, a line of explanation, then the people. */
export default function ConnectionsLoading() {
  return (
    <SkeletonRoot className="px-5 pb-6">
      <div aria-hidden="true" className="flex h-16 items-center gap-2 pt-3">
        <RoundBone className="-ml-2.5" />
        <Bone className="h-[26px] w-40 !rounded-md" />
      </div>

      <Bone className="mt-1 h-[13px] w-4/5 !rounded-md" />

      <ul aria-hidden="true" className="mt-4 flex flex-col gap-2.5">
        {Array.from({ length: 4 }, (_, i) => (
          <li
            key={i}
            className="flex items-center gap-3 rounded-[20px] bg-surface-1 p-3"
          >
            <Bone className="size-[52px] shrink-0 !rounded-full" />
            <div className="flex min-w-0 flex-1 flex-col gap-2">
              <Bone className="h-4 w-2/5 !rounded-md" />
              <Bone className="h-3 w-3/5 !rounded-md" />
            </div>
            <div className="flex gap-2">
              <RoundBone />
              <RoundBone />
            </div>
          </li>
        ))}
      </ul>
    </SkeletonRoot>
  );
}
