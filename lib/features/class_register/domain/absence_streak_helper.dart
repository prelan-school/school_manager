import '../../../core/ecs/school_entity.dart';
import '../../learners/domain/learner.dart';
import 'attendance_record.dart';

/// Represents an active learner with an ongoing consecutive unexcused absence
/// streak across recorded school days.
class AbsenceStreakAlert {
  const AbsenceStreakAlert({
    required this.learner,
    required this.classroomName,
    required this.streakDays,
    required this.missedDates,
    required this.latestRemark,
    required this.normalizedPhoneDigits,
    required this.maskedPhone,
  });

  final LearnerEntity learner;
  final String classroomName;
  final int streakDays;

  /// Consecutive missed ISO dates (`YYYY-MM-DD`), sorted oldest to newest.
  final List<String> missedDates;
  final String latestRemark;
  final String? normalizedPhoneDigits;
  final String? maskedPhone;

  bool get hasReachablePhone => normalizedPhoneDigits != null;

  String get earliestMissedDate =>
      missedDates.isNotEmpty ? missedDates.first : '';

  String get latestMissedDate =>
      missedDates.isNotEmpty ? missedDates.last : '';

  String get formattedDateRange {
    if (missedDates.isEmpty) return '';
    if (missedDates.length == 1) return missedDates.first;
    return '${missedDates.first} to ${missedDates.last}';
  }

  /// Structured template variables prepared for a future Meta Utility template
  /// send once configured server-side in Cloud Functions.
  Map<String, String> toFutureMetaTemplateParams({
    required String schoolName,
  }) =>
      {
        'school_name': schoolName.trim().isNotEmpty ? schoolName.trim() : 'School',
        'learner_name': learner.name,
        'classroom': classroomName,
        'streak_days': '$streakDays',
        'missed_dates': missedDates.join(', '),
      };
}

/// Normalizes Kenyan and standard international phone numbers into digits-only
/// E.164 format suitable for `https://wa.me/<digits>`.
String? normalizeInquiryPhoneDigits(String? raw) {
  if (raw == null) return null;
  var digits = raw.replaceAll(RegExp(r'\D'), '');
  if (digits.isEmpty) return null;

  if (digits.startsWith('00')) {
    digits = digits.substring(2);
  }
  if (digits.length == 10 &&
      (digits.startsWith('07') || digits.startsWith('01'))) {
    digits = '254${digits.substring(1)}';
  } else if (digits.length == 9 &&
      (digits.startsWith('7') || digits.startsWith('1'))) {
    digits = '254$digits';
  }

  if (digits.length < 10 || digits.length > 15) return null;
  return digits;
}

/// Masks middle phone digits for clean on-screen display.
String? maskInquiryPhone(String? normalizedDigits) {
  if (normalizedDigits == null || normalizedDigits.length < 10) return null;
  final prefixLen = normalizedDigits.startsWith('254') ? 3 : 2;
  final prefix = normalizedDigits.substring(0, prefixLen);
  final suffix = normalizedDigits.substring(normalizedDigits.length - 3);
  return '+$prefix *** *** $suffix';
}

/// Builds a validated `https://wa.me/` deep link with a URL-encoded message.
String? buildWhatsAppInquiryUrl({
  required String? normalizedDigits,
  required String message,
}) {
  if (normalizedDigits == null) return null;
  if (!RegExp(r'^\d{10,15}$').hasMatch(normalizedDigits)) return null;
  final trimmed = message.trim();
  if (trimmed.isEmpty) return 'https://wa.me/$normalizedDigits';
  return 'https://wa.me/$normalizedDigits?text=${Uri.encodeComponent(trimmed)}';
}

/// Builds a polite, editable parent/guardian absence inquiry message.
String buildAbsenceInquiryMessage(
  AbsenceStreakAlert alert, {
  required String schoolName,
}) {
  final cleanSchool =
      schoolName.trim().isNotEmpty ? schoolName.trim() : 'Our School';
  final parentGreeting = alert.learner.parentName.trim().isNotEmpty
      ? 'Dear ${alert.learner.parentName.trim()},'
      : 'Dear Parent/Guardian,';
  final dateList = alert.missedDates.join(', ');
  final remarkPart = alert.latestRemark.trim().isNotEmpty
      ? '\nLast recorded note: ${alert.latestRemark.trim()}'
      : '';
  return '$parentGreeting\n\n'
      'This is a polite check-in from $cleanSchool. Our class register shows '
      'that ${alert.learner.name} (${alert.classroomName}) has been marked '
      'absent for ${alert.streakDays} consecutive recorded school days '
      '($dateList) without an excused notice.$remarkPart\n\n'
      'Please let us know how ${alert.learner.name} is doing and when we '
      'should expect them back in class. Thank you for your partnership.';
}

/// Builds a plain-text summary list for staff internal sharing/follow-up.
String buildAbsenceSummaryText(
  List<AbsenceStreakAlert> alerts, {
  required String schoolName,
  required int minStreak,
}) {
  final cleanSchool =
      schoolName.trim().isNotEmpty ? schoolName.trim() : 'School';
  final buf = StringBuffer()
    ..writeln(
      '$cleanSchool - Unexcused Absence Streaks ($minStreak+ consecutive recorded days)',
    )
    ..writeln('Active learners flagged: ${alerts.length}')
    ..writeln();
  for (var i = 0; i < alerts.length; i++) {
    final a = alerts[i];
    final phone = a.maskedPhone ?? 'No valid phone';
    buf.writeln(
      '${i + 1}. ${a.learner.name} (${a.learner.admissionNo}) | '
      '${a.classroomName} | ${a.streakDays} days (${a.formattedDateRange}) | '
      '$phone',
    );
  }
  return buf.toString().trimRight();
}

String _isoDateOnly(DateTime dt) =>
    '${dt.year.toString().padLeft(4, '0')}-'
    '${dt.month.toString().padLeft(2, '0')}-'
    '${dt.day.toString().padLeft(2, '0')}';

/// Computes ongoing consecutive unexcused absence streaks strictly for
/// active learners (`!isExited`). Weekends, holidays, and unrecorded school
/// days are skipped automatically because only dates with saved roll calls for
/// the learner's classroom are evaluated. Any `present`, `late`, or `excused`
/// mark breaks the streak immediately.
List<AbsenceStreakAlert> computeAbsenceStreaks({
  required List<LearnerEntity> activeLearners,
  required List<ClassroomEntity> classrooms,
  required List<AttendanceRecordEntity> attendanceRecords,
  int minStreak = 3,
  int lookbackDays = 30,
  DateTime? asOf,
}) {
  final threshold = minStreak < 1 ? 1 : minStreak;
  final nowDate = asOf ?? DateTime.now();
  final asOfStr = _isoDateOnly(nowDate);
  final cutoffStr = lookbackDays > 0
      ? _isoDateOnly(nowDate.subtract(Duration(days: lookbackDays)))
      : '';

  final classNameById = {for (final c in classrooms) c.id: c.name};

  // Index records by classroom -> date -> learnerId within the active window.
  final byClassDate =
      <String, Map<String, Map<String, AttendanceRecordEntity>>>{};
  for (final rec in attendanceRecords) {
    final d = rec.date.trim();
    if (d.length < 10) continue;
    final dateOnly = d.substring(0, 10);
    if (dateOnly.compareTo(asOfStr) > 0) continue;
    if (cutoffStr.isNotEmpty && dateOnly.compareTo(cutoffStr) < 0) continue;
    final classMap = byClassDate.putIfAbsent(rec.classroomId, () => {});
    final dayMap = classMap.putIfAbsent(dateOnly, () => {});
    dayMap[rec.learnerId] = rec;
  }

  // Pre-sort recorded school days newest-first per classroom.
  final sortedDatesByClass = <String, List<String>>{};
  byClassDate.forEach((classId, dateMap) {
    final dates = dateMap.keys.toList()..sort((a, b) => b.compareTo(a));
    sortedDatesByClass[classId] = dates;
  });

  final alerts = <AbsenceStreakAlert>[];

  for (final learner in activeLearners) {
    // Defense-in-depth: never include exited/graduated/transferred learners.
    if (learner.isExited) continue;

    final classDates = sortedDatesByClass[learner.classroomId];
    if (classDates == null || classDates.isEmpty) continue;
    final dateMap = byClassDate[learner.classroomId]!;

    final missedNewestFirst = <String>[];
    var latestRemark = '';

    for (final date in classDates) {
      if (learner.registeredAt.isNotEmpty &&
          date.compareTo(learner.registeredAt) < 0) {
        break;
      }
      final rec = dateMap[date]?[learner.id];
      if (rec == null) {
        // Before any streak begins, ignore days where this learner was not yet
        // included in a saved roll call; once inside a streak, a gap breaks it
        // to avoid false positives.
        if (missedNewestFirst.isEmpty) continue;
        break;
      }
      if (rec.status == AttendanceStatus.absent) {
        missedNewestFirst.add(date);
        if (latestRemark.isEmpty && rec.remark.trim().isNotEmpty) {
          latestRemark = rec.remark.trim();
        }
      } else {
        // Present, Late, or Excused breaks an unexcused absence streak.
        break;
      }
    }

    if (missedNewestFirst.length >= threshold) {
      final digits = normalizeInquiryPhoneDigits(learner.guardianPhone);
      alerts.add(
        AbsenceStreakAlert(
          learner: learner,
          classroomName:
              classNameById[learner.classroomId] ?? learner.classroomId,
          streakDays: missedNewestFirst.length,
          missedDates: missedNewestFirst.reversed.toList(),
          latestRemark: latestRemark,
          normalizedPhoneDigits: digits,
          maskedPhone: maskInquiryPhone(digits),
        ),
      );
    }
  }

  alerts.sort((a, b) {
    final sCmp = b.streakDays.compareTo(a.streakDays);
    if (sCmp != 0) return sCmp;
    final dCmp = b.latestMissedDate.compareTo(a.latestMissedDate);
    if (dCmp != 0) return dCmp;
    return a.learner.name.toLowerCase().compareTo(b.learner.name.toLowerCase());
  });

  return alerts;
}
