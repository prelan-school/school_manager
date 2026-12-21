import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schola_ecs/features/lesson_plans/domain/lesson_plan.dart';
import '../../../app/app_theme.dart';
import '../../../app/router.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/analytics_charts.dart';
import '../../../core/widgets/collision_confirm_dialogs.dart';
import '../../../core/widgets/lottie_loading_widgets.dart';
import '../../learners/domain/learner.dart';
import '../../learners/domain/learner_longitudinal_system.dart';

class ClassroomAnalyticsPage extends ConsumerStatefulWidget {
  const ClassroomAnalyticsPage({super.key, this.initialClassroomId});

  final String? initialClassroomId;

  @override
  ConsumerState<ClassroomAnalyticsPage> createState() =>
      _ClassroomAnalyticsPageState();
}

class _ClassroomAnalyticsPageState
    extends ConsumerState<ClassroomAnalyticsPage> {
  String? _selectedId;
  int _homeroomDropdownRev = 0;
  bool _initialLoading = true;
  bool _pageDataLoading = false;

  @override
  void initState() {
    super.initState();
    _selectedId = widget.initialClassroomId;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadClassroomData(_selectedId);
    });
  }

  @override
  void didUpdateWidget(covariant ClassroomAnalyticsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialClassroomId != oldWidget.initialClassroomId &&
        widget.initialClassroomId != null) {
      _selectedId = widget.initialClassroomId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadClassroomData(_selectedId);
      });
    }
  }

  Future<void> _loadClassroomData(
    String? classroomId, {
    bool forceRefresh = false,
  }) async {
    if (!_initialLoading && mounted) {
      setState(() => _pageDataLoading = true);
    }
    try {
      final notifier = ref.read(schoolEcsProvider.notifier);
      final ecs = ref.read(schoolEcsProvider);
      final effectiveId = classroomId ?? ecs.classrooms.firstOrNull?.id;
      await Future.wait([
        notifier.ensureLearnersLoaded(
          classroomId: effectiveId,
          forceRefresh: forceRefresh,
        ),
        notifier.ensureSchemesLoaded(
          classroomId: effectiveId,
          forceRefresh: forceRefresh,
        ),
        notifier.ensureLessonPlansLoaded(
          classroomId: effectiveId,
          forceRefresh: forceRefresh,
        ),
        notifier.ensureAssessmentsLoaded(
          classroomId: effectiveId,
          forceRefresh: forceRefresh,
        ),
        notifier.ensureAttendanceLoaded(
          classroomId: effectiveId,
          forceRefresh: forceRefresh,
        ),
        notifier.ensureDiaryLoaded(
          classroomId: effectiveId,
          forceRefresh: forceRefresh,
        ),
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
    final matrix = ref.watch(classroomMatrixProvider);
    final showPageOverlay =
        _initialLoading || _pageDataLoading || ecs.hasAnyLoadingScope;

    if (matrix.isEmpty) {
      return ScholaPageContainer(
        children: [
          ScholaLoadingOverlay(
            isLoading: showPageOverlay,
            message: 'Loading classroom analytics...',
            subtitle: 'Syncing stream performance and attendance...',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const ScholaSectionHeader(
                  title: 'Classroom Analytics',
                  subtitle:
                      'Instructional delivery, mastery spread, and learner outcomes by classroom.',
                ),
                const SizedBox(height: 16),
                ScholaEmptyState(
                  icon: Icons.class_outlined,
                  title: 'No classrooms configured',
                  message:
                      'Add classrooms in School Setup before viewing stream analytics.',
                  action: FilledButton.icon(
                    onPressed: () => PortalNavigator.go(context, '/setup'),
                    icon: const Icon(Icons.settings_outlined, size: 16),
                    label: const Text('Open School Setup'),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final activeId = matrix.any((m) => m.classroom.id == _selectedId)
        ? _selectedId!
        : matrix.first.classroom.id;
    final selected = matrix.firstWhere((m) => m.classroom.id == activeId);
    final classAuditLogs = ecs.activeYearAuditLogs
        .where((a) => a.classroomId == selected.classroom.id)
        .toList();
    final classReports = ref
        .watch(substrandCoverageProvider)
        .where(
          (r) =>
              r.strand != null &&
              r.strand!.appliesToClassroom(
                selected.classroom,
                allClassrooms: ecs.classrooms,
              ),
        )
        .toList();

    return ScholaPageContainer(
      children: [
        ScholaLoadingOverlay(
          isLoading: showPageOverlay,
          message: 'Loading classroom analytics...',
          subtitle: 'Syncing stream mastery, delivery, and activity logs...',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScholaSectionHeader(
          title: 'Classrooms & Homeroom Mapping',
          subtitle:
              '${selected.classroom.name} (${selected.classroom.gradeLevel}) · Room ${selected.classroom.roomCode} · Class Teacher: ${selected.classTeacher?.name ?? 'Unassigned'}',
          actions: [
            OutlinedButton.icon(
              onPressed: () => PortalNavigator.go(context, '/timetable'),
              icon: const Icon(Icons.schedule_outlined, size: 16),
              label: const Text('Timetable'),
            ),
            OutlinedButton.icon(
              onPressed: () => PortalNavigator.go(context, '/register'),
              icon: const Icon(Icons.fact_check_outlined, size: 16),
              label: const Text('Class Register'),
            ),
            OutlinedButton.icon(
              onPressed: () => PortalNavigator.go(context, '/schemes'),
              icon: const Icon(Icons.account_tree_outlined, size: 16),
              label: const Text('Schemes'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ScholaCard(
          padding: const EdgeInsets.all(14),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 240,
                    child: ScholaLottieDropdownField(
                      isLoading: ecs.hasAnyLoadingScope && matrix.isEmpty,
                      labelText: 'Active Classroom Stream',
                      loadingMessage: 'Loading classrooms...',
                      child: DropdownButtonFormField<String>(
                        key: ValueKey(('dd_2', activeId)),
                        initialValue: activeId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Active Classroom Stream',
                        ),
                        items: matrix
                            .map(
                              (m) => DropdownMenuItem<String>(
                                value: m.classroom.id,
                                child: Text(
                                  m.classroom.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setState(() {
                              _selectedId = v;
                            });
                            _loadClassroomData(v);
                          }
                        },
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 240,
                    child: ScholaLottieDropdownField(
                      isLoading: ecs.hasAnyLoadingScope && ecs.teachers.isEmpty,
                      labelText: 'Assigned Homeroom Teacher',
                      loadingMessage: 'Loading teachers...',
                      child: DropdownButtonFormField<String>(
                        key: ValueKey((
                          'dd_3',
                          _homeroomDropdownRev,
                          ecs.teachers.any(
                                (t) => t.id == selected.classroom.classTeacherId,
                              )
                              ? selected.classroom.classTeacherId
                              : null,
                        )),
                        initialValue:
                            ecs.teachers.any(
                              (t) => t.id == selected.classroom.classTeacherId,
                            )
                            ? selected.classroom.classTeacherId
                            : null,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Assigned Homeroom Teacher',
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
                      onChanged: (tid) async {
                        if (tid == null ||
                            tid == selected.classroom.classTeacherId) {
                          return;
                        }
                        final decision = await confirmHomeroomReassignment(
                          context: context,
                          ecs: ref.read(schoolEcsProvider),
                          targetClassroomId: selected.classroom.id,
                          nextTeacherId: tid,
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
                          classroomId: selected.classroom.id,
                          teacherId: tid,
                          reassignFromOtherClassrooms:
                              decision.reassignFromOtherClassrooms,
                        );
                        if (!context.mounted) {
                          return;
                        }
                        final tName =
                            ecs.teachers
                                .where((t) => t.id == tid)
                                .firstOrNull
                                ?.name ??
                            'Teacher';
                        showActionSnackBar(
                          context,
                          kind: ActionFeedbackKind.success,
                          message:
                              'Assigned $tName as Class Teacher for ${selected.classroom.name}.',
                        );
                      },
                    ),
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ScholaBadge(
                    label: 'Room ${selected.classroom.roomCode}',
                    foreground: p.primary,
                    background: p.primarySoftBg,
                    borderColor: p.primarySoftBorder,
                  ),
                  ScholaBadge(
                    label: '${selected.teacherSlices.length} Teaching Staff',
                    foreground: p.textSecondary,
                    background: p.surfaceMuted,
                    borderColor: p.border,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (ctx, constraints) {
            final cards = [
              ScholaKpiCard(
                label: 'Enrolled Learners',
                value: '${selected.learners.length}',
                subtitle: selected.classroom.gradeLevel,
                icon: Icons.groups_outlined,
                accentColor: p.primary,
                softBgColor: p.primarySoftBg,
              ),
              ScholaKpiCard(
                label: 'Avg Class Score',
                value: selected.averageScore != null
                    ? '${selected.averageScore}%'
                    : '—',
                subtitle: 'Formative & summative avg',
                icon: Icons.analytics_outlined,
                accentColor: p.indigo,
                softBgColor: p.indigoSoftBg,
              ),
              ScholaKpiCard(
                label: 'Attendance Rate',
                value: selected.attendanceRate != null
                    ? '${selected.attendanceRate}%'
                    : '—',
                subtitle: 'Class roll-call rate',
                icon: Icons.fact_check_outlined,
                accentColor: p.success,
                softBgColor: p.successSoftBg,
              ),
              ScholaKpiCard(
                label: 'Lessons Delivered',
                value: '${selected.totalLessonsDelivered}',
                subtitle:
                    '${selected.taughtPlans}/${selected.totalPlans} plans taught',
                icon: Icons.menu_book_outlined,
                accentColor: p.warning,
                softBgColor: p.warningSoftBg,
              ),
            ];
            if (constraints.maxWidth >= 760) {
              return Row(
                children: [
                  for (var i = 0; i < cards.length; i++) ...[
                    Expanded(child: cards[i]),
                    if (i < cards.length - 1) const SizedBox(width: 12),
                  ],
                ],
              );
            }
            return Column(
              children: [
                Row(
                  children: [
                    Expanded(child: cards[0]),
                    const SizedBox(width: 12),
                    Expanded(child: cards[1]),
                  ],
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(child: cards[2]),
                    const SizedBox(width: 12),
                    Expanded(child: cards[3]),
                  ],
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (ctx, constraints) {
            final isWide = constraints.maxWidth >= 820;
            final teacherBars = GranularBarChart(
              title:
                  'Teacher Instructional Load in ${selected.classroom.gradeLevel}',
              subtitle:
                  'Lessons delivered vs assessments logged by each teacher.',
              primaryLabel: 'Lessons Delivered',
              secondaryLabel: 'Assessments Logged',
              primaryColor: p.primary,
              secondaryColor: p.success,
              data: selected.teacherSlices
                  .map(
                    (s) => MetricBarDatum(
                      label: s.teacher.name.split(' ').first,
                      primaryValue: s.lessonsDelivered.toDouble(),
                      secondaryValue: s.assessmentsLogged.toDouble(),
                    ),
                  )
                  .toList(),
            );
            final masteryPie = MasteryBreakdownChart(
              title: '${selected.classroom.gradeLevel} Mastery Breakdown',
              exceedingCount: selected.masteryExceeding,
              meetingCount: selected.masteryMeeting,
              approachingCount: selected.masteryApproaching,
              developingCount: selected.masteryDeveloping,
            );
            if (isWide) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: teacherBars),
                  const SizedBox(width: 16),
                  Expanded(child: masteryPie),
                ],
              );
            }
            return Column(
              children: [teacherBars, const SizedBox(height: 16), masteryPie],
            );
          },
        ),
        const SizedBox(height: 16),
        ScoreCandlestickChart(
          title: '${selected.classroom.name} Subject Score Spread',
          subtitle:
              'Min–Max score range and earliest-to-latest progression per subject.',
          candles: selected.subjectCandles,
        ),
        const SizedBox(height: 16),
        ScholaCollapsibleSection(
          key: ValueKey(('cls_schemes', selected.classroom.id)),
          icon: Icons.account_tree_outlined,
          title: 'Connected Schemes of Work',
          subtitle:
              'Substrand pacing linked directly to ${selected.classroom.name}.',
          badgeText: '${classReports.length} substrands',
          initiallyExpanded: true,
          trailing: TextButton.icon(
            onPressed: () => PortalNavigator.go(context, '/schemes'),
            icon: const Icon(Icons.open_in_new, size: 15),
            label: const Text('Manage'),
          ),
          child: classReports.isEmpty
              ? ScholaEmptyState(
                  icon: Icons.library_books_outlined,
                  title: 'No schemes linked yet',
                  message:
                      'Register curriculum strands for ${selected.classroom.name} in Schemes of Work.',
                  action: OutlinedButton.icon(
                    onPressed: () => PortalNavigator.go(context, '/schemes'),
                    icon: const Icon(Icons.add, size: 15),
                    label: const Text('Open Schemes'),
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: classReports
                      .map(
                        (r) {
                          final streamDelivered = selected.lessons
                              .where(
                                (lp) =>
                                    lp.substrandId == r.substrand.id &&
                                    lp.status != LessonStatus.planned,
                              )
                              .fold<int>(
                                0,
                                (sum, lp) => sum + lp.lessonsDelivered,
                              );
                          final streamTarget = r.substrand.targetLessons;
                          final streamPct = streamTarget <= 0
                              ? 0
                              : ((streamDelivered / streamTarget) * 100)
                                  .round()
                                  .clamp(0, 100);
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: ProgressBarChart(
                              title:
                                  '${r.strand?.code ?? ''} · ${r.substrand.code}: ${r.substrand.title}',
                              value: (streamPct / 100).clamp(0.0, 1.0),
                              label:
                                  '$streamPct% ($streamDelivered/$streamTarget lessons)',
                              color: streamPct >= 100 ? p.success : p.primary,
                            ),
                          );
                        },
                      )
                      .toList(),
                ),
        ),
        const SizedBox(height: 16),
        ScholaCollapsibleSection(
          key: ValueKey(('cls_learners', selected.classroom.id)),
          icon: Icons.groups_outlined,
          title: 'Enrolled Learners in ${selected.classroom.name}',
          subtitle: 'Individual learner scores and attendance summaries.',
          badgeText: '${selected.learners.length} learners',
          initiallyExpanded: true,
          child: selected.learners.isEmpty
              ? ScholaEmptyState(
                  icon: Icons.person_add_outlined,
                  title: 'No learners enrolled',
                  message:
                      'Enroll learners into ${selected.classroom.name} from School Setup.',
                  action: OutlinedButton.icon(
                    onPressed: () => PortalNavigator.go(context, '/setup'),
                    icon: const Icon(Icons.settings_outlined, size: 15),
                    label: const Text('Open Setup'),
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: selected.learners.map((learner) {
                    final report = LearnerLongitudinalSystem.buildReport(
                      ecs,
                      learner.id,
                      PortalRole.admin,
                      const LearnerTimeframe(
                        preset: TimeframePreset.sinceRegistration,
                      ),
                    );
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: ScholaCard(
                        padding: const EdgeInsets.all(14),
                        radius: 10,
                        color: p.surfaceSubtle,
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      learner.name,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    ScholaBadge(
                                      label: learner.admissionNo,
                                      foreground: p.textSecondary,
                                      background: p.surfaceMuted,
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  'Guardian: ${learner.parentName} · Avg: ${report?.averageScore != null ? '${report!.averageScore}%' : '—'} · Attendance: ${report?.attendanceRate != null ? '${report!.attendanceRate}%' : '—'}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: p.textMuted,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            FilledButton.icon(
                              onPressed: () => PortalNavigator.go(
                                context,
                                '/learners/${learner.id}',
                              ),
                              icon: const Icon(Icons.bar_chart, size: 15),
                              label: const Text('Inspect Learner'),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
        ),
        const SizedBox(height: 16),
        ScholaCollapsibleSection(
          key: ValueKey(('cls_lessons_audit', selected.classroom.id)),
          icon: Icons.history_edu_outlined,
          title: 'Lesson Delivery & Activity Log',
          subtitle:
              'Who taught each registered lesson and recent stream activity.',
          badgeText: '${selected.lessons.length} plans',
          initiallyExpanded: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (selected.lessons.isEmpty)
                const ScholaEmptyState(
                  icon: Icons.menu_book_outlined,
                  title: 'No lesson plans logged',
                  message:
                      'Lesson plans registered for this classroom will appear here.',
                )
              else
                ...selected.lessons.map((lp) {
                  final teacher = ecs.teachers
                      .where((t) => t.id == lp.effectiveTeacherId)
                      .firstOrNull;
                  final subj = ecs.subjects
                      .where((s) => s.id == lp.subjectId)
                      .firstOrNull;
                  final when = lp.taughtAt ?? lp.updatedAt ?? lp.scheduledDate;
                  final statusColor = lp.status == LessonStatus.taught
                      ? p.success
                      : p.warning;
                  final statusBg = lp.status == LessonStatus.taught
                      ? p.successSoftBg
                      : p.warningSoftBg;
                  return Container(
                    padding: const EdgeInsets.only(bottom: 10),
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      border: Border(bottom: BorderSide(color: p.divider)),
                    ),
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 10,
                      runSpacing: 6,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ScholaBadge(
                              label: subj?.code ?? lp.subjectId,
                              foreground: p.primary,
                              background: p.primarySoftBg,
                            ),
                            const SizedBox(width: 8),
                            Flexible(
                              child: Text(
                                '${lp.title} · ${lp.lessonsDelivered} lessons',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            ScholaBadge(
                              label: lp.status.label,
                              foreground: statusColor,
                              background: statusBg,
                            ),
                          ],
                        ),
                        AuditAttributionPill(
                          who: teacher?.name ?? lp.effectiveTeacherId,
                          when: when.replaceFirst('T', ' '),
                        ),
                      ],
                    ),
                  );
                }),
              if (classAuditLogs.isNotEmpty) ...[
                Divider(height: 22, color: p.border),
                Text(
                  'Recent Classroom Activity',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                ...classAuditLogs
                    .take(10)
                    .map(
                      (log) => Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Text(
                          '${log.timestamp.replaceFirst('T', ' ')} · ${log.actorName} (${log.actorRole}): ${log.targetLabel} — ${log.detail}',
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ),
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
}
