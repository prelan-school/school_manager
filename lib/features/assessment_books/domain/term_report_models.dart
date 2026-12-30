import 'package:cloud_firestore/cloud_firestore.dart';

class TermReportRecord {
  const TermReportRecord({
    required this.id,
    required this.academicYear,
    required this.term,
    required this.learnerId,
    required this.learnerName,
    required this.admissionNo,
    required this.classroomId,
    required this.classroomName,
    required this.published,
    required this.presentDays,
    required this.absentDays,
    required this.lateDays,
    required this.totalDays,
    required this.overallAverageScore,
    required this.proficientRate,
    this.closingDate,
    this.openingDate,
    this.teacherComment,
    this.headteacherComment,
    this.updatedBy,
    this.updatedAt,
  });

  final String id;
  final String academicYear;
  final String term;
  final String learnerId;
  final String learnerName;
  final String admissionNo;
  final String classroomId;
  final String classroomName;
  final bool published;
  final int presentDays;
  final int absentDays;
  final int lateDays;
  final int totalDays;
  final double overallAverageScore;
  final double proficientRate;
  final String? closingDate;
  final String? openingDate;
  final String? teacherComment;
  final String? headteacherComment;
  final String? updatedBy;
  final DateTime? updatedAt;

  static const List<String> terms = ['Term 1', 'Term 2', 'Term 3'];

  static String termSlug(String term) {
    final lower = term.trim().toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
    return lower.isEmpty ? 'term_1' : lower;
  }

  static String buildId({
    required String academicYear,
    required String term,
    required String learnerId,
  }) {
    final cleanYear = academicYear.trim().replaceAll(RegExp(r'[^0-9]'), '');
    final cleanLearner = learnerId.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return '${cleanYear}_${termSlug(term)}_$cleanLearner';
  }

  int get attendanceRate =>
      totalDays <= 0 ? 0 : (((presentDays + lateDays) / totalDays) * 100).round();

  bool get hasRemarks =>
      (teacherComment?.trim().isNotEmpty ?? false) ||
      (headteacherComment?.trim().isNotEmpty ?? false);

  TermReportRecord copyWith({
    String? id,
    String? academicYear,
    String? term,
    String? learnerId,
    String? learnerName,
    String? admissionNo,
    String? classroomId,
    String? classroomName,
    bool? published,
    int? presentDays,
    int? absentDays,
    int? lateDays,
    int? totalDays,
    double? overallAverageScore,
    double? proficientRate,
    String? closingDate,
    String? openingDate,
    String? teacherComment,
    String? headteacherComment,
    String? updatedBy,
    DateTime? updatedAt,
  }) {
    return TermReportRecord(
      id: id ?? this.id,
      academicYear: academicYear ?? this.academicYear,
      term: term ?? this.term,
      learnerId: learnerId ?? this.learnerId,
      learnerName: learnerName ?? this.learnerName,
      admissionNo: admissionNo ?? this.admissionNo,
      classroomId: classroomId ?? this.classroomId,
      classroomName: classroomName ?? this.classroomName,
      published: published ?? this.published,
      presentDays: presentDays ?? this.presentDays,
      absentDays: absentDays ?? this.absentDays,
      lateDays: lateDays ?? this.lateDays,
      totalDays: totalDays ?? this.totalDays,
      overallAverageScore: overallAverageScore ?? this.overallAverageScore,
      proficientRate: proficientRate ?? this.proficientRate,
      closingDate: closingDate ?? this.closingDate,
      openingDate: openingDate ?? this.openingDate,
      teacherComment: teacherComment ?? this.teacherComment,
      headteacherComment: headteacherComment ?? this.headteacherComment,
      updatedBy: updatedBy ?? this.updatedBy,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory TermReportRecord.fromMap(String id, Map<String, dynamic> map) {
    DateTime? parseTs(dynamic v) {
      if (v is Timestamp) return v.toDate();
      if (v is String) return DateTime.tryParse(v);
      return null;
    }

    return TermReportRecord(
      id: id,
      academicYear: (map['academicYear'] as String? ?? '').trim(),
      term: (map['term'] as String? ?? 'Term 1').trim(),
      learnerId: (map['learnerId'] as String? ?? '').trim(),
      learnerName: (map['learnerName'] as String? ?? '').trim(),
      admissionNo: (map['admissionNo'] as String? ?? '').trim(),
      classroomId: (map['classroomId'] as String? ?? '').trim(),
      classroomName: (map['classroomName'] as String? ?? '').trim(),
      published: map['published'] as bool? ?? false,
      presentDays: (map['presentDays'] as num?)?.toInt() ?? 0,
      absentDays: (map['absentDays'] as num?)?.toInt() ?? 0,
      lateDays: (map['lateDays'] as num?)?.toInt() ?? 0,
      totalDays: (map['totalDays'] as num?)?.toInt() ?? 0,
      overallAverageScore:
          ((map['overallAverageScore'] as num?)?.toDouble() ?? 0).clamp(0, 100),
      proficientRate:
          ((map['proficientRate'] as num?)?.toDouble() ?? 0).clamp(0, 100),
      closingDate: (map['closingDate'] as String?)?.trim(),
      openingDate: (map['openingDate'] as String?)?.trim(),
      teacherComment: (map['teacherComment'] as String?)?.trim(),
      headteacherComment: (map['headteacherComment'] as String?)?.trim(),
      updatedBy: (map['updatedBy'] as String?)?.trim(),
      updatedAt: parseTs(map['updatedAt']),
    );
  }

  Map<String, dynamic> toFirestoreWriteMap({required String actorName}) {
    final map = <String, dynamic>{
      'academicYear': academicYear,
      'term': term,
      'learnerId': learnerId,
      'learnerName': learnerName,
      'admissionNo': admissionNo,
      'classroomId': classroomId,
      'classroomName': classroomName,
      'published': published,
      'presentDays': presentDays,
      'absentDays': absentDays,
      'lateDays': lateDays,
      'totalDays': totalDays,
      'overallAverageScore': overallAverageScore.clamp(0, 100),
      'proficientRate': proficientRate.clamp(0, 100),
      'updatedBy': actorName,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (closingDate != null && closingDate!.trim().isNotEmpty) {
      map['closingDate'] = closingDate!.trim();
    }
    if (openingDate != null && openingDate!.trim().isNotEmpty) {
      map['openingDate'] = openingDate!.trim();
    }
    if (teacherComment != null && teacherComment!.trim().isNotEmpty) {
      map['teacherComment'] = teacherComment!.trim();
    }
    if (headteacherComment != null && headteacherComment!.trim().isNotEmpty) {
      map['headteacherComment'] = headteacherComment!.trim();
    }
    return map;
  }
}
