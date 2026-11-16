import {
  Bone,
  RoundBone,
  SkeletonRoot,
  TrackRowsSkeleton,
} from "@/components/skeletons";

/** An artist's page: back button, the big avatar and name, Play and Follow, the tracks. */
export default function ArtistLoading() {
  return (
    <SkeletonRoot className="pb-4">
      <div
        aria-hidden="true"
        className="flex h-[72px] items-center justify-between px-5 pt-3"
      >
        <RoundBone />
        <RoundBone />
      </div>

      <div aria-hidden="true" className="px-5">
        <div className="mt-2 flex items-center gap-4">
          <Bone className="size-[88px] shrink-0 !rounded-full" />
          <div className="flex min-w-0 flex-1 flex-col gap-2.5">
            <Bone className="h-[26px] w-3/5 !rounded-md" />
            <Bone className="h-[14px] w-2/5 !rounded-md" />
          </div>
        </div>

        <div className="mt-5 flex gap-3">
          <Bone className="h-[var(--h-button)] flex-1 !rounded-full" />
          <Bone className="h-[var(--h-button)] flex-1 !rounded-full" />
        </div>
      </div>

      <TrackRowsSkeleton count={4} className="mt-4 px-3" />
    </SkeletonRoot>
  );
}
