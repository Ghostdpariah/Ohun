import { Bone, FramedSkeleton } from "@/components/skeletons";

/** Delete my account: the warning, the list of what happens, and the form. */
export default function DeleteAccountLoading() {
  return (
    <FramedSkeleton titleWidth="w-48">
      <Bone className="mt-1 h-4 w-4/5 !rounded-md" />
      <Bone className="mt-6 h-5 w-32 !rounded-md" />
      <div aria-hidden="true" className="mt-3 flex flex-col gap-2.5">
        <Bone className="h-[13px] w-full !rounded-md" />
        <Bone className="h-[13px] w-11/12 !rounded-md" />
        <Bone className="h-[13px] w-4/5 !rounded-md" />
      </div>
      <Bone className="mt-8 h-12 w-full !rounded-input" />
      <Bone className="mt-4 h-14 w-full !rounded-full" />
    </FramedSkeleton>
  );
}
