// Tiny date formatting helpers (so we don't need an extra package).

const _months = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String _two(int n) => n.toString().padLeft(2, '0');

/// e.g. "Nov 30, 2026 · 14:05"
String formatDate(DateTime d) =>
    '${_months[d.month - 1]} ${d.day}, ${d.year} · ${_two(d.hour)}:${_two(d.minute)}';

/// e.g. "Survey Nov 30 14:05"
String defaultSurveyName(DateTime d) =>
    'Survey ${_months[d.month - 1]} ${d.day} ${_two(d.hour)}:${_two(d.minute)}';
