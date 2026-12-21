import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../app/router.dart';
import '../../../core/ecs/academic_year.dart';
import '../../../core/ecs/audit_log.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/admin_ai_briefing_card.dart';
import '../../../core/widgets/analytics_charts.dart';
import '../../../core/widgets/collision_confirm_dialogs.dart';
import '../../../core/widgets/lottie_loading_widgets.dart';
import '../../lesson_plans/domain/lesson_plan.dart';
import '../domain/syllabus_coverage_system.dart';

class AdminCoveragePage extends ConsumerStatefulWidget {
  const AdminCoveragePage({super.key});

  @override
  ConsumerState<AdminCoveragePage> createState() => _AdminCoveragePageState();
}

class _AdminCoveragePageState extends ConsumerState<AdminCoveragePage> {
  String _segment =
      'classrooms'; // 'substrands' | 'classrooms' | 'teachers' | 'charts' | 'audit'
  String _auditRoleFilter = 'all';
  AuditCategory? _auditCategoryFilter;
  String _auditGradeFilter = 'all';
  String _auditClassroomFilter = 'all';
  String _auditQuery = '';
  String _substrandQuery = '';
  bool _isMigrating = false;
  int _homeroomDropdownRev = 0;
  bool _initialLoading = true;
  bool _pageDataLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadCoverageData();
    });
  }

  Future<void> _loadCoverageData({bool forceRefresh = false}) async {
    if (!_initialLoading && mounted) {
      setState(() => _pageDataLoading = true);
    }
    try {
      final notifier = ref.read(schoolEcsProvider.notifier);
      await Future.wait([
        notifier.ensureWorkspaceAllLoaded(forceRefresh: forceRefresh),
        notifier.ensureAuditLogsLoaded(forceRefresh: forceRefresh),
      ]);
    } finally {
      if (mounted) {
        setState(() {
          _initialLoading = false;
          _pageDataLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final ecs = ref.watch(schoolEcsProvider);
    final notifier = ref.read(schoolEcsProvider.notifier);
    final substrandReports = ref.watch(substrandCoverageProvider);
    final teacherMatrix = ref.watch(teacherMatrixProvider);
    final classroomMatrix = ref.watch(classroomMatrixProvider);

    final yearPlans = ecs.activeYearLessonPlans;
    final yearAudits = ecs.activeYearAuditLogs;
    final avgCoverage = substrandReports.isEmpty
        ? 0
        : (substrandReports.fold<int>(0, (s, r) => s + r.coveragePercent) /
                  substrandReports.length)
              .round();
    final taughtCount = yearPlans
        .where((lp) => lp.status == LessonStatus.taught)
        .length;

    final showPageOverlay =
        _initialLoading || _pageDataLoading || ecs.hasAnyLoadingScope;

    return ScholaPageContainer(
      children: [
        ScholaLoadingOverlay(
          isLoading: showPageOverlay,
          message: 'Loading coverage & staff attribution...',
          subtitle:
              'Syncing curriculum pacing, teacher workload, and chronological audits...',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScholaSectionHeader(
          title:
              'Curriculum Coverage & Staff Attribution (${ecs.activeAcademicYear})',
          subtitle:
              'Monitor syllabus pacing across classrooms and educators, analyze mastery trends, and manage chronological audit records for ${ecs.activeAcademicYear}.',
          actions: [
            OutlinedButton.icon(
              onPressed: () => _loadCoverageData(forceRefresh: true),
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Refresh'),
            ),
            OutlinedButton.icon(
              onPressed: () => PortalNavigator.go(context, '/parents'),
              icon: const Icon(Icons.family_restroom_outlined, size: 16),
              label: const Text('Families & Bus Zones'),
            ),
            FilledButton.icon(
              onPressed: () => PortalNavigator.go(context, '/classrooms'),
              icon: const Icon(Icons.class_outlined, size: 16),
              label: const Text('Classroom Drill-Down'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (ctx, constraints) {
            final width = constraints.maxWidth;
            final cols = width >= 920 ? 4 : (width >= 520 ? 2 : 1);
            final tileWidth = (width - (cols - 1) * 12) / cols;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: tileWidth,
                  child: ScholaKpiCard(
                    label: 'Overall Coverage',
                    value: '$avgCoverage%',
                    subtitle:
                        '${substrandReports.length} substrands tracked in ${ecs.activeAcademicYear}',
                    icon: Icons.pie_chart_outline,
                    accentColor: p.primary,
                    softBgColor: p.primarySoftBg,
                  ),
                ),
                SizedBox(
                  width: tileWidth,
                  child: ScholaKpiCard(
                    label: 'Lesson Plans Taught',
                    value: '$taughtCount / ${yearPlans.length}',
                    subtitle: 'Completed plans in ${ecs.activeAcademicYear}',
                    icon: Icons.check_circle_outline,
                    accentColor: p.success,
                    softBgColor: p.successSoftBg,
                  ),
                ),
                SizedBox(
                  width: tileWidth,
                  child: ScholaKpiCard(
                    label: 'Active Classrooms',
                    value: '${ecs.classrooms.length}',
                    subtitle: 'Configured grade streams',
                    icon: Icons.class_outlined,
                    accentColor: p.indigo,
                    softBgColor: p.indigoSoftBg,
                  ),
                ),
                SizedBox(
                  width: tileWidth,
                  child: ScholaKpiCard(
                    label: 'Audit Events (${ecs.activeAcademicYear})',
                    value: '${yearAudits.length}',
                    subtitle: 'Year-partitioned activity records',
                    icon: Icons.history_outlined,
                    accentColor: p.warning,
                    softBgColor: p.warningSoftBg,
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        ScholaCollapsibleSection(
          icon: Icons.auto_awesome_outlined,
          title: 'AI School Overview & Priority Insights',
          subtitle:
              'Prioritized executive digest ranked from highest urgency to lowest across attendance, syllabus pacing, and learner risk.',
          badgeText: 'Admin Only',
          initiallyExpanded: false,
          child: AdminAiBriefingCard(ecsState: ecs),
        ),
        const SizedBox(height: 18),
        Align(
          alignment: Alignment.centerLeft,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ScholaSegmentedSwitch<String>(
              selected: _segment,
              onChanged: (v) => setState(() => _segment = v),
              options: const [
                ScholaSegmentOption(
                  value: 'classrooms',
                  label: 'Classrooms & Teachers',
                  icon: Icons.class_outlined,
                ),
                ScholaSegmentOption(
                  value: 'teachers',
                  label: 'Teacher Workload',
                  icon: Icons.badge_outlined,
                ),
                ScholaSegmentOption(
                  value: 'substrands',
                  label: 'Substrand Pacing',
                  icon: Icons.account_tree_outlined,
                ),
                ScholaSegmentOption(
                  value: 'charts',
                  label: 'Performance Trends',
                  icon: Icons.insights_outlined,
                ),
                ScholaSegmentOption(
                  value: 'audit',
                  label: 'Activity Trail',
                  icon: Icons.history_outlined,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        ScholaTabLoadingGate(
          tabKey: 'cov_$_segment',
          loadingMessage: _coverageSegmentLoadingMessage(_segment),
          isDataLoading: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_segment == 'classrooms') ...[
          GranularBarChart(
            title: 'Delivered vs Planned Lessons by Classroom',
            subtitle:
                'Compares taught teaching plans against registered targets across streams.',
            primaryLabel: 'Taught Plans',
            secondaryLabel: 'Total Plans',
            primaryColor: const Color(0xFF0284C7),
            secondaryColor: const Color(0xFFCBD5E1),
            data: classroomMatrix
                .map(
                  (c) => MetricBarDatum(
                    label: c.classroom.gradeLevel,
                    primaryValue: c.taughtPlans.toDouble(),
                    secondaryValue: c.totalPlans.toDouble(),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 16),
          ...classroomMatrix.map((c) {
            return ScholaCard(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 10,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${c.classroom.name} (${c.classroom.gradeLevel} · Room ${c.classroom.roomCode})',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              Text(
                                '${c.learners.length} learners · ${c.totalLessonsDelivered} lessons delivered · Avg Score: ${c.averageScore != null ? '${c.averageScore}%' : '—'}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textMuted,
                                ),
                              ),
                              if (c.classroom.updatedBy != null &&
                                  c.classroom.updatedAt != null)
                                AuditAttributionPill(
                                  who: c.classroom.updatedBy!,
                                  when: c.classroom.updatedAt!.replaceFirst(
                                    'T',
                                    ' ',
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          SizedBox(
                            width: 210,
                            child: DropdownButtonFormField<String>(
                              key: ValueKey((
                                'cov_teacher_${c.classroom.id}',
                                _homeroomDropdownRev,
                                c.classroom.classTeacherId,
                              )),
                              initialValue:
                                  ecs.teachers.any(
                                    (t) => t.id == c.classroom.classTeacherId,
                                  )
                                  ? c.classroom.classTeacherId
                                  : null,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Class Teacher',
                              ),
                              items: ecs.teachers
                                  .map(
                                    (t) => DropdownMenuItem<String>(
                                      value: t.id,
                                      child: Text(
                                        t.name,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (nextTeacherId) async {
                                if (nextTeacherId == null ||
                                    nextTeacherId ==
                                        c.classroom.classTeacherId) {
                                  return;
                                }
                                final decision =
                                    await confirmHomeroomReassignment(
                                  context: context,
                                  ecs: ref.read(schoolEcsProvider),
                                  targetClassroomId: c.classroom.id,
                                  nextTeacherId: nextTeacherId,
                                );
                                if (!decision.confirmed) {
                                  if (mounted) {
                                    setState(() => _homeroomDropdownRev++);
                                  }
                                  return;
                                }
                                if (!context.mounted) {
                                  return;
                                }
                                await notifier.assignClassTeacher(
                                  classroomId: c.classroom.id,
                                  teacherId: nextTeacherId,
                                  reassignFromOtherClassrooms:
                                      decision.reassignFromOtherClassrooms,
                                );
                                if (!context.mounted) {
                                  return;
                                }
                                final tName =
                                    ecs.teachers
                                        .where((t) => t.id == nextTeacherId)
                                        .firstOrNull
                                        ?.name ??
                                    'Teacher';
                                showActionSnackBar(
                                  context,
                                  kind: ActionFeedbackKind.success,
                                  message:
                                      'Assigned $tName as Class Teacher for ${c.classroom.name}.',
                                );
                              },
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: () => PortalNavigator.go(
                              context,
                              '/classrooms/${c.classroom.id}',
                            ),
                            icon: const Icon(Icons.open_in_new, size: 15),
                            label: const Text('Inspect Class'),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const Divider(height: 22),
                  Text(
                    'Teacher Contributions in this Classroom',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (c.teacherSlices.isEmpty)
                    Text(
                      'No teacher activity logged in this classroom yet.',
                      style: TextStyle(fontSize: 12, color: p.textMuted),
                    )
                  else
                    ...c.teacherSlices.map((slice) {
                      final ratio = slice.totalPlans == 0
                          ? 0.0
                          : slice.taughtPlans / slice.totalPlans;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: ProgressBarChart(
                          title:
                              '${slice.teacher.name}${slice.isClassTeacher ? ' (Class Teacher)' : ''}',
                          value: ratio,
                          label:
                              '${slice.completionPercent}% (${slice.taughtPlans}/${slice.totalPlans} plans · ${slice.lessonsDelivered} lessons · ${slice.assessmentsLogged} assessments)',
                          color: slice.isClassTeacher
                              ? const Color(0xFF2563EB)
                              : const Color(0xFF7C3AED),
                        ),
                      );
                    }),
                ],
              ),
            );
          }),
        ] else if (_segment == 'teachers') ...[
          GranularBarChart(
            title: 'Lessons Delivered vs Assessments Logged by Educator',
            subtitle:
                'Cross-classroom instructional output and assessment volume by educator.',
            primaryLabel: 'Lessons Delivered',
            secondaryLabel: 'Assessments Logged',
            primaryColor: const Color(0xFF7C3AED),
            secondaryColor: const Color(0xFF10B981),
            data: teacherMatrix
                .map(
                  (t) => MetricBarDatum(
                    label: t.teacher.name.split(' ').first,
                    primaryValue: t.totalLessonsDelivered.toDouble(),
                    secondaryValue: t.assessmentsLogged.toDouble(),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 16),
          ...teacherMatrix.map((t) {
            return ScholaCard(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${t.teacher.name} (${t.teacher.subjectSpecialties.join(", ")})',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${t.totalLessonsDelivered} lessons delivered · ${t.taughtPlans}/${t.totalPlans} plans taught · ${t.assessmentsLogged} assessments · ${t.diaryEntriesLogged} diary notes',
                            style: TextStyle(fontSize: 12, color: p.textMuted),
                          ),
                        ],
                      ),
                      if (t.homeroomClassrooms.isNotEmpty)
                        Wrap(
                          spacing: 6,
                          children: t.homeroomClassrooms
                              .map(
                                (hc) => InkWell(
                                  borderRadius: BorderRadius.circular(6),
                                  onTap: () => PortalNavigator.go(
                                    context,
                                    '/classrooms/${hc.id}',
                                  ),
                                  child: ScholaBadge(
                                    label: 'Class Teacher: ${hc.name}',
                                    icon: Icons.school_outlined,
                                    foreground: p.primary,
                                    background: p.primarySoftBg,
                                    borderColor: p.primarySoftBorder,
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                    ],
                  ),
                  const Divider(height: 20),
                  Text(
                    'Coverage Breakdown by Classroom',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...t.byClassroom.map((slice) {
                    final ratio = slice.totalPlans == 0
                        ? 0.0
                        : slice.taughtPlans / slice.totalPlans;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: ProgressBarChart(
                        title:
                            '${slice.classroom.name}${slice.isClassTeacher ? ' (Class Teacher)' : ''}',
                        value: ratio,
                        label:
                            '${slice.completionPercent}% (${slice.taughtPlans}/${slice.totalPlans} plans · ${slice.lessonsDelivered} lessons)',
                        color: const Color(0xFF0284C7),
                      ),
                    );
                  }),
                  if (t.lessons.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Lesson Attribution Log',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 6),
                    ...t.lessons.map((lp) {
                      final cls = ecs.classrooms
                          .where((c) => c.id == lp.classroomId)
                          .firstOrNull;
                      final when =
                          lp.taughtAt ?? lp.updatedAt ?? lp.scheduledDate;
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${lp.title} · ${cls?.name ?? lp.classroomId} (${lp.status.label}, ${lp.lessonsDelivered}p)',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                            AuditAttributionPill(
                              who: t.teacher.name,
                              when: when.replaceFirst('T', ' '),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ],
              ),
            );
          }),
        ] else if (_segment == 'substrands') ...[
          Builder(
            builder: (ctx) {
              final q = _substrandQuery.trim().toLowerCase();
              final filteredSubstrands = substrandReports.where((r) {
                if (q.isEmpty) return true;
                return r.substrand.code.toLowerCase().contains(q) ||
                    r.substrand.title.toLowerCase().contains(q) ||
                    r.gradeLevel.toLowerCase().contains(q) ||
                    (r.classroom?.name.toLowerCase().contains(q) ?? false) ||
                    (r.classroom?.gradeLevel.toLowerCase().contains(q) ??
                        false);
              }).toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  GranularBarChart(
                    title: 'Delivered vs Target Lessons by Substrand',
                    subtitle:
                        'Pacing comparison across canonical scheme substrands.',
                    primaryLabel: 'Delivered Lessons',
                    secondaryLabel: 'Target Lessons',
                    primaryColor: const Color(0xFF10B981),
                    secondaryColor: const Color(0xFFCBD5E1),
                    data: filteredSubstrands
                        .map(
                          (r) => MetricBarDatum(
                            label: r.substrand.code,
                            primaryValue: r.deliveredLessons.toDouble(),
                            secondaryValue: r.targetLessons.toDouble(),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 16),
                  ScholaCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          runSpacing: 10,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Substrand Coverage Breakdown',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                                Text(
                                  '${filteredSubstrands.length} of ${substrandReports.length} substrands shown',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: p.textMuted,
                                  ),
                                ),
                              ],
                            ),
                            SizedBox(
                              width: 240,
                              child: TextField(
                                decoration: const InputDecoration(
                                  prefixIcon: Icon(Icons.search, size: 18),
                                  hintText: 'Filter by substrand or class...',
                                ),
                                onChanged: (val) =>
                                    setState(() => _substrandQuery = val),
                              ),
                            ),
                          ],
                        ),
                        const Divider(height: 20),
                        if (filteredSubstrands.isEmpty)
                          const ScholaEmptyState(
                            icon: Icons.account_tree_outlined,
                            title: 'No matching substrands',
                            message:
                                'No curriculum substrands match your current search query.',
                          )
                        else
                          ...filteredSubstrands.map(
                            (r) => Padding(
                              padding: const EdgeInsets.only(bottom: 14),
                              child: ProgressBarChart(
                                title:
                                    '${r.gradeLevel.isNotEmpty ? r.gradeLevel : (r.classroom?.name ?? 'Grade')} · ${r.substrand.code}: ${r.substrand.title}',
                                value: (r.coveragePercent / 100).clamp(
                                  0.0,
                                  1.0,
                                ),
                                label:
                                    '${r.coveragePercent}% (${r.deliveredLessons}/${r.targetLessons} lessons)',
                                color: r.coveragePercent >= 100
                                    ? const Color(0xFF10B981)
                                    : (r.coveragePercent > 0
                                          ? const Color(0xFF2563EB)
                                          : const Color(0xFF94A3B8)),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ] else if (_segment == 'charts') ...[
          _buildSchoolWideCharts(ecs),
        ] else ...[
          _buildAuditTrailSection(context, p, ecs, notifier),
        ],
            ],
          ),
        ),
            ],
          ),
        ),
      ],
    );
  }

  String _coverageSegmentLoadingMessage(String segment) {
    switch (segment) {
      case 'teachers':
        return 'Loading teacher workload attribution...';
      case 'substrands':
        return 'Loading substrand curriculum pacing...';
      case 'charts':
        return 'Loading school-wide performance trends...';
      case 'audit':
        return 'Loading chronological audit trail...';
      default:
        return 'Loading classrooms & homeroom mapping...';
    }
  }

  Widget _buildSchoolWideCharts(SchoolEcsState ecs) {
    final assessments = ecs.activeYearAssessments;
    var exceeding = 0;
    var meeting = 0;
    var approaching = 0;
    var developing = 0;
    for (final a in assessments) {
      switch (a.mastery.label) {
        case 'Exceeding':
          exceeding++;
          break;
        case 'Meeting':
          meeting++;
          break;
        case 'Approaching':
          approaching++;
          break;
        case 'Developing':
          developing++;
          break;
      }
    }

    final candles = SyllabusCoverageSystem.buildScoreCandlesticks(
      ecs,
      assessments,
    );
    final sortedAssessments = [...assessments]
      ..sort((a, b) => a.date.compareTo(b.date));
    final trendPoints = sortedAssessments
        .map(
          (a) => TrendPoint(
            label: a.date.length >= 10 ? a.date.substring(5) : a.date,
            value: a.scorePercent.toDouble(),
          ),
        )
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        LayoutBuilder(
          builder: (ctx, constraints) {
            final isWide = constraints.maxWidth >= 820;
            final pie = MasteryBreakdownChart(
              title:
                  'Assessment Mastery Distribution (${ecs.activeAcademicYear})',
              exceedingCount: exceeding,
              meetingCount: meeting,
              approachingCount: approaching,
              developingCount: developing,
            );
            final candle = ScoreCandlestickChart(
              title:
                  'Subject Score Range & Progression (${ecs.activeAcademicYear})',
              subtitle:
                  'Earliest to latest score progression and min-max range per subject.',
              candles: candles,
            );
            if (isWide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: pie),
                  const SizedBox(width: 16),
                  Expanded(child: candle),
                ],
              );
            }
            return Column(children: [pie, const SizedBox(height: 16), candle]);
          },
        ),
        const SizedBox(height: 16),
        MetricTrendLineChart(
          title: 'Score Trajectory (${ecs.activeAcademicYear})',
          subtitle:
              'Chronological assessment scores across all learners and subjects for ${ecs.activeAcademicYear}.',
          points: trendPoints,
          lineColor: const Color(0xFF4F46E5),
        ),
      ],
    );
  }

  String? _effectiveAuditGrade(AuditLogEntry entry, SchoolEcsState ecs) {
    if (entry.gradeLevel != null && entry.gradeLevel!.trim().isNotEmpty) {
      return normalizeGradeLevel(entry.gradeLevel!);
    }
    if (entry.classroomId != null && entry.classroomId!.trim().isNotEmpty) {
      final cls = ecs.classrooms
          .where((c) => c.id == entry.classroomId!.trim())
          .firstOrNull;
      if (cls != null && cls.gradeLevel.trim().isNotEmpty) {
        return normalizeGradeLevel(cls.gradeLevel);
      }
    }
    return null;
  }

  Widget _buildAuditTrailSection(
    BuildContext context,
    ScholaPalette p,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
  ) {
    final logs = ecs.activeYearAuditLogs;
    final years = ecs.academicYears.isNotEmpty
        ? ecs.academicYears
        : defaultAcademicYears;
    final gradeClassrooms = ecs.classrooms.where((c) {
      if (_auditGradeFilter == 'all') return true;
      return normalizeGradeLevel(c.gradeLevel) == _auditGradeFilter;
    }).toList();
    final effectiveClassFilter =
        gradeClassrooms.any((c) => c.id == _auditClassroomFilter)
        ? _auditClassroomFilter
        : 'all';

    final filtered = logs.where((entry) {
      final matchesCategory =
          _auditCategoryFilter == null ||
          entry.resolvedCategory == _auditCategoryFilter;
      final matchesRole =
          _auditRoleFilter == 'all' || entry.actorRole == _auditRoleFilter;
      final entryGrade = _effectiveAuditGrade(entry, ecs);
      final matchesGrade =
          _auditGradeFilter == 'all' || entryGrade == _auditGradeFilter;
      final matchesClassroom =
          effectiveClassFilter == 'all' ||
          entry.classroomId == effectiveClassFilter;
      final q = _auditQuery.trim().toLowerCase();
      final matchesQuery =
          q.isEmpty ||
          entry.actorName.toLowerCase().contains(q) ||
          entry.targetLabel.toLowerCase().contains(q) ||
          entry.detail.toLowerCase().contains(q) ||
          entry.entityType.toLowerCase().contains(q) ||
          entry.resolvedCategory.label.toLowerCase().contains(q) ||
          (entryGrade?.toLowerCase().contains(q) ?? false);
      return matchesCategory &&
          matchesRole &&
          matchesGrade &&
          matchesClassroom &&
          matchesQuery;
    }).toList();

    return ScholaCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Chronological Audit Trail · audits/${ecs.activeAcademicYear}/${_auditCategoryFilter?.collectionName ?? '{category}'}',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  Text(
                    'Partitioned by academic year and workflow category (${filtered.length} of ${logs.length} shown).',
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: _isMigrating
                        ? null
                        : () async {
                            setState(() => _isMigrating = true);
                            final res = await notifier
                                .consolidateLegacyCollections();
                            if (!mounted) return;
                            setState(() => _isMigrating = false);
                            if (!context.mounted) return;
                            final totalMoved =
                                res.consolidatedCount + res.schemesMerged;
                            showActionSnackBar(
                              context,
                              kind: totalMoved > 0
                                  ? ActionFeedbackKind.success
                                  : ActionFeedbackKind.info,
                              message: totalMoved > 0
                                  ? 'Consolidated ${res.consolidatedCount} legacy records and ${res.schemesMerged} scheme strands.'
                                  : 'Collections and categorized audits are already consolidated.',
                            );
                          },
                    icon: Icon(
                      _isMigrating ? Icons.sync : Icons.sync_alt_outlined,
                      size: 16,
                    ),
                    label: Text(
                      _isMigrating
                          ? 'Consolidating...'
                          : 'Consolidate Legacy Data',
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () =>
                        _showAuditEntryDialog(context, ecs, notifier, null),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add Audit Note'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 170,
                child: DropdownButtonFormField<String>(
                  key: ValueKey(('audit_yr', ecs.activeAcademicYear)),
                  initialValue:
                      years.any((y) => y.year == ecs.activeAcademicYear)
                      ? ecs.activeAcademicYear
                      : null,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Academic Year'),
                  items: years
                      .map(
                        (y) => DropdownMenuItem<String>(
                          value: y.year,
                          child: Text('${y.year} (${y.status.label})'),
                        ),
                      )
                      .toList(),
                  onChanged: (nextYear) async {
                    if (nextYear != null) {
                      await notifier.setActiveAcademicYear(nextYear);
                    }
                  },
                ),
              ),
              SizedBox(
                width: 170,
                child: DropdownButtonFormField<String>(
                  key: ValueKey(('audit_grade', _auditGradeFilter)),
                  initialValue: _auditGradeFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Grade Segment'),
                  items: [
                    const DropdownMenuItem<String>(
                      value: 'all',
                      child: Text('All Grades'),
                    ),
                    ...staticGradeLevels.map(
                      (g) => DropdownMenuItem<String>(
                        value: g.label,
                        child: Text(g.label),
                      ),
                    ),
                  ],
                  onChanged: (nextGrade) {
                    if (nextGrade != null) {
                      setState(() {
                        _auditGradeFilter = nextGrade;
                        _auditClassroomFilter = 'all';
                      });
                    }
                  },
                ),
              ),
              SizedBox(
                width: 210,
                child: DropdownButtonFormField<String>(
                  key: ValueKey((
                    'audit_cls',
                    effectiveClassFilter,
                    _auditGradeFilter,
                  )),
                  initialValue: effectiveClassFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Classroom Stream',
                  ),
                  items: [
                    const DropdownMenuItem<String>(
                      value: 'all',
                      child: Text('All Streams'),
                    ),
                    ...gradeClassrooms.map(
                      (c) => DropdownMenuItem<String>(
                        value: c.id,
                        child: Text(c.name, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  onChanged: (nextClass) {
                    if (nextClass != null) {
                      setState(() => _auditClassroomFilter = nextClass);
                    }
                  },
                ),
              ),
              SizedBox(
                width: 210,
                child: DropdownButtonFormField<AuditCategory?>(
                  key: ValueKey(('audit_cat', _auditCategoryFilter)),
                  initialValue: _auditCategoryFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Audit Workflow',
                  ),
                  items: [
                    const DropdownMenuItem<AuditCategory?>(
                      value: null,
                      child: Text('All Audit Workflows'),
                    ),
                    ...AuditCategory.values.map(
                      (cat) => DropdownMenuItem<AuditCategory?>(
                        value: cat,
                        child: Text(cat.label, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  onChanged: (nextCat) {
                    setState(() => _auditCategoryFilter = nextCat);
                  },
                ),
              ),
              SizedBox(
                width: 240,
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search, size: 18),
                    hintText: 'Filter by person, class, entity...',
                  ),
                  onChanged: (val) => setState(() => _auditQuery = val),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ScholaSegmentedSwitch<String>(
            compact: true,
            selected: _auditRoleFilter,
            onChanged: (v) => setState(() => _auditRoleFilter = v),
            options: const [
              ScholaSegmentOption(value: 'all', label: 'All Actors'),
              ScholaSegmentOption(value: 'admin', label: 'ADMIN'),
              ScholaSegmentOption(value: 'teacher', label: 'TEACHER'),
              ScholaSegmentOption(value: 'parent', label: 'PARENT'),
            ],
          ),
          const Divider(height: 22),
          if (filtered.isEmpty)
            ScholaEmptyState(
              icon: Icons.history_outlined,
              title: 'No matching audit records in ${ecs.activeAcademicYear}',
              message:
                  'No recorded staff or guardian events match the active year, workflow, grade, role, and search filters.',
              action:
                  (_auditCategoryFilter != null ||
                      _auditRoleFilter != 'all' ||
                      _auditGradeFilter != 'all' ||
                      effectiveClassFilter != 'all' ||
                      _auditQuery.trim().isNotEmpty)
                  ? OutlinedButton(
                      onPressed: () => setState(() {
                        _auditCategoryFilter = null;
                        _auditRoleFilter = 'all';
                        _auditGradeFilter = 'all';
                        _auditClassroomFilter = 'all';
                        _auditQuery = '';
                      }),
                      child: const Text('Reset Filters'),
                    )
                  : null,
            )
          else
            ...filtered.map((log) {
              final entryGrade = _effectiveAuditGrade(log, ecs);
              final clsName = log.classroomId != null
                  ? ecs.classrooms
                        .where((c) => c.id == log.classroomId)
                        .firstOrNull
                        ?.name
                  : null;
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: p.surfaceSubtle,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.border),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ScholaBadge(
                      label: log.actorRole.toUpperCase(),
                      background: log.actorRole == 'admin'
                          ? p.indigoSoftBg
                          : (log.actorRole == 'teacher'
                                ? p.successSoftBg
                                : p.warningSoftBg),
                      foreground: log.actorRole == 'admin'
                          ? p.indigo
                          : (log.actorRole == 'teacher'
                                ? p.success
                                : p.warning),
                      borderColor: log.actorRole == 'admin'
                          ? p.indigoSoftBorder
                          : (log.actorRole == 'teacher'
                                ? p.successBorder
                                : p.warningBorder),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                '${log.actorName} ${log.action} ${log.entityType.replaceAll('_', ' ')} · ${log.targetLabel}',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                              ScholaBadge(
                                label: log.resolvedCategory.label,
                                background: p.indigoSoftBg,
                                foreground: p.indigo,
                                borderColor: p.indigoSoftBorder,
                              ),
                              ScholaBadge(
                                label: log.effectiveAcademicYear,
                                background: p.primarySoftBg,
                                foreground: p.primary,
                                borderColor: p.primarySoftBorder,
                              ),
                              if (entryGrade != null)
                                ScholaBadge(
                                  label: clsName ?? entryGrade,
                                  background: p.surfaceMuted,
                                  foreground: p.textSecondary,
                                  borderColor: p.border,
                                ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            log.detail,
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textSecondary,
                            ),
                          ),
                          if (log.updatedBy != null &&
                              log.updatedAt != null &&
                              log.updatedAt != log.timestamp)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                'Edited by ${log.updatedBy} on ${log.updatedAt!.replaceFirst('T', ' ')}',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: p.textMuted,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          log.timestamp.replaceFirst('T', ' '),
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: p.textMuted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Edit Audit Record',
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                Icons.edit_outlined,
                                size: 17,
                                color: p.textSecondary,
                              ),
                              onPressed: () => _showAuditEntryDialog(
                                context,
                                ecs,
                                notifier,
                                log,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Delete Audit Record',
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                Icons.delete_outline,
                                size: 17,
                                color: p.danger,
                              ),
                              onPressed: () => _confirmDeleteAuditEntry(
                                context,
                                notifier,
                                log,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  void _showAuditEntryDialog(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
    AuditLogEntry? existing,
  ) {
    final years = ecs.academicYears.isNotEmpty
        ? ecs.academicYears
        : defaultAcademicYears;
    var selectedYear =
        existing?.effectiveAcademicYear ?? ecs.activeAcademicYear;
    if (!years.any((y) => y.year == selectedYear)) {
      selectedYear = years.first.year;
    }
    var selectedCategory =
        existing?.resolvedCategory ??
        _auditCategoryFilter ??
        AuditCategory.adminAudits;
    String? selectedGrade = existing != null
        ? _effectiveAuditGrade(existing, ecs)
        : (_auditGradeFilter != 'all' ? _auditGradeFilter : null);
    String? selectedClassroomId =
        existing?.classroomId ??
        (_auditClassroomFilter != 'all' ? _auditClassroomFilter : null);
    final labelCtrl = TextEditingController(text: existing?.targetLabel ?? '');
    final detailCtrl = TextEditingController(text: existing?.detail ?? '');
    String? error;
    var isSaving = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final dp = modalCtx.schola;
          final availableClassrooms = ecs.classrooms.where((c) {
            if (selectedGrade == null) return true;
            return normalizeGradeLevel(c.gradeLevel) == selectedGrade;
          }).toList();
          if (selectedClassroomId != null &&
              !availableClassrooms.any((c) => c.id == selectedClassroomId)) {
            selectedClassroomId = null;
          }
          return AlertDialog(
            title: Text(
              existing == null
                  ? 'Add Chronological Audit Note'
                  : 'Edit Audit Record (${existing.effectiveAcademicYear})',
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      key: ValueKey(('dlg_aud_yr', selectedYear)),
                      initialValue: selectedYear,
                      decoration: const InputDecoration(
                        labelText: 'Academic Year Collection *',
                      ),
                      items: years
                          .map(
                            (y) => DropdownMenuItem<String>(
                              value: y.year,
                              child: Text('${y.year} (${y.status.label})'),
                            ),
                          )
                          .toList(),
                      onChanged: isSaving
                          ? null
                          : (val) {
                              if (val != null) {
                                setModalState(() => selectedYear = val);
                              }
                            },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<AuditCategory>(
                      key: ValueKey(('dlg_aud_cat', selectedCategory)),
                      initialValue: selectedCategory,
                      decoration: const InputDecoration(
                        labelText: 'Audit Workflow Category *',
                      ),
                      items: AuditCategory.values
                          .map(
                            (cat) => DropdownMenuItem<AuditCategory>(
                              value: cat,
                              child: Text(cat.label),
                            ),
                          )
                          .toList(),
                      onChanged: isSaving
                          ? null
                          : (val) {
                              if (val != null) {
                                setModalState(() => selectedCategory = val);
                              }
                            },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String?>(
                      key: ValueKey(('dlg_aud_grade', selectedGrade)),
                      initialValue: selectedGrade,
                      decoration: const InputDecoration(
                        labelText: 'Grade Segment (Optional)',
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('School-Wide / Unsegmented'),
                        ),
                        ...staticGradeLevels.map(
                          (g) => DropdownMenuItem<String?>(
                            value: g.label,
                            child: Text(g.label),
                          ),
                        ),
                      ],
                      onChanged: isSaving
                          ? null
                          : (val) => setModalState(() {
                              selectedGrade = val;
                              selectedClassroomId = null;
                            }),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String?>(
                      key: ValueKey((
                        'dlg_aud_cls',
                        selectedClassroomId,
                        selectedGrade,
                      )),
                      initialValue: selectedClassroomId,
                      decoration: const InputDecoration(
                        labelText: 'Classroom Stream (Optional)',
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('All Streams in Segment'),
                        ),
                        ...availableClassrooms.map(
                          (c) => DropdownMenuItem<String?>(
                            value: c.id,
                            child: Text(c.name),
                          ),
                        ),
                      ],
                      onChanged: isSaving
                          ? null
                          : (val) => setModalState(() {
                              selectedClassroomId = val;
                              if (val != null) {
                                final cls = ecs.classrooms
                                    .where((c) => c.id == val)
                                    .firstOrNull;
                                if (cls != null) {
                                  selectedGrade = normalizeGradeLevel(
                                    cls.gradeLevel,
                                  );
                                }
                              }
                            }),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: labelCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Target Subject / Class / Summary Title *',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: detailCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Audit Detail / Observation *',
                      ),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: dp.dangerSoftBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: dp.dangerBorder),
                        ),
                        child: Text(
                          error!,
                          style: TextStyle(
                            color: dp.danger,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: isSaving
                    ? null
                    : () async {
                        final label = labelCtrl.text.trim();
                        final detail = detailCtrl.text.trim();
                        if (label.isEmpty || detail.isEmpty) {
                          setModalState(() {
                            error = 'Enter both a target title and detail.';
                          });
                          return;
                        }
                        setModalState(() {
                          isSaving = true;
                          error = null;
                        });
                        if (existing == null) {
                          await notifier.addManualAuditEntry(
                            targetLabel: label,
                            detail: detail,
                            category: selectedCategory,
                            academicYear: selectedYear,
                            gradeLevel: selectedGrade,
                            classroomId: selectedClassroomId,
                          );
                        } else {
                          await notifier.updateAuditEntry(
                            existing.copyWith(
                              targetLabel: label,
                              detail: detail,
                              auditCategory: selectedCategory.collectionName,
                              academicYear: selectedYear,
                              gradeLevel: selectedGrade,
                              clearGradeLevel: selectedGrade == null,
                              classroomId: selectedClassroomId,
                              clearClassroomId: selectedClassroomId == null,
                            ),
                          );
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.success,
                            message: existing == null
                                ? 'Audit note saved under audits/$selectedYear/${selectedCategory.collectionName}.'
                                : 'Audit record updated in audits/$selectedYear/${selectedCategory.collectionName}.',
                          );
                        }
                      },
                child: Text(isSaving ? 'Saving...' : 'Save Record'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _confirmDeleteAuditEntry(
    BuildContext context,
    SchoolEcsNotifier notifier,
    AuditLogEntry log,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Audit Record'),
        content: Text(
          'Remove audit record "${log.targetLabel}" from audits/${log.effectiveAcademicYear}/${log.resolvedCategory.collectionName}? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    try {
      await notifier.deleteAuditEntry(
        log.id,
        academicYear: log.effectiveAcademicYear,
        category: log.resolvedCategory,
      );
      if (!context.mounted) return;
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.info,
        message:
            'Removed audit record from audits/${log.effectiveAcademicYear}/${log.resolvedCategory.collectionName}.',
      );
    } catch (e) {
      if (!context.mounted) return;
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.error,
        message: e.toString(),
      );
    }
  }
}
