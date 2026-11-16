import {
  Bone,
  RoundBone,
  SkeletonRoot,
  TrackRowsSkeleton,
} from "@/components/skeletons";

const CHIP_WIDTHS = ["w-16", "w-24", "w-20", "w-24", "w-[72px]"];

/** Feed: header, genre chips, the hero card, then the rows. Same boxes as the page. */
export default function FeedLoading() {
  return (
    <SkeletonRoot>
      <div
        aria-hidden="true"
        className="flex h-16 items-center justify-between px-5 pb-1 pt-4"
      >
        <Bone className="h-7 w-28 !rounded-md" />
        <RoundBone />
      </div>

      <div
        aria-hidden="true"
        className="flex gap-2 overflow-hidden pb-1 pl-5 pr-8 pt-2"
      >
        {CHIP_WIDTHS.map((width, i) => (
          <Bone
            key={i}
            className={`h-[var(--h-chip)] shrink-0 !rounded-full ${width}`}
          />
        ))}
      </div>

      <Bone className="mx-5 mt-3 h-[188px] !rounded-[24px]" />

      <div aria-hidden="true" className="px-5 pb-1 pt-5">
        <Bone className="h-5 w-40 !rounded-md" />
      </div>
      <TrackRowsSkeleton count={5} className="px-3" />
    </SkeletonRoot>
  );
}
