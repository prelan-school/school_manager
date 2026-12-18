import '../../../core/ecs/academic_year.dart';
import '../../../core/ecs/school_entity.dart';
import '../../auth/domain/auth_user.dart';
import '../../learners/domain/learner.dart';

class SchoolEventEntity {
  const SchoolEventEntity({
    required this.id,
    required this.date, // YYYY-MM-DD
    required this.title,
    required this.description,
    required this.kind, // 'holiday', 'exam', 'event', 'meeting', 'sports'
    this.classroomId, // null if school-wide
    this.academicYear,
    this.gradeLevel,
  });

  final String id;
  final String date;
  final String title;
  final String description;
  final String kind;
  final String? classroomId;
  final String? academicYear;
  final String? gradeLevel;

  String get effectiveAcademicYear =>
      (academicYear != null && isValidAcademicYearId(academicYear!))
          ? academicYear!
          : inferAcademicYearFromIsoDate(date);

  SchoolEventEntity copyWith({
    String? date,
    String? title,
    String? description,
    String? kind,
    String? classroomId,
    bool clearClassroom = false,
    String? academicYear,
    String? gradeLevel,
  }) {
    return SchoolEventEntity(
      id: id,
      date: date ?? this.date,
      title: title ?? this.title,
      description: description ?? this.description,
      kind: kind ?? this.kind,
      classroomId: clearClassroom ? null : (classroomId ?? this.classroomId),
      academicYear: academicYear ?? this.academicYear,
      gradeLevel: gradeLevel ?? this.gradeLevel,
    );
  }

  factory SchoolEventEntity.fromMap(String id, Map<String, dynamic> map) {
    final date = map['date'] as String? ?? '2026-11-28';
    final rawYear = map['academicYear'] as String?;
    return SchoolEventEntity(
      id: id,
      date: date,
      title: map['title'] as String? ?? '',
      description: map['description'] as String? ?? '',
      kind: map['kind'] as String? ?? 'event',
      classroomId: map['classroomId'] as String?,
      academicYear: (rawYear != null && isValidAcademicYearId(rawYear))
          ? rawYear
          : inferAcademicYearFromIsoDate(date),
      gradeLevel: map['gradeLevel'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
        'date': date,
        'title': title,
        'description': description,
        'kind': kind,
        'classroomId': classroomId,
        'academicYear': effectiveAcademicYear,
        if (gradeLevel != null) 'gradeLevel': gradeLevel,
      };
}

String formatCalendarDate(DateTime date) {
  final y = date.year.toString().padLeft(4, '0');
  final m = date.month.toString().padLeft(2, '0');
  final d = date.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

DateTime? parseCalendarDate(String raw) {
  final parts = raw.split('-');
  if (parts.length != 3) {
    return null;
  }
  final y = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  final d = int.tryParse(parts[2]);
  if (y == null || m == null || d == null) {
    return null;
  }
  return DateTime(y, m, d);
}

String relativeEventCountdown(String dateStr, DateTime now) {
  final target = parseCalendarDate(dateStr);
  if (target == null) {
    return dateStr;
  }
  final today = DateTime(now.year, now.month, now.day);
  final diff = target.difference(today).inDays;
  if (diff == 0) {
    return 'Today';
  }
  if (diff == 1) {
    return 'Tomorrow';
  }
  if (diff > 1) {
    return 'In $diff days';
  }
  if (diff == -1) {
    return 'Yesterday';
  }
  return '${diff.abs()} days ago';
}

List<SchoolEventEntity> visibleEventsForPortal({
  required List<SchoolEventEntity> events,
  required PortalRole role,
  required List<LearnerEntity> learners,
  AuthUser? user,
  Set<String>? allowedClassroomIds,
}) {
  if (role == PortalRole.admin) {
    return [...events]..sort((a, b) => a.date.compareTo(b.date));
  }
  if (role == PortalRole.teacher) {
    final allowed = allowedClassroomIds ?? const <String>{};
    return events
        .where(
          (e) =>
              e.classroomId == null ||
              e.classroomId!.trim().isEmpty ||
              allowed.contains(e.classroomId),
        )
        .toList()
      ..sort((a, b) => a.date.compareTo(b.date));
  }
  final linkedIds = user?.linkedLearnerIds ?? const <String>[];
  final childClassroomIds = learners
      .where((l) => linkedIds.isEmpty || linkedIds.contains(l.id))
      .map((l) => l.classroomId)
      .toSet();

  return events
      .where(
        (e) =>
            e.classroomId == null ||
            e.classroomId!.isEmpty ||
            childClassroomIds.contains(e.classroomId),
      )
      .toList()
    ..sort((a, b) => a.date.compareTo(b.date));
}
