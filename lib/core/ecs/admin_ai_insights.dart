import '../../features/admin_dashboard/domain/syllabus_coverage_system.dart';
import '../../features/assessment_books/domain/assessment_entry.dart';
import '../../features/class_register/domain/attendance_record.dart';
import '../../features/lesson_plans/domain/lesson_plan.dart';
import 'early_warning.dart';
import 'ecs_seed_data.dart';

enum AdminInsightSeverity {
  critical('critical', 'Critical'),
  high('high', 'High'),
  medium('medium', 'Medium'),
  low('low', 'Low');

  const AdminInsightSeverity(this.key, this.label);
  final String key;
  final String label;

  int get rank => switch (this) {
        AdminInsightSeverity.critical => 4,
        AdminInsightSeverity.high => 3,
        AdminInsightSeverity.medium => 2,
        AdminInsightSeverity.low => 1,
      };

  static AdminInsightSeverity fromKey(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    return AdminInsightSeverity.values.firstWhere(
      (s) => s.key == normalized,
      orElse: () => AdminInsightSeverity.medium,
    );
  }
}

enum AdminInsightCategory {
  attendance('attendance', 'Attendance'),
  academics('academics', 'Academics'),
  curriculum('curriculum', 'Curriculum'),
  operations('operations', 'Operations');

  const AdminInsightCategory(this.key, this.label);
  final String key;
  final String label;

  static AdminInsightCategory fromKey(String? raw) {
    final normalized = (raw ?? '').trim().toLowerCase();
    return AdminInsightCategory.values.firstWhere(
      (c) => c.key == normalized,
      orElse: () => AdminInsightCategory.operations,
    );
  }
}

class AdminPriorityInsight {
  const AdminPriorityInsight({
    required this.title,
    required this.area,
    required this.category,
    required this.severity,
    required this.priorityScore,
    required this.affectedCount,
    required this.targetRoute,
    required this.summary,
    required this.recommendedAction,
  });

  final String title;
  final String area;
  final AdminInsightCategory category;
  final AdminInsightSeverity severity;
  final int priorityScore; // 1..100 (100 = needs most immediate attention)
  final int affectedCount;
  final String targetRoute;
  final String summary;
  final String recommendedAction;

  Map<String, dynamic> toMap() => {
        'title': title,
        'area': area,
        'category': category.key,
        'severity': severity.key,
        'priorityScore': priorityScore,
        'affectedCount': affectedCount,
        'targetRoute': targetRoute,
        'summary': summary,
        'recommendedAction': recommendedAction,
      };
}

class AdminPositiveHighlight {
  const AdminPositiveHighlight({
    required this.area,
    required this.metric,
    required this.comment,
  });

  final String area;
  final String metric;
  final String comment;

  Map<String, dynamic> toMap() => {
        'area': area,
        'metric': metric,
        'comment': comment,
      };
}

class AdminBriefingReport {
  const AdminBriefingReport({
    required this.academicYear,
    required this.schoolHealthScore,
    required this.prioritySummary,
    required this.executiveOverview,
    required this.urgentAlerts,
    required this.positiveHighlights,
    required this.generatedAt,
    required this.fromAiApi,
  });

  final String academicYear;
  final int schoolHealthScore; // 0..100
  final String prioritySummary;
  final String executiveOverview;
  final List<AdminPriorityInsight> urgentAlerts;
  final List<AdminPositiveHighlight> positiveHighlights;
  final String generatedAt;
  final bool fromAiApi;

  String get healthStatusLabel {
    if (schoolHealthScore >= 85) return 'Healthy';
    if (schoolHealthScore >= 68) return 'Needs Attention';
    return 'Action Required';
  }
}

const Set<String> allowedAdminInsightRoutes = {
  '/register',
  '/learners',
  '/coverage',
  '/lessons',
  '/diary',
  '/classrooms',
  '/schemes',
  '/assessments',
  '/setup',
};

String sanitizeInsightRoute(String? rawRoute) {
  final trimmed = (rawRoute ?? '').trim();
  if (allowedAdminInsightRoutes.contains(trimmed)) {
    return trimmed;
  }
  return '/coverage';
}

String _isoDate(DateTime dt) =>
    '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

/// Builds a compact, analytics-ready snapshot of the active academic year so
/// Gemini receives high-signal school aggregates without raw database bloat.
Map<String, dynamic> buildAdminInsightSnapshot(
  SchoolEcsState state, {
  DateTime? now,
}) {
  final current = now ?? DateTime.now();
  final todayStr = _isoDate(current);
  final activeYear = state.activeAcademicYear;

  final substrands = SyllabusCoverageSystem.computeSubstrandCoverage(state);
  final teachers = SyllabusCoverageSystem.computeTeacherSummaries(state);
  final classroomCoverage =
      SyllabusCoverageSystem.computeClassroomMatrix(state);

  String learnerName(String id) =>
      state.findAnyLearnerById(id)?.name ?? id;
  String subjectName(String id) =>
      state.subjects.where((s) => s.id == id).firstOrNull?.name ?? id;
  String teacherName(String? id) {
    if (id == null || id.isEmpty) return 'Unassigned';
    return state.teachers.where((t) => t.id == id).firstOrNull?.name ?? id;
  }
  String classroomName(String id) =>
      state.classrooms.where((c) => c.id == id).firstOrNull?.name ?? id;

  final activeLearnerIds = {for (final l in state.activeLearners) l.id};
  final diaryList = state.activeYearDiaryEntries
      .where((d) => activeLearnerIds.contains(d.learnerId))
      .toList();
  final assessmentList = state.activeYearAssessments
      .where((a) => activeLearnerIds.contains(a.learnerId))
      .toList();
  final attendanceList = state.activeYearAttendanceRecords
      .where((r) => activeLearnerIds.contains(r.learnerId))
      .toList();
  final lessonList = state.activeYearLessonPlans;
  final strandList = state.strands;
  final substrandList = state.substrands;
  final eventList = state.activeYearSchoolEvents;

  final earlyWarnings = detectEarlyWarnings(
    learners: state.activeLearners,
    assessments: assessmentList,
    attendanceRecords: attendanceList,
    asOf: todayStr,
  );

  final classroomsWithoutTodayRegister = state.classrooms
      .where(
        (c) => !attendanceList.any(
          (r) => r.classroomId == c.id && r.date == todayStr,
        ),
      )
      .map(
        (c) => {
          'classroom': c.name,
          'gradeLevel': c.gradeLevel,
          'homeroomTeacher': teacherName(c.classTeacherId),
        },
      )
      .toList();

  final pendingDiaries = diaryList
      .where((d) => !d.parentAcknowledged)
      .map(
        (d) => {
          'date': d.date,
          'learner': learnerName(d.learnerId),
          'homework': d.homeworkSummary,
        },
      )
      .take(40)
      .toList();

  final lowMastery = assessmentList
      .where(
        (a) =>
            a.mastery == MasteryLevel.approaching ||
            a.mastery == MasteryLevel.developing,
      )
      .map(
        (a) => {
          'learner': learnerName(a.learnerId),
          'subject': subjectName(a.subjectId),
          'mastery': a.mastery.label,
          'scorePercent': a.scorePercent,
        },
      )
      .take(40)
      .toList();

  final topMastery = assessmentList
      .where(
        (a) =>
            a.mastery == MasteryLevel.exceeding ||
            a.mastery == MasteryLevel.meeting,
      )
      .map(
        (a) => {
          'learner': learnerName(a.learnerId),
          'subject': subjectName(a.subjectId),
          'mastery': a.mastery.label,
          'scorePercent': a.scorePercent,
        },
      )
      .take(25)
      .toList();

  final attendanceIssues = attendanceList
      .where(
        (r) =>
            r.status != AttendanceStatus.present ||
            r.customFields['uniform_compliant'] == false,
      )
      .map(
        (r) => {
          'date': r.date,
          'learner': learnerName(r.learnerId),
          'classroom': classroomName(r.classroomId),
          'status': r.status.label,
          'uniformCompliant': r.customFields['uniform_compliant'] != false,
          'remark': r.remark,
        },
      )
      .take(40)
      .toList();

  final overduePlans = lessonList
      .where(
        (lp) =>
            lp.status != LessonStatus.taught &&
            lp.scheduledDate.compareTo(todayStr) < 0,
      )
      .map(
        (lp) => {
          'title': lp.title,
          'teacher': teacherName(lp.effectiveTeacherId),
          'classroom': classroomName(lp.classroomId),
          'scheduledDate': lp.scheduledDate,
        },
      )
      .take(30)
      .toList();

  final avgCoverage = substrands.isEmpty
      ? 0
      : (substrands.fold<int>(0, (s, r) => s + r.coveragePercent) /
                substrands.length)
            .round();
  final presentCount = attendanceList
      .where(
        (a) =>
            a.status == AttendanceStatus.present ||
            a.status == AttendanceStatus.late,
      )
      .length;
  final attendanceRate = attendanceList.isEmpty
      ? 100
      : ((presentCount / attendanceList.length) * 100).round();

  return {
    'academicYear': activeYear,
    'today': todayStr,
    'counts': {
      'learners': state.activeLearners.length,
      'classrooms': state.classrooms.length,
      'teachers': state.teachers.length,
      'strands': strandList.length,
      'substrands': substrandList.length,
      'averageSyllabusCoveragePercent': avgCoverage,
      'averageAttendancePercent': attendanceRate,
      'lessonPlansTotal': lessonList.length,
      'lessonPlansTaught':
          lessonList.where((lp) => lp.status == LessonStatus.taught).length,
      'overdueUntaughtPlans': overduePlans.length,
      'diaryEntriesTotal': diaryList.length,
      'diaryPendingCount': diaryList.where((d) => !d.parentAcknowledged).length,
      'attendanceIssuesCount': attendanceIssues.length,
      'earlyWarningLearnerCount': earlyWarnings.length,
      'classroomsMissingTodayRegisterCount':
          classroomsWithoutTodayRegister.length,
    },
    'classroomRollups': classroomCoverage
        .map(
          (c) => {
            'classroom': c.classroom.name,
            'learnerCount': c.learners.length,
            'lessonCompletionPercent': c.completionPercent,
            'averageScore': c.averageScore,
            'attendanceRate': c.attendanceRate,
            'developingOrApproachingCount':
                c.masteryApproaching + c.masteryDeveloping,
          },
        )
        .toList(),
    'teacherRollups': teachers
        .map(
          (t) => {
            'teacher': t.teacher.name,
            'taughtPlans': t.taughtPlans,
            'totalPlans': t.totalPlans,
            'lessonsDelivered': t.totalLessonsDelivered,
            'assessmentsLogged': t.assessmentsLogged,
            'diaryEntriesLogged': t.diaryEntriesLogged,
          },
        )
        .toList(),
    'laggingSubstrands': substrands
        .where((s) => s.coveragePercent < 60)
        .map(
          (s) => {
            'subject': s.subject?.name ?? s.substrand.subjectId,
            'classroom': s.classroom?.name ?? '',
            'substrand': '${s.substrand.code} ${s.substrand.title}',
            'coveragePercent': s.coveragePercent,
            'deliveredLessons': s.deliveredLessons,
            'targetLessons': s.targetLessons,
          },
        )
        .take(25)
        .toList(),
    'alertsContext': {
      'classroomsMissingTodayRegister': classroomsWithoutTodayRegister,
      'earlyWarningLearners': earlyWarnings
          .map((f) => {'learner': f.learnerName, 'reasons': f.reasons})
          .toList(),
      'overdueLessonPlans': overduePlans,
      'attendanceOrUniformFlags': attendanceIssues,
      'lowMasteryAssessments': lowMastery,
      'pendingParentDiarySignoffs': pendingDiaries,
    },
    'highlightsContext': {
      'strongAssessments': topMastery,
      'upcomingCalendarEvents': eventList
          .where((e) => e.date.compareTo(todayStr) >= 0)
          .take(8)
          .map(
            (e) => {
              'date': e.date,
              'title': e.title,
              'kind': e.kind,
            },
          )
          .toList(),
      'recentReflections': lessonList
          .where(
            (lp) =>
                lp.status == LessonStatus.taught &&
                lp.reflectionNote.isNotEmpty,
          )
          .take(10)
          .map((lp) => {'title': lp.title, 'reflection': lp.reflectionNote})
          .toList(),
    },
  };
}

int _computeHealthScore(SchoolEcsState state, DateTime current) {
  final todayStr = _isoDate(current);
  final attendanceList = state.activeYearAttendanceRecords;
  final lessonList = state.activeYearLessonPlans;
  final diaryList = state.activeYearDiaryEntries;
  final assessmentList = state.activeYearAssessments;
  final substrands = SyllabusCoverageSystem.computeSubstrandCoverage(state);

  final earlyWarnings = detectEarlyWarnings(
    learners: state.activeLearners,
    assessments: assessmentList,
    attendanceRecords: attendanceList,
    asOf: todayStr,
  );
  final noRegisterCount = state.classrooms
      .where(
        (c) => !attendanceList.any(
          (r) => r.classroomId == c.id && r.date == todayStr,
        ),
      )
      .length;
  final overduePlans = lessonList
      .where(
        (lp) =>
            lp.status != LessonStatus.taught &&
            lp.scheduledDate.compareTo(todayStr) < 0,
      )
      .length;
  final lowCoverage = substrands.where((c) => c.coveragePercent < 50).length;
  final unsignedDiaries =
      diaryList.where((d) => !d.parentAcknowledged).length;

  var score = 100;
  if (noRegisterCount > 0) {
    score -= (noRegisterCount * 4).clamp(4, 18);
  }
  if (earlyWarnings.isNotEmpty) {
    score -= (earlyWarnings.length * 5).clamp(5, 22);
  }
  if (overduePlans > 0) {
    score -= (overduePlans * 2).clamp(3, 14);
  }
  if (lowCoverage > 0) {
    score -= (lowCoverage * 2).clamp(2, 12);
  }
  if (unsignedDiaries > 0) {
    score -= (unsignedDiaries >= 8 ? 8 : unsignedDiaries);
  }
  return score.clamp(25, 100);
}

/// Deterministic fallback & baseline briefing ranked strictly from highest
/// priority score (most urgent) to lowest (least urgent).
AdminBriefingReport buildDeterministicAdminBriefing(
  SchoolEcsState state, {
  DateTime? now,
}) {
  final current = now ?? DateTime.now();
  final todayStr = _isoDate(current);
  final activeYear = state.activeAcademicYear;

  final activeLearnerIds = {for (final l in state.activeLearners) l.id};
  final diaryList = state.activeYearDiaryEntries
      .where((d) => activeLearnerIds.contains(d.learnerId))
      .toList();
  final lessonList = state.activeYearLessonPlans;
  final attendanceList = state.activeYearAttendanceRecords
      .where((r) => activeLearnerIds.contains(r.learnerId))
      .toList();
  final assessmentList = state.activeYearAssessments
      .where((a) => activeLearnerIds.contains(a.learnerId))
      .toList();
  final eventList = state.activeYearSchoolEvents;
  final substrands = SyllabusCoverageSystem.computeSubstrandCoverage(state);

  final alerts = <AdminPriorityInsight>[];

  // 1. Early-warning learners (multi-signal risk: low mastery, score drops, repeated absences)
  final earlyWarnings = detectEarlyWarnings(
    learners: state.activeLearners,
    assessments: assessmentList,
    attendanceRecords: attendanceList,
    asOf: todayStr,
  );
  if (earlyWarnings.isNotEmpty) {
    final namesPreview =
        earlyWarnings.take(3).map((e) => e.learnerName).join(', ');
    final suffix =
        earlyWarnings.length > 3 ? ' +${earlyWarnings.length - 3} more' : '';
    alerts.add(
      AdminPriorityInsight(
        title: 'Learners Showing Early Risk Signals',
        area: 'Learner Support & Early Warning',
        category: AdminInsightCategory.academics,
        severity: earlyWarnings.length >= 3
            ? AdminInsightSeverity.critical
            : AdminInsightSeverity.high,
        priorityScore: (88 + earlyWarnings.length * 2).clamp(80, 98),
        affectedCount: earlyWarnings.length,
        targetRoute: '/learners',
        summary:
            '${earlyWarnings.length} learner${earlyWarnings.length == 1 ? '' : 's'} flagged for consecutive low mastery, score drops, or repeated absences ($namesPreview$suffix).',
        recommendedAction:
            'Review individual learner profiles and schedule guardian/teacher check-ins.',
      ),
    );
  }

  // 2. Classrooms missing today's attendance register
  final noRegister = state.classrooms
      .where(
        (c) => !attendanceList.any(
          (r) => r.classroomId == c.id && r.date == todayStr,
        ),
      )
      .toList();
  if (noRegister.isNotEmpty) {
    final preview = noRegister.take(3).map((c) => c.name).join(', ');
    final suffix = noRegister.length > 3 ? ' +${noRegister.length - 3} more' : '';
    alerts.add(
      AdminPriorityInsight(
        title: 'Daily Attendance Registers Missing Today',
        area: 'Daily Attendance Roll Call',
        category: AdminInsightCategory.attendance,
        severity: noRegister.length >= 2
            ? AdminInsightSeverity.high
            : AdminInsightSeverity.medium,
        priorityScore: (78 + noRegister.length * 3).clamp(75, 92),
        affectedCount: noRegister.length,
        targetRoute: '/register',
        summary:
            '${noRegister.length} classroom${noRegister.length == 1 ? ' has' : 's have'} no register submitted for $todayStr ($preview$suffix).',
        recommendedAction:
            'Follow up with homeroom teachers to submit today\'s roll call.',
      ),
    );
  }

  // 3. Attendance & uniform compliance flags
  final attendanceFlags = attendanceList
      .where(
        (r) =>
            r.status != AttendanceStatus.present ||
            r.customFields['uniform_compliant'] == false,
      )
      .toList();
  if (attendanceFlags.isNotEmpty) {
    final absentCount = attendanceFlags
        .where((r) => r.status == AttendanceStatus.absent)
        .length;
    alerts.add(
      AdminPriorityInsight(
        title: 'Attendance & Uniform Compliance Flags',
        area: 'Student Attendance & Welfare',
        category: AdminInsightCategory.attendance,
        severity: absentCount >= 5
            ? AdminInsightSeverity.high
            : AdminInsightSeverity.medium,
        priorityScore: (68 + absentCount * 2).clamp(64, 86),
        affectedCount: attendanceFlags.length,
        targetRoute: '/register',
        summary:
            '${attendanceFlags.length} attendance or uniform flag${attendanceFlags.length == 1 ? '' : 's'} logged in $activeYear ($absentCount marked absent).',
        recommendedAction:
            'Confirm guardian notifications on unexcused absences and late arrivals.',
      ),
    );
  }

  // 4. Overdue un-taught lesson plans
  final overduePlans = lessonList
      .where(
        (lp) =>
            lp.status != LessonStatus.taught &&
            lp.scheduledDate.compareTo(todayStr) < 0,
      )
      .toList();
  if (overduePlans.isNotEmpty) {
    alerts.add(
      AdminPriorityInsight(
        title: 'Overdue Lesson Plans Awaiting Delivery',
        area: 'Instructional Delivery',
        category: AdminInsightCategory.curriculum,
        severity: overduePlans.length >= 5
            ? AdminInsightSeverity.high
            : AdminInsightSeverity.medium,
        priorityScore: (60 + overduePlans.length * 2).clamp(58, 82),
        affectedCount: overduePlans.length,
        targetRoute: '/lessons',
        summary:
            '${overduePlans.length} lesson plan${overduePlans.length == 1 ? ' is' : 's are'} past scheduled dates without being marked taught.',
        recommendedAction:
            'Check with subject teachers to log taught status or reschedule topics.',
      ),
    );
  }

  // 5. Lagging curriculum substrands (< 50% target lessons delivered)
  final lowCoverage = substrands.where((c) => c.coveragePercent < 50).toList();
  if (lowCoverage.isNotEmpty) {
    alerts.add(
      AdminPriorityInsight(
        title: 'Syllabus Topics Below 50% Coverage',
        area: 'Curriculum Pacing',
        category: AdminInsightCategory.curriculum,
        severity: AdminInsightSeverity.medium,
        priorityScore: (52 + lowCoverage.length * 2).clamp(50, 74),
        affectedCount: lowCoverage.length,
        targetRoute: '/coverage',
        summary:
            '${lowCoverage.length} scheme sub-strand${lowCoverage.length == 1 ? ' is' : 's are'} currently below 50% of planned lesson targets.',
        recommendedAction:
            'Inspect classroom coverage breakdown and reassign timetable slots if needed.',
      ),
    );
  }

  // 6. Low mastery assessments needing targeted support
  final lowMasteryCount = assessmentList
      .where(
        (a) =>
            a.mastery == MasteryLevel.approaching ||
            a.mastery == MasteryLevel.developing,
      )
      .length;
  if (lowMasteryCount > 0) {
    alerts.add(
      AdminPriorityInsight(
        title: 'Approaching & Developing Assessment Scores',
        area: 'Academic Mastery',
        category: AdminInsightCategory.academics,
        severity: AdminInsightSeverity.medium,
        priorityScore: (46 + lowMasteryCount).clamp(44, 68),
        affectedCount: lowMasteryCount,
        targetRoute: '/assessments',
        summary:
            '$lowMasteryCount recorded assessment${lowMasteryCount == 1 ? ' falls' : 's fall'} in Approaching or Developing bands.',
        recommendedAction:
            'Group affected learners for remedial practice in the lowest-scoring subjects.',
      ),
    );
  }

  // 7. Pending parent diary acknowledgements (lower urgency than active learner risk)
  final pendingDiaries =
      diaryList.where((d) => !d.parentAcknowledged).toList();
  if (pendingDiaries.isNotEmpty) {
    alerts.add(
      AdminPriorityInsight(
        title: 'Pending Parent Diary Sign-Offs',
        area: 'Home-School Communication',
        category: AdminInsightCategory.operations,
        severity: pendingDiaries.length >= 10
            ? AdminInsightSeverity.medium
            : AdminInsightSeverity.low,
        priorityScore: (32 + pendingDiaries.length).clamp(28, 55),
        affectedCount: pendingDiaries.length,
        targetRoute: '/diary',
        summary:
            '${pendingDiaries.length} diary note${pendingDiaries.length == 1 ? '' : 's'} remain unsigned by parents in $activeYear.',
        recommendedAction:
            'Send a reminder or review guardian contact details for repeatedly unsigned entries.',
      ),
    );
  }

  if (alerts.isEmpty) {
    alerts.add(
      AdminPriorityInsight(
        title: 'All Tracked School Operations On Track',
        area: 'Daily Operations ($activeYear)',
        category: AdminInsightCategory.operations,
        severity: AdminInsightSeverity.low,
        priorityScore: 15,
        affectedCount: 0,
        targetRoute: '/coverage',
        summary:
            'No overdue lesson plans, missing registers, or early-warning learner flags detected.',
        recommendedAction:
            'Continue routine daily registers, assessment logging, and curriculum reviews.',
      ),
    );
  }

  // Enforce strict descending priority order: most attention -> least attention.
  alerts.sort((a, b) {
    final scoreCmp = b.priorityScore.compareTo(a.priorityScore);
    if (scoreCmp != 0) return scoreCmp;
    return b.severity.rank.compareTo(a.severity.rank);
  });

  final highlights = <AdminPositiveHighlight>[];
  final strongAssessments = assessmentList
      .where(
        (a) =>
            a.mastery == MasteryLevel.exceeding ||
            a.mastery == MasteryLevel.meeting,
      )
      .toList();
  if (strongAssessments.isNotEmpty) {
    final sortedStrong = [...strongAssessments]
      ..sort((a, b) => b.scorePercent.compareTo(a.scorePercent));
    final top = sortedStrong.first;
    final topName = state.findAnyLearnerById(top.learnerId)?.name ?? top.learnerId;
    highlights.add(
      AdminPositiveHighlight(
        area: 'Learner Mastery',
        metric: '${strongAssessments.length} high-band marks',
        comment:
            '${strongAssessments.length} Meeting/Exceeding assessments logged (highest: $topName at ${top.scorePercent}%).',
      ),
    );
  }

  final taughtCount =
      lessonList.where((lp) => lp.status == LessonStatus.taught).length;
  if (lessonList.isNotEmpty) {
    final pct = ((taughtCount / lessonList.length) * 100).round();
    highlights.add(
      AdminPositiveHighlight(
        area: 'Lesson Delivery',
        metric: '$pct% taught',
        comment:
            '$taughtCount of ${lessonList.length} planned lessons have been delivered across classrooms.',
      ),
    );
  }

  final upcomingEvents =
      eventList.where((e) => e.date.compareTo(todayStr) >= 0).toList();
  if (upcomingEvents.isNotEmpty) {
    final nextEvt = upcomingEvents.first;
    highlights.add(
      AdminPositiveHighlight(
        area: 'Upcoming Calendar',
        metric: nextEvt.date,
        comment: 'Next milestone: ${nextEvt.title} (${nextEvt.kind}).',
      ),
    );
  }

  if (highlights.isEmpty) {
    highlights.add(
      AdminPositiveHighlight(
        area: 'Workspace Readiness',
        metric: '${state.classrooms.length} classes',
        comment:
            '${state.classrooms.length} classrooms and ${state.teachers.length} educators active in $activeYear.',
      ),
    );
  }

  final healthScore = _computeHealthScore(state, current);
  final topFocus = alerts.first.title;
  final totalLessons = lessonList.length;

  return AdminBriefingReport(
    academicYear: activeYear,
    schoolHealthScore: healthScore,
    prioritySummary: 'Top Priority: $topFocus',
    executiveOverview:
        'Academic Year $activeYear tracks ${state.activeLearners.length} enrolled learners across ${state.classrooms.length} classrooms and ${state.teachers.length} educators. $taughtCount of $totalLessons lesson plans are taught, with ${earlyWarnings.length} early-warning learner flag${earlyWarnings.length == 1 ? '' : 's'} and ${pendingDiaries.length} pending parent diary sign-off${pendingDiaries.length == 1 ? '' : 's'}.',
    urgentAlerts: alerts,
    positiveHighlights: highlights,
    generatedAt: current.toIso8601String(),
    fromAiApi: false,
  );
}

/// Parses and validates raw JSON returned by Gemini / Firebase AI Logic and
/// guarantees alerts are ordered from most attention (highest score) to least.
AdminBriefingReport parseAndNormalizeBriefingJson(
  Map<String, dynamic> raw, {
  required String academicYear,
  required bool fromAiApi,
  String? generatedAt,
  int fallbackHealthScore = 75,
}) {
  final rawHealth = raw['schoolHealthScore'];
  final healthScore = (rawHealth is num
          ? rawHealth.round()
          : int.tryParse('$rawHealth') ?? fallbackHealthScore)
      .clamp(0, 100);

  final rawAlerts = raw['urgentAlerts'];
  final parsedAlerts = <AdminPriorityInsight>[];
  if (rawAlerts is List) {
    for (final entry in rawAlerts) {
      if (entry is! Map) continue;
      final map = Map<String, dynamic>.from(entry);
      final sev = AdminInsightSeverity.fromKey(map['severity'] as String?);
      final rawScore = map['priorityScore'];
      final defaultScore = switch (sev) {
        AdminInsightSeverity.critical => 92,
        AdminInsightSeverity.high => 76,
        AdminInsightSeverity.medium => 54,
        AdminInsightSeverity.low => 28,
      };
      final score = (rawScore is num
              ? rawScore.round()
              : int.tryParse('$rawScore') ?? defaultScore)
          .clamp(1, 100);
      final rawCount = map['affectedCount'];
      final count = (rawCount is num
              ? rawCount.round()
              : int.tryParse('$rawCount') ?? 0)
          .clamp(0, 99999);

      final area = (map['area'] as String? ?? 'School Operations').trim();
      final title = (map['title'] as String? ?? area).trim();
      parsedAlerts.add(
        AdminPriorityInsight(
          title: title.isEmpty ? 'Operational Follow-Up' : title,
          area: area.isEmpty ? 'School Operations' : area,
          category: AdminInsightCategory.fromKey(map['category'] as String?),
          severity: sev,
          priorityScore: score,
          affectedCount: count,
          targetRoute: sanitizeInsightRoute(map['targetRoute'] as String?),
          summary: (map['summary'] as String? ?? '').trim(),
          recommendedAction:
              (map['recommendedAction'] as String? ?? '').trim(),
        ),
      );
    }
  }

  // Enforce strict descending priority order even if model order drifted.
  parsedAlerts.sort((a, b) {
    final scoreCmp = b.priorityScore.compareTo(a.priorityScore);
    if (scoreCmp != 0) return scoreCmp;
    return b.severity.rank.compareTo(a.severity.rank);
  });

  final rawHighlights = raw['positiveHighlights'];
  final parsedHighlights = <AdminPositiveHighlight>[];
  if (rawHighlights is List) {
    for (final entry in rawHighlights) {
      if (entry is! Map) continue;
      final map = Map<String, dynamic>.from(entry);
      parsedHighlights.add(
        AdminPositiveHighlight(
          area: (map['area'] as String? ?? 'Highlight').trim(),
          metric: (map['metric'] as String? ?? '').trim(),
          comment: (map['comment'] as String? ?? '').trim(),
        ),
      );
    }
  }

  final topTitle = parsedAlerts.isNotEmpty
      ? parsedAlerts.first.title
      : 'All Operations Monitored';
  final prioritySummary =
      (raw['prioritySummary'] as String? ?? '').trim().isNotEmpty
          ? (raw['prioritySummary'] as String).trim()
          : 'Top Priority: $topTitle';

  return AdminBriefingReport(
    academicYear: academicYear,
    schoolHealthScore: healthScore,
    prioritySummary: prioritySummary,
    executiveOverview:
        (raw['executiveOverview'] as String? ?? '').trim(),
    urgentAlerts: parsedAlerts,
    positiveHighlights: parsedHighlights,
    generatedAt: generatedAt ?? DateTime.now().toIso8601String(),
    fromAiApi: fromAiApi,
  );
}
