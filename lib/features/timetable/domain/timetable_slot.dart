import '../../../core/ecs/academic_year.dart';
import '../../../core/ecs/school_entity.dart';

class TimetableBlockTypes {
  const TimetableBlockTypes._();

  static const String teaching = 'teaching';
  static const String assembly = 'assembly';
  static const String breakTime = 'break';
  static const String lunch = 'lunch';
  static const String games = 'games';
  static const String other = 'other';

  static const List<String> all = [
    teaching,
    assembly,
    breakTime,
    lunch,
    games,
    other,
  ];

  static String normalize(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    return all.contains(clean) ? clean : teaching;
  }

  static String label(String? raw) {
    switch (normalize(raw)) {
      case assembly:
        return 'Assembly';
      case breakTime:
        return 'Break';
      case lunch:
        return 'Lunch';
      case games:
        return 'Games';
      case other:
        return 'Activity';
      case teaching:
      default:
        return 'Lesson';
    }
  }

  static String defaultTitle(String? raw) {
    switch (normalize(raw)) {
      case assembly:
        return 'Morning Assembly';
      case breakTime:
        return 'Tea Break';
      case lunch:
        return 'Lunch Break';
      case games:
        return 'Games & Sports';
      case other:
        return 'School Activity';
      case teaching:
      default:
        return '';
    }
  }
}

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
    this.blockType = TimetableBlockTypes.teaching,
    this.title,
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
  final String blockType;
  final String? title;

  String get normalizedBlockType => TimetableBlockTypes.normalize(blockType);

  bool get isTeachingBlock =>
      normalizedBlockType == TimetableBlockTypes.teaching;

  String get blockTypeLabel => TimetableBlockTypes.label(normalizedBlockType);

  String get displayTitle {
    final clean = (title ?? '').trim();
    if (clean.isNotEmpty) {
      return clean;
    }
    return isTeachingBlock
        ? subjectId
        : TimetableBlockTypes.defaultTitle(normalizedBlockType);
  }

  /// Parses the starting minute-of-day from `HH:MM - HH:MM`, or null if unset.
  int? get startMinutes {
    final match = RegExp(r'(\d{1,2}):(\d{2})').firstMatch(timeRange);
    if (match == null) return null;
    final h = int.tryParse(match.group(1)!) ?? 0;
    final m = int.tryParse(match.group(2)!) ?? 0;
    return h * 60 + m;
  }

  /// Displays `P1 (08:00 - 08:45)` for lessons and just `09:45 - 10:30` for
  /// breaks, lunch, assemblies, or other non-teaching blocks.
  String get timePrefixLabel =>
      isTeachingBlock ? 'P$period ($timeRange)' : timeRange;

  static int compareByTimeThenPeriod(
    TimetableSlotEntity a,
    TimetableSlotEntity b,
  ) {
    final startA = a.startMinutes;
    final startB = b.startMinutes;
    if (startA != null && startB != null && startA != startB) {
      return startA.compareTo(startB);
    }
    final periodCmp = a.period.compareTo(b.period);
    if (periodCmp != 0) return periodCmp;
    return a.timeRange.compareTo(b.timeRange);
  }

  bool get hasSubstituteCover =>
      isTeachingBlock &&
      substituteTeacherId != null &&
      substituteTeacherId!.trim().isNotEmpty &&
      substituteTeacherId!.trim() != teacherId;

  String get effectiveTeacherId =>
      hasSubstituteCover ? substituteTeacherId!.trim() : teacherId;

  bool involvesTeacher(String tid) =>
      isTeachingBlock &&
      tid.trim().isNotEmpty &&
      (teacherId == tid ||
          (substituteTeacherId != null && substituteTeacherId!.trim() == tid));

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
    String? blockType,
    String? title,
    bool clearTitle = false,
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
      blockType: blockType ?? this.blockType,
      title: clearTitle ? null : (title ?? this.title),
    );
  }

  factory TimetableSlotEntity.fromMap(String id, Map<String, dynamic> map) {
    final rawYear = map['academicYear'] as String?;
    final rawSubId = (map['substituteTeacherId'] as String?)?.trim();
    final rawSubNote = (map['substituteNote'] as String?)?.trim();
    final rawTitle = (map['title'] as String?)?.trim();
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
      blockType: TimetableBlockTypes.normalize(map['blockType'] as String?),
      title: (rawTitle != null && rawTitle.isNotEmpty) ? rawTitle : null,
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
        if (!isTeachingBlock) 'blockType': normalizedBlockType,
        if ((title ?? '').trim().isNotEmpty) 'title': title!.trim(),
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
      final subjectLabel = slot.isTeachingBlock
          ? (subjectById[slot.subjectId] ?? slot.subjectId)
          : slot.displayTitle;
      final slotWhen = '${slot.day} Period ${slot.period} (${slot.timeRange})';

      if (slot.classroomId == candidate.classroomId) {
        final roomPart =
            slot.room.trim().isNotEmpty ? ' in Room ${slot.room.trim()}' : '';
        final whoPart = slot.isTeachingBlock && teacherLabel.trim().isNotEmpty
            ? ' with $teacherLabel'
            : '';
        conflicts.add(
          TimetableConflictDetail(
            type: TimetableConflictType.classroom,
            conflictingSlot: slot,
            message:
                'Class collision: $clsLabel already has $subjectLabel$whoPart on $slotWhen$roomPart.',
          ),
        );
      } else if (slot.isTeachingBlock &&
          candidate.isTeachingBlock &&
          activeTeacherId.trim().isNotEmpty &&
          activeTeacherId == candidate.effectiveTeacherId) {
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
      } else if (slot.isTeachingBlock &&
          candidate.isTeachingBlock &&
          normalizedRoom.isNotEmpty &&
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
