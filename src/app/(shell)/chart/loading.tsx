import { Bone, SkeletonRoot, TrackRowsSkeleton } from "@/components/skeletons";

/** Chart: title and week line, the leader card, then the ranked rows. */
export default function ChartLoading() {
  return (
    <SkeletonRoot className="px-5 pb-6">
      <div aria-hidden="true" className="pt-3">
        <Bone className="h-[26px] w-28 !rounded-md" />
        <Bone className="mt-2 h-[13px] w-44 !rounded-md" />
      </div>

      <Bone className="mb-2 mt-4 min-h-[128px] !rounded-[20px]" />
      <TrackRowsSkeleton count={5} />
    </SkeletonRoot>
  );
}
