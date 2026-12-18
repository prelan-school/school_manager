import 'package:material_ui/material_ui.dart';

const List<({String key, String label})> schoolEventKinds = [
  (key: 'event', label: 'School Event'),
  (key: 'holiday', label: 'Holiday'),
  (key: 'exam', label: 'Exam'),
  (key: 'meeting', label: 'Meeting'),
  (key: 'sports', label: 'Sports'),
];

Color schoolEventKindColor(String kind) {
  switch (kind.toLowerCase()) {
    case 'holiday':
      return const Color(0xFF0F766E);
    case 'exam':
      return const Color(0xFFBE123C);
    case 'meeting':
      return const Color(0xFFB45309);
    case 'sports':
      return const Color(0xFF0369A1);
    default:
      return const Color(0xFF3730A3);
  }
}

String schoolEventKindLabel(String kind) {
  final normalized = kind.toLowerCase();
  for (final item in schoolEventKinds) {
    if (item.key == normalized) return item.label;
  }
  return 'School Event';
}

IconData schoolEventKindIcon(String kind) {
  switch (kind.toLowerCase()) {
    case 'holiday':
      return Icons.event_available_outlined;
    case 'exam':
      return Icons.assignment_outlined;
    case 'meeting':
      return Icons.groups_outlined;
    case 'sports':
      return Icons.directions_run_outlined;
    default:
      return Icons.calendar_today_outlined;
  }
}
