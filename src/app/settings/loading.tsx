import { Bone, FramedSkeleton, RowBone } from "@/components/skeletons";

/** Settings: the theme control, then the grouped rows. */
export default function SettingsLoading() {
  return (
    <FramedSkeleton titleWidth="w-28">
      <div aria-hidden="true" className="mt-4">
        <Bone className="h-5 w-32 !rounded-md" />
        <Bone className="mt-3 h-12 !rounded-full" />
      </div>

      {["w-24", "w-28"].map((width) => (
        <div key={width} aria-hidden="true" className="mt-7">
          <Bone className={`mb-1 h-5 !rounded-md ${width}`} />
          <RowBone />
          <RowBone className="w-1/2" />
          <RowBone className="w-1/3" />
        </div>
      ))}
    </FramedSkeleton>
  );
}
