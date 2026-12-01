/// Current date as `YYYY-MM-DD` (local time). Used for new records so nothing
/// is stamped with a fixed sample date.
String todayIso([DateTime? now]) {
  final d = now ?? DateTime.now();
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}
