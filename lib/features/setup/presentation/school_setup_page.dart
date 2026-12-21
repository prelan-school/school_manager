import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../app/router.dart';
import '../../../core/ecs/csv_imports.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/uniqueness_engine.dart';
import '../../../core/platform/web_io.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/annual_rollover_dialog.dart';
import '../../../core/widgets/archive_confirm_dialog.dart';
import '../../../core/widgets/csv_import_dialog.dart';
import '../../../core/widgets/data_entry_templates_dialog.dart';
import '../../../core/widgets/lottie_loading_widgets.dart';
import '../../../core/widgets/reusable_catalog_pickers.dart';
import '../../learners/domain/learner.dart';
import 'widgets/school_setup_people_dialogs.dart';
import 'widgets/school_setup_structure_dialogs.dart';
import 'widgets/school_setup_years_archive_tabs.dart';

class SchoolSetupPage extends ConsumerStatefulWidget {
  const SchoolSetupPage({super.key});

  @override
  ConsumerState<SchoolSetupPage> createState() => _SchoolSetupPageState();
}

class _SchoolSetupPageState extends ConsumerState<SchoolSetupPage>
    with BusyActionMixin {
  int _activeTab =
      0; // 0: Checklist, 1: Subjects, 2: Classrooms, 3: Teachers, 4: Learners, 5: Archive Vault
  bool _showAllStaticGrades = true;
  SchoolIntegrityReport? _lastIntegrityReport;
  String _learnerCohort = 'enrolled';
  String _exitedYearFilter = 'ALL';
  bool _initialLoading = true;
  bool _pageDataLoading = false;

  @override
  void initState() {
    super.initState();
    final requestedTab = ref.read(schoolSetupRequestedTabProvider);
    if (requestedTab != null && requestedTab >= 0 && requestedTab <= 7) {
      _activeTab = requestedTab;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (ref.read(schoolSetupRequestedTabProvider) != null) {
        ref.read(schoolSetupRequestedTabProvider.notifier).state = null;
      }
      _loadSetupData();
    });
  }

  Future<void> _loadSetupData({bool forceRefresh = false}) async {
    if (!_initialLoading && mounted) {
      setState(() => _pageDataLoading = true);
    }
    try {
      final notifier = ref.read(schoolEcsProvider.notifier);
      await Future.wait([
        notifier.ensureCatalogLoaded(forceRefresh: forceRefresh),
        notifier.ensureLearnersLoaded(forceRefresh: forceRefresh),
        notifier.ensureExitedLearnersLoaded(forceRefresh: forceRefresh),
        notifier.ensureArchivesLoaded(forceRefresh: forceRefresh),
        notifier.ensureAnnualRolloversLoaded(forceRefresh: forceRefresh),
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
    final ecsState = ref.watch(schoolEcsProvider);
    final notifier = ref.read(schoolEcsProvider.notifier);
    final requestedTab = ref.watch(schoolSetupRequestedTabProvider);
    if (requestedTab != null &&
        requestedTab >= 0 &&
        requestedTab <= 7 &&
        requestedTab != _activeTab) {
      _activeTab = requestedTab;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          ref.read(schoolSetupRequestedTabProvider.notifier).state = null;
        }
      });
    }

    final hasSubjects = ecsState.subjects.isNotEmpty;
    final hasClassrooms = ecsState.classrooms.isNotEmpty;
    final hasTeachers = ecsState.teachers.isNotEmpty;
    final hasLearners = ecsState.activeLearners.isNotEmpty;
    final hasLocations = ecsState.locations.isNotEmpty;

    final completedSteps = [
      hasSubjects,
      hasClassrooms,
      hasTeachers,
      hasLearners,
      hasLocations,
    ].where((c) => c).length;
    final progress = completedSteps / 5.0;

    final showPageOverlay =
        _initialLoading || _pageDataLoading || ecsState.hasAnyLoadingScope;

    return ScholaPageContainer(
      children: [
        ScholaLoadingOverlay(
          isLoading: showPageOverlay,
          message: 'Loading school setup & directories...',
          subtitle:
              'Syncing subjects, classrooms, faculty, learners, and archives...',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScholaSectionHeader(
          title: 'School Setup & Onboarding',
          subtitle:
              'Configure subjects, classrooms, faculty, enrolled learners, and protected archive recovery.',
          actions: [
            OutlinedButton.icon(
              onPressed: isBusy
                  ? null
                  : () => showDataEntryTemplatesDialog(
                      context: context,
                      ecs: ecsState,
                    ),
              icon: const Icon(Icons.download_outlined, size: 16),
              label: const Text('Templates'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ScholaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                runSpacing: 6,
                children: [
                  Text(
                    'School Deployment Readiness',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  ScholaBadge(
                    label:
                        '$completedSteps of 5 Complete · ${(progress * 100).round()}%',
                    foreground: progress == 1.0 ? p.success : p.primary,
                    background: progress == 1.0
                        ? p.successSoftBg
                        : p.primarySoftBg,
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: progress,
                  minHeight: 8,
                  backgroundColor: p.surfaceMuted,
                  color: progress == 1.0 ? p.success : p.primary,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Follow the checklist below to configure your school subjects, classrooms, faculty, enrolled learners, and catchment zones.',
                style: TextStyle(fontSize: 12.5, color: p.textSecondary),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ScholaSegmentedSwitch<int>(
              selected: _activeTab,
              onChanged: (idx) => setState(() => _activeTab = idx),
              options: [
                const ScholaSegmentOption(
                  value: 0,
                  label: 'Setup Checklist',
                  icon: Icons.checklist_outlined,
                ),
                ScholaSegmentOption(
                  value: 1,
                  label: 'Subjects (${ecsState.subjects.length})',
                  icon: Icons.menu_book_outlined,
                ),
                ScholaSegmentOption(
                  value: 2,
                  label: 'Classrooms (${ecsState.classrooms.length})',
                  icon: Icons.class_outlined,
                ),
                ScholaSegmentOption(
                  value: 3,
                  label: 'Teachers (${ecsState.teachers.length})',
                  icon: Icons.person_outline,
                ),
                ScholaSegmentOption(
                  value: 4,
                  label: 'Learners (${ecsState.activeLearners.length})',
                  icon: Icons.groups_outlined,
                ),
                ScholaSegmentOption(
                  value: 5,
                  label: 'Archive Vault (${ecsState.totalArchivedCount})',
                  icon: Icons.inventory_2_outlined,
                ),
                ScholaSegmentOption(
                  value: 6,
                  label: 'Academic Years (${ecsState.academicYears.length})',
                  icon: Icons.calendar_month_outlined,
                ),
                ScholaSegmentOption(
                  value: 7,
                  label:
                      'Content Codes (${ecsState.learningResources.length + ecsState.assessmentMethods.length + ecsState.curriculumTags.length + ecsState.rubricDescriptors.length})',
                  icon: Icons.fact_check_outlined,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),
        ScholaTabLoadingGate(
          tabKey: 'setup_tab_$_activeTab',
          loadingMessage: _setupTabLoadingMessage(_activeTab),
          isDataLoading: false,
          child: switch (_activeTab) {
            1 => _buildSubjectsTab(context, ecsState, notifier),
            2 => _buildClassroomsTab(context, ecsState, notifier),
            3 => _buildTeachersTab(context, ecsState, notifier),
            4 => _buildLearnersTab(context, ecsState, notifier),
            5 => SchoolSetupArchiveVaultTab(
              ecs: ecsState,
              notifier: notifier,
              isBusy: isBusy,
              onRunLocked: runLockedAction,
            ),
            6 => SchoolSetupAcademicYearsTab(
              ecs: ecsState,
              notifier: notifier,
              isBusy: isBusy,
              onRunLocked: runLockedAction,
            ),
            7 => const ReusableCatalogRegistryView(allowDelete: true),
            _ => _buildChecklistTab(context, ecsState, notifier),
          },
        ),
            ],
          ),
        ),
      ],
    );
  }

  String _setupTabLoadingMessage(int tabIndex) {
    switch (tabIndex) {
      case 1:
        return 'Loading subjects & learning areas...';
      case 2:
        return 'Loading classroom streams & rooms...';
      case 3:
        return 'Loading teachers & staff assignments...';
      case 4:
        return 'Loading learner roster & admissions...';
      case 5:
        return 'Loading protected archive vault...';
      case 6:
        return 'Loading academic years & rollover history...';
      case 7:
        return 'Loading reusable content codes & rubrics...';
      default:
        return 'Loading school deployment checklist...';
    }
  }

  Widget _buildChecklistTab(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
  ) {
    return Column(
      children: [
        _checkStep(
          context: context,
          stepNumber: 1,
          title: 'Curriculum Subjects',
          subtitle:
              'Add subjects taught at the school (e.g. Mathematics, English, Kiswahili, Science).',
          isDone: ecs.subjects.isNotEmpty,
          actionLabel: 'Manage Subjects',
          onTap: () => setState(() => _activeTab = 1),
        ),
        _checkStep(
          context: context,
          stepNumber: 2,
          title: 'Classrooms & Grade Streams',
          subtitle:
              'Define class streams and allocate classroom codes (e.g. Grade 5A — Acacia).',
          isDone: ecs.classrooms.isNotEmpty,
          actionLabel: 'Manage Classrooms',
          onTap: () => setState(() => _activeTab = 2),
        ),
        _checkStep(
          context: context,
          stepNumber: 3,
          title: 'Faculty Teachers & Class Teachers',
          subtitle:
              'Register teachers with subject specialties and assign homeroom class teachers.',
          isDone: ecs.teachers.isNotEmpty,
          actionLabel: 'Manage Teachers',
          onTap: () => setState(() => _activeTab = 3),
        ),
        _checkStep(
          context: context,
          stepNumber: 4,
          title: 'Learner Enrollment & Parent Linking',
          subtitle: 'Add learners one by one or import in bulk via CSV format.',
          isDone: ecs.activeLearners.isNotEmpty,
          actionLabel: 'Manage Learners',
          onTap: () => setState(() => _activeTab = 4),
        ),
        _checkStep(
          context: context,
          stepNumber: 5,
          title: 'Transport Catchment Zones',
          subtitle:
              'Configure school bus and pickup routes for guardian families.',
          isDone: ecs.locations.isNotEmpty,
          actionLabel: 'Families & Zones',
          onTap: () => PortalNavigator.go(context, '/parents'),
        ),
        const SizedBox(height: 4),
        _buildIntegrityAuditCard(context, ecs, notifier),
      ],
    );
  }

  Widget _buildIntegrityAuditCard(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
  ) {
    final p = context.schola;
    final report =
        _lastIntegrityReport ?? UniquenessRegistry.auditWorkspace(ecs);

    return ScholaCard(
      borderColor: report.isClean ? p.border : p.warningBorder,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    report.isClean
                        ? Icons.verified_user_outlined
                        : Icons.warning_amber_outlined,
                    size: 20,
                    color: report.isClean ? p.primary : p.warning,
                  ),
                  const SizedBox(width: 8),
                  Text(
                    'Data Uniqueness & Integrity Audit',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ScholaBadge(
                    label: report.isClean
                        ? 'Clean · ${report.checkedRecordsCount} Checked'
                        : '${report.duplicateGroups.length} Duplicate Group(s)',
                    foreground: report.isClean ? p.success : p.warning,
                    background: report.isClean
                        ? p.successSoftBg
                        : p.warningSoftBg,
                  ),
                  FilledButton.icon(
                    onPressed: isBusy
                        ? null
                        : () => runLockedAction(() async {
                            await Future.wait([
                              notifier.ensureCatalogLoaded(forceRefresh: true),
                              notifier.ensureLearnersLoaded(forceRefresh: true),
                              notifier.ensureExitedLearnersLoaded(
                                forceRefresh: true,
                              ),
                              notifier.ensureArchivesLoaded(forceRefresh: true),
                              notifier.ensureSchemesLoaded(
                                forceRefresh: true,
                              ),
                              notifier.ensureLessonPlansLoaded(
                                academicYear: ecs.activeAcademicYear,
                                forceRefresh: true,
                              ),
                            ]);
                            final auditReport =
                                await notifier.auditWorkspaceIntegrity();
                            if (!mounted) return;
                            setState(() {
                              _lastIntegrityReport = auditReport;
                            });
                            if (!context.mounted) return;
                            showActionSnackBar(
                              context,
                              kind: auditReport.isClean
                                  ? ActionFeedbackKind.success
                                  : ActionFeedbackKind.warning,
                              message: auditReport.isClean
                                  ? 'Audited ${auditReport.checkedRecordsCount} records with zero duplicate identifiers.'
                                  : 'Audited ${auditReport.checkedRecordsCount} records and flagged ${auditReport.duplicateGroups.length} duplicate group(s) for review.',
                            );
                          }),
                    icon: const Icon(Icons.fact_check_outlined, size: 16),
                    label: const Text('Scan & Audit'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Checks loaded records across learners, staff, classes, subjects, schedules, schemes, lesson plans, and catalogs for duplicate identifiers.',
            style: TextStyle(fontSize: 12.5, color: p.textSecondary),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _auditMetricTile(
                context,
                label: 'Records Audited',
                value: '${report.checkedRecordsCount}',
              ),
              _auditMetricTile(
                context,
                label: 'Duplicate Groups',
                value: '${report.duplicateGroups.length}',
                highlightWarning: !report.isClean,
              ),
            ],
          ),
          if (report.duplicateGroups.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              'Legacy Duplicate Identifiers Detected',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: p.warning,
              ),
            ),
            const SizedBox(height: 6),
            ...report.duplicateGroups.map(
              (group) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.warningSoftBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: p.warningBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${_integrityEntityLabel(group.entityType)}: ${group.displayValue}',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          if (group.includesArchived)
                            ScholaBadge(
                              label: 'Includes Archived',
                              foreground: p.warning,
                              background: p.surface,
                            ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Conflicting records: ${group.recordLabels.join('  |  ')}',
                        style: TextStyle(fontSize: 12, color: p.textSecondary),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _auditMetricTile(
    BuildContext context, {
    required String label,
    required String value,
    bool highlightWarning = false,
  }) {
    final p = context.schola;
    return Container(
      constraints: const BoxConstraints(minWidth: 150),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: highlightWarning ? p.warningSoftBg : p.surfaceSubtle,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: highlightWarning ? p.warningBorder : p.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 11, color: p.textMuted)),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: highlightWarning ? p.warning : p.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }

  String _integrityEntityLabel(String entityType) => switch (entityType) {
    'learner' => 'Learner ADM',
    'subject' => 'Subject Code',
    'learning_resource' => 'Learning Resource',
    'assessment_method' => 'Assessment Method',
    'curriculum_tag' => 'Competency / Value / PCI',
    'teacher' => 'Staff Email',
    'classroom' => 'Classroom Stream',
    'location' => 'Catchment Zone',
    'schedule_day' => 'Schedule Day',
    'scheme_strand' => 'Scheme Strand',
    'scheme_substrand' => 'Scheme Substrand',
    'lesson_plan' => 'Lesson Plan',
    'component_schema' => 'Custom Schema Field',
    _ => entityType,
  };

  Widget _checkStep({
    required BuildContext context,
    required int stepNumber,
    required String title,
    required String subtitle,
    required bool isDone,
    required String actionLabel,
    required VoidCallback onTap,
  }) {
    final p = context.schola;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ScholaCard(
        padding: const EdgeInsets.all(16),
        borderColor: isDone ? p.successBorder : p.border,
        child: Row(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isDone ? p.successSoftBg : p.surfaceMuted,
                border: Border.all(color: isDone ? p.successBorder : p.border),
              ),
              child: Icon(
                isDone ? Icons.check : Icons.circle_outlined,
                color: isDone ? p.success : p.textMuted,
                size: 18,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Step $stepNumber: $title',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            OutlinedButton(
              onPressed: isBusy ? null : onTap,
              child: Text(actionLabel),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSubjectsTab(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
  ) {
    final p = context.schola;
    return ScholaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                'Curriculum Subjects',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              FilledButton.icon(
                onPressed: isBusy
                    ? null
                    : () => showSubjectFormDialog(context, notifier, null),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Subject'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (ecs.subjects.isEmpty)
            ScholaEmptyState(
              icon: Icons.menu_book_outlined,
              title: 'No curriculum subjects yet',
              message:
                  'Add the subjects offered at your school to unlock schemes and assessments.',
              action: FilledButton.icon(
                onPressed: isBusy
                    ? null
                    : () => showSubjectFormDialog(context, notifier, null),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add First Subject'),
              ),
            )
          else
            ...ecs.subjects.map(
              (subj) => Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ScholaCard(
                  padding: const EdgeInsets.all(12),
                  radius: 10,
                  color: p.surfaceSubtle,
                  child: Row(
                    children: [
                      ScholaBadge(
                        label: subj.code,
                        foreground: p.primary,
                        background: p.primarySoftBg,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          subj.name,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.edit_outlined,
                          size: 18,
                          color: p.textSecondary,
                        ),
                        onPressed: isBusy
                            ? null
                            : () => showSubjectFormDialog(context, notifier, subj),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.archive_outlined,
                          size: 18,
                          color: p.warning,
                        ),
                        tooltip: 'Archive Subject',
                        onPressed: isBusy
                            ? null
                            : () => runLockedAction(() async {
                                final reason = await showProtectedArchiveDialog(
                                  context: context,
                                  entityLabel: 'Subject',
                                  recordName: '${subj.code}: ${subj.name}',
                                  confirmationToken: subj.code,
                                  archiveCollection: 'archived_subjects',
                                  impactSummary:
                                      'Moves this subject to the Archive Vault while keeping existing assessment & strand links.',
                                );
                                if (reason == null || !context.mounted) {
                                  return;
                                }
                                await notifier.archiveSubject(
                                  subj.id,
                                  reason: reason,
                                );
                                if (!context.mounted) {
                                  return;
                                }
                                showActionSnackBar(
                                  context,
                                  kind: ActionFeedbackKind.info,
                                  message:
                                      'Subject "${subj.name}" moved to Archive Vault.',
                                );
                              }),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildClassroomsTab(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
  ) {
    final p = context.schola;
    final visibleGrades = staticGradeLevels.where((g) {
      if (_showAllStaticGrades) return true;
      return ecs.classrooms.any(
        (c) => normalizeGradeLevel(c.gradeLevel) == g.label,
      );
    }).toList();

    return ScholaCard(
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
                    'Classes & Grade Streams',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  Text(
                    'Creche through Grade 12 reference grades (${ecs.classrooms.length} active streams)',
                    style: TextStyle(fontSize: 11.5, color: p.textMuted),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton(
                    onPressed: () {
                      setState(() {
                        _showAllStaticGrades = !_showAllStaticGrades;
                      });
                    },
                    child: Text(
                      _showAllStaticGrades
                          ? 'Active Grades Only'
                          : 'All 15 Grades',
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: isBusy
                        ? null
                        : () => showClassroomFormDialog(context, notifier, null),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add Stream'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (visibleGrades.isEmpty)
            ScholaEmptyState(
              icon: Icons.class_outlined,
              title: 'No active grade streams yet',
              message:
                  'Select a canonical grade from Creche through Grade 12 and attach your first stream.',
              action: FilledButton.icon(
                onPressed: isBusy
                    ? null
                    : () => showClassroomFormDialog(context, notifier, null),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add First Stream'),
              ),
            )
          else
            ...visibleGrades.map((grade) {
              final gradeStreams = ecs.classrooms
                  .where(
                    (c) => normalizeGradeLevel(c.gradeLevel) == grade.label,
                  )
                  .toList();
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: ScholaCard(
                  padding: const EdgeInsets.all(12),
                  radius: 10,
                  color: p.surfaceSubtle,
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
                                  grade.label,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                                Text(
                                  '${grade.band} · ${gradeStreams.length} ${gradeStreams.length == 1 ? 'stream' : 'streams'}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: p.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          OutlinedButton.icon(
                            onPressed: isBusy
                                ? null
                                : () => showClassroomFormDialog(
                                    context,
                                    notifier,
                                    null,
                                    presetGrade: grade.label,
                                  ),
                            icon: const Icon(Icons.add, size: 14),
                            label: const Text('Add Stream'),
                          ),
                        ],
                      ),
                      if (gradeStreams.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        ...gradeStreams.map((cls) {
                          final teacher = ecs.teachers
                              .where((t) => t.id == cls.classTeacherId)
                              .firstOrNull;
                          final learnerCount = ecs.learners
                              .where((l) => l.classroomId == cls.id)
                              .length;
                          final streamLabel = extractStreamName(cls);
                          return Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: p.surface,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: p.border),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          '$streamLabel (${cls.name})',
                                          style: TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Room ${cls.roomCode} · Class Teacher: ${teacher?.name ?? "Unassigned"} · $learnerCount ${learnerCount == 1 ? "learner" : "learners"}',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: p.textMuted,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    icon: Icon(
                                      Icons.edit_outlined,
                                      size: 18,
                                      color: p.textSecondary,
                                    ),
                                    tooltip: 'Edit Stream',
                                    onPressed: isBusy
                                        ? null
                                        : () => showClassroomFormDialog(
                                            context,
                                            notifier,
                                            cls,
                                          ),
                                  ),
                                  IconButton(
                                    icon: Icon(
                                      Icons.archive_outlined,
                                      size: 18,
                                      color: p.warning,
                                    ),
                                    tooltip: 'Archive Stream',
                                    onPressed: isBusy
                                        ? null
                                        : () => runLockedAction(() async {
                                            final reason =
                                                await showProtectedArchiveDialog(
                                                  context: context,
                                                  entityLabel:
                                                      'Classroom Stream',
                                                  recordName: cls.name,
                                                  confirmationToken: cls.name,
                                                  archiveCollection:
                                                      'archived_classrooms',
                                                  impactSummary:
                                                      '$learnerCount enrolled learner${learnerCount == 1 ? '' : 's'} remain intact; classroom stream moves to the Archive Vault.',
                                                );
                                            if (reason == null ||
                                                !context.mounted) {
                                              return;
                                            }
                                            await notifier.archiveClassroom(
                                              cls.id,
                                              reason: reason,
                                            );
                                            if (!context.mounted) {
                                              return;
                                            }
                                            showActionSnackBar(
                                              context,
                                              kind: ActionFeedbackKind.info,
                                              message:
                                                  'Stream "${cls.name}" moved to Archive Vault.',
                                            );
                                          }),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }),
                      ],
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildTeachersTab(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
  ) {
    final p = context.schola;
    return ScholaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 8,
            children: [
              Text(
                'Faculty Teachers',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              FilledButton.icon(
                onPressed: isBusy
                    ? null
                    : () => showTeacherFormDialog(context, ecs, notifier, null),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Teacher'),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (ecs.teachers.isEmpty)
            ScholaEmptyState(
              icon: Icons.person_outline,
              title: 'No faculty registered',
              message:
                  'Add teachers and assign their subject specialties and homeroom streams.',
              action: FilledButton.icon(
                onPressed: isBusy
                    ? null
                    : () => showTeacherFormDialog(context, ecs, notifier, null),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add First Teacher'),
              ),
            )
          else
            ...ecs.teachers.map((teacher) {
              final homeroom = ecs.classrooms
                  .where((c) => c.classTeacherId == teacher.id)
                  .toList();
              final subjects = ecs.subjects
                  .where((s) => teacher.subjectIds.contains(s.id))
                  .map((s) => s.name)
                  .join(', ');
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ScholaCard(
                  padding: const EdgeInsets.all(12),
                  radius: 10,
                  color: p.surfaceSubtle,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  teacher.name,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary,
                                  ),
                                ),
                                if (homeroom.isNotEmpty)
                                  ScholaBadge(
                                    label:
                                        'Class Teacher: ${homeroom.map((c) => c.name).join(", ")}',
                                    foreground: p.primary,
                                    background: p.primarySoftBg,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${teacher.email}${subjects.isNotEmpty ? " · Subjects: $subjects" : ""}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.edit_outlined,
                          size: 18,
                          color: p.textSecondary,
                        ),
                        onPressed: isBusy
                            ? null
                            : () => showTeacherFormDialog(
                                context,
                                ecs,
                                notifier,
                                teacher,
                              ),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.archive_outlined,
                          size: 18,
                          color: p.warning,
                        ),
                        tooltip: 'Archive Teacher',
                        onPressed: isBusy
                            ? null
                            : () => runLockedAction(() async {
                                final reason = await showProtectedArchiveDialog(
                                  context: context,
                                  entityLabel: 'Teacher',
                                  recordName: teacher.name,
                                  confirmationToken: teacher.name,
                                  archiveCollection: 'archived_teachers',
                                  impactSummary: homeroom.isEmpty
                                      ? 'Moves faculty profile to the Archive Vault; lesson plans and assessments remain attributed.'
                                      : 'Clears homeroom assignment on ${homeroom.map((c) => c.name).join(', ')} and moves profile to the Archive Vault.',
                                );
                                if (reason == null || !context.mounted) {
                                  return;
                                }
                                await notifier.archiveTeacher(
                                  teacher.id,
                                  reason: reason,
                                );
                                if (!context.mounted) {
                                  return;
                                }
                                showActionSnackBar(
                                  context,
                                  kind: ActionFeedbackKind.info,
                                  message:
                                      'Teacher "${teacher.name}" moved to Archive Vault.',
                                );
                              }),
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildLearnersTab(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
  ) {
    final p = context.schola;
    final activeLearners = ecs.activeLearners;
    final exitedList = _learnerCohort == 'graduated'
        ? ecs.graduatedLearnersForYear(_exitedYearFilter)
        : _learnerCohort == 'transferred'
        ? ecs.transferredLearnersForYear(_exitedYearFilter)
        : const <ExitedLearnerRecord>[];

    return ScholaCard(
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
                    'Learners Directory',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  Text(
                    'Enrolled learners persist globally across academic years. Graduated and transferred cohorts move to exited_learners with their exit year recorded.',
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: isBusy
                        ? null
                        : () {
                            final csv = buildLearnerEntryTemplateCsv(ecs);
                            downloadTextFile(
                              'learners-roster-template.csv',
                              withUtf8Bom(csv),
                            );
                            showActionSnackBar(
                              context,
                              kind: ActionFeedbackKind.info,
                              message:
                                  'Downloaded learners-roster-template.csv.',
                            );
                          },
                    icon: const Icon(Icons.download_outlined, size: 16),
                    label: const Text('Learner Template'),
                  ),
                  OutlinedButton.icon(
                    onPressed: isBusy
                        ? null
                        : () => showSetupLearnerCsvImportDialog(context, ref, ecs, notifier),
                    icon: const Icon(Icons.upload_file_outlined, size: 16),
                    label: const Text('Bulk CSV Import'),
                  ),
                  OutlinedButton.icon(
                    onPressed: isBusy
                        ? null
                        : () => showAnnualRolloverDialog(
                            context: context,
                            ref: ref,
                          ),
                    icon: const Icon(Icons.upgrade_outlined, size: 16),
                    label: const Text('Roll Yearly Updates'),
                  ),
                  FilledButton.icon(
                    onPressed: isBusy
                        ? null
                        : () =>
                              showLearnerFormDialog(context, ecs, notifier, null),
                    icon: const Icon(Icons.person_add_outlined, size: 16),
                    label: const Text('Enroll Learner'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ScholaSegmentedSwitch<String>(
                  compact: true,
                  selected: _learnerCohort,
                  onChanged: (next) => setState(() => _learnerCohort = next),
                  options: [
                    ScholaSegmentOption(
                      value: 'enrolled',
                      label: 'Enrolled (${activeLearners.length})',
                      icon: Icons.school_outlined,
                    ),
                    ScholaSegmentOption(
                      value: 'graduated',
                      label: 'Graduated (${ecs.graduatedLearners.length})',
                      icon: Icons.workspace_premium_outlined,
                    ),
                    ScholaSegmentOption(
                      value: 'transferred',
                      label: 'Transferred (${ecs.transferredLearners.length})',
                      icon: Icons.swap_horiz_outlined,
                    ),
                  ],
                ),
              ),
              if (_learnerCohort != 'enrolled')
                SizedBox(
                  width: 170,
                  child: ScholaLottieDropdownField(
                    isLoading:
                        ecs.hasAnyLoadingScope && ecs.exitedYears.isEmpty,
                    labelText: 'Cohort Year',
                    loadingMessage: 'Loading exit years...',
                    child: DropdownButtonFormField<String>(
                      key: ValueKey((
                        'setup_exit_yr',
                        _exitedYearFilter,
                        ecs.exitedYears.length,
                      )),
                      initialValue:
                          _exitedYearFilter == 'ALL' ||
                              ecs.exitedYears.contains(_exitedYearFilter)
                          ? _exitedYearFilter
                          : 'ALL',
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Cohort Year'),
                      items: [
                        const DropdownMenuItem(
                          value: 'ALL',
                          child: Text('All Years'),
                        ),
                        ...ecs.exitedYears.map(
                          (y) =>
                              DropdownMenuItem(value: y, child: Text('Year $y')),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => _exitedYearFilter = v);
                        }
                      },
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (_learnerCohort == 'enrolled' && activeLearners.isEmpty)
            ScholaEmptyState(
              icon: Icons.groups_outlined,
              title: 'No learners currently enrolled',
              message:
                  'Download the Excel CSV template or enroll learners individually.',
              action: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: isBusy
                        ? null
                        : () {
                            final csv = buildLearnerEntryTemplateCsv(ecs);
                            downloadTextFile(
                              'learners-roster-template.csv',
                              withUtf8Bom(csv),
                            );
                            showActionSnackBar(
                              context,
                              kind: ActionFeedbackKind.info,
                              message:
                                  'Downloaded learners-roster-template.csv.',
                            );
                          },
                    icon: const Icon(Icons.download_outlined, size: 16),
                    label: const Text('Download Template'),
                  ),
                  OutlinedButton.icon(
                    onPressed: isBusy
                        ? null
                        : () => showSetupLearnerCsvImportDialog(context, ref, ecs, notifier),
                    icon: const Icon(Icons.upload_file_outlined, size: 16),
                    label: const Text('Bulk CSV Import'),
                  ),
                  FilledButton.icon(
                    onPressed: isBusy
                        ? null
                        : () =>
                              showLearnerFormDialog(context, ecs, notifier, null),
                    icon: const Icon(Icons.person_add_outlined, size: 16),
                    label: const Text('Enroll Learner'),
                  ),
                ],
              ),
            )
          else if (_learnerCohort != 'enrolled' && exitedList.isEmpty)
            ScholaEmptyState(
              icon: _learnerCohort == 'graduated'
                  ? Icons.workspace_premium_outlined
                  : Icons.swap_horiz_outlined,
              title: _learnerCohort == 'graduated'
                  ? 'No graduated learners found'
                  : 'No transferred learners found',
              message: _exitedYearFilter == 'ALL'
                  ? 'Learners moved via Annual Rollover graduation or manual status transfer appear here by cohort year.'
                  : 'No learners found in $_learnerCohort for $_exitedYearFilter.',
            )
          else if (_learnerCohort != 'enrolled')
            ...exitedList.map((rec) {
              final learner = rec.learner;
              final cls = ecs.classrooms
                  .where((c) => c.id == learner.classroomId)
                  .firstOrNull;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ScholaCard(
                  padding: const EdgeInsets.all(12),
                  radius: 10,
                  color: p.surfaceSubtle,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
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
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary,
                                  ),
                                ),
                                ScholaBadge(
                                  label: learner.admissionNo,
                                  foreground: p.textSecondary,
                                  background: p.surfaceMuted,
                                ),
                                ScholaBadge(
                                  label: rec.isGraduated
                                      ? 'Class of ${rec.exitYear}'
                                      : 'Transferred ${rec.exitYear}',
                                  foreground: rec.isGraduated
                                      ? p.primary
                                      : p.indigo,
                                  background: rec.isGraduated
                                      ? p.primarySoftBg
                                      : p.indigoSoftBg,
                                  borderColor: rec.isGraduated
                                      ? p.primarySoftBorder
                                      : p.indigoSoftBorder,
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Last Class: ${rec.previousClassroomName ?? cls?.name ?? learner.classroomId}${rec.destinationSchool != null ? ' · To: ${rec.destinationSchool}' : ''} · Reason: ${rec.exitReason}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: isBusy
                            ? null
                            : () => runLockedAction(() async {
                                final conflict = await notifier
                                    .restoreExitedLearnerToActive(
                                      learnerId: rec.id,
                                    );
                                if (!context.mounted) return;
                                if (conflict != null) {
                                  showActionSnackBar(
                                    context,
                                    kind: ActionFeedbackKind.warning,
                                    message: conflict.message,
                                  );
                                  return;
                                }
                                showActionSnackBar(
                                  context,
                                  kind: ActionFeedbackKind.success,
                                  message:
                                      '${learner.name} re-enrolled to active learners.',
                                );
                              }),
                        icon: const Icon(Icons.restore_outlined, size: 16),
                        label: const Text('Re-enroll'),
                      ),
                    ],
                  ),
                ),
              );
            })
          else
            ...activeLearners.map((learner) {
              final cls = ecs.classrooms
                  .where((c) => c.id == learner.classroomId)
                  .firstOrNull;
              final loc = ecs.locations
                  .where((l) => l.id == learner.locationId)
                  .firstOrNull;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: ScholaCard(
                  padding: const EdgeInsets.all(12),
                  radius: 10,
                  color: p.surfaceSubtle,
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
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
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary,
                                  ),
                                ),
                                ScholaBadge(
                                  label: learner.admissionNo,
                                  foreground: p.textSecondary,
                                  background: p.surfaceMuted,
                                ),
                                if (learner.enrollmentStatus
                                        .trim()
                                        .toLowerCase() !=
                                    'active')
                                  ScholaBadge(
                                    label: learner.enrollmentStatus,
                                    foreground: p.primary,
                                    background: p.primarySoftBg,
                                    borderColor: p.primarySoftBorder,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              '${cls?.name ?? learner.classroomId}${loc != null ? " · ${loc.name}" : ""} · Guardian: ${learner.parentName} (${learner.guardianPhone})',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.swap_horiz_outlined,
                          size: 18,
                          color: p.indigo,
                        ),
                        tooltip: 'Graduate or Transfer Learner',
                        onPressed: isBusy
                            ? null
                            : () => showExitLearnerFormDialog(
                                context,
                                ecs,
                                notifier,
                                learner,
                              ),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.edit_outlined,
                          size: 18,
                          color: p.textSecondary,
                        ),
                        tooltip: 'Edit Learner',
                        onPressed: isBusy
                            ? null
                            : () => showLearnerFormDialog(
                                context,
                                ecs,
                                notifier,
                                learner,
                              ),
                      ),
                      IconButton(
                        icon: Icon(
                          Icons.archive_outlined,
                          size: 18,
                          color: p.warning,
                        ),
                        tooltip: 'Archive Learner',
                        onPressed: isBusy
                            ? null
                            : () => runLockedAction(() async {
                                final reason = await showProtectedArchiveDialog(
                                  context: context,
                                  entityLabel: 'Learner',
                                  recordName:
                                      '${learner.name} (${learner.admissionNo})',
                                  confirmationToken: learner.admissionNo,
                                  archiveCollection: 'archived_learners',
                                  impactSummary:
                                      'Moves learner to the Archive Vault while preserving longitudinal CBE assessments, diary entries, and attendance.',
                                );
                                if (reason == null || !context.mounted) {
                                  return;
                                }
                                await notifier.archiveLearner(
                                  learner.id,
                                  reason: reason,
                                );
                                if (!context.mounted) {
                                  return;
                                }
                                showActionSnackBar(
                                  context,
                                  kind: ActionFeedbackKind.info,
                                  message:
                                      'Learner "${learner.name}" moved to Archive Vault.',
                                );
                              }),
                      ),
                    ],
                  ),
                ),
              );
            }),
        ],
      ),
    );
  }

}
