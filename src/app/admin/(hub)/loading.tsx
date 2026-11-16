import { Bone, FramedSkeleton } from "@/components/skeletons";

/** The hub: a title and a stack of cards (one line each). */
export default function AdminHubLoading() {
  return (
    <FramedSkeleton titleWidth="w-24">
      <Bone className="mt-1 h-[13px] w-32 !rounded-md" />

      <ul aria-hidden="true" className="mt-4 flex flex-col gap-3">
        {Array.from({ length: 3 }, (_, i) => (
          <li
            key={i}
            className="flex min-h-[76px] items-center gap-3 rounded-[20px] bg-surface-1 p-4"
          >
            <div className="flex min-w-0 flex-1 flex-col gap-2">
              <Bone className="h-[17px] w-2/5 !rounded-md" />
              <Bone className="h-3 w-4/5 !rounded-md" />
            </div>
            <Bone className="size-7 shrink-0 !rounded-full" />
          </li>
        ))}
      </ul>
    </FramedSkeleton>
  );
}
