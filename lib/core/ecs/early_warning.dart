import '../../features/assessment_books/domain/assessment_entry.dart';
import '../../features/class_register/domain/attendance_record.dart';
import '../../features/learners/domain/learner.dart';

class EarlyWarningFlag {
  const EarlyWarningFlag({
    required this.learnerId,
    required this.learnerName,
    required this.reasons,
  });

  final String learnerId;
  final String learnerName;
  final List<String> reasons;
}

/// Deterministic early-warning rules (same as the web app, so results match):
///  - 2+ of the last 3 assessments Approaching/Developing
///  - score fell 15+ points across the last 4 assessments
///  - 3+ absent/late marks in the 14 days up to [asOf] (YYYY-MM-DD)
List<EarlyWarningFlag> detectEarlyWarnings({
  required List<LearnerEntity> learners,
  required List<AssessmentEntryEntity> assessments,
  required List<AttendanceRecordEntity> attendanceRecords,
  String? asOf,
}) {
  final asOfDate = asOf ?? DateTime.now().toIso8601String().substring(0, 10);
  final asOfDt = DateTime.tryParse(asOfDate);
  final flags = <EarlyWarningFlag>[];

  for (final learner in learners) {
    if (learner.enrollmentStatus == 'Alumni') continue;
    final reasons = <String>[];

    final mine = assessments.where((a) => a.learnerId == learner.id).toList()
      ..sort((a, b) => a.date.compareTo(b.date));

    final last3 = mine.length > 3 ? mine.sublist(mine.length - 3) : mine;
    final lowCount = last3
        .where((a) =>
            a.mastery == MasteryLevel.approaching ||
            a.mastery == MasteryLevel.developing)
        .length;
    if (lowCount >= 2) {
      reasons.add('2+ of last 3 assessments Approaching/Developing');
    }

    if (mine.length >= 4) {
      final last4 = mine.sublist(mine.length - 4);
      final drop = last4.first.scorePercent - last4.last.scorePercent;
      if (drop >= 15) {
        reasons.add('Scores fell $drop points over last 4 assessments');
      }
    }

    var missed = 0;
    if (asOfDt != null) {
      for (final r in attendanceRecords) {
        if (r.learnerId != learner.id) continue;
        if (r.status != AttendanceStatus.absent &&
            r.status != AttendanceStatus.late) {
          continue;
        }
        final d = DateTime.tryParse(r.date);
        if (d == null || r.date.compareTo(asOfDate) > 0) continue;
        if (asOfDt.difference(d).inHours.abs() / 24 <= 14) missed++;
      }
    }
    if (missed >= 3) {
      reasons.add('$missed absent/late marks in the last 14 days');
    }

    if (reasons.isNotEmpty) {
      flags.add(EarlyWarningFlag(
        learnerId: learner.id,
        learnerName: learner.name,
        reasons: reasons,
      ));
    }
  }
  return flags;
}
