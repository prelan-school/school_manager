class LearnerEntity {
  const LearnerEntity({
    required this.id,
    required this.name,
    required this.admissionNo,
    required this.classroomId,
    this.locationId,
    required this.parentName,
    required this.parentEmail,
    required this.guardianPhone,
    required this.registeredAt,
    required this.enrollmentStatus,
    required this.internalHealthNote,
    this.customFields = const {},
  });

  final String id;
  final String name;
  final String admissionNo;
  final String classroomId;
  final String? locationId;
  final String parentName;
  final String parentEmail;
  final String guardianPhone;
  final String registeredAt; // YYYY-MM-DD
  final String enrollmentStatus;
  final String internalHealthNote;
  final Map<String, dynamic> customFields;

  static bool isTerminalStatus(String raw) {
    final clean = raw.trim().toLowerCase();
    return clean == 'graduated' ||
        clean == 'alumni' ||
        clean == 'transferred' ||
        clean == 'withdrawn' ||
        clean == 'archived' ||
        clean == 'inactive';
  }

  static bool isGraduatedStatus(String raw) {
    final clean = raw.trim().toLowerCase();
    return clean == 'graduated' || clean == 'alumni';
  }

  static bool isTransferredStatus(String raw) {
    return raw.trim().toLowerCase() == 'transferred';
  }

  bool get isExited => isTerminalStatus(enrollmentStatus);
  bool get isGraduated => isGraduatedStatus(enrollmentStatus);
  bool get isTransferred => isTransferredStatus(enrollmentStatus);

  LearnerEntity copyWith({
    String? name,
    String? admissionNo,
    String? classroomId,
    String? locationId,
    bool clearLocation = false,
    String? enrollmentStatus,
    String? parentName,
    String? parentEmail,
    String? guardianPhone,
    String? internalHealthNote,
    Map<String, dynamic>? customFields,
  }) {
    return LearnerEntity(
      id: id,
      name: name ?? this.name,
      admissionNo: admissionNo ?? this.admissionNo,
      classroomId: classroomId ?? this.classroomId,
      locationId: clearLocation ? null : (locationId ?? this.locationId),
      parentName: parentName ?? this.parentName,
      parentEmail: parentEmail ?? this.parentEmail,
      guardianPhone: guardianPhone ?? this.guardianPhone,
      registeredAt: registeredAt,
      enrollmentStatus: enrollmentStatus ?? this.enrollmentStatus,
      internalHealthNote: internalHealthNote ?? this.internalHealthNote,
      customFields: customFields ?? this.customFields,
    );
  }

  factory LearnerEntity.fromMap(String id, Map<String, dynamic> map) {
    return LearnerEntity(
      id: id,
      name: map['name'] as String? ?? '',
      admissionNo: map['admissionNo'] as String? ?? '',
      classroomId: map['classroomId'] as String? ?? '',
      locationId: map['locationId'] as String?,
      parentName: map['parentName'] as String? ?? '',
      parentEmail: map['parentEmail'] as String? ?? '',
      guardianPhone: map['guardianPhone'] as String? ?? '',
      registeredAt: map['registeredAt'] as String? ?? '2025-09-01',
      enrollmentStatus: map['enrollmentStatus'] as String? ?? 'Active',
      internalHealthNote: map['internalHealthNote'] as String? ?? '',
      customFields: Map<String, dynamic>.from(
        map['customFields'] as Map<dynamic, dynamic>? ?? const {},
      ),
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        'admissionNo': admissionNo,
        'classroomId': classroomId,
        'locationId': locationId,
        'parentName': parentName,
        'parentEmail': parentEmail,
        'guardianPhone': guardianPhone,
        'registeredAt': registeredAt,
        'enrollmentStatus': enrollmentStatus,
        'internalHealthNote': internalHealthNote,
        'customFields': customFields,
      };
}

/// Exited student record stored in flat `exited_learners/{learnerId}` with
/// `exitType` (`graduated` or `transferred`) and `exitYear`.
class ExitedLearnerRecord {
  const ExitedLearnerRecord({
    required this.id,
    required this.learner,
    required this.exitType, // 'graduated' | 'transferred'
    required this.exitYear,
    required this.exitedAt,
    required this.exitedBy,
    required this.exitedByUid,
    required this.exitReason,
    this.destinationSchool,
    this.fromGrade,
    this.previousClassroomName,
  });

  final String id;
  final LearnerEntity learner;
  final String exitType;
  final String exitYear;
  final String exitedAt;
  final String exitedBy;
  final String exitedByUid;
  final String exitReason;
  final String? destinationSchool;
  final String? fromGrade;
  final String? previousClassroomName;

  bool get isGraduated => exitType == 'graduated';
  bool get isTransferred => exitType == 'transferred';

  String get exitedDatePart =>
      exitedAt.length >= 10 ? exitedAt.substring(0, 10) : exitedAt;

  ExitedLearnerRecord copyWith({
    LearnerEntity? learner,
    String? exitYear,
    String? exitReason,
    String? destinationSchool,
    bool clearDestinationSchool = false,
  }) {
    return ExitedLearnerRecord(
      id: id,
      learner: learner ?? this.learner,
      exitType: exitType,
      exitYear: exitYear ?? this.exitYear,
      exitedAt: exitedAt,
      exitedBy: exitedBy,
      exitedByUid: exitedByUid,
      exitReason: exitReason ?? this.exitReason,
      destinationSchool: clearDestinationSchool
          ? null
          : (destinationSchool ?? this.destinationSchool),
      fromGrade: fromGrade,
      previousClassroomName: previousClassroomName,
    );
  }

  Map<String, dynamic> toMap() => {
        ...learner.toMap(),
        'exitType': exitType,
        'exitYear': exitYear,
        'exitedAt': exitedAt,
        'exitedBy': exitedBy,
        'exitedByUid': exitedByUid,
        'exitReason': exitReason,
        if (destinationSchool != null && destinationSchool!.trim().isNotEmpty)
          'destinationSchool': destinationSchool!.trim(),
        if (fromGrade != null && fromGrade!.trim().isNotEmpty)
          'fromGrade': fromGrade!.trim(),
        if (previousClassroomName != null &&
            previousClassroomName!.trim().isNotEmpty)
          'previousClassroomName': previousClassroomName!.trim(),
      };

  static ExitedLearnerRecord fromMap(
    String id,
    Map<String, dynamic> map, {
    required String defaultExitType,
    required String defaultYear,
  }) {
    final parsedLearner = LearnerEntity.fromMap(id, map);
    final rawType = (map['exitType'] as String? ?? defaultExitType)
        .trim()
        .toLowerCase();
    final exitType =
        rawType == 'transferred' ? 'transferred' : 'graduated';
    final normalizedStatus = parsedLearner.enrollmentStatus.trim().isEmpty ||
            !LearnerEntity.isTerminalStatus(parsedLearner.enrollmentStatus)
        ? (exitType == 'transferred' ? 'Transferred' : 'Graduated')
        : parsedLearner.enrollmentStatus;
    return ExitedLearnerRecord(
      id: id,
      learner: parsedLearner.copyWith(enrollmentStatus: normalizedStatus),
      exitType: exitType,
      exitYear: (map['exitYear'] as String?)?.trim().isNotEmpty == true
          ? (map['exitYear'] as String).trim()
          : defaultYear,
      exitedAt: map['exitedAt'] as String? ?? '',
      exitedBy: map['exitedBy'] as String? ?? 'Administrator',
      exitedByUid: map['exitedByUid'] as String? ?? '',
      exitReason: map['exitReason'] as String? ??
          (exitType == 'transferred'
              ? 'Transferred to another school'
              : 'Completed terminal grade'),
      destinationSchool: map['destinationSchool'] as String?,
      fromGrade: map['fromGrade'] as String?,
      previousClassroomName: map['previousClassroomName'] as String?,
    );
  }
}

enum TimeframePreset {
  sinceRegistration('Since Registration'),
  thisTerm('This Term'),
  last30Days('Last 30 Days'),
  custom('Custom Range');

  const TimeframePreset(this.label);
  final String label;
}

class LearnerTimeframe {
  const LearnerTimeframe({
    required this.preset,
    this.fromDate,
    this.toDate,
  });

  final TimeframePreset preset;
  final String? fromDate;
  final String? toDate;
}

class LearnerTimelineEvent {
  const LearnerTimelineEvent({
    required this.id,
    required this.date,
    required this.category,
    required this.title,
    required this.detail,
    required this.meta,
  });

  final String id;
  final String date;
  final String category; // diary | assessment | attendance
  final String title;
  final String detail;
  final String meta;
}
