import { Bone, RoundBone, SkeletonRoot } from "@/components/skeletons";

/**
 * Profile: header with the Settings button, the identity card, the three
 * songs, the two link cards and the photo grid.
 */
export default function ProfileLoading() {
  return (
    <SkeletonRoot className="px-5 pb-6">
      <div
        aria-hidden="true"
        className="flex h-16 items-center justify-between pt-3"
      >
        <Bone className="h-[26px] w-28 !rounded-md" />
        <RoundBone />
      </div>

      <div
        aria-hidden="true"
        className="mt-3 flex items-center gap-4 rounded-[20px] bg-surface-1 p-4"
      >
        <Bone className="size-[72px] shrink-0 !rounded-full" />
        <div className="flex min-w-0 flex-1 flex-col gap-2">
          <Bone className="h-5 w-2/5 !rounded-md" />
          <Bone className="h-3 w-3/5 !rounded-md" />
        </div>
      </div>

      <div aria-hidden="true" className="mt-6 flex items-baseline justify-between">
        <Bone className="h-5 w-32 !rounded-md" />
        <Bone className="h-[13px] w-16 !rounded-md" />
      </div>
      <div aria-hidden="true" className="mt-3 flex flex-col gap-2">
        {Array.from({ length: 3 }, (_, i) => (
          <Bone key={i} className="h-14 !rounded-[14px]" />
        ))}
      </div>

      <Bone className="mt-6 h-[76px] !rounded-[20px]" />
      <Bone className="mt-3 h-[76px] !rounded-[20px]" />

      <div aria-hidden="true" className="mt-7">
        <Bone className="h-5 w-28 !rounded-md" />
        <div className="mt-3 grid grid-cols-2 gap-3">
          {Array.from({ length: 4 }, (_, i) => (
            <Bone key={i} className="aspect-square !rounded-[16px]" />
          ))}
        </div>
      </div>
    </SkeletonRoot>
  );
}
