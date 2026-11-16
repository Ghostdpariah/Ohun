import { Bone, RoundBone, SkeletonRoot } from "@/components/skeletons";

/**
 * Matches: the header with its Connections pill, then one card (a photo,
 * a name and chips) and the two round decision buttons under it.
 */
export default function MatchesLoading() {
  return (
    <SkeletonRoot className="px-5 pb-6">
      <div
        aria-hidden="true"
        className="flex min-h-16 items-center justify-between pt-3"
      >
        <Bone className="h-[26px] w-28 !rounded-md" />
        <Bone className="h-11 w-36 !rounded-full" />
      </div>

      <div
        aria-hidden="true"
        className="mt-3 overflow-hidden rounded-[24px] bg-surface-1"
      >
        <Bone className="aspect-[350/318] w-full !rounded-none" />
        <div className="px-4 pb-4 pt-3.5">
          <Bone className="h-[22px] w-40 !rounded-md" />
          <div className="mt-3 flex gap-2">
            <Bone className="h-8 w-20 !rounded-full" />
            <Bone className="h-8 w-24 !rounded-full" />
            <Bone className="h-8 w-16 !rounded-full" />
          </div>
        </div>
      </div>

      <div aria-hidden="true" className="mt-5 flex justify-center gap-6">
        <RoundBone className="!size-16" />
        <RoundBone className="!size-16" />
      </div>
    </SkeletonRoot>
  );
}
