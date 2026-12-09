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
