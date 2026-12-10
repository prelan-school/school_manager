import 'academic_year.dart';

class AuditLogEntry {
  const AuditLogEntry({
    required this.id,
    required this.timestamp,
    required this.actorId,
    required this.actorName,
    required this.actorRole,
    required this.action,
    required this.entityType,
    required this.entityId,
    required this.targetLabel,
    required this.detail,
    this.academicYear,
    this.gradeLevel,
    this.classroomId,
    this.teacherId,
    this.learnerId,
    this.updatedAt,
    this.updatedBy,
  });

  final String id;
  final String timestamp; // ISO-8601 YYYY-MM-DDTHH:mm:ss
  final String actorId;
  final String actorName;
  final String actorRole; // admin | teacher | parent
  final String action; // created | updated | taught | signed | assigned | deleted | recorded | manual_note
  final String entityType; // classroom | lesson_plan | assessment_entry | diary_entry | attendance_record | learner | school_event | timetable_slot | scheme_strand | scheme_substrand | dynamic_field | page_widget | manual_audit
  final String entityId;
  final String targetLabel;
  final String detail;
  final String? academicYear;
  final String? gradeLevel;
  final String? classroomId;
  final String? teacherId;
  final String? learnerId;
  final String? updatedAt;
  final String? updatedBy;

  String get effectiveAcademicYear =>
      (academicYear != null && isValidAcademicYearId(academicYear!))
          ? academicYear!
          : inferAcademicYearFromIsoDate(timestamp);

  String get datePart =>
      timestamp.length >= 10 ? timestamp.substring(0, 10) : timestamp;

  String get timePart =>
      timestamp.length >= 16 ? timestamp.substring(11, 16) : '';

  AuditLogEntry copyWith({
    String? timestamp,
    String? actorId,
    String? actorName,
    String? actorRole,
    String? action,
    String? entityType,
    String? entityId,
    String? targetLabel,
    String? detail,
    String? academicYear,
    String? gradeLevel,
    bool clearGradeLevel = false,
    String? classroomId,
    bool clearClassroomId = false,
    String? teacherId,
    String? learnerId,
    String? updatedAt,
    String? updatedBy,
  }) {
    return AuditLogEntry(
      id: id,
      timestamp: timestamp ?? this.timestamp,
      actorId: actorId ?? this.actorId,
      actorName: actorName ?? this.actorName,
      actorRole: actorRole ?? this.actorRole,
      action: action ?? this.action,
      entityType: entityType ?? this.entityType,
      entityId: entityId ?? this.entityId,
      targetLabel: targetLabel ?? this.targetLabel,
      detail: detail ?? this.detail,
      academicYear: academicYear ?? this.academicYear,
      gradeLevel: clearGradeLevel ? null : (gradeLevel ?? this.gradeLevel),
      classroomId: clearClassroomId ? null : (classroomId ?? this.classroomId),
      teacherId: teacherId ?? this.teacherId,
      learnerId: learnerId ?? this.learnerId,
      updatedAt: updatedAt ?? this.updatedAt,
      updatedBy: updatedBy ?? this.updatedBy,
    );
  }

  factory AuditLogEntry.fromMap(String id, Map<String, dynamic> map) {
    final ts = map['timestamp'] as String? ?? '';
    final rawYear = map['academicYear'] as String?;
    return AuditLogEntry(
      id: id,
      timestamp: ts,
      actorId: map['actorId'] as String? ?? '',
      actorName: map['actorName'] as String? ?? 'System',
      actorRole: map['actorRole'] as String? ?? 'admin',
      action: map['action'] as String? ?? 'updated',
      entityType: map['entityType'] as String? ?? '',
      entityId: map['entityId'] as String? ?? '',
      targetLabel: map['targetLabel'] as String? ?? '',
      detail: map['detail'] as String? ?? '',
      academicYear: (rawYear != null && isValidAcademicYearId(rawYear))
          ? rawYear
          : inferAcademicYearFromIsoDate(ts),
      gradeLevel: map['gradeLevel'] as String?,
      classroomId: map['classroomId'] as String?,
      teacherId: map['teacherId'] as String?,
      learnerId: map['learnerId'] as String?,
      updatedAt: map['updatedAt'] as String?,
      updatedBy: map['updatedBy'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
        'timestamp': timestamp,
        'actorId': actorId,
        'actorName': actorName,
        'actorRole': actorRole,
        'action': action,
        'entityType': entityType,
        'entityId': entityId,
        'targetLabel': targetLabel,
        'detail': detail,
        'academicYear': effectiveAcademicYear,
        if (gradeLevel != null) 'gradeLevel': gradeLevel,
        'classroomId': classroomId,
        'teacherId': teacherId,
        'learnerId': learnerId,
        if (updatedAt != null) 'updatedAt': updatedAt,
        if (updatedBy != null) 'updatedBy': updatedBy,
      };
}
