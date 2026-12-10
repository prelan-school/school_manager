import '../../../core/ecs/academic_year.dart';

enum MasteryLevel {
  exceeding('Exceeding'),
  meeting('Meeting'),
  approaching('Approaching'),
  developing('Developing');

  const MasteryLevel(this.label);
  final String label;

  String get shortCode {
    switch (this) {
      case MasteryLevel.exceeding:
        return 'EE';
      case MasteryLevel.meeting:
        return 'ME';
      case MasteryLevel.approaching:
        return 'AE';
      case MasteryLevel.developing:
        return 'BE';
    }
  }

  String get cbeLevelLabel {
    switch (this) {
      case MasteryLevel.exceeding:
        return 'Level 4 — Exceeding (EE)';
      case MasteryLevel.meeting:
        return 'Level 3 — Meeting (ME)';
      case MasteryLevel.approaching:
        return 'Level 2 — Approaching (AE)';
      case MasteryLevel.developing:
        return 'Level 1 — Below / Developing (BE)';
    }
  }

  int get defaultScore {
    switch (this) {
      case MasteryLevel.exceeding:
        return 85;
      case MasteryLevel.meeting:
        return 72;
      case MasteryLevel.approaching:
        return 58;
      case MasteryLevel.developing:
        return 42;
    }
  }

  String get defaultComment {
    switch (this) {
      case MasteryLevel.exceeding:
        return 'Exceeding standard competencies. Demonstrates advanced problem solving and creative mastery.';
      case MasteryLevel.meeting:
        return 'Meeting expected learning outcomes independently and proficiently.';
      case MasteryLevel.approaching:
        return 'Approaching expectations with occasional prompts and guided practice.';
      case MasteryLevel.developing:
        return 'Developing basic foundational competencies; requires focused remediation.';
    }
  }

  static MasteryLevel fromLabel(String? raw) {
    return MasteryLevel.values.firstWhere(
      (m) => m.label == raw,
      orElse: () => MasteryLevel.meeting,
    );
  }
}

enum AssessmentType {
  formative('formative', 'Formative (Continuous)'),
  summative('summative', 'Summative (End of Strand)');

  const AssessmentType(this.key, this.label);
  final String key;
  final String label;

  static AssessmentType fromKey(String? raw) {
    return AssessmentType.values.firstWhere(
      (t) => t.key == raw,
      orElse: () => AssessmentType.formative,
    );
  }
}

class AssessmentEntryEntity {
  const AssessmentEntryEntity({
    required this.id,
    required this.learnerId,
    required this.subjectId,
    required this.strandId,
    required this.substrandId,
    required this.teacherId,
    required this.date,
    required this.mastery,
    required this.scorePercent,
    required this.performanceComment,
    this.assessmentType = AssessmentType.formative,
    this.academicYear,
    this.classroomId,
    this.gradeLevel,
    this.customFields = const {},
  });

  final String id;
  final String learnerId;
  final String subjectId;
  final String strandId; // Pulled by reference from Schemes DB
  final String substrandId; // Pulled by reference from Schemes DB
  final String teacherId;
  final String date;
  final MasteryLevel mastery;
  final int scorePercent;
  final String performanceComment;
  final AssessmentType assessmentType;
  final String? academicYear;
  final String? classroomId;
  final String? gradeLevel;
  final Map<String, dynamic> customFields;

  String get effectiveAcademicYear =>
      (academicYear != null && isValidAcademicYearId(academicYear!))
          ? academicYear!
          : inferAcademicYearFromIsoDate(date);

  AssessmentEntryEntity copyWith({
    String? id,
    String? learnerId,
    String? subjectId,
    String? strandId,
    String? substrandId,
    String? teacherId,
    String? date,
    MasteryLevel? mastery,
    int? scorePercent,
    String? performanceComment,
    AssessmentType? assessmentType,
    String? academicYear,
    String? classroomId,
    String? gradeLevel,
    Map<String, dynamic>? customFields,
  }) {
    return AssessmentEntryEntity(
      id: id ?? this.id,
      learnerId: learnerId ?? this.learnerId,
      subjectId: subjectId ?? this.subjectId,
      strandId: strandId ?? this.strandId,
      substrandId: substrandId ?? this.substrandId,
      teacherId: teacherId ?? this.teacherId,
      date: date ?? this.date,
      mastery: mastery ?? this.mastery,
      scorePercent: scorePercent ?? this.scorePercent,
      performanceComment: performanceComment ?? this.performanceComment,
      assessmentType: assessmentType ?? this.assessmentType,
      academicYear: academicYear ?? this.academicYear,
      classroomId: classroomId ?? this.classroomId,
      gradeLevel: gradeLevel ?? this.gradeLevel,
      customFields: customFields ?? this.customFields,
    );
  }

  factory AssessmentEntryEntity.fromMap(String id, Map<String, dynamic> map) {
    final date = map['date'] as String? ?? '';
    final rawYear = map['academicYear'] as String?;
    return AssessmentEntryEntity(
      id: id,
      learnerId: map['learnerId'] as String? ?? '',
      subjectId: map['subjectId'] as String? ?? '',
      strandId: map['strandId'] as String? ?? '',
      substrandId: map['substrandId'] as String? ?? '',
      teacherId: map['teacherId'] as String? ?? '',
      date: date,
      mastery: MasteryLevel.fromLabel(map['mastery'] as String?),
      scorePercent: (map['scorePercent'] as num?)?.toInt() ?? 0,
      performanceComment: map['performanceComment'] as String? ?? '',
      assessmentType: AssessmentType.fromKey(map['assessmentType'] as String?),
      academicYear: (rawYear != null && isValidAcademicYearId(rawYear))
          ? rawYear
          : inferAcademicYearFromIsoDate(date),
      classroomId: map['classroomId'] as String?,
      gradeLevel: map['gradeLevel'] as String?,
      customFields: Map<String, dynamic>.from(
        map['customFields'] as Map<dynamic, dynamic>? ?? const {},
      ),
    );
  }

  Map<String, dynamic> toMap() => {
        'learnerId': learnerId,
        'subjectId': subjectId,
        'strandId': strandId,
        'substrandId': substrandId,
        'teacherId': teacherId,
        'date': date,
        'mastery': mastery.label,
        'scorePercent': scorePercent,
        'performanceComment': performanceComment,
        'assessmentType': assessmentType.key,
        'academicYear': effectiveAcademicYear,
        if (classroomId != null) 'classroomId': classroomId,
        if (gradeLevel != null) 'gradeLevel': gradeLevel,
        'customFields': customFields,
      };
}
