import { Bone, RoundBone, SkeletonRoot } from "@/components/skeletons";

/** How matches reach you: back and title, a line of explanation, two fields. */
export default function HandlesLoading() {
  return (
    <SkeletonRoot className="px-5 pb-6">
      <div aria-hidden="true" className="flex h-16 items-center gap-2 pt-3">
        <RoundBone className="-ml-2.5" />
        <Bone className="h-6 w-44 !rounded-md" />
      </div>

      <Bone className="mt-1 h-[13px] w-full !rounded-md" />
      <Bone className="mt-2 h-[13px] w-3/5 !rounded-md" />

      <div aria-hidden="true" className="mt-6 flex flex-col gap-5">
        {[0, 1].map((i) => (
          <div key={i}>
            <Bone className="mb-2 h-4 w-24 !rounded-md" />
            <Bone className="h-[var(--h-input)]" />
          </div>
        ))}
        <Bone className="h-[var(--h-button)] !rounded-full" />
      </div>
    </SkeletonRoot>
  );
}
