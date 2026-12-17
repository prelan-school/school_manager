import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../app/router.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/i18n/i18n.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/teacher_scope.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/admin_ai_briefing_card.dart';
import '../../../core/widgets/analytics_charts.dart';
import '../../../core/widgets/data_entry_templates_dialog.dart';
import '../../../features/admin_dashboard/domain/syllabus_coverage_system.dart';
import '../../../features/assessment_books/domain/assessment_entry.dart';
import '../../../features/auth/data/firebase_auth_repository.dart';
import '../../../features/auth/domain/auth_user.dart';
import '../../../features/class_register/domain/attendance_record.dart';
import '../../../features/learners/domain/learner.dart';
import '../../../features/learners/domain/learner_longitudinal_system.dart';
import '../../../features/lesson_plans/domain/lesson_plan.dart';
import '../domain/attention_items.dart';
import '../domain/school_event.dart';
import 'school_calendar_card.dart';

enum AdminDashboardTab { overview, insightsHealth, tools }

enum TeacherDashboardTab { workspace, healthTools }

class HomeDashboardPage extends ConsumerStatefulWidget {
  const HomeDashboardPage({super.key});

  @override
  ConsumerState<HomeDashboardPage> createState() => _HomeDashboardPageState();
}

class _HomeDashboardPageState extends ConsumerState<HomeDashboardPage>
    with BusyActionMixin {
  DateTime selectedCalendarDate = DateTime.now();
  String _teacherDayFilter = 'Wed';
  bool _checklistExpanded = false;
  AdminDashboardTab _adminTab = AdminDashboardTab.overview;
  TeacherDashboardTab _teacherTab = TeacherDashboardTab.workspace;

  String tr(String en) => translate(ref.read(langProvider), en);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadDashboardData();
    });
  }

  Future<void> _loadDashboardData({bool forceRefresh = false}) async {
    await ref
        .read(schoolEcsProvider.notifier)
        .ensureWorkspaceAllLoaded(forceRefresh: forceRefresh);
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(langProvider); // rebuild when the language changes
    final p = context.schola;
    final user = ref.watch(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final ecsState = ref.watch(schoolEcsProvider);
    final authWarning = ref.watch(firebaseAuthSyncWarningProvider);
    final effectiveSyncAlert = ecsState.syncError ?? authWarning;

    final isAdmin = role == PortalRole.admin;
    final isTeacher = role == PortalRole.teacher;
    final isParent = role == PortalRole.parent;
    final scope = TeacherScope.resolve(ecsState, role: role, user: user);
    final visibleClassrooms = scope.visibleClassrooms(ecsState);
    final visibleSubjects = scope.visibleSubjects(ecsState);
    final visibleLearners = scope.visibleLearners(ecsState.activeLearners);

    final totalLearners = isTeacher
        ? visibleLearners.length
        : ecsState.activeLearners.length;
    final totalClassrooms = isTeacher
        ? visibleClassrooms.length
        : ecsState.classrooms.length;
    final totalTeachers = ecsState.teachers.length;
    final totalEvents = visibleEventsForPortal(
      events: ecsState.activeYearSchoolEvents,
      role: role,
      learners: [
        ...ecsState.activeLearners,
        if (isParent)
          for (final id in user?.linkedLearnerIds ?? const <String>[])
            if (ecsState.findExitedLearnerById(id) != null)
              ecsState.findExitedLearnerById(id)!.learner,
      ],
      user: user,
      allowedClassroomIds: isTeacher ? scope.homeroomClassroomIds : null,
    ).length;

    // Live curriculum, attendance & lesson delivery metrics
    final coverageReports = SyllabusCoverageSystem.computeSubstrandCoverage(
      ecsState,
    );
    final teachingClassrooms = scope.visibleTeachingClassrooms(ecsState);
    final teacherGrades = teachingClassrooms
        .map((c) => normalizeGradeLevel(c.gradeLevel))
        .where((g) => g.isNotEmpty)
        .toSet();
    final scopedCoverageReports = isTeacher
        ? coverageReports.where((r) {
            if (!scope.canViewSubject(r.substrand.subjectId)) return false;
            if (teacherGrades.isEmpty) return true;
            return r.gradeLevel.isEmpty ||
                teacherGrades.contains(normalizeGradeLevel(r.gradeLevel));
          }).toList()
        : coverageReports;
    final avgCoverage = scopedCoverageReports.isEmpty
        ? 0
        : (scopedCoverageReports.fold<int>(
                    0,
                    (sum, r) => sum + r.coveragePercent,
                  ) /
                  scopedCoverageReports.length)
              .round();

    final yearAttendance = isTeacher
        ? ecsState.activeYearAttendanceRecords
              .where(scope.canViewAttendance)
              .toList()
        : ecsState.activeYearAttendanceRecords;
    final presentCount = yearAttendance
        .where(
          (a) =>
              a.status == AttendanceStatus.present ||
              a.status == AttendanceStatus.late,
        )
        .length;
    final attendanceRate = yearAttendance.isEmpty
        ? (isTeacher ? 0 : 100)
        : ((presentCount / yearAttendance.length) * 100).round();

    final yearPlans = isTeacher
        ? ecsState.activeYearLessonPlans.where(scope.canViewLessonPlan).toList()
        : ecsState.activeYearLessonPlans;
    final taughtCount = yearPlans
        .where((l) => l.status == LessonStatus.taught)
        .length;
    final pendingPlanCount = yearPlans.length - taughtCount;
    final lessonCompletionRate = yearPlans.isEmpty
        ? 0
        : ((taughtCount / yearPlans.length) * 100).round();

    final todayIso = isoDate(DateTime.now());
    final missingRegisterCount = isAdmin
        ? ecsState.classrooms
            .where(
              (c) => !ecsState.activeYearAttendanceRecords.any(
                (r) => r.classroomId == c.id && r.date == todayIso,
              ),
            )
            .length
        : 0;
    final unsignedDiaryCount = ecsState.activeYearDiaryEntries
        .where((d) => !d.parentAcknowledged)
        .length;
    final adminAttentionCount =
        unsignedDiaryCount + pendingPlanCount + missingRegisterCount;
    final teacherTodayPeriodCount = isTeacher
        ? scope.timetableSlots
              .where(
                (s) => s.day.toLowerCase() == _teacherDayFilter.toLowerCase(),
              )
              .length
        : 0;

    // Mastery distribution
    var exceeding = 0;
    var meeting = 0;
    var approaching = 0;
    var developing = 0;
    for (final a in ecsState.activeYearAssessments) {
      if (isTeacher && !scope.canViewAssessment(a, ecsState)) continue;
      switch (a.mastery) {
        case MasteryLevel.exceeding:
          exceeding++;
          break;
        case MasteryLevel.meeting:
          meeting++;
          break;
        case MasteryLevel.approaching:
          approaching++;
          break;
        case MasteryLevel.developing:
          developing++;
          break;
      }
    }

    // Parent linked children
    final linkedChildren = isParent
        ? (user == null || user.linkedLearnerIds.isEmpty
              ? ecsState.activeLearners
              : [
                  for (final id in user.linkedLearnerIds)
                    if (ecsState.findAnyLearnerById(id) != null)
                      ecsState.findAnyLearnerById(id)!,
                ])
        : <LearnerEntity>[];

    final width = MediaQuery.sizeOf(context).width;
    // final isWide = width >= 960;

    return ScholaPageContainer(
      children: [
        if (ecsState.hasAnyLoadingScope) ...[
          const LinearProgressIndicator(minHeight: 3),
          const SizedBox(height: 10),
        ],
        // 1. Dashboard Welcome Header
        Container(
          padding: EdgeInsets.all(width >= 640 ? 24 : 18),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: p.border),
            boxShadow: p.isDark
                ? null
                : const [
                    BoxShadow(
                      color: Color(0x060F172A),
                      blurRadius: 16,
                      offset: Offset(0, 4),
                    ),
                  ],
          ),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 14,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 740),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: p.isDark
                            ? const Color(0xFF1E1E22)
                            : const Color(0xFFF1F3F5),
                        borderRadius: BorderRadius.circular(9999),
                        border: Border.all(
                          color: p.isDark
                              ? const Color(0xFF2E2E34)
                              : const Color(0xFFE2E8F0),
                        ),
                      ),
                      child: Text(
                        (isParent
                                ? 'Family & Guardian Portal'
                                : (isAdmin
                                      ? 'School Administration'
                                      : 'Teacher Workspace'))
                            .toUpperCase(),
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: p.isDark
                              ? const Color(0xFFFAFAFA)
                              : const Color(0xFF0F172A),
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      isParent
                          ? 'Family Calendar & Child Updates'
                          : 'Today at School',
                      style: TextStyle(
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.8,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      isParent
                          ? 'View upcoming school dates, daily attendance, and homework notes needing your signature.'
                          : (isTeacher
                                ? 'Your scheduled periods, registers to complete, and lesson plans ready to teach.'
                                : 'Unresolved school tasks, daily attendance health, upcoming events, and curriculum pacing.'),
                      style: TextStyle(fontSize: 13.5, color: p.textSecondary),
                    ),
                  ],
                ),
              ),
              if (isAdmin || isTeacher)
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: isBusy
                          ? null
                          : () => showDataEntryTemplatesDialog(
                              context: context,
                              ecs: ecsState,
                              teacherScope: scope,
                            ),
                      icon: const Icon(Icons.download_outlined, size: 16),
                      label: const Text('Data Templates'),
                    ),
                    FilledButton.icon(
                      onPressed:
                          isBusy || (isTeacher && visibleClassrooms.isEmpty)
                          ? null
                          : () => showDayEventsCrudDialog(
                              context: context,
                              ref: ref,
                              date: selectedCalendarDate,
                              role: role,
                              user: user,
                            ),
                      icon: const Icon(Icons.add, size: 16),
                      label: Text(
                        isTeacher ? 'Add Class Event' : 'Add Event / Holiday',
                      ),
                    ),
                  ],
                ),
              if (isParent && linkedChildren.isNotEmpty)
                FilledButton.icon(
                  onPressed: () {
                    final first = linkedChildren.first;
                    ref.read(selectedParentLearnerIdProvider.notifier).state =
                        first.id;
                    PortalNavigator.go(context, '/learners/${first.id}');
                  },
                  icon: const Icon(Icons.school_outlined, size: 16),
                  label: Text("Open ${linkedChildren.first.name}'s Details"),
                ),
            ],
          ),
        ),

        // Sync notice banner
        if (effectiveSyncAlert != null || ecsState.pendingSyncCount > 0) ...[
          const SizedBox(height: 14),
          Builder(
            builder: (context) {
              final hasQueuedOnly =
                  ecsState.pendingSyncCount > 0 && authWarning == null;
              final bannerBg =
                  hasQueuedOnly ? p.warningSoftBg : p.dangerSoftBg;
              final bannerBorder =
                  hasQueuedOnly ? p.warningBorder : p.dangerBorder;
              final bannerFg = hasQueuedOnly ? p.warning : p.danger;
              final bannerIcon = hasQueuedOnly
                  ? Icons.cloud_upload_outlined
                  : Icons.error_outline;
              final noticeText = effectiveSyncAlert ??
                  '${ecsState.pendingSyncCount} offline change(s) queued and awaiting cloud sync.';
              return ScholaCard(
                color: bannerBg,
                borderColor: bannerBorder,
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(bannerIcon, color: bannerFg, size: 18),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            hasQueuedOnly
                                ? 'Offline Queue (${ecsState.pendingSyncCount}): $noticeText'
                                : 'Sync Notice: $noticeText',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: bannerFg,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      onPressed: () async {
                        ref
                            .read(firebaseAuthSyncWarningProvider.notifier)
                            .state = null;
                        final notifier = ref.read(schoolEcsProvider.notifier);
                        final flushed = await notifier.flushOfflineQueue();
                        ref.invalidate(currentUserProvider);
                        await _loadDashboardData(forceRefresh: true);
                        if (!context.mounted) return;
                        if (flushed > 0) {
                          showActionFeedback(
                            context,
                            message:
                                'Synced $flushed queued change${flushed == 1 ? '' : 's'} to cloud.',
                            kind: ActionFeedbackKind.success,
                          );
                        }
                      },
                      child: Text(
                        hasQueuedOnly ? 'Sync Now' : 'Retry Sync',
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ],

        // Empty workspace setup prompt
        if (isAdmin &&
            ecsState.isLiveSynced &&
            ecsState.activeLearners.isEmpty &&
            ecsState.classrooms.isEmpty &&
            ecsState.subjects.isEmpty) ...[
          const SizedBox(height: 14),
          ScholaCard(
            color: p.primarySoftBg,
            borderColor: p.primarySoftBorder,
            padding: const EdgeInsets.all(16),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 10,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Welcome to Your School Workspace',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: p.primary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        isAdmin
                            ? 'Your school directory is ready for setup. Add subjects, classrooms, teachers, and learners in School Setup to begin.'
                            : 'Your school workspace has not been configured yet. Contact your school administrator to add classrooms and learners.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: p.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isAdmin)
                  FilledButton.icon(
                    onPressed: isBusy
                        ? null
                        : () => PortalNavigator.go(context, '/setup'),
                    icon: const Icon(Icons.settings_outlined, size: 16),
                    label: const Text('Open School Setup'),
                  ),
              ],
            ),
          ),
        ],

        // 2. KPI Summary Strip (4 columns desktop, 2 columns tablet, 1 column mobile)
        const SizedBox(height: 18),
        _buildKpiStrip(
          context: context,
          isParent: isParent,
          isTeacher: isTeacher,
          scope: scope,
          visibleClassrooms: visibleClassrooms,
          visibleSubjects: visibleSubjects,
          ecsState: ecsState,
          linkedChildren: linkedChildren,
          totalLearners: totalLearners,
          totalClassrooms: totalClassrooms,
          totalTeachers: totalTeachers,
          totalEvents: totalEvents,
          p: p,
        ),

        // 3. Role-Scoped Workspace Navigation & Content
        const SizedBox(height: 18),
        if (isParent)
          _buildCalendarPrioritySplit(
            calendarCard: SchoolCalendarCard(
              role: role,
              user: user,
              selectedDate: selectedCalendarDate,
              onDateSelected: (dt) => setState(() => selectedCalendarDate = dt),
              isBusy: isBusy,
              onRunLocked: runLockedAction,
            ),
            priorityPanel: _buildParentChildrenSection(
              context,
              ecsState,
              linkedChildren,
              false,
              p,
            ),
            isParent: true,
          )
        else ...[
          _buildDashboardTabToolbar(
            isAdmin: isAdmin,
            adminAttentionCount: adminAttentionCount,
            avgCoverage: avgCoverage,
            attendanceRate: attendanceRate,
            teacherTodayPeriodCount: teacherTodayPeriodCount,
            teacherPendingPlansCount: pendingPlanCount,
            p: p,
          ),
          const SizedBox(height: 16),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 180),
            switchInCurve: Curves.easeOutCubic,
            switchOutCurve: Curves.easeInCubic,
            child: isAdmin
                ? KeyedSubtree(
                    key: ValueKey('admin_${_adminTab.name}'),
                    child: _buildAdminTabBody(
                      context: context,
                      role: role,
                      user: user,
                      ecsState: ecsState,
                      width: width,
                      exceeding: exceeding,
                      meeting: meeting,
                      approaching: approaching,
                      developing: developing,
                      avgCoverage: avgCoverage,
                      attendanceRate: attendanceRate,
                      lessonCompletionRate: lessonCompletionRate,
                      p: p,
                    ),
                  )
                : KeyedSubtree(
                    key: ValueKey('teacher_${_teacherTab.name}'),
                    child: _buildTeacherTabBody(
                      context: context,
                      role: role,
                      user: user,
                      ecsState: ecsState,
                      scope: scope,
                      width: width,
                      exceeding: exceeding,
                      meeting: meeting,
                      approaching: approaching,
                      developing: developing,
                      avgCoverage: avgCoverage,
                      attendanceRate: attendanceRate,
                      lessonCompletionRate: lessonCompletionRate,
                      p: p,
                    ),
                  ),
          ),
        ],
      ],
    );
  }

  Widget _buildDashboardTabToolbar({
    required bool isAdmin,
    required int adminAttentionCount,
    required int avgCoverage,
    required int attendanceRate,
    required int teacherTodayPeriodCount,
    required int teacherPendingPlansCount,
    required ScholaPalette p,
  }) {
    final summaryText = isAdmin
        ? '$adminAttentionCount attention ${adminAttentionCount == 1 ? 'item' : 'items'} · $avgCoverage% coverage · $attendanceRate% attendance'
        : '$teacherTodayPeriodCount periods ($_teacherDayFilter) · $teacherPendingPlansCount pending ${teacherPendingPlansCount == 1 ? 'lesson' : 'lessons'} · $avgCoverage% coverage';

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 10,
      children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: isAdmin
              ? ScholaSegmentedSwitch<AdminDashboardTab>(
                  selected: _adminTab,
                  onChanged: (tab) => setState(() => _adminTab = tab),
                  options: const [
                    ScholaSegmentOption(
                      value: AdminDashboardTab.overview,
                      label: 'Overview',
                      icon: Icons.dashboard_outlined,
                    ),
                    ScholaSegmentOption(
                      value: AdminDashboardTab.insightsHealth,
                      label: 'Insights & Health',
                      icon: Icons.insights_outlined,
                    ),
                    ScholaSegmentOption(
                      value: AdminDashboardTab.tools,
                      label: 'Tools (11)',
                      icon: Icons.apps_outlined,
                    ),
                  ],
                )
              : ScholaSegmentedSwitch<TeacherDashboardTab>(
                  selected: _teacherTab,
                  onChanged: (tab) => setState(() => _teacherTab = tab),
                  options: const [
                    ScholaSegmentOption(
                      value: TeacherDashboardTab.workspace,
                      label: 'Workspace',
                      icon: Icons.today_outlined,
                    ),
                    ScholaSegmentOption(
                      value: TeacherDashboardTab.healthTools,
                      label: 'Health & Tools',
                      icon: Icons.insights_outlined,
                    ),
                  ],
                ),
        ),
        Text(
          summaryText,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: p.textMuted,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }

  Widget _buildCalendarPrioritySplit({
    required Widget calendarCard,
    required Widget priorityPanel,
    required bool isParent,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 980) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: isParent ? 6 : 7,
                child: isParent ? priorityPanel : calendarCard,
              ),
              const SizedBox(width: 18),
              Expanded(
                flex: isParent ? 6 : 5,
                child: isParent ? calendarCard : priorityPanel,
              ),
            ],
          );
        }

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            priorityPanel,
            const SizedBox(height: 18),
            calendarCard,
          ],
        );
      },
    );
  }

  Widget _buildAdminTabBody({
    required BuildContext context,
    required PortalRole role,
    required AuthUser? user,
    required SchoolEcsState ecsState,
    required double width,
    required int exceeding,
    required int meeting,
    required int approaching,
    required int developing,
    required int avgCoverage,
    required int attendanceRate,
    required int lessonCompletionRate,
    required ScholaPalette p,
  }) {
    switch (_adminTab) {
      case AdminDashboardTab.overview:
        return _buildCalendarPrioritySplit(
          calendarCard: SchoolCalendarCard(
            role: role,
            user: user,
            selectedDate: selectedCalendarDate,
            onDateSelected: (dt) => setState(() => selectedCalendarDate = dt),
            isBusy: isBusy,
            onRunLocked: runLockedAction,
          ),
          priorityPanel: _buildAdminAttentionCard(context, ecsState, p),
          isParent: false,
        );
      case AdminDashboardTab.insightsHealth:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AdminAiBriefingCard(ecsState: ecsState),
            const SizedBox(height: 20),
            _buildMasteryAndHealthSection(
              title: 'Mastery & Curriculum Health',
              subtitle:
                  'Learner mastery distribution, syllabus coverage, and attendance pulse.',
              exceeding: exceeding,
              meeting: meeting,
              approaching: approaching,
              developing: developing,
              avgCoverage: avgCoverage,
              attendanceRate: attendanceRate,
              lessonCompletionRate: lessonCompletionRate,
              p: p,
            ),
          ],
        );
      case AdminDashboardTab.tools:
        return _buildToolsDirectoryCard(context, role, width, true, p);
    }
  }

  Widget _buildTeacherTabBody({
    required BuildContext context,
    required PortalRole role,
    required AuthUser? user,
    required SchoolEcsState ecsState,
    required TeacherScope scope,
    required double width,
    required int exceeding,
    required int meeting,
    required int approaching,
    required int developing,
    required int avgCoverage,
    required int attendanceRate,
    required int lessonCompletionRate,
    required ScholaPalette p,
  }) {
    switch (_teacherTab) {
      case TeacherDashboardTab.workspace:
        return _buildCalendarPrioritySplit(
          calendarCard: SchoolCalendarCard(
            role: role,
            user: user,
            selectedDate: selectedCalendarDate,
            onDateSelected: (dt) => setState(() => selectedCalendarDate = dt),
            isBusy: isBusy,
            onRunLocked: runLockedAction,
          ),
          priorityPanel: _buildTeacherWorkspace(
            context,
            ecsState,
            scope,
            false,
            p,
          ),
          isParent: false,
        );
      case TeacherDashboardTab.healthTools:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildMasteryAndHealthSection(
              title: 'My Mastery & Curriculum Health',
              subtitle:
                  'Learner mastery in your homerooms, assigned syllabus coverage, and attendance pulse.',
              exceeding: exceeding,
              meeting: meeting,
              approaching: approaching,
              developing: developing,
              avgCoverage: avgCoverage,
              attendanceRate: attendanceRate,
              lessonCompletionRate: lessonCompletionRate,
              p: p,
            ),
            const SizedBox(height: 20),
            _buildToolsDirectoryCard(context, role, width, false, p),
          ],
        );
    }
  }

  Widget _buildMasteryAndHealthSection({
    required String title,
    required String subtitle,
    required int exceeding,
    required int meeting,
    required int approaching,
    required int developing,
    required int avgCoverage,
    required int attendanceRate,
    required int lessonCompletionRate,
    required ScholaPalette p,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 6,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                ),
              ],
            ),
            Text(
              '$avgCoverage% Coverage · $attendanceRate% Attendance · $lessonCompletionRate% Taught',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: p.textMuted,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final masteryChart = MasteryBreakdownChart(
              exceedingCount: exceeding,
              meetingCount: meeting,
              approachingCount: approaching,
              developingCount: developing,
            );
            final healthCard = ScholaCard(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Curriculum & Attendance Quick Health',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  ProgressBarChart(
                    title: 'Syllabus Substrand Coverage',
                    value: avgCoverage / 100.0,
                    label: '$avgCoverage% Complete',
                    color: const Color(0xFF10B981),
                  ),
                  const SizedBox(height: 14),
                  ProgressBarChart(
                    title: 'Average Daily Attendance Rate',
                    value: attendanceRate / 100.0,
                    label: '$attendanceRate% Present',
                    color: p.primary,
                  ),
                  const SizedBox(height: 14),
                  ProgressBarChart(
                    title: 'Teacher Lesson Plan Delivery',
                    value: lessonCompletionRate / 100.0,
                    label: '$lessonCompletionRate% Taught',
                    color: const Color(0xFF7C3AED),
                  ),
                ],
              ),
            );
            if (constraints.maxWidth >= 820) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: masteryChart),
                  const SizedBox(width: 16),
                  Expanded(child: healthCard),
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                masteryChart,
                const SizedBox(height: 16),
                healthCard,
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _buildToolsDirectoryCard(
    BuildContext context,
    PortalRole role,
    double width,
    bool isAdmin,
    ScholaPalette p,
  ) {
    return ScholaCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 6,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'School Tools Directory',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Organized shortcuts for daily operations, planning, and administration.',
                    style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                  ),
                ],
              ),
              Text(
                isAdmin ? '11 Tools · 3 Groups' : '7 Tools · 2 Groups',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: p.textMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Divider(height: 1, color: p.divider),
          const SizedBox(height: 16),
          _buildQuickModulesGrid(context, role, width, p),
        ],
      ),
    );
  }

  Widget _buildAdminAttentionCard(
    BuildContext context,
    SchoolEcsState ecsState,
    ScholaPalette p,
  ) {
    final todayIso = isoDate(DateTime.now());
    final missingRegisterClasses = ecsState.classrooms
        .where(
          (c) => !ecsState.activeYearAttendanceRecords.any(
            (r) => r.classroomId == c.id && r.date == todayIso,
          ),
        )
        .toList();
    final unsignedCount = ecsState.activeYearDiaryEntries
        .where((d) => !d.parentAcknowledged)
        .length;
    final pendingPlans = ecsState.activeYearLessonPlans
        .where((l) => l.status != LessonStatus.taught)
        .length;

    final checklistItems = [
      (
        label: 'Academic Subjects',
        desc: '${ecsState.subjects.length} learning areas configured',
        done: ecsState.subjects.isNotEmpty,
        route: '/setup',
      ),
      (
        label: 'Classrooms & Streams',
        desc: '${ecsState.classrooms.length} streams active',
        done: ecsState.classrooms.isNotEmpty,
        route: '/classrooms',
      ),
      (
        label: 'Teaching Staff',
        desc: '${ecsState.teachers.length} educators linked',
        done: ecsState.teachers.isNotEmpty,
        route: '/setup',
      ),
      (
        label: 'Enrolled Learners',
        desc: '${ecsState.activeLearners.length} learners registered',
        done: ecsState.activeLearners.isNotEmpty,
        route: '/learners',
      ),
    ];
    final completedCount = checklistItems.where((c) => c.done).length;

    return ScholaCard(
      padding: const EdgeInsets.all(20),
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
                    'What Needs Attention Today',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Prioritized follow-ups across attendance, homework sign-offs, and syllabus pacing.',
                    style: TextStyle(fontSize: 12.5, color: p.textMuted),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => setState(
                      () => _checklistExpanded = !_checklistExpanded,
                    ),
                    icon: Icon(
                      _checklistExpanded
                          ? Icons.expand_less
                          : Icons.checklist_outlined,
                      size: 16,
                    ),
                    label: Text(
                      'Setup Checklist ($completedCount/${checklistItems.length})',
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => PortalNavigator.go(context, '/setup'),
                    icon: const Icon(Icons.handyman_outlined, size: 16),
                    label: const Text('Open School Setup'),
                  ),
                ],
              ),
            ],
          ),
          if (_checklistExpanded) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.surfaceSubtle,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.border),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final cols = constraints.maxWidth >= 780
                      ? 4
                      : (constraints.maxWidth >= 480 ? 2 : 1);
                  final itemWidth =
                      (constraints.maxWidth - (cols - 1) * 10) / cols;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: checklistItems.map((item) {
                      return SizedBox(
                        width: itemWidth,
                        child: ScholaCard(
                          padding: const EdgeInsets.all(12),
                          radius: 8,
                          onTap: () => PortalNavigator.go(context, item.route),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                item.done
                                    ? Icons.check_circle_outline
                                    : Icons.radio_button_unchecked,
                                size: 16,
                                color: item.done ? p.success : p.textMuted,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.label,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      item.desc,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: p.textMuted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 14),
          Divider(height: 1, color: p.divider),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 900
                  ? 3
                  : (constraints.maxWidth >= 600 ? 2 : 1);
              final tileWidth =
                  (constraints.maxWidth - (cols - 1) * 12) / cols;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: tileWidth,
                    child: _AttentionTile(
                      title:
                          'Missing Today\'s Register (${missingRegisterClasses.length})',
                      detail: missingRegisterClasses.isNotEmpty
                          ? '${missingRegisterClasses.take(3).map((c) => c.name).join(', ')}${missingRegisterClasses.length > 3 ? '...' : ''} need morning roll call.'
                          : 'All active classrooms submitted attendance today.',
                      actionLabel: 'Open Register',
                      isWarning: missingRegisterClasses.isNotEmpty,
                      onTap: () => PortalNavigator.go(context, '/register'),
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: _AttentionTile(
                      title: 'Unsigned Diary Notes ($unsignedCount)',
                      detail: unsignedCount > 0
                          ? '$unsignedCount homework notes awaiting parent signature.'
                          : 'All homework notes signed off by guardians.',
                      actionLabel: 'Review Diary',
                      isWarning: unsignedCount > 0,
                      onTap: () => PortalNavigator.go(context, '/diary'),
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: _AttentionTile(
                      title: 'Lesson Plans Pending Delivery ($pendingPlans)',
                      detail: pendingPlans > 0
                          ? '$pendingPlans planned lessons not yet marked taught.'
                          : 'All scheduled lessons delivered.',
                      actionLabel: 'View Plans',
                      isWarning: pendingPlans > 0,
                      onTap: () => PortalNavigator.go(context, '/lessons'),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildTeacherWorkspace(
    BuildContext context,
    SchoolEcsState ecsState,
    TeacherScope scope,
    bool isWide,
    ScholaPalette p,
  ) {
    if (!scope.hasTeacherProfile) {
      return ScholaCard(
        padding: const EdgeInsets.all(20),
        child: const ScholaEmptyState(
          icon: Icons.person_off_outlined,
          title: 'No Teacher Profile Linked',
          message:
              'Ask your school administrator to link your account to a teacher profile to unlock your timetable, homeroom register, and lesson plans.',
        ),
      );
    }
    final teacher = scope.teacher;
    final teacherId = scope.resolvedTeacherId ?? '';
    final daySlots =
        scope.timetableSlots
            .where(
              (s) => s.day.toLowerCase() == _teacherDayFilter.toLowerCase(),
            )
            .toList()
          ..sort((a, b) => a.period.compareTo(b.period));
    final pendingPlans = ecsState.activeYearLessonPlans
        .where(
          (lp) =>
              scope.canViewLessonPlan(lp) && lp.status != LessonStatus.taught,
        )
        .toList();

    final periodsCard = ScholaCard(
      padding: const EdgeInsets.all(20),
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
                    'Scheduled Periods ($_teacherDayFilter) · ${teacher?.name ?? 'Teacher'}',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Your weekly timetable assignments. Jump to a homeroom register where you are class teacher.',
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
                    onPressed: () => PortalNavigator.go(context, '/timetable'),
                    icon: const Icon(Icons.table_chart_outlined, size: 15),
                    label: const Text('My Teaching Matrix'),
                  ),
                  ScholaSegmentedSwitch<String>(
                    compact: true,
                    selected: _teacherDayFilter,
                    onChanged: (d) => setState(() => _teacherDayFilter = d),
                    options: const [
                      ScholaSegmentOption(value: 'Mon', label: 'Mon'),
                      ScholaSegmentOption(value: 'Tue', label: 'Tue'),
                      ScholaSegmentOption(value: 'Wed', label: 'Wed'),
                      ScholaSegmentOption(value: 'Thu', label: 'Thu'),
                      ScholaSegmentOption(value: 'Fri', label: 'Fri'),
                    ],
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: p.divider),
          const SizedBox(height: 12),
          if (daySlots.isEmpty)
            ScholaEmptyState(
              icon: Icons.schedule_outlined,
              title: 'No Periods on $_teacherDayFilter',
              message:
                  'Select another weekday above or check your weekly teaching matrix.',
              action: OutlinedButton(
                onPressed: () => PortalNavigator.go(context, '/timetable'),
                child: const Text('Open Timetable'),
              ),
            )
          else
            ...daySlots.map((slot) {
              final subj = ecsState.subjects
                  .where((s) => s.id == slot.subjectId)
                  .firstOrNull;
              final cls = ecsState.classrooms
                  .where((c) => c.id == slot.classroomId)
                  .firstOrNull;
              final isHomeroom = scope.canViewClassroom(slot.classroomId);
              final isCoveringTeacher = slot.hasSubstituteCover &&
                  scope.teacherIds.contains(slot.substituteTeacherId);
              final isCoveredByOther = slot.hasSubstituteCover &&
                  !isCoveringTeacher;
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: slot.hasSubstituteCover ? p.warningSoftBg : p.surfaceSubtle,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: slot.hasSubstituteCover ? p.warningBorder : p.border,
                  ),
                ),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'P${slot.period} · ${slot.timeRange} · Room ${slot.room}',
                          style: TextStyle(
                            fontSize: 11,
                            color: p.textMuted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${subj?.name ?? slot.subjectId} — ${cls?.name ?? slot.classroomId}',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    if (isCoveringTeacher)
                      ScholaBadge(
                        label: 'Covering Period',
                        foreground: p.warning,
                        background: p.warningSoftBg,
                        borderColor: p.warningBorder,
                      )
                    else if (isCoveredByOther)
                      ScholaBadge(
                        label: 'Covered',
                        foreground: p.warning,
                        background: p.warningSoftBg,
                        borderColor: p.warningBorder,
                      )
                    else if (isHomeroom)
                      FilledButton(
                        onPressed: () =>
                            PortalNavigator.go(context, '/register'),
                        child: const Text(
                          'Take Register',
                          style: TextStyle(fontSize: 12),
                        ),
                      )
                    else
                      ScholaBadge(
                        label: 'Subject Period',
                        foreground: p.textSecondary,
                        background: p.surface,
                        borderColor: p.border,
                      ),
                  ],
                ),
              );
            }),
        ],
      ),
    );

    final pendingCard = ScholaCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Plans Not Yet Marked Taught (${pendingPlans.length})',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Finish delivery and mark taught in one click.',
                      style: TextStyle(fontSize: 12, color: p.textMuted),
                    ),
                  ],
                ),
              ),
              Icon(Icons.schedule_outlined, size: 18, color: p.textMuted),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: p.divider),
          const SizedBox(height: 12),
          if (pendingPlans.isEmpty)
            Text(
              'All of your registered lesson plans are marked taught.',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: p.success,
              ),
            )
          else
            ...pendingPlans.take(4).map((lp) {
              final cls = ecsState.classrooms
                  .where((c) => c.id == lp.classroomId)
                  .firstOrNull;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: p.surfaceSubtle,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            lp.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${cls?.name ?? lp.classroomId} · ${lp.scheduledDate}',
                            style: TextStyle(fontSize: 11, color: p.textMuted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: isBusy || teacherId.isEmpty
                          ? null
                          : () => runLockedAction(() async {
                              await ref
                                  .read(schoolEcsProvider.notifier)
                                  .updateLessonPlanStatus(
                                    lp.id,
                                    LessonStatus.taught,
                                    2,
                                    taughtByTeacherId: teacherId,
                                  );
                              if (!context.mounted) return;
                              showActionSnackBar(
                                context,
                                kind: ActionFeedbackKind.success,
                                message:
                                    'Lesson "${lp.title}" marked as Taught.',
                              );
                            }),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.success,
                        backgroundColor: p.successSoftBg,
                        side: BorderSide(color: p.successBorder),
                      ),
                      child: const Text(
                        'Mark Taught',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );

    if (isWide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 7, child: periodsCard),
          const SizedBox(width: 16),
          Expanded(flex: 5, child: pendingCard),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [periodsCard, const SizedBox(height: 16), pendingCard],
    );
  }

  Widget _buildParentChildrenSection(
    BuildContext context,
    SchoolEcsState ecsState,
    List<LearnerEntity> linkedChildren,
    bool isWide,
    ScholaPalette p,
  ) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Needs Your Attention Today',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Attendance, recent assessment scores, and one-tap homework sign-off for each child.',
          style: TextStyle(fontSize: 12.5, color: p.textMuted),
        ),
        const SizedBox(height: 12),
        if (linkedChildren.isEmpty)
          const ScholaEmptyState(
            icon: Icons.family_restroom_outlined,
            title: 'No Linked Learners Yet',
            message:
                'No children are linked to your parent account yet. Contact the school office to link your child.',
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCols = constraints.maxWidth >= 780;
              final cardWidth = twoCols
                  ? (constraints.maxWidth - 16) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: 16,
                runSpacing: 16,
                children: linkedChildren.map((child) {
                  final cls = ecsState.classrooms
                      .where((c) => c.id == child.classroomId)
                      .firstOrNull;
                  final loc = child.locationId == null
                      ? null
                      : ecsState.locations
                            .where((z) => z.id == child.locationId)
                            .firstOrNull;
                  final report = LearnerLongitudinalSystem.buildReport(
                    ecsState,
                    child.id,
                    PortalRole.parent,
                    const LearnerTimeframe(
                      preset: TimeframePreset.sinceRegistration,
                    ),
                  );
                  final pendingDiary = ecsState.activeYearDiaryEntries
                      .where(
                        (d) => d.learnerId == child.id && !d.parentAcknowledged,
                      )
                      .toList();

                  return SizedBox(
                    width: cardWidth,
                    child: ScholaCard(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${child.admissionNo} · ${cls?.name ?? child.classroomId}${loc != null ? ' · ${loc.name}' : ''}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: p.textMuted,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      child.name,
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () {
                                  ref
                                          .read(
                                            selectedParentLearnerIdProvider
                                                .notifier,
                                          )
                                          .state =
                                      child.id;
                                  PortalNavigator.go(
                                    context,
                                    '/learners/${child.id}',
                                  );
                                },
                                icon: const Icon(Icons.arrow_forward, size: 14),
                                label: const Text(
                                  'Child Details',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Divider(height: 1, color: p.divider),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _ChildMetric(
                                  label: 'Attendance',
                                  value: '${report?.attendanceRate ?? '—'}%',
                                ),
                              ),
                              Expanded(
                                child: _ChildMetric(
                                  label: 'Avg Score',
                                  value: '${report?.averageScore ?? '—'}%',
                                ),
                              ),
                              Expanded(
                                child: _ChildMetric(
                                  label: 'Needs Sign-Off',
                                  value: '${pendingDiary.length} pending',
                                  valueColor: pendingDiary.isNotEmpty
                                      ? p.warning
                                      : p.success,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (pendingDiary.isEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: p.successSoftBg,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: p.successBorder),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.check_circle_outline,
                                    size: 16,
                                    color: p.success,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'All diary notes signed for ${child.name}.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: p.success,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            ...pendingDiary
                                .take(2)
                                .map(
                                  (entry) => Container(
                                    margin: const EdgeInsets.only(bottom: 8),
                                    padding: const EdgeInsets.all(11),
                                    decoration: BoxDecoration(
                                      color: p.warningSoftBg,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: p.warningBorder,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                entry.date,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: p.warning,
                                                  fontFeatures: const [
                                                    FontFeature.tabularFigures(),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                entry.homeworkSummary,
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: p.textPrimary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        FilledButton(
                                          onPressed: isBusy
                                              ? null
                                              : () => runLockedAction(() async {
                                                  await ref
                                                      .read(
                                                        schoolEcsProvider
                                                            .notifier,
                                                      )
                                                      .toggleDiaryAcknowledgment(
                                                        entry.id,
                                                      );
                                                  if (!context.mounted) return;
                                                  showActionSnackBar(
                                                    context,
                                                    kind: ActionFeedbackKind
                                                        .success,
                                                    message: tr(
                                                      'Diary signed off.',
                                                    ),
                                                  );
                                                }),
                                          style: FilledButton.styleFrom(
                                            backgroundColor: const Color(
                                              0xFF047857,
                                            ),
                                            foregroundColor: Colors.white,
                                          ),
                                          child: Text(
                                            isBusy
                                                ? tr('Saving...')
                                                : tr('Sign Off'),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
      ],
    );
  }

  Widget _buildKpiStrip({
    required BuildContext context,
    required bool isParent,
    required bool isTeacher,
    required TeacherScope scope,
    required List<ClassroomEntity> visibleClassrooms,
    required List<SubjectEntity> visibleSubjects,
    required SchoolEcsState ecsState,
    required List<LearnerEntity> linkedChildren,
    required int totalLearners,
    required int totalClassrooms,
    required int totalTeachers,
    required int totalEvents,
    required ScholaPalette p,
  }) {
    final childIds = linkedChildren.map((c) => c.id).toSet();
    final pendingSignOffs = ecsState.activeYearDiaryEntries
        .where((d) => childIds.contains(d.learnerId) && !d.parentAcknowledged)
        .length;
    final childAttendanceRecs = ecsState.activeYearAttendanceRecords
        .where((a) => childIds.contains(a.learnerId))
        .toList();
    final childPresent = childAttendanceRecs
        .where(
          (a) =>
              a.status == AttendanceStatus.present ||
              a.status == AttendanceStatus.late,
        )
        .length;
    final childAttRate = childAttendanceRecs.isEmpty
        ? 100
        : ((childPresent / childAttendanceRecs.length) * 100).round();

    final cards = isParent
        ? [
            ScholaKpiCard(
              label: 'Enrolled Children',
              value:
                  '${linkedChildren.length} ${linkedChildren.length == 1 ? 'Child' : 'Children'}',
              subtitle: linkedChildren.map((c) => c.name).join(', '),
              icon: Icons.people_outline,
              cardColor: p.isDark ? null : const Color(0xFF1D4ED8),
              textColor: p.isDark ? null : Colors.white,
            ),
            ScholaKpiCard(
              label: 'School Events',
              value: '$totalEvents Dates',
              subtitle: 'School & class calendar',
              icon: Icons.calendar_month_outlined,
              cardColor: p.isDark ? null : const Color(0xFFFEF08A),
              textColor: p.isDark ? null : const Color(0xFF0F172A),
            ),
            ScholaKpiCard(
              label: 'Homework Diary',
              value: pendingSignOffs > 0
                  ? '$pendingSignOffs Awaiting'
                  : 'Up to Date',
              subtitle: pendingSignOffs > 0
                  ? 'Tap Sign Off above'
                  : 'All homework signed',
              icon: Icons.menu_book_outlined,
              onTap: linkedChildren.isNotEmpty
                  ? () => PortalNavigator.go(
                      context,
                      '/learners/${linkedChildren.first.id}',
                    )
                  : null,
            ),
            ScholaKpiCard(
              label: 'Child Attendance',
              value: '$childAttRate% Present',
              subtitle:
                  '$childPresent of ${childAttendanceRecs.length} roll calls',
              icon: Icons.fact_check_outlined,
            ),
          ]
        : (isTeacher
              ? [
                  ScholaKpiCard(
                    label: 'My Class Learners',
                    value: '$totalLearners Enrolled',
                    subtitle: visibleClassrooms.isEmpty
                        ? 'No homeroom assigned'
                        : 'In my homeroom streams',
                    icon: Icons.people_outline,
                    cardColor: p.isDark ? null : const Color(0xFF1D4ED8),
                    textColor: p.isDark ? null : Colors.white,
                    onTap: () => PortalNavigator.go(context, '/learners'),
                  ),
                  ScholaKpiCard(
                    label: 'My Homerooms',
                    value:
                        '$totalClassrooms ${totalClassrooms == 1 ? 'Stream' : 'Streams'}',
                    subtitle: visibleClassrooms.isEmpty
                        ? 'Unassigned'
                        : visibleClassrooms.map((c) => c.name).join(', '),
                    icon: Icons.class_outlined,
                    cardColor: p.isDark ? null : const Color(0xFFFEF08A),
                    textColor: p.isDark ? null : const Color(0xFF0F172A),
                    onTap: () => PortalNavigator.go(context, '/register'),
                  ),
                  ScholaKpiCard(
                    label: 'Assigned Subjects',
                    value: '${visibleSubjects.length} Areas',
                    subtitle: visibleSubjects.isEmpty
                        ? 'No learning areas assigned'
                        : 'Schemes & assessment books',
                    icon: Icons.menu_book_outlined,
                    onTap: () => PortalNavigator.go(context, '/schemes'),
                  ),
                  ScholaKpiCard(
                    label: 'My Timetable',
                    value: '${scope.timetableSlots.length} Periods',
                    subtitle: '$totalEvents calendar dates',
                    icon: Icons.schedule_outlined,
                    onTap: () => PortalNavigator.go(context, '/timetable'),
                  ),
                ]
              : [
                  ScholaKpiCard(
                    label: 'Total Learners',
                    value: '$totalLearners Enrolled',
                    subtitle: 'Active student registry',
                    icon: Icons.people_outline,
                    cardColor: p.isDark ? null : const Color(0xFF1D4ED8),
                    textColor: p.isDark ? null : Colors.white,
                    onTap: () => PortalNavigator.go(context, '/learners'),
                  ),
                  ScholaKpiCard(
                    label: 'Active Classrooms',
                    value: '$totalClassrooms Streams',
                    subtitle: 'Homerooms & grade levels',
                    icon: Icons.class_outlined,
                    cardColor: p.isDark ? null : const Color(0xFFFEF08A),
                    textColor: p.isDark ? null : const Color(0xFF0F172A),
                    onTap: () => PortalNavigator.go(context, '/classrooms'),
                  ),
                  ScholaKpiCard(
                    label: 'Faculty Staff',
                    value: '$totalTeachers Teachers',
                    subtitle: 'Educators & department leads',
                    icon: Icons.school_outlined,
                    onTap: () => PortalNavigator.go(context, '/classrooms'),
                  ),
                  ScholaKpiCard(
                    label: 'Calendar Dates',
                    value: '$totalEvents Events',
                    subtitle: 'Active term dates & holidays',
                    icon: Icons.event_note_outlined,
                  ),
                ]);

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 980
            ? 4
            : (constraints.maxWidth >= 560 ? 2 : 1);
        final cardWidth = (constraints.maxWidth - (cols - 1) * 14) / cols;
        return Wrap(
          spacing: 14,
          runSpacing: 14,
          children: cards
              .map((card) => SizedBox(width: cardWidth, child: card))
              .toList(),
        );
      },
    );
  }

  Widget _buildQuickModulesGrid(
    BuildContext context,
    PortalRole role,
    double width,
    ScholaPalette p,
  ) {
    final groups = [
      (
        heading: 'Daily Operations',
        items: [
          (
            title: 'Learners Directory',
            subtitle: 'Enrollment profiles & catchment zones',
            icon: Icons.people_outline,
            accent: p.primary,
            bg: p.primarySoftBg,
            route: '/learners',
          ),
          (
            title: 'Class Register',
            subtitle: 'Daily roll call & uniform checks',
            icon: Icons.fact_check_outlined,
            accent: p.primary,
            bg: p.primarySoftBg,
            route: '/register',
          ),
          (
            title: 'School Diary',
            subtitle: 'Daily homework & parent sign-offs',
            icon: Icons.menu_book_outlined,
            accent: p.success,
            bg: p.successSoftBg,
            route: '/diary',
          ),
          (
            title: 'Timetable',
            subtitle: 'Class, teacher & room schedules',
            icon: Icons.schedule_outlined,
            accent: const Color(0xFF0891B2),
            bg: p.isDark ? p.surfaceMuted : const Color(0xFFECFEFF),
            route: '/timetable',
          ),
        ],
      ),
      (
        heading: 'Curriculum & Assessment',
        items: [
          (
            title: 'Schemes of Work',
            subtitle: 'Strands, substrands & lesson targets',
            icon: Icons.account_tree_outlined,
            accent: p.indigo,
            bg: p.indigoSoftBg,
            route: '/schemes',
          ),
          (
            title: 'Lesson Plans',
            subtitle: 'Scheduled lesson notes & delivery',
            icon: Icons.edit_calendar_outlined,
            accent: const Color(0xFFDB2777),
            bg: p.isDark ? p.surfaceMuted : const Color(0xFFFDF2F8),
            route: '/lessons',
          ),
          (
            title: 'Assessments',
            subtitle: 'Topic mastery & learner scores',
            icon: Icons.grading_outlined,
            accent: p.warning,
            bg: p.warningSoftBg,
            route: '/assessments',
          ),
        ],
      ),
      if (role == PortalRole.admin)
        (
          heading: 'School Administration',
          items: [
            (
              title: 'Coverage & Audit',
              subtitle: 'Teacher-class matrix, charts & audit log',
              icon: Icons.analytics_outlined,
              accent: p.indigo,
              bg: p.indigoSoftBg,
              route: '/coverage',
            ),
            (
              title: 'Parents & Zones',
              subtitle: 'Guardian households, zones & engagement',
              icon: Icons.family_restroom_outlined,
              accent: const Color(0xFF0284C7),
              bg: p.isDark ? p.surfaceMuted : const Color(0xFFF0F9FF),
              route: '/parents',
            ),
            (
              title: 'Classrooms',
              subtitle: 'Homeroom teachers, streams & analytics',
              icon: Icons.class_outlined,
              accent: const Color(0xFF0D9488),
              bg: p.isDark ? p.surfaceMuted : const Color(0xFFF0FDFA),
              route: '/classrooms',
            ),
            (
              title: 'Custom Fields & Layout',
              subtitle: 'Custom fields, learner layout & setup',
              icon: Icons.tune_outlined,
              accent: p.textSecondary,
              bg: p.surfaceMuted,
              route: '/schema',
            ),
          ],
        ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 960
            ? 3
            : (constraints.maxWidth >= 600 ? 2 : 1);
        final cardWidth = (constraints.maxWidth - (cols - 1) * 12) / cols;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var gIdx = 0; gIdx < groups.length; gIdx++) ...[
              if (gIdx > 0) const SizedBox(height: 18),
              Text(
                groups[gIdx].heading.toUpperCase(),
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.7,
                  color: p.textMuted,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: groups[gIdx].items.map((m) {
                  return SizedBox(
                    width: cardWidth,
                    child: ScholaCard(
                      padding: const EdgeInsets.all(14),
                      color: p.surfaceSubtle,
                      onTap: () => PortalNavigator.go(context, m.route),
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              color: m.bg,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(m.icon, size: 19, color: m.accent),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  m.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  m.subtitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: p.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            Icons.chevron_right,
                            size: 18,
                            color: p.textMuted,
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _AttentionTile extends StatelessWidget {
  const _AttentionTile({
    required this.title,
    required this.detail,
    required this.actionLabel,
    required this.isWarning,
    required this.onTap,
  });

  final String title;
  final String detail;
  final String actionLabel;
  final bool isWarning;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: p.surfaceSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Icon(
            isWarning ? Icons.error_outline : Icons.check_circle_outline,
            size: 18,
            color: isWarning ? p.warning : p.success,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: p.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: onTap,
            style: OutlinedButton.styleFrom(
              foregroundColor: p.primary,
              side: BorderSide(color: p.primarySoftBorder),
              backgroundColor: p.surface,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            ),
            child: Text(actionLabel, style: const TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}

class _ChildMetric extends StatelessWidget {
  const _ChildMetric({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11, color: p.textMuted)),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: valueColor ?? p.textPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
