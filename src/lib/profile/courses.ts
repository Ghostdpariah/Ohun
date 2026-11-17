/**
 * SUGGESTIONS for the course box on "About you". NOT a closed set: the box accepts any
 * text of 1 to 60 characters (profiles_course_shape, 0037), and a member whose course
 * is missing from this list, or is named differently, just types it.
 *
 * SOURCE: a third-party list, myschool.ng's OAU course listing, checked by the team.
 * It is the university's courses as a student would name them ("Computer Science with
 * Economics"), alphabetical, with no faculty, because a student knows their course and
 * not necessarily where the university files it. The longest entry is 44 characters,
 * inside the 60 the database allows. Nothing depends on any entry being right: it only
 * feeds suggestions as somebody types.
 */

export const COURSES: readonly string[] = [
  "Accounting",
  "Adult Education",
  "Agricultural Economics",
  "Agricultural Engineering",
  "Agricultural Extension and Rural Development",
  "Animal Science",
  "Applied Geophysics",
  "Architecture",
  "Biochemistry",
  "Botany",
  "Building",
  "Business Administration",
  "Chemical Engineering",
  "Chemistry",
  "Civil Engineering",
  "Computer Engineering",
  "Computer Science with Economics",
  "Computer Science with Mathematics",
  "Crop Production and Protection",
  "Demography and Social Statistics",
  "Dentistry and Dental Surgery",
  "Dentistry and Dental Technology",
  "Dramatic Arts",
  "Early Childhood and Primary Education",
  "Economics",
  "Education and Biology",
  "Education and Chemistry",
  "Education and Economics",
  "Education and English Language",
  "Education and Fine and Applied Arts",
  "Education and French",
  "Education and Geography",
  "Education and History",
  "Education and Integrated Science",
  "Education and Language Arts",
  "Education and Mathematics",
  "Education and Music",
  "Education and Physics",
  "Education and Political Science",
  "Education and Religious Studies",
  "Education and Social Studies",
  "Education and Yoruba",
  "Educational Management",
  "Electrical and Electronics Engineering",
  "Engineering Physics",
  "English Language",
  "Entrepreneurship",
  "Estate Management",
  "Family, Nutrition and Consumer Sciences",
  "Fine Art",
  "Food Science and Technology",
  "French",
  "Geography",
  "Geology",
  "German",
  "Guidance and Counselling",
  "Health Education",
  "History",
  "Home Economics",
  "Home Economics and Education",
  "Human Nutrition and Dietetics",
  "Industrial Chemistry",
  "Insurance and Actuarial Science",
  "Integrated Science/Mathematics Education",
  "International Relations",
  "Language and Communication Arts Education",
  "Law",
  "Library and Information Science",
  "Linguistics",
  "Linguistics and African Languages",
  "Literature in English",
  "Local Government Administration",
  "Local Government Studies",
  "Mathematics",
  "Mechanical Engineering",
  "Medical Rehabilitation",
  "Medicine and Surgery",
  "Metallurgical and Materials Engineering",
  "Microbiology",
  "Music",
  "Nursing Science",
  "Nutrition and Consumer Services",
  "Pharmacy",
  "Philosophy",
  "Physical and Health Education",
  "Physics",
  "Political Science",
  "Portuguese",
  "Psychology",
  "Public Administration",
  "Quantity Surveying",
  "Religious Studies",
  "Sociology and Anthropology",
  "Soil Science",
  "Statistics",
  "Surveying and Geo-Informatics",
  "Teacher Education Science",
  "Urban and Regional Planning",
  "Yoruba",
  "Zoology",
];

/**
 * Up to `limit` suggestions that contain what has been typed, prefix matches first.
 * Case-insensitive; an empty box suggests nothing rather than the whole list.
 */
export function suggestCourses(typed: string, limit = 6): string[] {
  const needle = typed.trim().toLowerCase();

  if (needle === "") return [];

  const starts: string[] = [];
  const contains: string[] = [];

  for (const name of COURSES) {
    const hay = name.toLowerCase();

    if (hay.startsWith(needle)) starts.push(name);
    else if (hay.includes(needle)) contains.push(name);
  }

  return [...starts, ...contains].slice(0, limit);
}
