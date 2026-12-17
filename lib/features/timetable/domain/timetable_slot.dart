import '../../../core/ecs/academic_year.dart';
import '../../../core/ecs/school_entity.dart';

class TimetableSlotEntity {
  const TimetableSlotEntity({
    required this.id,
    required this.classroomId,
    required this.subjectId,
    required this.teacherId,
    required this.day,
    required this.period,
    required this.timeRange,
    required this.room,
    this.lessonPlanId,
    this.academicYear,
    this.gradeLevel,
    this.substituteTeacherId,
    this.substituteNote,
  });

  final String id;
  final String classroomId;
  final String subjectId;
  final String teacherId;
  final String day;
  final int period;
  final String timeRange;
  final String room;
  final String? lessonPlanId;
  final String? academicYear;
  final String? gradeLevel;
  final String? substituteTeacherId;
  final String? substituteNote;

  bool get hasSubstituteCover =>
      substituteTeacherId != null &&
      substituteTeacherId!.trim().isNotEmpty &&
      substituteTeacherId!.trim() != teacherId;

  String get effectiveTeacherId =>
      hasSubstituteCover ? substituteTeacherId!.trim() : teacherId;

  bool involvesTeacher(String tid) =>
      teacherId == tid ||
      (substituteTeacherId != null && substituteTeacherId!.trim() == tid);

  String get effectiveAcademicYear =>
      (academicYear != null && isValidAcademicYearId(academicYear!))
          ? academicYear!
          : '2026';

  TimetableSlotEntity copyWith({
    String? classroomId,
    String? subjectId,
    String? teacherId,
    String? day,
    int? period,
    String? timeRange,
    String? room,
    String? lessonPlanId,
    bool clearLessonPlan = false,
    String? academicYear,
    String? gradeLevel,
    String? substituteTeacherId,
    String? substituteNote,
    bool clearSubstitute = false,
  }) {
    return TimetableSlotEntity(
      id: id,
      classroomId: classroomId ?? this.classroomId,
      subjectId: subjectId ?? this.subjectId,
      teacherId: teacherId ?? this.teacherId,
      day: day ?? this.day,
      period: period ?? this.period,
      timeRange: timeRange ?? this.timeRange,
      room: room ?? this.room,
      lessonPlanId: clearLessonPlan ? null : (lessonPlanId ?? this.lessonPlanId),
      academicYear: academicYear ?? this.academicYear,
      gradeLevel: gradeLevel ?? this.gradeLevel,
      substituteTeacherId: clearSubstitute
          ? null
          : (substituteTeacherId ?? this.substituteTeacherId),
      substituteNote:
          clearSubstitute ? null : (substituteNote ?? this.substituteNote),
    );
  }

  factory TimetableSlotEntity.fromMap(String id, Map<String, dynamic> map) {
    final rawYear = map['academicYear'] as String?;
    final rawSubId = (map['substituteTeacherId'] as String?)?.trim();
    final rawSubNote = (map['substituteNote'] as String?)?.trim();
    return TimetableSlotEntity(
      id: id,
      classroomId: map['classroomId'] as String? ?? '',
      subjectId: map['subjectId'] as String? ?? '',
      teacherId: map['teacherId'] as String? ?? '',
      day: map['day'] as String? ?? 'Mon',
      period: (map['period'] as num?)?.toInt() ?? 1,
      timeRange: map['timeRange'] as String? ?? '',
      room: map['room'] as String? ?? '',
      lessonPlanId: map['lessonPlanId'] as String?,
      academicYear: (rawYear != null && isValidAcademicYearId(rawYear))
          ? rawYear
          : null,
      gradeLevel: map['gradeLevel'] as String?,
      substituteTeacherId:
          (rawSubId != null && rawSubId.isNotEmpty) ? rawSubId : null,
      substituteNote:
          (rawSubNote != null && rawSubNote.isNotEmpty) ? rawSubNote : null,
    );
  }

  Map<String, dynamic> toMap() => {
        'classroomId': classroomId,
        'subjectId': subjectId,
        'teacherId': teacherId,
        'day': day,
        'period': period,
        'timeRange': timeRange,
        'room': room,
        if (academicYear != null) 'academicYear': academicYear,
        if (gradeLevel != null) 'gradeLevel': gradeLevel,
        if (hasSubstituteCover) 'substituteTeacherId': substituteTeacherId!.trim(),
        if (hasSubstituteCover &&
            substituteNote != null &&
            substituteNote!.trim().isNotEmpty)
          'substituteNote': substituteNote!.trim(),
      };
}

enum TimetableConflictType { classroom, teacher, room }

class TimetableConflictDetail {
  const TimetableConflictDetail({
    required this.type,
    required this.conflictingSlot,
    required this.message,
  });

  final TimetableConflictType type;
  final TimetableSlotEntity conflictingSlot;
  final String message;
}

class TimetableConflictValidator {
  const TimetableConflictValidator._();

  static ({int start, int end})? _parseMinutes(String timeRange) {
    final match = RegExp(r'(\d{1,2}):(\d{2})\s*[-–—]\s*(\d{1,2}):(\d{2})')
        .firstMatch(timeRange);
    if (match == null) {
      return null;
    }
    final start =
        int.parse(match.group(1)!) * 60 + int.parse(match.group(2)!);
    final end = int.parse(match.group(3)!) * 60 + int.parse(match.group(4)!);
    if (end <= start) {
      return null;
    }
    return (start: start, end: end);
  }

  static bool _timesConflict(TimetableSlotEntity a, TimetableSlotEntity b) {
    if (a.period == b.period) {
      return true;
    }
    final parsedA = _parseMinutes(a.timeRange);
    final parsedB = _parseMinutes(b.timeRange);
    if (parsedA == null || parsedB == null) {
      return false;
    }
    return parsedA.start < parsedB.end && parsedB.start < parsedA.end;
  }

  static List<TimetableConflictDetail> detectConflicts({
    required List<TimetableSlotEntity> existingSlots,
    required TimetableSlotEntity candidate,
    String? ignoreSlotId,
    List<ClassroomEntity> classrooms = const [],
    List<TeacherEntity> teachers = const [],
    List<SubjectEntity> subjects = const [],
  }) {
    final normalizedRoom = candidate.room.trim().toLowerCase();
    final normalizedDay = candidate.day.trim().toLowerCase();
    final classById = {for (final c in classrooms) c.id: c.name};
    final teacherById = {for (final t in teachers) t.id: t.name};
    final subjectById = {for (final s in subjects) s.id: '${s.code}: ${s.name}'};

    final conflicts = <TimetableConflictDetail>[];
    for (final slot in existingSlots) {
      if (ignoreSlotId != null && slot.id == ignoreSlotId) {
        continue;
      }
      if (slot.id == candidate.id) {
        continue;
      }
      if (slot.day.trim().toLowerCase() != normalizedDay) {
        continue;
      }
      if (!_timesConflict(slot, candidate)) {
        continue;
      }

      final clsLabel = classById[slot.classroomId] ?? slot.classroomId;
      final activeTeacherId = slot.effectiveTeacherId;
      final teacherLabel = teacherById[activeTeacherId] ?? activeTeacherId;
      final subjectLabel = subjectById[slot.subjectId] ?? slot.subjectId;
      final slotWhen = '${slot.day} Period ${slot.period} (${slot.timeRange})';

      if (slot.classroomId == candidate.classroomId) {
        conflicts.add(
          TimetableConflictDetail(
            type: TimetableConflictType.classroom,
            conflictingSlot: slot,
            message:
                'Class collision: $clsLabel already has $subjectLabel with $teacherLabel on $slotWhen in Room ${slot.room}.',
          ),
        );
      } else if (activeTeacherId == candidate.effectiveTeacherId) {
        final coverTag = slot.hasSubstituteCover || candidate.hasSubstituteCover
            ? ' (cover assignment)'
            : '';
        conflicts.add(
          TimetableConflictDetail(
            type: TimetableConflictType.teacher,
            conflictingSlot: slot,
            message:
                'Teacher collision$coverTag: $teacherLabel is already scheduled in $clsLabel ($subjectLabel) on $slotWhen in Room ${slot.room}.',
          ),
        );
      } else if (normalizedRoom.isNotEmpty &&
          slot.room.trim().toLowerCase() == normalizedRoom) {
        conflicts.add(
          TimetableConflictDetail(
            type: TimetableConflictType.room,
            conflictingSlot: slot,
            message:
                'Room collision: Room "${slot.room.trim()}" is already occupied by $clsLabel ($subjectLabel with $teacherLabel) on $slotWhen.',
          ),
        );
      }
    }
    return conflicts;
  }

  static String? detectConflict({
    required List<TimetableSlotEntity> existingSlots,
    required TimetableSlotEntity candidate,
    String? ignoreSlotId,
    List<ClassroomEntity> classrooms = const [],
    List<TeacherEntity> teachers = const [],
    List<SubjectEntity> subjects = const [],
  }) {
    final conflicts = detectConflicts(
      existingSlots: existingSlots,
      candidate: candidate,
      ignoreSlotId: ignoreSlotId,
      classrooms: classrooms,
      teachers: teachers,
      subjects: subjects,
    );
    return conflicts.isEmpty ? null : conflicts.first.message;
  }
}
