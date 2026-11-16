import {
  Bone,
  RoundBone,
  SkeletonRoot,
  TrackRowsSkeleton,
} from "@/components/skeletons";

/** Search: back button and the box, then a few rows. */
export default function SearchLoading() {
  return (
    <SkeletonRoot className="pb-4">
      <div
        aria-hidden="true"
        className="flex h-[72px] items-center gap-3 px-5 pt-3"
      >
        <RoundBone />
        <Bone className="h-12 flex-1 !rounded-full" />
      </div>

      <div aria-hidden="true" className="px-5 pb-1 pt-4">
        <Bone className="h-5 w-20 !rounded-md" />
      </div>
      <TrackRowsSkeleton count={4} className="px-3" />
    </SkeletonRoot>
  );
}
