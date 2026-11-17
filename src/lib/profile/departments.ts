/**
 * SUGGESTIONS for the department box on "About you". NOT a closed set: the box accepts
 * any text of 1 to 60 characters (profiles_department_shape, 0037), and a member whose
 * department is missing from this list, or is named differently, just types it.
 *
 * ======================================================================================
 * UNVERIFIED DRAFT. This list was written from general knowledge of how Nigerian
 * universities arrange their faculties and from the two departments that appear in the
 * designs. It has NOT been checked against OAU's own faculty and department list. Names
 * may be missing, merged, split, renamed or filed under the wrong faculty. The owner is
 * to check it against the university's website or a student before the beta, and then
 * delete this banner. Nothing depends on any entry being right: it only feeds
 * suggestions as somebody types.
 * ======================================================================================
 *
 * Plain department names, alphabetical, no faculty: a student knows their department,
 * not necessarily where the university files it. No client-side validation uses it.
 */

export const DEPARTMENTS_DRAFT_UNVERIFIED: readonly string[] = [
  "Accounting",
  "Agricultural Economics and Extension",
  "Agricultural and Environmental Engineering",
  "Animal Science",
  "Anatomy",
  "Architecture",
  "Banking and Finance",
  "Biochemistry",
  "Botany",
  "Building",
  "Business Administration",
  "Chemical Engineering",
  "Chemistry",
  "Civil Engineering",
  "Computer Science",
  "Computer Science and Engineering",
  "Crop Production and Protection",
  "Dentistry",
  "Dramatic Arts",
  "Economics",
  "Educational Foundations and Counselling",
  "Educational Management",
  "Electronic and Electrical Engineering",
  "English Language",
  "Estate Management",
  "Food Science and Technology",
  "Foreign Languages",
  "Geography",
  "Geology",
  "History",
  "Industrial Relations and Personnel Management",
  "International Relations",
  "Law",
  "Linguistics and African Languages",
  "Local Government and Development Administration",
  "Mass Communication",
  "Materials Science and Engineering",
  "Mathematics",
  "Mechanical Engineering",
  "Medical Rehabilitation",
  "Medicine and Surgery",
  "Microbiology",
  "Music",
  "Nursing",
  "Pharmacy",
  "Philosophy",
  "Physics",
  "Physiology",
  "Political Science",
  "Psychology",
  "Public Administration",
  "Quantity Surveying",
  "Religious Studies",
  "Soil Science and Land Resources Management",
  "Sociology and Anthropology",
  "Urban and Regional Planning",
  "Zoology",
];

/**
 * Up to `limit` suggestions that contain what has been typed, prefix matches first.
 * Case-insensitive; an empty box suggests nothing rather than the whole list.
 */
export function suggestDepartments(typed: string, limit = 6): string[] {
  const needle = typed.trim().toLowerCase();

  if (needle === "") return [];

  const starts: string[] = [];
  const contains: string[] = [];

  for (const name of DEPARTMENTS_DRAFT_UNVERIFIED) {
    const hay = name.toLowerCase();

    if (hay.startsWith(needle)) starts.push(name);
    else if (hay.includes(needle)) contains.push(name);
  }

  return [...starts, ...contains].slice(0, limit);
}
