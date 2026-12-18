import 'academic_year.dart';

/// Workflow subcollections stored under `audits/{year}/{category}/{entryId}`.
enum AuditCategory {
  registerAudits('register_audits', 'Register Audits'),
  diaryAudits('diary_audits', 'Diary Audits'),
  assessmentAudits('assessment_audits', 'Assessment Audits'),
  lessonAudits('lesson_audits', 'Lesson Audits'),
  schemeAudits('scheme_audits', 'Scheme Audits'),
  learnerAudits('learner_audits', 'Learner Audits'),
  timetableAudits('timetable_audits', 'Timetable Audits'),
  calendarAudits('calendar_audits', 'Calendar Audits'),
  adminAudits('admin_audits', 'Admin & System Audits');

  const AuditCategory(this.collectionName, this.label);
  final String collectionName;
  final String label;

  static AuditCategory fromCollectionName(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    for (final cat in AuditCategory.values) {
      if (cat.collectionName == clean) return cat;
    }
    return AuditCategory.adminAudits;
  }

  static AuditCategory forEntityType(String entityType) {
    switch (entityType.trim().toLowerCase()) {
      case 'attendance_record':
      case 'register_audit':
        return AuditCategory.registerAudits;
      case 'diary_entry':
      case 'diary_audit':
        return AuditCategory.diaryAudits;
      case 'assessment_entry':
      case 'assessment_audit':
        return AuditCategory.assessmentAudits;
      case 'lesson_plan':
      case 'lesson_audit':
        return AuditCategory.lessonAudits;
      case 'scheme_strand':
      case 'scheme_substrand':
      case 'scheme_of_work':
      case 'learning_resource':
      case 'assessment_method':
      case 'curriculum_tag':
      case 'rubric_descriptor':
      case 'scheme_audit':
        return AuditCategory.schemeAudits;
      case 'learner':
      case 'exited_learner':
      case 'learner_audit':
        return AuditCategory.learnerAudits;
      case 'timetable_slot':
      case 'timetable_audit':
        return AuditCategory.timetableAudits;
      case 'school_event':
      case 'calendar_audit':
        return AuditCategory.calendarAudits;
      default:
        return AuditCategory.adminAudits;
    }
  }
}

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
    this.auditCategory,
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
  final String entityType;
  final String entityId;
  final String targetLabel;
  final String detail;
  final String? auditCategory; // register_audits | diary_audits | ...
  final String? academicYear;
  final String? gradeLevel;
  final String? classroomId;
  final String? teacherId;
  final String? learnerId;
  final String? updatedAt;
  final String? updatedBy;

  AuditCategory get resolvedCategory => (auditCategory != null &&
          auditCategory!.trim().isNotEmpty)
      ? AuditCategory.fromCollectionName(auditCategory)
      : AuditCategory.forEntityType(entityType);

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
    String? auditCategory,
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
      auditCategory: auditCategory ?? this.auditCategory,
      academicYear: academicYear ?? this.academicYear,
      gradeLevel: clearGradeLevel ? null : (gradeLevel ?? this.gradeLevel),
      classroomId: clearClassroomId ? null : (classroomId ?? this.classroomId),
      teacherId: teacherId ?? this.teacherId,
      learnerId: learnerId ?? this.learnerId,
      updatedAt: updatedAt ?? this.updatedAt,
      updatedBy: updatedBy ?? this.updatedBy,
    );
  }

  factory AuditLogEntry.fromMap(
    String id,
    Map<String, dynamic> map, {
    String? defaultCategory,
  }) {
    final ts = map['timestamp'] as String? ?? '';
    final rawYear = map['academicYear'] as String?;
    final entityType = map['entityType'] as String? ?? '';
    final rawCategory = (map['auditCategory'] as String?)?.trim();
    final resolvedCat = (rawCategory != null && rawCategory.isNotEmpty)
        ? AuditCategory.fromCollectionName(rawCategory).collectionName
        : (defaultCategory != null && defaultCategory.trim().isNotEmpty
              ? AuditCategory.fromCollectionName(defaultCategory).collectionName
              : AuditCategory.forEntityType(entityType).collectionName);
    return AuditLogEntry(
      id: id,
      timestamp: ts,
      actorId: map['actorId'] as String? ?? '',
      actorName: map['actorName'] as String? ?? 'System',
      actorRole: map['actorRole'] as String? ?? 'admin',
      action: map['action'] as String? ?? 'updated',
      entityType: entityType,
      entityId: map['entityId'] as String? ?? '',
      targetLabel: map['targetLabel'] as String? ?? '',
      detail: map['detail'] as String? ?? '',
      auditCategory: resolvedCat,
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
        'auditCategory': resolvedCategory.collectionName,
        'academicYear': effectiveAcademicYear,
        if (gradeLevel != null) 'gradeLevel': gradeLevel,
        'classroomId': classroomId,
        'teacherId': teacherId,
        'learnerId': learnerId,
        if (updatedAt != null) 'updatedAt': updatedAt,
        if (updatedBy != null) 'updatedBy': updatedBy,
      };
}
