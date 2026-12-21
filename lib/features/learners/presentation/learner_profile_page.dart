import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../app/router.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/teacher_scope.dart';
import '../../../core/i18n/i18n.dart';
import '../../../core/platform/web_io.dart';
import '../../../core/utils/print_report.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/archive_confirm_dialog.dart';
import '../../../core/widgets/lottie_loading_widgets.dart';
import '../../assessment_books/domain/cbe_assessment_book_system.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../domain/learner.dart';
import '../domain/learner_longitudinal_system.dart';
import 'widgets/learner_profile_dialogs.dart';
import 'widgets/learner_profile_section_cards.dart';

class LearnerProfilePage extends ConsumerStatefulWidget {
  const LearnerProfilePage({super.key, required this.learnerId});

  final String learnerId;

  @override
  ConsumerState<LearnerProfilePage> createState() => _LearnerProfilePageState();
}

class _LearnerProfilePageState extends ConsumerState<LearnerProfilePage>
    with BusyActionMixin {
  TimeframePreset _preset = TimeframePreset.sinceRegistration;
  String? _customFrom;
  String? _customTo;
  String _timelineFilter = 'all';
  String _sectionSegment = 'all';
  bool _initialLoading = true;
  bool _pageDataLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadLearnerData(widget.learnerId);
    });
  }

  @override
  void didUpdateWidget(covariant LearnerProfilePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.learnerId != widget.learnerId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadLearnerData(widget.learnerId);
      });
    }
  }

  Future<void> _loadLearnerData(
    String learnerId, {
    bool forceRefresh = false,
  }) async {
    if (!_initialLoading && mounted) {
      setState(() => _pageDataLoading = true);
    }
    try {
      final notifier = ref.read(schoolEcsProvider.notifier);
      await Future.wait([
        notifier.ensureLearnersLoaded(forceRefresh: forceRefresh),
        notifier.ensureExitedLearnersLoaded(forceRefresh: forceRefresh),
      ]);
      final current = ref.read(schoolEcsProvider);
      final learner = current.findAnyLearnerById(learnerId);
      final clsId = learner?.classroomId;
      await Future.wait([
        notifier.ensureSchemesLoaded(
          classroomId: clsId,
          forceRefresh: forceRefresh,
        ),
        notifier.ensureAssessmentsLoaded(
          learnerIds: [learnerId],
          forceRefresh: forceRefresh,
        ),
        notifier.ensureDiaryLoaded(
          classroomId: clsId,
          forceRefresh: forceRefresh,
        ),
        notifier.ensureAttendanceLoaded(
          classroomId: clsId,
          forceRefresh: forceRefresh,
        ),
        notifier.ensureTimetableLoaded(
          classroomId: clsId,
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

  Future<void> _pickCustomDateRange(LearnerEntity learner) async {
    final todayStr = LearnerLongitudinalSystem.dynamicToday();
    final nowDate = DateTime.tryParse(todayStr) ?? DateTime.now();
    final initialStart =
        DateTime.tryParse(_customFrom ?? learner.registeredAt) ??
            DateTime(nowDate.year, 1, 1);
    final initialEnd = DateTime.tryParse(_customTo ?? todayStr) ?? nowDate;

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(nowDate.year + 4, 12, 31),
      initialDateRange: DateTimeRange(
        start: initialStart.isAfter(initialEnd) ? initialEnd : initialStart,
        end: initialEnd,
      ),
    );
    if (picked == null) return;

    String fmt(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    setState(() {
      _preset = TimeframePreset.custom;
      _customFrom = fmt(picked.start);
      _customTo = fmt(picked.end);
    });
  }

  String tr(String en) => translate(ref.read(langProvider), en);

  @override
  Widget build(BuildContext context) {
    ref.watch(langProvider); // rebuild when the language changes
    final p = context.schola;
    final user = ref.watch(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final ecs = ref.watch(schoolEcsProvider);
    final selectedParentChildId = ref.watch(selectedParentLearnerIdProvider);

    final effectiveLearnerId = role == PortalRole.parent &&
            (user?.linkedLearnerIds.isNotEmpty ?? false)
        ? (user!.linkedLearnerIds.contains(widget.learnerId)
            ? widget.learnerId
            : (selectedParentChildId != null &&
                    user.linkedLearnerIds.contains(selectedParentChildId)
                ? selectedParentChildId
                : user.linkedLearnerIds.first))
        : widget.learnerId;

    final scope = TeacherScope.resolve(ecs, role: role, user: user);
    final allowedSubjectIds =
        role == PortalRole.teacher ? scope.assignedSubjectIds : null;

    final report = LearnerLongitudinalSystem.buildReport(
      ecs,
      effectiveLearnerId,
      role,
      LearnerTimeframe(
        preset: _preset,
        fromDate: _customFrom,
        toDate: _customTo,
      ),
      allowedSubjectIds: allowedSubjectIds,
    );
    final activeWidgets = LearnerLongitudinalSystem.getWidgetsForRole(ecs, role);

    final showPageOverlay =
        _initialLoading || _pageDataLoading || ecs.hasAnyLoadingScope;

    if (report == null) {
      if (showPageOverlay) {
        return const ScholaPageContainer(
          children: [
            Padding(
              padding: EdgeInsets.symmetric(vertical: 48, horizontal: 24),
              child: ScholaLottiePlaceholder(
                title: 'Loading learner profile...',
                subtitle:
                    'Restoring assessments, diary, and attendance records...',
              ),
            ),
          ],
        );
      }
      return ScholaPageContainer(
        children: [
          ScholaEmptyState(
            icon: Icons.person_search_outlined,
            title: 'Learner record not found',
            message:
                'This learner profile could not be loaded or may have been archived.',
            action: FilledButton.icon(
              onPressed: () => PortalNavigator.go(context, '/learners'),
              icon: const Icon(Icons.arrow_back, size: 15),
              label: const Text('Return to Learners'),
            ),
          ),
        ],
      );
    }

    if (role == PortalRole.teacher && !scope.canViewLearner(report.learner)) {
      return ScholaPageContainer(
        children: [
          ScholaEmptyState(
            icon: Icons.lock_outline,
            title: 'Access restricted',
            message: scope.hasTeacherProfile
                ? 'You can only view learner profiles for classes/streams where you are the assigned class teacher.'
                : 'Your account is not linked to an active teacher profile.',
            action: FilledButton.icon(
              onPressed: () => PortalNavigator.go(context, '/learners'),
              icon: const Icon(Icons.arrow_back, size: 15),
              label: const Text('Return to Learners'),
            ),
          ),
        ],
      );
    }

    final exitedRecord = ecs.findExitedLearnerById(report.learner.id);
    final classroom = ecs.classrooms
        .where((c) => c.id == report.learner.classroomId)
        .firstOrNull;
    final location = report.learner.locationId == null
        ? null
        : ecs.locations
            .where((loc) => loc.id == report.learner.locationId)
            .firstOrNull;
    final classTeacher = classroom?.classTeacherId == null
        ? null
        : ecs.teachers
            .where((t) => t.id == classroom!.classTeacherId)
            .firstOrNull;
    final teacherId = role == PortalRole.teacher
        ? (scope.resolvedTeacherId ?? '')
        : (user?.teacherId ?? ecs.teachers.firstOrNull?.id ?? 'tch_amara');
    final learnerFields = ecs.dynamicFields
        .where(
          (f) => f.targetEntityType == EntityType.learner && f.isVisibleTo(role),
        )
        .toList();

    bool matchesSegment(PageWidgetId id) {
      switch (_sectionSegment) {
        case 'overview':
          return id == PageWidgetId.learnerOverview ||
              id == PageWidgetId.learnerEnrollment ||
              id == PageWidgetId.learnerTimetable;
        case 'assessments':
          return id == PageWidgetId.learnerAssessments;
        case 'diary':
          return id == PageWidgetId.learnerDiary;
        case 'attendance':
          return id == PageWidgetId.learnerAttendance;
        case 'timeline':
          return id == PageWidgetId.learnerTimeline;
        default:
          return true;
      }
    }

    final visibleWidgets =
        activeWidgets.where((w) => matchesSegment(w.id)).toList();

    return ScholaPageContainer(
      children: [
        ScholaLoadingOverlay(
          isLoading: showPageOverlay,
          message: 'Loading learner profile...',
          subtitle:
              'Syncing longitudinal assessments, diary, and attendance...',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScholaCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.start,
                spacing: 16,
                runSpacing: 12,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () =>
                              PortalNavigator.go(context, '/learners'),
                          icon: const Icon(Icons.arrow_back, size: 15),
                          label: const Text('Back'),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${report.learner.admissionNo} · ${classroom?.name ?? exitedRecord?.previousClassroomName ?? ''}${location != null ? ' · ${location.name}' : ''} · Class Teacher: ${classTeacher?.name ?? 'Unassigned'} · Reg ${report.learner.registeredAt}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textMuted,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                report.learner.name,
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                              if (exitedRecord != null) ...[
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    ScholaBadge(
                                      label: exitedRecord.isGraduated
                                          ? 'Graduated · Class of ${exitedRecord.exitYear}'
                                          : 'Transferred · ${exitedRecord.exitYear}',
                                      foreground: exitedRecord.isGraduated
                                          ? p.primary
                                          : p.indigo,
                                      background: exitedRecord.isGraduated
                                          ? p.primarySoftBg
                                          : p.indigoSoftBg,
                                      borderColor: exitedRecord.isGraduated
                                          ? p.primarySoftBorder
                                          : p.indigoSoftBorder,
                                      icon: exitedRecord.isGraduated
                                          ? Icons.workspace_premium_outlined
                                          : Icons.swap_horiz_outlined,
                                    ),
                                    if (exitedRecord.destinationSchool != null)
                                      Text(
                                        'Destination: ${exitedRecord.destinationSchool}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: p.textSecondary,
                                        ),
                                      ),
                                    Text(
                                      exitedRecord.exitReason,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: p.textMuted,
                                      ),
                                    ),
                                    if (role == PortalRole.admin)
                                      OutlinedButton.icon(
                                        onPressed: isBusy
                                            ? null
                                            : () => runLockedAction(() async {
                                                final conflict = await ref
                                                    .read(
                                                      schoolEcsProvider
                                                          .notifier,
                                                    )
                                                    .restoreExitedLearnerToActive(
                                                      learnerId:
                                                          exitedRecord.id,
                                                    );
                                                if (!context.mounted) return;
                                                if (conflict != null) {
                                                  showActionSnackBar(
                                                    context,
                                                    kind: ActionFeedbackKind
                                                        .warning,
                                                    message: conflict.message,
                                                  );
                                                  return;
                                                }
                                                showActionSnackBar(
                                                  context,
                                                  kind: ActionFeedbackKind
                                                      .success,
                                                  message:
                                                      '${report.learner.name} re-enrolled to active learners.',
                                                );
                                              }),
                                        icon: const Icon(
                                          Icons.restore_outlined,
                                          size: 15,
                                        ),
                                        label: const Text('Re-enroll to Active'),
                                      ),
                                  ],
                                ),
                              ] else if (role == PortalRole.admin &&
                                  classroom != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(6),
                                    onTap: () => PortalNavigator.go(
                                      context,
                                      '/classrooms/${classroom.id}',
                                    ),
                                    child: ScholaBadge(
                                      label:
                                          'Inspect ${classroom.name} Analytics',
                                      foreground: p.primary,
                                      background: p.primarySoftBg,
                                      borderColor: p.primarySoftBorder,
                                      icon: Icons.class_outlined,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => showLearnerExportReportDialog(
                          context,
                          ecs,
                          report,
                          allowedSubjectIds: allowedSubjectIds,
                        ),
                        icon: const Icon(Icons.description_outlined, size: 16),
                        label: Text(tr('Export Report')),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          final cbe = buildLearnerCbeReport(
                            ecs,
                            report.learner.id,
                            allowedSubjectIds: allowedSubjectIds,
                          );
                          printHtml(
                            cbe != null
                                ? buildCbeTermReportHtml(
                                    ecs,
                                    cbe,
                                    longitudinalReport: report,
                                    allowedSubjectIds: allowedSubjectIds,
                                  )
                                : markdownToPrintableHtml(
                                    LearnerReportFormatter.toMarkdown(
                                      ecs,
                                      report,
                                      allowedSubjectIds: allowedSubjectIds,
                                    ),
                                    title:
                                        'Term Progress Report · ${report.learner.name}',
                                  ),
                          );
                        },
                        icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                        label: Text(tr('Print / Save as PDF')),
                      ),
                      if (role == PortalRole.admin) ...[
                        FilledButton.icon(
                          onPressed: () => showLearnerEditDialog(
                            context,
                            ref,
                            report.learner,
                            learnerFields.where((f) => !f.archived).toList(),
                            role,
                            ecs.locations,
                            classrooms: ecs.classrooms,
                            exitedRecord: exitedRecord,
                            defaultExitYear: ecs.activeAcademicYear,
                          ),
                          icon: const Icon(Icons.edit_outlined, size: 16),
                          label: const Text('Edit Details'),
                        ),
                        if (exitedRecord == null)
                          OutlinedButton.icon(
                            onPressed: isBusy
                                ? null
                                : () => runLockedAction(() async {
                                    final reason =
                                        await showProtectedArchiveDialog(
                                      context: context,
                                      entityLabel: 'Learner',
                                      recordName:
                                          '${report.learner.name} (${report.learner.admissionNo})',
                                      confirmationToken:
                                          report.learner.admissionNo,
                                      archiveCollection: 'archived_learners',
                                      impactSummary:
                                          'Moves this learner to the Archive while keeping past scores, diary notes, and attendance safe.',
                                    );
                                    if (reason == null || !context.mounted) {
                                      return;
                                    }
                                    await ref
                                        .read(schoolEcsProvider.notifier)
                                        .archiveLearner(
                                          report.learner.id,
                                          reason: reason,
                                        );
                                    if (!context.mounted) return;
                                    showActionSnackBar(
                                      context,
                                      kind: ActionFeedbackKind.info,
                                      message:
                                          'Learner "${report.learner.name}" moved to Archive.',
                                    );
                                    PortalNavigator.go(context, '/learners');
                                  }),
                            icon: Icon(
                              Icons.archive_outlined,
                              size: 16,
                              color: p.warning,
                            ),
                            label: const Text('Archive'),
                          ),
                        OutlinedButton.icon(
                          onPressed: () => showLearnerConfigureWidgetsDialog(context),
                          icon: const Icon(Icons.tune, size: 16),
                          label: const Text('Page Sections'),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Divider(height: 1, color: p.divider),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Time Period:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: p.textSecondary,
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ScholaSegmentedSwitch<TimeframePreset>(
                      compact: true,
                      selected: _preset,
                      onChanged: (presetVal) {
                        if (presetVal == TimeframePreset.custom) {
                          _pickCustomDateRange(report.learner);
                        } else {
                          setState(() => _preset = presetVal);
                        }
                      },
                      options: TimeframePreset.values
                          .map(
                            (tp) => ScholaSegmentOption(
                              value: tp,
                              label: tp == TimeframePreset.custom &&
                                      _preset == TimeframePreset.custom &&
                                      _customFrom != null &&
                                      _customTo != null
                                  ? 'Custom ($_customFrom -> $_customTo)'
                                  : tp.label,
                            ),
                          )
                          .toList(),
                    ),
                  ),
                  Text(
                    '${report.fromDate} -> ${report.toDate} · ${visibleWidgets.length} sections for ${role.label}',
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Section:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: p.textSecondary,
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ScholaSegmentedSwitch<String>(
                      compact: true,
                      selected: _sectionSegment,
                      onChanged: (seg) => setState(() => _sectionSegment = seg),
                      options: const [
                        ScholaSegmentOption(value: 'all', label: 'All Sections'),
                        ScholaSegmentOption(
                          value: 'overview',
                          label: 'Overview & Timetable',
                        ),
                        ScholaSegmentOption(
                          value: 'assessments',
                          label: 'Academic & Charts',
                        ),
                        ScholaSegmentOption(
                          value: 'diary',
                          label: 'Diary & Reading',
                        ),
                        ScholaSegmentOption(
                          value: 'attendance',
                          label: 'Attendance',
                        ),
                        ScholaSegmentOption(
                          value: 'timeline',
                          label: 'History',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ScholaTabLoadingGate(
          tabKey: 'learner_seg_$_sectionSegment',
          loadingMessage: _profileSegmentLoadingMessage(_sectionSegment),
          isDataLoading: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (visibleWidgets.isEmpty)
                ScholaEmptyState(
                  icon: Icons.layers_clear_outlined,
                  title: 'No sections match this filter',
                  message: _sectionSegment == 'all'
                      ? 'All profile sections are currently hidden for ${role.label}.'
                      : 'This profile section is empty or hidden for ${role.label}.',
                  action: _sectionSegment != 'all'
                      ? OutlinedButton.icon(
                          onPressed: () =>
                              setState(() => _sectionSegment = 'all'),
                          icon: const Icon(Icons.filter_alt_off_outlined, size: 15),
                          label: const Text('Show All Sections'),
                        )
                      : null,
                )
              else
                ...visibleWidgets.map(
                  (w) => buildLearnerProfileSectionWidget(
                    context,
                    ref,
                    w.id,
                    ecs,
                    report,
                    role,
                    scope,
                    teacherId,
                    learnerFields,
                    p,
                    timelineFilter: _timelineFilter,
                    onTimelineFilterChanged: (cat) =>
                        setState(() => _timelineFilter = cat),
                    isBusy: isBusy,
                    onRunLocked: runLockedAction,
                    tr: tr,
                    onEditLearner: role == PortalRole.admin
                        ? () => showLearnerEditDialog(
                              context,
                              ref,
                              report.learner,
                              learnerFields.where((f) => !f.archived).toList(),
                              role,
                              ecs.locations,
                              classrooms: ecs.classrooms,
                              exitedRecord: exitedRecord,
                              defaultExitYear: ecs.activeAcademicYear,
                            )
                        : null,
                  ),
                ),
            ],
          ),
        ),
            ],
          ),
        ),
      ],
    );
  }

  String _profileSegmentLoadingMessage(String segment) {
    switch (segment) {
      case 'overview':
        return 'Loading learner overview and timetable...';
      case 'assessments':
        return 'Loading academic mastery charts...';
      case 'diary':
        return 'Loading school diary and reading log...';
      case 'attendance':
        return 'Loading attendance history...';
      case 'timeline':
        return 'Loading longitudinal timeline and audit...';
      default:
        return 'Loading all learner profile sections...';
    }
  }
}
