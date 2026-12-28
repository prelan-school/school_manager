import '../../../core/ecs/academic_year.dart';

enum AttendanceStatus {
  present('present', 'Present'),
  late('late', 'Late'),
  absent('absent', 'Absent'),
  excused('excused', 'Excused');

  const AttendanceStatus(this.key, this.label);
  final String key;
  final String label;

  static AttendanceStatus fromKey(String? raw) {
    return AttendanceStatus.values.firstWhere(
      (s) => s.key == raw,
      orElse: () => AttendanceStatus.present,
    );
  }
}

class AttendanceRecordEntity {
  const AttendanceRecordEntity({
    required this.id,
    required this.learnerId,
    required this.classroomId,
    required this.teacherId,
    required this.date,
    required this.status,
    required this.remark,
    this.academicYear,
    this.gradeLevel,
    this.customFields = const {},
  });

  final String id;
  final String learnerId;
  final String classroomId;
  final String teacherId;
  final String date;
  final AttendanceStatus status;
  final String remark;
  final String? academicYear;
  final String? gradeLevel;
  final Map<String, dynamic> customFields;

  String get effectiveAcademicYear =>
      (academicYear != null && isValidAcademicYearId(academicYear!))
          ? academicYear!
          : inferAcademicYearFromIsoDate(date);

  AttendanceRecordEntity copyWith({
    AttendanceStatus? status,
    String? remark,
    String? academicYear,
    String? gradeLevel,
    Map<String, dynamic>? customFields,
  }) {
    return AttendanceRecordEntity(
      id: id,
      learnerId: learnerId,
      classroomId: classroomId,
      teacherId: teacherId,
      date: date,
      status: status ?? this.status,
      remark: remark ?? this.remark,
      academicYear: academicYear ?? this.academicYear,
      gradeLevel: gradeLevel ?? this.gradeLevel,
      customFields: customFields ?? this.customFields,
    );
  }

  factory AttendanceRecordEntity.fromMap(String id, Map<String, dynamic> map) {
    final date = map['date'] as String? ?? '';
    final rawYear = map['academicYear'] as String?;
    return AttendanceRecordEntity(
      id: id,
      learnerId: map['learnerId'] as String? ?? '',
      classroomId: map['classroomId'] as String? ?? '',
      teacherId: map['teacherId'] as String? ?? '',
      date: date,
      status: AttendanceStatus.fromKey(map['status'] as String?),
      remark: map['remark'] as String? ?? '',
      academicYear: (rawYear != null && isValidAcademicYearId(rawYear))
          ? rawYear
          : inferAcademicYearFromIsoDate(date),
      gradeLevel: map['gradeLevel'] as String?,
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
        'status': status.key,
        'remark': remark,
        'academicYear': effectiveAcademicYear,
        if (gradeLevel != null) 'gradeLevel': gradeLevel,
        'customFields': customFields,
      };
}

/// Compact 1-doc-per-class-per-date roll call stored in `roll_calls/{year}_{classroomId}_{date}`.
/// Expands cleanly into [AttendanceRecordEntity] rows for UI compatibility.
class ClassRollCall {
  const ClassRollCall({
    required this.year,
    required this.classroomId,
    required this.date,
    required this.loggedById,
    this.gradeLevel,
    this.statuses = const {},
    this.remarks = const {},
    this.customFieldsByLearner = const {},
    this.updatedAt,
  });

  final String year;
  final String classroomId;
  final String date;
  final String loggedById;
  final String? gradeLevel;
  final Map<String, String> statuses;
  final Map<String, String> remarks;
  final Map<String, Map<String, dynamic>> customFieldsByLearner;
  final String? updatedAt;

  static String buildDocId({
    required String year,
    required String classroomId,
    required String date,
  }) =>
      '${year}_${classroomId}_$date';

  String get docId => buildDocId(
        year: year,
        classroomId: classroomId,
        date: date,
      );

  factory ClassRollCall.fromRecords({
    required String year,
    required String classroomId,
    required String date,
    required String loggedById,
    required Iterable<AttendanceRecordEntity> records,
    String? gradeLevel,
    String? updatedAt,
  }) {
    final statuses = <String, String>{};
    final remarks = <String, String>{};
    final customByLearner = <String, Map<String, dynamic>>{};
    for (final rec in records) {
      statuses[rec.learnerId] = rec.status.key;
      final trimmedRemark = rec.remark.trim();
      if (trimmedRemark.isNotEmpty) {
        remarks[rec.learnerId] = trimmedRemark;
      }
      if (rec.customFields.isNotEmpty) {
        customByLearner[rec.learnerId] =
            Map<String, dynamic>.from(rec.customFields);
      }
    }
    return ClassRollCall(
      year: year,
      classroomId: classroomId,
      date: date,
      loggedById: loggedById,
      gradeLevel: gradeLevel,
      statuses: statuses,
      remarks: remarks,
      customFieldsByLearner: customByLearner,
      updatedAt: updatedAt,
    );
  }

  factory ClassRollCall.fromMap(String id, Map<String, dynamic> map) {
    final date = map['date'] as String? ?? '';
    final rawYear = map['year'] as String?;
    final rawStatuses = map['statuses'] as Map<dynamic, dynamic>? ?? const {};
    final rawRemarks = map['remarks'] as Map<dynamic, dynamic>? ?? const {};
    final rawCustom =
        map['customFieldsByLearner'] as Map<dynamic, dynamic>? ?? const {};

    final statuses = <String, String>{
      for (final entry in rawStatuses.entries)
        entry.key.toString(): entry.value.toString(),
    };
    final remarks = <String, String>{
      for (final entry in rawRemarks.entries)
        if (entry.value != null && entry.value.toString().trim().isNotEmpty)
          entry.key.toString(): entry.value.toString().trim(),
    };
    final customByLearner = <String, Map<String, dynamic>>{};
    for (final entry in rawCustom.entries) {
      if (entry.value is Map) {
        customByLearner[entry.key.toString()] =
            Map<String, dynamic>.from(entry.value as Map<dynamic, dynamic>);
      }
    }

    return ClassRollCall(
      year: (rawYear != null && isValidAcademicYearId(rawYear))
          ? rawYear
          : inferAcademicYearFromIsoDate(date),
      classroomId: map['classroomId'] as String? ?? '',
      date: date,
      loggedById: map['loggedById'] as String? ?? '',
      gradeLevel: map['gradeLevel'] as String?,
      statuses: statuses,
      remarks: remarks,
      customFieldsByLearner: customByLearner,
      updatedAt: map['updatedAt'] as String?,
    );
  }

  Map<String, dynamic> toMap() => {
        'year': year,
        'classroomId': classroomId,
        'date': date,
        'loggedById': loggedById,
        if (gradeLevel != null) 'gradeLevel': gradeLevel,
        'statuses': statuses,
        if (remarks.isNotEmpty) 'remarks': remarks,
        if (customFieldsByLearner.isNotEmpty)
          'customFieldsByLearner': customFieldsByLearner,
        if (updatedAt != null) 'updatedAt': updatedAt,
      };

  List<AttendanceRecordEntity> expandToRecords() {
    return [
      for (final entry in statuses.entries)
        AttendanceRecordEntity(
          id: 'att_${entry.key}_$date',
          learnerId: entry.key,
          classroomId: classroomId,
          teacherId: loggedById,
          date: date,
          academicYear: year,
          gradeLevel: gradeLevel,
          status: AttendanceStatus.fromKey(entry.value),
          remark: remarks[entry.key] ?? '',
          customFields: Map<String, dynamic>.from(
            customFieldsByLearner[entry.key] ?? const {},
          ),
        ),
    ];
  }
}
