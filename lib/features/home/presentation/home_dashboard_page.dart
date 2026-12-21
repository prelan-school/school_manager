import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../app/router.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/i18n/i18n.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/teacher_scope.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/admin_ai_briefing_card.dart'
    deferred as admin_ai_briefing;
import '../../../core/widgets/analytics_charts.dart';
import '../../../core/widgets/data_entry_templates_dialog.dart'
    deferred as data_entry_templates;
import '../../../core/widgets/deferred_route_view.dart';
import '../../../core/widgets/lottie_loading_widgets.dart';
import '../../../features/admin_dashboard/domain/syllabus_coverage_system.dart';
import '../../../features/assessment_books/domain/assessment_entry.dart';
import '../../../features/auth/data/firebase_auth_repository.dart';
import '../../../features/auth/domain/auth_user.dart';
import '../../../features/class_register/domain/attendance_record.dart';
import '../../../features/learners/domain/learner.dart';
import '../../../features/lesson_plans/domain/lesson_plan.dart';
import '../domain/attention_items.dart';
import '../domain/school_event.dart';
import 'school_calendar_card.dart';
import 'widgets/day_events_dialog.dart' deferred as day_events_dialog;
import 'widgets/home_admin_and_kpi_sections.dart';
import 'widgets/home_dashboard_dialogs.dart' deferred as home_dialogs;
import 'widgets/home_role_workspaces.dart';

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
  bool _initialLoading = true;
  bool _pageReloading = false;

  String tr(String en) => translate(ref.read(langProvider), en);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadDashboardData();
    });
  }

  Future<void> _loadDashboardData({bool forceRefresh = false}) async {
    if (forceRefresh && mounted) {
      setState(() => _pageReloading = true);
    }
    try {
      await ref
          .read(schoolEcsProvider.notifier)
          .ensureDashboardOverviewLoaded(forceRefresh: forceRefresh);
    } finally {
      if (mounted) {
        setState(() {
          _initialLoading = false;
          _pageReloading = false;
        });
      }
    }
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
        : ecsState.displayActiveLearnersCount;
    final totalClassrooms = isTeacher
        ? visibleClassrooms.length
        : ecsState.classrooms.length;
    final totalTeachers = ecsState.teachers.length;
    final visibleEvents = visibleEventsForPortal(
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
    );
    final totalEvents = visibleEvents.length;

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
        : (isTeacher
            ? visibleClassrooms
                .where(
                  (c) => !ecsState.activeYearAttendanceRecords.any(
                    (r) => r.classroomId == c.id && r.date == todayIso,
                  ),
                )
                .length
            : 0);
    final attendanceWatch = computeAttendanceWatchSummary(
      ecsState,
      restrictClassroomIds: isTeacher ? scope.homeroomClassroomIds : null,
    );
    final unsignedDiaryCount = ecsState.activeYearDiaryEntries
        .where((d) => !d.parentAcknowledged)
        .length;
    final adminAttentionCount =
        unsignedDiaryCount +
        pendingPlanCount +
        missingRegisterCount +
        (attendanceWatch.hasAlert ? attendanceWatch.flaggedClassroomIds.length : 0);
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

    final showPageOverlay = _initialLoading || _pageReloading;

    return ScholaPageContainer(
      children: [
        ScholaLoadingOverlay(
          isLoading: showPageOverlay,
          message: 'Loading dashboard workspace...',
          subtitle: 'Syncing calendar events, attendance, and class priorities...',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // 1. Dashboard Welcome Header
        Container(
          padding: EdgeInsets.symmetric(
            horizontal: width >= 640 ? 22 : 16,
            vertical: width >= 640 ? 18 : 14,
          ),
          decoration: BoxDecoration(
            color: p.surface,
            borderRadius: BorderRadius.circular(18),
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
            spacing: 14,
            runSpacing: 12,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 740),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 3,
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
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.6,
                          color: p.isDark
                              ? const Color(0xFFFAFAFA)
                              : const Color(0xFF0F172A),
                        ),
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      isParent
                          ? 'Family Calendar & Child Updates'
                          : 'Today at School',
                      style: TextStyle(
                        fontSize: width >= 640 ? 25 : 22,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.7,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      isParent
                          ? 'View upcoming school dates, daily attendance, and homework notes needing your signature.'
                          : (isTeacher
                                ? 'Your scheduled periods, registers to complete, and lesson plans ready to teach.'
                                : 'Unresolved school tasks, daily attendance health, upcoming events, and curriculum pacing.'),
                      style: TextStyle(fontSize: 13, color: p.textSecondary),
                    ),
                  ],
                ),
              ),
              if (isAdmin || isTeacher)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    PopupMenuButton<String>(
                      enabled: !isBusy,
                      tooltip: 'Daily Quick Actions',
                      color: p.surface,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                        side: BorderSide(color: p.border),
                      ),
                      onSelected: (action) {
                        switch (action) {
                          case 'take_register':
                            PortalNavigator.go(context, '/register');
                            break;
                          case 'log_absence':
                            runDeferredAction(
                              context,
                              moduleKey: 'home_dashboard_dialogs',
                              loadLibrary: home_dialogs.loadLibrary,
                              loadingMessage: 'Opening absence logger...',
                              action: (ctx) =>
                                  home_dialogs.showQuickLogAbsenceDialog(
                                    ctx,
                                    ref,
                                    ecsState,
                                    scope,
                                    role,
                                    user,
                                  ),
                            );
                            break;
                          case 'enroll_learner':
                            ref
                                .read(schoolSetupRequestedTabProvider.notifier)
                                .state = 4;
                            PortalNavigator.go(context, '/setup');
                            break;
                          case 'data_templates':
                            runDeferredAction(
                              context,
                              moduleKey: 'data_entry_templates',
                              loadLibrary: data_entry_templates.loadLibrary,
                              loadingMessage: 'Opening data templates...',
                              action: (ctx) => data_entry_templates
                                  .showDataEntryTemplatesDialog(
                                    context: ctx,
                                    ecs: ecsState,
                                    teacherScope: scope,
                                  ),
                            );
                            break;
                        }
                      },
                      itemBuilder: (_) => [
                        const PopupMenuItem(
                          value: 'take_register',
                          child: Row(
                            children: [
                              Icon(Icons.fact_check_outlined, size: 17),
                              SizedBox(width: 8),
                              Text('Take Register'),
                            ],
                          ),
                        ),
                        const PopupMenuItem(
                          value: 'log_absence',
                          child: Row(
                            children: [
                              Icon(Icons.person_off_outlined, size: 17),
                              SizedBox(width: 8),
                              Text('Log Absence'),
                            ],
                          ),
                        ),
                        if (isAdmin)
                          const PopupMenuItem(
                            value: 'enroll_learner',
                            child: Row(
                              children: [
                                Icon(Icons.person_add_outlined, size: 17),
                                SizedBox(width: 8),
                                Text('Enroll Learner'),
                              ],
                            ),
                          ),
                        const PopupMenuDivider(),
                        const PopupMenuItem(
                          value: 'data_templates',
                          child: Row(
                            children: [
                              Icon(Icons.download_outlined, size: 17),
                              SizedBox(width: 8),
                              Text('Data Templates'),
                            ],
                          ),
                        ),
                      ],
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 9,
                        ),
                        decoration: BoxDecoration(
                          color: p.surfaceSubtle,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.bolt_outlined, size: 16, color: p.primary),
                            const SizedBox(width: 6),
                            Text(
                              'Quick Actions',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: p.textPrimary,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.arrow_drop_down,
                              size: 18,
                              color: p.textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: isBusy
                          ? null
                          : () => runDeferredAction(
                              context,
                              moduleKey: 'data_entry_templates',
                              loadLibrary: data_entry_templates.loadLibrary,
                              loadingMessage: 'Opening data templates...',
                              action: (ctx) => data_entry_templates
                                  .showDataEntryTemplatesDialog(
                                    context: ctx,
                                    ecs: ecsState,
                                    teacherScope: scope,
                                  ),
                            ),
                      icon: const Icon(Icons.download_outlined, size: 16),
                      label: const Text('Data Templates'),
                    ),
                    FilledButton.icon(
                      onPressed:
                          isBusy || (isTeacher && visibleClassrooms.isEmpty)
                          ? null
                          : () => runDeferredAction(
                              context,
                              moduleKey: 'day_events_dialog',
                              loadLibrary: day_events_dialog.loadLibrary,
                              loadingMessage: 'Opening event editor...',
                              action: (ctx) =>
                                  day_events_dialog.showDayEventsCrudDialog(
                                    context: ctx,
                                    ref: ref,
                                    date: selectedCalendarDate,
                                    role: role,
                                    user: user,
                                  ),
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
                          showActionSnackBar(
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

        // 2. KPI Summary Strip (4 columns desktop, 2 columns tablet/mobile)
        const SizedBox(height: 14),
        HomeKpiStrip(
          role: role,
          user: user,
          isParent: isParent,
          isTeacher: isTeacher,
          scope: scope,
          visibleClassrooms: visibleClassrooms,
          visibleSubjects: visibleSubjects,
          visibleEvents: visibleEvents,
          ecsState: ecsState,
          linkedChildren: linkedChildren,
          totalLearners: totalLearners,
          totalClassrooms: totalClassrooms,
          totalTeachers: totalTeachers,
          totalEvents: totalEvents,
          missingRegisterCount: missingRegisterCount,
          attendanceWatch: attendanceWatch,
          p: p,
          onShowUpcomingEvents: () => runDeferredAction(
            context,
            moduleKey: 'home_dashboard_dialogs',
            loadLibrary: home_dialogs.loadLibrary,
            loadingMessage: 'Loading upcoming school events...',
            action: (ctx) => home_dialogs.showUpcomingEventsDrawer(
              ctx,
              ref,
              ecsState,
              visibleEvents,
              role,
              user,
              visibleClassrooms,
              selectedCalendarDate,
            ),
          ),
          onShowFacultyDirectory: () => runDeferredAction(
            context,
            moduleKey: 'home_dashboard_dialogs',
            loadLibrary: home_dialogs.loadLibrary,
            loadingMessage: 'Opening faculty directory...',
            action: (ctx) => home_dialogs.showFacultyDirectoryModal(
              ctx,
              ref,
              ecsState,
            ),
          ),
        ),

        // 3. Role-Scoped Workspace Navigation & Content
        const SizedBox(height: 14),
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
            priorityPanel: HomeParentChildrenSection(
              ecsState: ecsState,
              linkedChildren: linkedChildren,
              isWide: false,
              p: p,
              tr: tr,
              isBusy: isBusy,
              onRunLocked: runLockedAction,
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
                ? ScholaTabLoadingGate(
                    key: const ValueKey('admin_tab_gate'),
                    tabKey: 'admin_${_adminTab.name}',
                    loadingMessage: _adminTabLoadingMessage(_adminTab),
                    isDataLoading:
                        !showPageOverlay && ecsState.hasAnyLoadingScope,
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
                : ScholaTabLoadingGate(
                    key: const ValueKey('teacher_tab_gate'),
                    tabKey: 'teacher_${_teacherTab.name}',
                    loadingMessage: _teacherTabLoadingMessage(_teacherTab),
                    isDataLoading:
                        !showPageOverlay && ecsState.hasAnyLoadingScope,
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
          ),
        ),
      ],
    );
  }

  String _adminTabLoadingMessage(AdminDashboardTab tab) {
    switch (tab) {
      case AdminDashboardTab.overview:
        return 'Loading school overview and calendar...';
      case AdminDashboardTab.insightsHealth:
        return 'Loading insights and curriculum health...';
      case AdminDashboardTab.tools:
        return 'Loading school workspace tools...';
    }
  }

  String _teacherTabLoadingMessage(TeacherDashboardTab tab) {
    switch (tab) {
      case TeacherDashboardTab.workspace:
        return 'Loading today\'s teacher workspace...';
      case TeacherDashboardTab.healthTools:
        return 'Loading syllabus health and teaching tools...';
    }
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
        : '$teacherTodayPeriodCount ${teacherTodayPeriodCount == 1 ? 'period' : 'periods'} ($_teacherDayFilter) · $teacherPendingPlansCount pending ${teacherPendingPlansCount == 1 ? 'lesson' : 'lessons'} · $avgCoverage% coverage';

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
                  onChanged: (tab) {
                    setState(() => _adminTab = tab);
                    if (tab == AdminDashboardTab.insightsHealth) {
                      unawaited(
                        ref
                            .read(schoolEcsProvider.notifier)
                            .ensureWorkspaceAllLoaded(),
                      );
                    }
                  },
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
                  onChanged: (tab) {
                    setState(() => _teacherTab = tab);
                    if (tab == TeacherDashboardTab.healthTools) {
                      final notifier = ref.read(schoolEcsProvider.notifier);
                      unawaited(notifier.ensureSchemesLoaded());
                      unawaited(notifier.ensureAssessmentsLoaded());
                    }
                  },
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
          priorityPanel: HomeAdminAttentionCard(
            ecsState: ecsState,
            checklistExpanded: _checklistExpanded,
            onToggleChecklist: () =>
                setState(() => _checklistExpanded = !_checklistExpanded),
            p: p,
          ),
          isParent: false,
        );
      case AdminDashboardTab.insightsHealth:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DeferredRouteView(
              moduleKey: 'admin_ai_briefing',
              loadLibrary: admin_ai_briefing.loadLibrary,
              builder: (_) =>
                  admin_ai_briefing.AdminAiBriefingCard(ecsState: ecsState),
            ),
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
        return HomeToolsDirectoryCard(
          role: role,
          width: width,
          isAdmin: true,
          p: p,
        );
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
          priorityPanel: HomeTeacherWorkspaceSection(
            ecsState: ecsState,
            scope: scope,
            isWide: false,
            p: p,
            teacherDayFilter: _teacherDayFilter,
            onDayFilterChanged: (d) => setState(() => _teacherDayFilter = d),
            isBusy: isBusy,
            onRunLocked: runLockedAction,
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
            HomeToolsDirectoryCard(
              role: role,
              width: width,
              isAdmin: false,
              p: p,
            ),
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

}
