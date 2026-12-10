import 'dart:convert';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/http.dart' as http;
import 'package:schola_ecs/features/assessment_books/domain/assessment_entry.dart';
import '../../app/app_theme.dart';
import '../../features/admin_dashboard/domain/syllabus_coverage_system.dart';
import '../../features/class_register/domain/attendance_record.dart';
import '../../features/lesson_plans/domain/lesson_plan.dart';
import '../ecs/ecs_seed_data.dart';
import '../ecs/early_warning.dart';
import '../ecs/school_entity.dart';
import '../ecs/snapshot_pseudonymizer.dart';

class AdminAiBriefingCard extends StatefulWidget {
  const AdminAiBriefingCard({
    super.key,
    required this.ecsState,
    this.apiBaseUrl = const String.fromEnvironment('API_BASE_URL'),
  });

  final SchoolEcsState ecsState;
  final String apiBaseUrl;

  @override
  State<AdminAiBriefingCard> createState() => _AdminAiBriefingCardState();
}

class _AdminAiBriefingCardState extends State<AdminAiBriefingCard> {
  bool _loading = false;
  bool _fromAiApi = false;
  Map<String, dynamic>? _apiSummary;
  String? _generatedAt;

  Map<String, dynamic> _buildSnapshot(SchoolEcsState state) {
    final substrands = SyllabusCoverageSystem.computeSubstrandCoverage(state);
    final teachers = SyllabusCoverageSystem.computeTeacherSummaries(state);

    String learnerName(String id) =>
        state.learners.where((l) => l.id == id).firstOrNull?.name ?? id;
    String subjectName(String id) =>
        state.subjects.where((s) => s.id == id).firstOrNull?.name ?? id;
    String teacherName(String id) =>
        state.teachers.where((t) => t.id == id).firstOrNull?.name ?? id;
    String classroomName(String id) =>
        state.classrooms.where((c) => c.id == id).firstOrNull?.name ?? id;

    final activeYear = state.activeAcademicYear;
    final diaryList = state.activeYearDiaryEntries;
    final assessmentList = state.activeYearAssessments;
    final attendanceList = state.activeYearAttendanceRecords;
    final lessonList = state.activeYearLessonPlans;
    final strandList = state.activeYearStrands;
    final substrandList = state.activeYearSubstrands;
    final eventList = state.activeYearSchoolEvents;

    final pendingDiaries = diaryList
        .where((d) => !d.parentAcknowledged)
        .map(
          (d) => {
            'date': d.date,
            'learner': learnerName(d.learnerId),
            'homework': d.homeworkSummary,
            'note': d.teacherNote,
          },
        )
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
            'comment': a.performanceComment,
          },
        )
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
            'comment': a.performanceComment,
          },
        )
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
            'status': r.status.label,
            'uniformCompliant': r.customFields['uniform_compliant'] != false,
            'remark': r.remark,
          },
        )
        .toList();

    final unscheduledPlans = lessonList
        .where(
          (lp) =>
              (lp.timetableSlotId == null || lp.timetableSlotId!.isEmpty) &&
              lp.status != LessonStatus.taught,
        )
        .map(
          (lp) => {
            'title': lp.title,
            'teacher': teacherName(lp.teacherId),
            'classroom': classroomName(lp.classroomId),
            'scheduledDate': lp.scheduledDate,
          },
        )
        .toList();

    return {
      'academicYear': activeYear,
      'counts': {
        'learners': state.learners.length,
        'classrooms': state.classrooms.length,
        'teachers': state.teachers.length,
        'strands': strandList.length,
        'substrands': substrandList.length,
        'lessonPlansTotal': lessonList.length,
        'lessonPlansTaught': lessonList
            .where((lp) => lp.status == LessonStatus.taught)
            .length,
        'diaryEntriesTotal': diaryList.length,
        'diarySignedCount': diaryList
            .where((d) => d.parentAcknowledged)
            .length,
        'attendanceRecordsTotal': attendanceList.length,
        'attendancePresentCount': attendanceList
            .where((a) => a.status == AttendanceStatus.present)
            .length,
      },
      'upcomingCalendarEvents': eventList
          .map(
            (e) => {
              'date': e.date,
              'title': e.title,
              'kind': e.kind,
              'description': e.description,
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
      'substrandCoverage': substrands
          .map(
            (s) => {
              'subject': s.subject?.name ?? s.substrand.subjectId,
              'substrand': '${s.substrand.code} ${s.substrand.title}',
              'coveragePercent': s.coveragePercent,
              'deliveredLessons': s.deliveredLessons,
              'targetLessons': s.targetLessons,
            },
          )
          .toList(),
      'alertsContext': {
        'earlyWarningLearners': detectEarlyWarnings(
          learners: state.learners,
          assessments: assessmentList,
          attendanceRecords: attendanceList,
        ).map((f) => {'learner': f.learnerName, 'reasons': f.reasons}).toList(),
        'pendingParentDiarySignoffs': pendingDiaries,
        'lowMasteryAssessments': lowMastery,
        'attendanceOrUniformFlags': attendanceIssues,
        'unscheduledLessonPlans': unscheduledPlans,
      },
      'highlightsContext': {
        'strongAssessments': topMastery,
        'recentReflections': lessonList
            .where(
              (lp) =>
                  lp.status == LessonStatus.taught &&
                  lp.reflectionNote.isNotEmpty,
            )
            .map((lp) => {'title': lp.title, 'reflection': lp.reflectionNote})
            .toList(),
      },
    };
  }

  Map<String, dynamic> _buildLocalFallbackBriefing(SchoolEcsState state) {
    final activeYear = state.activeAcademicYear;
    final diaryList = state.activeYearDiaryEntries;
    final lessonList = state.activeYearLessonPlans;
    final attendanceList = state.activeYearAttendanceRecords;
    final assessmentList = state.activeYearAssessments;
    final eventList = state.activeYearSchoolEvents;
    final substrands = SyllabusCoverageSystem.computeSubstrandCoverage(state);
    final pendingDiaryCount = diaryList
        .where((d) => !d.parentAcknowledged)
        .length;
    final taughtCount = lessonList
        .where((lp) => lp.status == LessonStatus.taught)
        .length;
    final totalPlans = lessonList.length;
    final lowCoverage = substrands
        .where((c) => c.coveragePercent < 50)
        .toList();
    final attendanceIssues = attendanceList
        .where(
          (r) =>
              r.status != AttendanceStatus.present ||
              r.customFields['uniform_compliant'] == false,
        )
        .toList();

    final urgentAlerts = <Map<String, dynamic>>[];
    if (pendingDiaryCount > 0) {
      urgentAlerts.add({
        'area': 'Parent Diary Sign-Offs',
        'severity': 'medium',
        'summary':
            '$pendingDiaryCount diary entr${pendingDiaryCount == 1 ? 'y' : 'ies'} await parent confirmation in $activeYear.',
        'recommendedAction':
            'Review unsigned entries in School Diary or notify families.',
      });
    }
    if (lowCoverage.isNotEmpty) {
      urgentAlerts.add({
        'area': 'Curriculum Pacing',
        'severity': 'medium',
        'summary':
            '${lowCoverage.length} scheme topic${lowCoverage.length == 1 ? '' : 's'} are currently below 50% target coverage.',
        'recommendedAction':
            'Check unassigned lesson plans in Schemes of Work.',
      });
    }
    if (attendanceIssues.isNotEmpty) {
      urgentAlerts.add({
        'area': 'Daily Attendance',
        'severity': 'high',
        'summary':
            '${attendanceIssues.length} recent attendance or uniform flag recorded in $activeYear.',
        'recommendedAction': 'Confirm guardian follow-up on flagged learners.',
      });
    }
    if (urgentAlerts.isEmpty) {
      urgentAlerts.add({
        'area': 'Daily Operations ($activeYear)',
        'severity': 'low',
        'summary':
            'No critical unresolved operational gaps flagged across classes.',
        'recommendedAction':
            'Continue routine daily register and homework logging.',
      });
    }

    final positiveHighlights = <Map<String, dynamic>>[];
    final strongAssessments = assessmentList
        .where(
          (a) =>
              a.mastery == MasteryLevel.exceeding ||
              a.mastery == MasteryLevel.meeting,
        )
        .toList();
    if (strongAssessments.isNotEmpty) {
      final top = strongAssessments.first;
      final topName =
          state.learners
              .where((l) => l.id == top.learnerId)
              .firstOrNull
              ?.name ??
          top.learnerId;
      positiveHighlights.add({
        'area': 'Learner Mastery',
        'comment':
            '${strongAssessments.length} high-performing assessments recorded (top: $topName at ${top.scorePercent}%).',
      });
    }
    if (eventList.isNotEmpty) {
      final nextEvt = eventList.first;
      positiveHighlights.add({
        'area': 'Upcoming School Calendar',
        'comment':
            'Next scheduled milestone: ${nextEvt.title} on ${nextEvt.date}.',
      });
    }
    if (positiveHighlights.isEmpty) {
      positiveHighlights.add({
        'area': 'Classroom Readiness',
        'comment':
            '${state.classrooms.length} classrooms and ${state.teachers.length} teachers active.',
      });
    }

    return {
      'executiveOverview':
          'Academic Year $activeYear: ${state.learners.length} enrolled learners across ${state.classrooms.length} classrooms. $taughtCount of $totalPlans lesson plans are marked taught, and $pendingDiaryCount diary note${pendingDiaryCount == 1 ? '' : 's'} await parent sign-off.',
      'urgentAlerts': urgentAlerts,
      'positiveHighlights': positiveHighlights,
    };
  }

  Future<void> _refreshBriefing() async {
    setState(() {
      _loading = true;
    });
    try {
      final idToken = await FirebaseAuth.instance.currentUser?.getIdToken();
      if (idToken == null) {
        throw StateError('Not signed in with Firebase; using local digest.');
      }
      final pseudo = SnapshotPseudonymizer(
        widget.ecsState.learners.map((l) => l.name),
      );
      final uri = Uri.parse('${widget.apiBaseUrl}/api/admin/ai-summary');
      final response = await http.post(
        uri,
        headers: {
          'Content-Type': 'application/json',
          'Authorization': 'Bearer $idToken',
        },
        body: jsonEncode({
          'snapshot': pseudo.pseudonymize(_buildSnapshot(widget.ecsState)),
        }),
      );
      if (response.statusCode >= 200 && response.statusCode < 300) {
        final decoded = jsonDecode(response.body) as Map<String, dynamic>;
        final rawSummary = decoded['summary'];
        final summary = rawSummary == null
            ? null
            : Map<String, dynamic>.from(pseudo.restore(rawSummary) as Map);
        if (summary != null && mounted) {
          setState(() {
            _apiSummary = summary;
            _generatedAt = decoded['generatedAt'] as String?;
            _fromAiApi = true;
            _loading = false;
          });
          return;
        }
      }
    } catch (_) {
      // Fall back to live snapshot digest silently.
    }
    if (!mounted) return;
    setState(() {
      _apiSummary = _buildLocalFallbackBriefing(widget.ecsState);
      _generatedAt = DateTime.now().toIso8601String();
      _fromAiApi = false;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final activeSummary =
        _apiSummary ?? _buildLocalFallbackBriefing(widget.ecsState);
    final alerts =
        (activeSummary['urgentAlerts'] as List<dynamic>? ?? const <dynamic>[])
            .cast<Map<String, dynamic>>();
    final highlights =
        (activeSummary['positiveHighlights'] as List<dynamic>? ??
                const <dynamic>[])
            .cast<Map<String, dynamic>>();

    final nowTime = TimeOfDay.now().format(context);

    return ScholaCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: p.primarySoftBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.primarySoftBorder),
                    ),
                    child: Icon(
                      Icons.auto_awesome_outlined,
                      color: p.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 10,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'Daily School Briefing',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            Text(
                              _fromAiApi
                                  ? 'AI Summary Cached'
                                  : 'Live Snapshot Digest',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Automatically tracks alerts, pending parent sign-offs, and syllabus progress.',
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              OutlinedButton.icon(
                onPressed: _loading ? null : _refreshBriefing,
                icon: _loading
                    ? SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: p.primary,
                        ),
                      )
                    : const Icon(Icons.refresh, size: 15),
                label: Text(_loading ? 'Refreshing...' : 'Refresh Briefing'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Divider(height: 1, color: p.divider),
          const SizedBox(height: 16),

          // Executive Overview box
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surfaceSubtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Overview',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: p.textMuted,
                      ),
                    ),
                    Text(
                      _generatedAt != null && _generatedAt!.length >= 16
                          ? _generatedAt!.substring(11, 16)
                          : nowTime,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        color: p.textMuted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  (activeSummary['executiveOverview'] as String?) ?? '',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: p.textPrimary,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCols = constraints.maxWidth >= 720;
              final alertsPane = Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.warning_amber_rounded,
                          size: 16,
                          color: p.warning,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Attention Items (${alerts.length})',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Divider(height: 1, color: p.divider),
                    const SizedBox(height: 10),
                    ...alerts.map((a) {
                      final sev = (a['severity'] ?? 'medium').toString();
                      final sevColor = sev == 'high'
                          ? p.danger
                          : sev == 'medium'
                          ? p.warning
                          : p.textSecondary;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: p.surfaceSubtle,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.divider),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Expanded(
                                  child: Text(
                                    '${a['area'] ?? ''}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ),
                                Text(
                                  sev[0].toUpperCase() + sev.substring(1),
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: sevColor,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${a['summary'] ?? ''}',
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Next step: ${a['recommendedAction'] ?? ''}',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: p.primary,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              );

              final highlightsPane = Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.check_circle_outline,
                          size: 16,
                          color: p.success,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Highlights (${highlights.length})',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Divider(height: 1, color: p.divider),
                    const SizedBox(height: 10),
                    ...highlights.map((h) {
                      return Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.all(11),
                        decoration: BoxDecoration(
                          color: p.successSoftBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.successBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${h['area'] ?? ''}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: p.success,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '${h['comment'] ?? ''}',
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              );

              if (twoCols) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: alertsPane),
                    const SizedBox(width: 14),
                    Expanded(child: highlightsPane),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  alertsPane,
                  const SizedBox(height: 12),
                  highlightsPane,
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
