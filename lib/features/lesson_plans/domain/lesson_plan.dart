import '../../../core/ecs/academic_year.dart';
import '../../schemes/domain/scheme_nodes.dart';

enum LessonStatus {
  planned('planned', 'Planned'),
  inProgress('in_progress', 'In Progress'),
  taught('taught', 'Taught');

  const LessonStatus(this.key, this.label);
  final String key;
  final String label;

  static LessonStatus fromKey(String? raw) {
    return LessonStatus.values.firstWhere(
      (s) => s.key == raw,
      orElse: () => LessonStatus.planned,
    );
  }
}

class LessonPlanEntity {
  const LessonPlanEntity({
    required this.id,
    required this.teacherId,
    required this.classroomId,
    required this.subjectId,
    required this.strandId,
    required this.substrandId,
    this.timetableSlotId,
    required this.title,
    required this.scheduledDate,
    required this.lessonsDelivered,
    required this.status,
    required this.reflectionNote,
    this.academicYear,
    this.gradeLevel,
    this.taughtByTeacherId,
    this.taughtAt,
    this.updatedBy,
    this.updatedAt,
    this.weekNumber = '',
    this.periodsAllocated = 1,
    this.specificLearningOutcomes = '',
    this.keyInquiryQuestions = const [],
    this.learningExperiences = '',
    this.learningResources = const [],
    this.assessmentMethods = const [],
    this.assessmentActivity = '',
  });

  final String id;
  final String teacherId;
  final String classroomId;
  final String subjectId;
  final String strandId;
  final String substrandId;
  final String? timetableSlotId;
  final String title;
  final String scheduledDate;
  final int lessonsDelivered;
  final LessonStatus status;
  final String reflectionNote;
  final String? academicYear;
  final String? gradeLevel;
  final String? taughtByTeacherId;
  final String? taughtAt;
  final String? updatedBy;
  final String? updatedAt;

  String get effectiveAcademicYear =>
      (academicYear != null && isValidAcademicYearId(academicYear!))
          ? academicYear!
          : inferAcademicYearFromIsoDate(scheduledDate);

  /// Rich instructional fields (automatically inherited from SchemeSubstrandEntity when empty)
  final String weekNumber;
  final int periodsAllocated;
  final String specificLearningOutcomes;
  final List<String> keyInquiryQuestions;
  final String learningExperiences;
  final List<String> learningResources;
  final List<String> assessmentMethods;
  final String assessmentActivity;

  String get effectiveTeacherId =>
      (taughtByTeacherId?.isNotEmpty ?? false) ? taughtByTeacherId! : teacherId;

  bool get hasCurriculumDetails =>
      weekNumber.trim().isNotEmpty ||
      specificLearningOutcomes.trim().isNotEmpty ||
      keyInquiryQuestions.isNotEmpty ||
      learningExperiences.trim().isNotEmpty ||
      learningResources.isNotEmpty ||
      assessmentMethods.isNotEmpty ||
      assessmentActivity.trim().isNotEmpty;

  /// Populates blank instructional fields from the linked Scheme of Work substrand.
  LessonPlanEntity inheritMissingFromSubstrand(SchemeSubstrandEntity sub) {
    final inheritedMethods =
        assessmentMethods.isNotEmpty ? assessmentMethods : sub.assessmentMethods;
    final defaultAssessment = sub.suggestedEvidence.trim().isNotEmpty
        ? sub.suggestedEvidence.trim()
        : (sub.assessmentMethods.isNotEmpty
            ? sub.assessmentMethods.join(', ')
            : '');

    return copyWith(
      weekNumber:
          weekNumber.trim().isNotEmpty ? weekNumber : sub.weekLabel,
      specificLearningOutcomes: specificLearningOutcomes.trim().isNotEmpty
          ? specificLearningOutcomes
          : sub.learningOutcome,
      keyInquiryQuestions: keyInquiryQuestions.isNotEmpty
          ? keyInquiryQuestions
          : sub.keyInquiryQuestions,
      learningExperiences: learningExperiences.trim().isNotEmpty
          ? learningExperiences
          : sub.learningExperiences,
      learningResources: learningResources.isNotEmpty
          ? learningResources
          : sub.learningResources,
      assessmentMethods: inheritedMethods,
      assessmentActivity: assessmentActivity.trim().isNotEmpty
          ? assessmentActivity
          : defaultAssessment,
    );
  }

  LessonPlanEntity copyWith({
    String? teacherId,
    String? classroomId,
    String? subjectId,
    String? strandId,
    String? substrandId,
    String? timetableSlotId,
    bool clearTimetableSlot = false,
    String? title,
    String? scheduledDate,
    LessonStatus? status,
    int? lessonsDelivered,
    String? reflectionNote,
    String? academicYear,
    String? gradeLevel,
    String? taughtByTeacherId,
    String? taughtAt,
    String? updatedBy,
    String? updatedAt,
    String? weekNumber,
    int? periodsAllocated,
    String? specificLearningOutcomes,
    List<String>? keyInquiryQuestions,
    String? learningExperiences,
    List<String>? learningResources,
    List<String>? assessmentMethods,
    String? assessmentActivity,
  }) {
    return LessonPlanEntity(
      id: id,
      teacherId: teacherId ?? this.teacherId,
      classroomId: classroomId ?? this.classroomId,
      subjectId: subjectId ?? this.subjectId,
      strandId: strandId ?? this.strandId,
      substrandId: substrandId ?? this.substrandId,
      timetableSlotId:
          clearTimetableSlot ? null : (timetableSlotId ?? this.timetableSlotId),
      title: title ?? this.title,
      scheduledDate: scheduledDate ?? this.scheduledDate,
      lessonsDelivered: lessonsDelivered ?? this.lessonsDelivered,
      status: status ?? this.status,
      reflectionNote: reflectionNote ?? this.reflectionNote,
      academicYear: academicYear ?? this.academicYear,
      gradeLevel: gradeLevel ?? this.gradeLevel,
      taughtByTeacherId: taughtByTeacherId ?? this.taughtByTeacherId,
      taughtAt: taughtAt ?? this.taughtAt,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedAt: updatedAt ?? this.updatedAt,
      weekNumber: weekNumber ?? this.weekNumber,
      periodsAllocated: periodsAllocated ?? this.periodsAllocated,
      specificLearningOutcomes:
          specificLearningOutcomes ?? this.specificLearningOutcomes,
      keyInquiryQuestions: keyInquiryQuestions ?? this.keyInquiryQuestions,
      learningExperiences: learningExperiences ?? this.learningExperiences,
      learningResources: learningResources ?? this.learningResources,
      assessmentMethods: assessmentMethods ?? this.assessmentMethods,
      assessmentActivity: assessmentActivity ?? this.assessmentActivity,
    );
  }

  static List<String> _readStringList(dynamic raw) {
    if (raw is List) {
      return raw
          .map((e) => e.toString().trim())
          .where((s) => s.isNotEmpty)
          .toList();
    }
    return const [];
  }

  factory LessonPlanEntity.fromMap(String id, Map<String, dynamic> map) {
    final date = map['scheduledDate'] as String? ?? '';
    final rawYear = map['academicYear'] as String?;
    return LessonPlanEntity(
      id: id,
      teacherId: map['teacherId'] as String? ?? '',
      classroomId: map['classroomId'] as String? ?? '',
      subjectId: map['subjectId'] as String? ?? '',
      strandId: map['strandId'] as String? ?? '',
      substrandId: map['substrandId'] as String? ?? '',
      timetableSlotId: map['timetableSlotId'] as String?,
      title: map['title'] as String? ?? '',
      scheduledDate: date,
      lessonsDelivered: (map['lessonsDelivered'] as num?)?.toInt() ?? 0,
      status: LessonStatus.fromKey(map['status'] as String?),
      reflectionNote: map['reflectionNote'] as String? ?? '',
      academicYear: (rawYear != null && isValidAcademicYearId(rawYear))
          ? rawYear
          : inferAcademicYearFromIsoDate(date),
      gradeLevel: map['gradeLevel'] as String?,
      taughtByTeacherId: map['taughtByTeacherId'] as String?,
      taughtAt: map['taughtAt'] as String?,
      updatedBy: map['updatedBy'] as String?,
      updatedAt: map['updatedAt'] as String?,
      weekNumber: map['weekNumber'] as String? ?? '',
      periodsAllocated: (map['periodsAllocated'] as num?)?.toInt() ?? 1,
      specificLearningOutcomes:
          map['specificLearningOutcomes'] as String? ?? '',
      keyInquiryQuestions: _readStringList(map['keyInquiryQuestions']),
      learningExperiences: map['learningExperiences'] as String? ?? '',
      learningResources: _readStringList(map['learningResources']),
      assessmentMethods: _readStringList(map['assessmentMethods']),
      assessmentActivity: map['assessmentActivity'] as String? ?? '',
    );
  }

  Map<String, dynamic> toMap() => {
        'teacherId': teacherId,
        'classroomId': classroomId,
        'subjectId': subjectId,
        'strandId': strandId,
        'substrandId': substrandId,
        'timetableSlotId': timetableSlotId,
        'title': title,
        'scheduledDate': scheduledDate,
        'lessonsDelivered': lessonsDelivered,
        'status': status.key,
        'reflectionNote': reflectionNote,
        'academicYear': effectiveAcademicYear,
        if (gradeLevel != null) 'gradeLevel': gradeLevel,
        'taughtByTeacherId': taughtByTeacherId,
        'taughtAt': taughtAt,
        'updatedBy': updatedBy,
        'updatedAt': updatedAt,
        if (weekNumber.isNotEmpty) 'weekNumber': weekNumber,
        if (periodsAllocated != 1) 'periodsAllocated': periodsAllocated,
        if (specificLearningOutcomes.isNotEmpty)
          'specificLearningOutcomes': specificLearningOutcomes,
        if (keyInquiryQuestions.isNotEmpty)
          'keyInquiryQuestions': keyInquiryQuestions,
        if (learningExperiences.isNotEmpty)
          'learningExperiences': learningExperiences,
        if (learningResources.isNotEmpty)
          'learningResources': learningResources,
        if (assessmentMethods.isNotEmpty)
          'assessmentMethods': assessmentMethods,
        if (assessmentActivity.isNotEmpty)
          'assessmentActivity': assessmentActivity,
      };
}
