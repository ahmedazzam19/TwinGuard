/// Normalises a course title so the same course can be matched across the
/// attendance, timetable and results pages (case, spacing and HTML entities
/// can differ slightly between them).
String normalizeCourseName(String s) => s
    .replaceAll('&amp;', '&')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim()
    .toLowerCase();
