import '../../../core/ecs/academic_year.dart';

class DiaryEntryEntity {
  const DiaryEntryEntity({
    required this.id,
    required this.learnerId,
    required this.classroomId,
    required this.teacherId,
    required this.date,
    required this.homeworkSummary,
    required this.teacherNote,
    required this.parentAcknowledged,
    this.academicYear,
    this.gradeLevel,
    this.subjectId,
    this.strandId,
    this.substrandId,
    this.coreCompetency,
    this.coreValue,
    this.pciFocus,
    this.cslActivity,
    this.parentComment,
    this.acknowledgedAt,
    this.customFields = const {},
  });

  final String id;
  final String learnerId;
  final String classroomId;
  final String teacherId;
  final String date;
  final String homeworkSummary;
  final String teacherNote;
  final bool parentAcknowledged;
  final String? academicYear;
  final String? gradeLevel;
  final String? subjectId;
  final String? strandId;
  final String? substrandId;
  final String? coreCompetency;
  final String? coreValue;
  final String? pciFocus;
  final String? cslActivity;
  final String? parentComment;
  final String? acknowledgedAt;
  final Map<String, dynamic> customFields;

  String get effectiveAcademicYear =>
      (academicYear != null && isValidAcademicYearId(academicYear!))
          ? academicYear!
          : inferAcademicYearFromIsoDate(date);

  DiaryEntryEntity copyWith({
    bool? parentAcknowledged,
    String? parentComment,
    String? acknowledgedAt,
    bool clearAcknowledgedAt = false,
    String? academicYear,
    String? gradeLevel,
  }) {
    return DiaryEntryEntity(
      id: id,
      learnerId: learnerId,
      classroomId: classroomId,
      teacherId: teacherId,
      date: date,
      homeworkSummary: homeworkSummary,
      teacherNote: teacherNote,
      parentAcknowledged: parentAcknowledged ?? this.parentAcknowledged,
      academicYear: academicYear ?? this.academicYear,
      gradeLevel: gradeLevel ?? this.gradeLevel,
      subjectId: subjectId,
      strandId: strandId,
      substrandId: substrandId,
      coreCompetency: coreCompetency,
      coreValue: coreValue,
      pciFocus: pciFocus,
      cslActivity: cslActivity,
      parentComment: parentComment ?? this.parentComment,
      acknowledgedAt:
          clearAcknowledgedAt ? null : (acknowledgedAt ?? this.acknowledgedAt),
      customFields: customFields,
    );
  }

  factory DiaryEntryEntity.fromMap(String id, Map<String, dynamic> map) {
    final date = map['date'] as String? ?? '';
    final rawYear = map['academicYear'] as String?;
    return DiaryEntryEntity(
      id: id,
      learnerId: map['learnerId'] as String? ?? '',
      classroomId: map['classroomId'] as String? ?? '',
      teacherId: map['teacherId'] as String? ?? '',
      date: date,
      homeworkSummary: map['homeworkSummary'] as String? ?? '',
      teacherNote: map['teacherNote'] as String? ?? '',
      parentAcknowledged: map['parentAcknowledged'] as bool? ?? false,
      academicYear: (rawYear != null && isValidAcademicYearId(rawYear))
          ? rawYear
          : inferAcademicYearFromIsoDate(date),
      gradeLevel: map['gradeLevel'] as String?,
      subjectId: map['subjectId'] as String?,
      strandId: map['strandId'] as String?,
      substrandId: map['substrandId'] as String?,
      coreCompetency: map['coreCompetency'] as String?,
      coreValue: map['coreValue'] as String?,
      pciFocus: map['pciFocus'] as String?,
      cslActivity: map['cslActivity'] as String?,
      parentComment: map['parentComment'] as String?,
      acknowledgedAt: map['acknowledgedAt'] as String?,
      customFields: Map<String, dynamic>.from(
        map['customFields'] as Map<dynamic, dynamic>? ?? const {},
      ),
    );
  }

  Map<String, dynamic> toMap() => {
        'learnerId': learnerId,
        'classroomId': classroomId,
        'teacherId': teacherId,
        'date': date,
        'homeworkSummary': homeworkSummary,
        'teacherNote': teacherNote,
        'parentAcknowledged': parentAcknowledged,
        'academicYear': effectiveAcademicYear,
        if (gradeLevel != null) 'gradeLevel': gradeLevel,
        if (subjectId != null) 'subjectId': subjectId,
        if (strandId != null) 'strandId': strandId,
        if (substrandId != null) 'substrandId': substrandId,
        if (coreCompetency != null) 'coreCompetency': coreCompetency,
        if (coreValue != null) 'coreValue': coreValue,
        if (pciFocus != null) 'pciFocus': pciFocus,
        if (cslActivity != null) 'cslActivity': cslActivity,
        if (parentComment != null) 'parentComment': parentComment,
        if (acknowledgedAt != null) 'acknowledgedAt': acknowledgedAt,
        'customFields': customFields,
      };
}
