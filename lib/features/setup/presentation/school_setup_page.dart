import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../app/router.dart';
import '../../../core/ecs/academic_year.dart';
import '../../../core/ecs/archived_record.dart';
import '../../../core/ecs/csv_imports.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/uniqueness_engine.dart';
import '../../../core/platform/web_io.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/annual_rollover_dialog.dart';
import '../../../core/widgets/archive_confirm_dialog.dart';
import '../../../core/widgets/blocking_lottie_overlay.dart';
import '../../../core/widgets/collision_confirm_dialogs.dart';
import '../../../core/widgets/csv_import_dialog.dart';
import '../../../core/widgets/data_entry_templates_dialog.dart';
import '../../../core/widgets/reusable_catalog_pickers.dart';
import '../../../core/widgets/unique_conflict_banner.dart';
import '../../learners/domain/learner.dart';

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
    final notifier = ref.read(schoolEcsProvider.notifier);
    await Future.wait([
      notifier.ensureCatalogLoaded(forceRefresh: forceRefresh),
      notifier.ensureLearnersLoaded(forceRefresh: forceRefresh),
      notifier.ensureExitedLearnersLoaded(forceRefresh: forceRefresh),
      notifier.ensureArchivesLoaded(forceRefresh: forceRefresh),
      notifier.ensureAnnualRolloversLoaded(forceRefresh: forceRefresh),
    ]);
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

    if (ecsState.isLoading &&
        ecsState.subjects.isEmpty &&
        ecsState.classrooms.isEmpty &&
        ecsState.learners.isEmpty) {
      return const Center(child: ScholaLottieLoader(size: 62));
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

    return ScholaPageContainer(
      children: [
        if (ecsState.hasAnyLoadingScope) ...[
          const LinearProgressIndicator(minHeight: 3),
          const SizedBox(height: 10),
        ],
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
        switch (_activeTab) {
          1 => _buildSubjectsTab(context, ecsState, notifier),
          2 => _buildClassroomsTab(context, ecsState, notifier),
          3 => _buildTeachersTab(context, ecsState, notifier),
          4 => _buildLearnersTab(context, ecsState, notifier),
          5 => _buildArchiveVaultTab(context, ecsState, notifier),
          6 => _buildAcademicYearsTab(context, ecsState, notifier),
          7 => const ReusableCatalogRegistryView(allowDelete: true),
          _ => _buildChecklistTab(context, ecsState, notifier),
        },
      ],
    );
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
                    : () => _showSubjectDialog(context, notifier, null),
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
                    : () => _showSubjectDialog(context, notifier, null),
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
                            : () => _showSubjectDialog(context, notifier, subj),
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
                        : () => _showClassroomDialog(context, notifier, null),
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
                    : () => _showClassroomDialog(context, notifier, null),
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
                                : () => _showClassroomDialog(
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
                                        : () => _showClassroomDialog(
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
                    : () => _showTeacherDialog(context, ecs, notifier, null),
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
                    : () => _showTeacherDialog(context, ecs, notifier, null),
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
                            : () => _showTeacherDialog(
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
                        : () => _showCsvImportDialog(context, ecs, notifier),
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
                              _showLearnerDialog(context, ecs, notifier, null),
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
                        : () => _showCsvImportDialog(context, ecs, notifier),
                    icon: const Icon(Icons.upload_file_outlined, size: 16),
                    label: const Text('Bulk CSV Import'),
                  ),
                  FilledButton.icon(
                    onPressed: isBusy
                        ? null
                        : () =>
                              _showLearnerDialog(context, ecs, notifier, null),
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
                            : () => _showExitLearnerDialog(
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
                            : () => _showLearnerDialog(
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

  Future<void> _showExitLearnerDialog(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
    LearnerEntity learner,
  ) async {
    var exitType = 'graduated';
    final yearCtrl = TextEditingController(text: ecs.activeAcademicYear);
    final reasonCtrl = TextEditingController();
    final destCtrl = TextEditingController();
    String? error;
    var isSubmitting = false;

    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final dp = modalCtx.schola;
          return AlertDialog(
            title: Text('Graduate or Transfer · ${learner.name}'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Moves ${learner.name} (${learner.admissionNo}) out of the active school roster into the year-partitioned cohort collection while preserving full CBE history.',
                      style: TextStyle(fontSize: 12, color: dp.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    ScholaSegmentedSwitch<String>(
                      compact: true,
                      selected: exitType,
                      onChanged: (v) => setModalState(() => exitType = v),
                      options: const [
                        ScholaSegmentOption(
                          value: 'graduated',
                          label: 'Graduated',
                        ),
                        ScholaSegmentOption(
                          value: 'transferred',
                          label: 'Transferred',
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: yearCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Cohort Year *',
                        hintText: 'e.g. 2026',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: reasonCtrl,
                      decoration: InputDecoration(
                        labelText: exitType == 'transferred'
                            ? 'Transfer Reason *'
                            : 'Graduation Note / Reason',
                        hintText: exitType == 'transferred'
                            ? 'e.g. Family relocation'
                            : 'e.g. Completed terminal grade',
                      ),
                    ),
                    if (exitType == 'transferred') ...[
                      const SizedBox(height: 10),
                      TextField(
                        controller: destCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Destination School',
                          hintText: 'Optional receiving school name',
                        ),
                      ),
                    ],
                    if (error != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        error!,
                        style: TextStyle(color: dp.danger, fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: isSubmitting
                    ? null
                    : () async {
                        final yr = yearCtrl.text.trim();
                        if (!isValidAcademicYearId(yr)) {
                          setModalState(
                            () => error =
                                'Enter a valid 4-digit cohort year (2000 to 2099).',
                          );
                          return;
                        }
                        if (exitType == 'transferred' &&
                            reasonCtrl.text.trim().isEmpty) {
                          setModalState(
                            () => error = 'Enter a transfer reason.',
                          );
                          return;
                        }
                        setModalState(() {
                          isSubmitting = true;
                          error = null;
                        });
                        if (exitType == 'graduated') {
                          await notifier.graduateLearner(
                            learnerId: learner.id,
                            year: yr,
                            reason: reasonCtrl.text.trim(),
                          );
                        } else {
                          await notifier.transferLearner(
                            learnerId: learner.id,
                            year: yr,
                            reason: reasonCtrl.text.trim(),
                            destinationSchool: destCtrl.text.trim(),
                          );
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.success,
                            message: exitType == 'graduated'
                                ? '${learner.name} moved to exited_learners (Graduated $yr).'
                                : '${learner.name} moved to exited_learners (Transferred $yr).',
                          );
                        }
                      },
                child: Text(
                  isSubmitting
                      ? 'Moving...'
                      : (exitType == 'graduated'
                            ? 'Mark Graduated'
                            : 'Mark Transferred'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildArchiveVaultTab(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
  ) {
    final p = context.schola;
    return ScholaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.shield_outlined, color: p.warning, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Protected Archive Vault (Dedicated Archive Collections)',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Sensitive school records (Classrooms, Teachers, Learners, Subjects, and Catchment Zones) cannot be permanently deleted without moving to their dedicated archive collection first. Administrators can audit reasons and restore any record below.',
            style: TextStyle(fontSize: 12.5, color: p.textSecondary),
          ),
          const SizedBox(height: 16),
          if (ecs.totalArchivedCount == 0)
            const ScholaEmptyState(
              icon: Icons.inventory_2_outlined,
              title: 'Archive Vault is empty',
              message:
                  'Archived classrooms, teachers, learners, subjects, and zones can be restored from here anytime.',
            )
          else ...[
            _archiveSection<LearnerEntity>(
              context: context,
              title: 'Archived Learners',
              records: ecs.archivedLearners,
              labelOf: (l) => '${l.name} (${l.admissionNo})',
              subtitleOf: (l) =>
                  'Class: ${l.classroomId} · Guardian: ${l.parentName}',
              onRestore: (r) => notifier.restoreLearner(r.id),
            ),
            _archiveSection<TeacherEntity>(
              context: context,
              title: 'Archived Teachers',
              records: ecs.archivedTeachers,
              labelOf: (t) => t.name,
              subtitleOf: (t) => t.email,
              onRestore: (r) => notifier.restoreTeacher(r.id),
            ),
            _archiveSection<ClassroomEntity>(
              context: context,
              title: 'Archived Classrooms',
              records: ecs.archivedClassrooms,
              labelOf: (c) => c.name,
              subtitleOf: (c) => '${c.gradeLevel} · Room ${c.roomCode}',
              onRestore: (r) => notifier.restoreClassroom(r.id),
            ),
            _archiveSection<SubjectEntity>(
              context: context,
              title: 'Archived Subjects',
              records: ecs.archivedSubjects,
              labelOf: (s) => '${s.code}: ${s.name}',
              subtitleOf: (s) => 'Curriculum Track ID: ${s.id}',
              onRestore: (r) => notifier.restoreSubject(r.id),
            ),
            _archiveSection<LocationEntity>(
              context: context,
              title: 'Archived Catchment Zones',
              records: ecs.archivedLocations,
              labelOf: (loc) => loc.name,
              subtitleOf: (loc) => loc.zone,
              onRestore: (r) => notifier.restoreLocation(r.id),
            ),
          ],
        ],
      ),
    );
  }

  Widget _archiveSection<T>({
    required BuildContext context,
    required String title,
    required List<ArchivedRecord<T>> records,
    required String Function(T entity) labelOf,
    required String Function(T entity) subtitleOf,
    required Future<UniqueConflict?> Function(ArchivedRecord<T> record)
    onRestore,
  }) {
    if (records.isEmpty) {
      return const SizedBox.shrink();
    }
    final p = context.schola;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$title (${records.length})',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: p.warning,
            ),
          ),
          const SizedBox(height: 8),
          ...records.map((rec) {
            final label = labelOf(rec.entity);
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ScholaCard(
                padding: const EdgeInsets.all(12),
                radius: 10,
                color: p.warningSoftBg,
                borderColor: p.warningBorder,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            '${subtitleOf(rec.entity)} · Reason: ${rec.archiveReason}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.textSecondary,
                            ),
                          ),
                          Text(
                            'Archived by ${rec.archivedBy} on ${rec.archivedDatePart}',
                            style: TextStyle(fontSize: 11, color: p.warning),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: isBusy
                          ? null
                          : () => runLockedAction(() async {
                              final conflict = await onRestore(rec);
                              if (!context.mounted) {
                                return;
                              }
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
                                message: '"$label" restored from archive.',
                              );
                            }),
                      icon: const Icon(Icons.restore_outlined, size: 16),
                      label: const Text('Restore'),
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

  Widget _buildAcademicYearsTab(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
  ) {
    final p = context.schola;
    final years = ecs.academicYears.isNotEmpty
        ? ecs.academicYears
        : defaultAcademicYears;
    final appliedRollovers = ecs.annualRollovers
        .where((r) => r.isApplied)
        .toList();
    final eligibleLearners = ecs.activeLearners.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScholaCard(
          borderColor: p.primarySoftBorder,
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
                        'Annual Grade Promotion & Proceedings',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Automatically advance all $eligibleLearners active learner(s) to their next grade level (for example Grade 1 to Grade 2, Grade 2 to Grade 3) and transition the active year. Requires admin password and typed confirmation.',
                        style: TextStyle(fontSize: 12, color: p.textMuted),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: isBusy || appliedRollovers.isEmpty
                            ? null
                            : () => showRollbackAnnualProceedingsDialog(
                                context: context,
                                ref: ref,
                                targetRecord: appliedRollovers.first,
                              ),
                        icon: Icon(
                          Icons.history_outlined,
                          size: 16,
                          color: appliedRollovers.isEmpty
                              ? p.textMuted
                              : p.danger,
                        ),
                        label: Text(
                          'Roll Back Annual Proceedings',
                          style: TextStyle(
                            color: appliedRollovers.isEmpty
                                ? p.textMuted
                                : p.danger,
                          ),
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: isBusy
                            ? null
                            : () => showAnnualRolloverDialog(
                                context: context,
                                ref: ref,
                              ),
                        icon: const Icon(Icons.upgrade_outlined, size: 16),
                        label: const Text('Roll Yearly Updates to School'),
                      ),
                    ],
                  ),
                ],
              ),
              if (ecs.annualRollovers.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Annual Proceedings Log',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                ...ecs.annualRollovers.take(8).map((roll) {
                  final isApplied = roll.isApplied;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ScholaCard(
                      padding: const EdgeInsets.all(12),
                      radius: 10,
                      color: isApplied ? p.surfaceSubtle : p.surfaceMuted,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 10,
                        runSpacing: 6,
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
                                    'Annual Rollover ${roll.fromYear} -> ${roll.toYear}',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  ScholaBadge(
                                    label: roll.status.label,
                                    foreground: isApplied
                                        ? p.success
                                        : p.textSecondary,
                                    background: isApplied
                                        ? p.successSoftBg
                                        : p.surface,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Promoted: ${roll.promotedCount} · Graduated: ${roll.graduatedCount} · Auto-streams: ${roll.createdClassroomIds.length} · By ${roll.executedBy} on ${roll.executedAt.replaceFirst('T', ' ')}${roll.rolledBackAt != null ? ' · Rolled back on ${roll.rolledBackAt!.replaceFirst('T', ' ')}' : ''}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: p.textMuted,
                                ),
                              ),
                            ],
                          ),
                          if (isApplied)
                            OutlinedButton(
                              onPressed: isBusy
                                  ? null
                                  : () => showRollbackAnnualProceedingsDialog(
                                      context: context,
                                      ref: ref,
                                      targetRecord: roll,
                                    ),
                              child: const Text('Roll Back'),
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
        const SizedBox(height: 16),
        ScholaCard(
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
                        'Academic Years & Audit Logs',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      Text(
                        'Schemes of work are year-independent. Operational records use flat collections filtered by year, and audit trails are organized under audits/{year}/{category}.',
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
                            : () => runLockedAction(() async {
                                final res = await notifier
                                    .consolidateLegacyCollections();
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
                                      : 'All collections and categorized audits are already consolidated.',
                                );
                              }),
                        icon: const Icon(Icons.sync_alt_outlined, size: 16),
                        label: const Text('Consolidate Legacy Data'),
                      ),
                      FilledButton.icon(
                        onPressed: isBusy
                            ? null
                            : () => _showAcademicYearDialog(
                                context,
                                notifier,
                                null,
                              ),
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Add Academic Year'),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ...years.map((yr) {
                final isViewing = yr.year == ecs.activeAcademicYear;
                final statusColor = yr.status == AcademicYearStatus.active
                    ? p.success
                    : (yr.status == AcademicYearStatus.planned
                          ? p.primary
                          : p.textMuted);
                final statusBg = yr.status == AcademicYearStatus.active
                    ? p.successSoftBg
                    : (yr.status == AcademicYearStatus.planned
                          ? p.primarySoftBg
                          : p.surfaceMuted);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ScholaCard(
                    padding: const EdgeInsets.all(14),
                    radius: 10,
                    color: isViewing ? p.primarySoftBg : p.surfaceSubtle,
                    borderColor: isViewing ? p.primarySoftBorder : p.border,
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
                                  yr.label,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                                ScholaBadge(
                                  label: yr.status.label,
                                  foreground: statusColor,
                                  background: statusBg,
                                ),
                                if (isViewing)
                                  ScholaBadge(
                                    label: 'Currently Viewing',
                                    foreground: p.primary,
                                    background: p.surface,
                                    borderColor: p.primarySoftBorder,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Partition ID: ${yr.year} · Default Term: ${yr.activeTerm}${yr.updatedBy != null ? ' · Updated by ${yr.updatedBy}' : ''}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            if (!isViewing)
                              OutlinedButton(
                                onPressed: isBusy
                                    ? null
                                    : () => runLockedAction(() async {
                                        await notifier.setActiveAcademicYear(
                                          yr.year,
                                        );
                                        if (!context.mounted) return;
                                        showActionSnackBar(
                                          context,
                                          kind: ActionFeedbackKind.info,
                                          message:
                                              'Switched workspace view to ${yr.year}.',
                                        );
                                      }),
                                child: const Text('View Year'),
                              ),
                            if (yr.status != AcademicYearStatus.active)
                              OutlinedButton(
                                onPressed: isBusy
                                    ? null
                                    : () => runLockedAction(() async {
                                        await notifier.upsertAcademicYear(
                                          yr.copyWith(
                                            status: AcademicYearStatus.active,
                                          ),
                                          setAsActive: true,
                                        );
                                        if (!context.mounted) return;
                                        showActionSnackBar(
                                          context,
                                          kind: ActionFeedbackKind.success,
                                          message:
                                              '${yr.year} marked as Active Academic Year.',
                                        );
                                      }),
                                child: const Text('Set Active'),
                              ),
                            IconButton(
                              tooltip: 'Edit Academic Year',
                              icon: Icon(
                                Icons.edit_outlined,
                                size: 18,
                                color: p.textSecondary,
                              ),
                              onPressed: isBusy
                                  ? null
                                  : () => _showAcademicYearDialog(
                                      context,
                                      notifier,
                                      yr,
                                    ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ),
        ),
      ],
    );
  }

  void _showAcademicYearDialog(
    BuildContext context,
    SchoolEcsNotifier notifier,
    AcademicYearEntity? existing,
  ) {
    final yearCtrl = TextEditingController(text: existing?.year ?? '2027');
    final labelCtrl = TextEditingController(text: existing?.label ?? '');
    var selectedStatus = existing?.status ?? AcademicYearStatus.planned;
    var selectedTerm = existing?.activeTerm ?? 'Term 1';
    var switchViewing = existing == null;
    String? error;
    var isSaving = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final dp = modalCtx.schola;
          return AlertDialog(
            title: Text(
              existing == null
                  ? 'Create Academic Year'
                  : 'Edit Academic Year (${existing.year})',
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: yearCtrl,
                      enabled: existing == null,
                      decoration: const InputDecoration(
                        labelText: '4-Digit Academic Year * (e.g. 2027)',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: labelCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Display Label (e.g. Academic Year 2027)',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<AcademicYearStatus>(
                      key: ValueKey(('yr_status', selectedStatus)),
                      initialValue: selectedStatus,
                      decoration: const InputDecoration(
                        labelText: 'Lifecycle Status',
                      ),
                      items: AcademicYearStatus.values
                          .map(
                            (s) => DropdownMenuItem<AcademicYearStatus>(
                              value: s,
                              child: Text(s.label),
                            ),
                          )
                          .toList(),
                      onChanged: isSaving
                          ? null
                          : (val) {
                              if (val != null) {
                                setModalState(() => selectedStatus = val);
                              }
                            },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey(('yr_term', selectedTerm)),
                      initialValue:
                          const [
                            'Term 1',
                            'Term 2',
                            'Term 3',
                          ].contains(selectedTerm)
                          ? selectedTerm
                          : 'Term 1',
                      decoration: const InputDecoration(
                        labelText: 'Default Term',
                      ),
                      items: const ['Term 1', 'Term 2', 'Term 3']
                          .map(
                            (t) => DropdownMenuItem<String>(
                              value: t,
                              child: Text(t),
                            ),
                          )
                          .toList(),
                      onChanged: isSaving
                          ? null
                          : (val) {
                              if (val != null) {
                                setModalState(() => selectedTerm = val);
                              }
                            },
                    ),
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: switchViewing,
                      title: const Text(
                        'Switch workspace to this year after saving',
                        style: TextStyle(fontSize: 12.5),
                      ),
                      onChanged: isSaving
                          ? null
                          : (v) =>
                                setModalState(() => switchViewing = v ?? false),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 8),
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
                        final yearText = yearCtrl.text.trim();
                        if (!isValidAcademicYearId(yearText)) {
                          setModalState(() {
                            error =
                                'Enter a valid 4-digit year between 2000 and 2099.';
                          });
                          return;
                        }
                        setModalState(() {
                          isSaving = true;
                          error = null;
                        });
                        final err = await notifier.upsertAcademicYear(
                          AcademicYearEntity(
                            year: yearText,
                            label: labelCtrl.text.trim().isEmpty
                                ? 'Academic Year $yearText'
                                : labelCtrl.text.trim(),
                            status: selectedStatus,
                            activeTerm: selectedTerm,
                          ),
                          setAsActive: switchViewing,
                        );
                        if (err != null) {
                          if (ctx.mounted) {
                            setModalState(() {
                              isSaving = false;
                              error = err;
                            });
                          }
                          return;
                        }
                        if (ctx.mounted) Navigator.pop(ctx);
                        if (context.mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.success,
                            message: 'Academic Year $yearText saved.',
                          );
                        }
                      },
                child: Text(isSaving ? 'Saving...' : 'Save Year'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showSubjectDialog(
    BuildContext context,
    SchoolEcsNotifier notifier,
    SubjectEntity? existing,
  ) {
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    String? error;
    UniqueConflict? serverConflict;
    var isSubmitting = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final dp = modalCtx.schola;
          final liveEcs = ref.read(schoolEcsProvider);
          final liveConflict = UniquenessRegistry.checkSubject(
            liveEcs,
            code: codeCtrl.text,
            name: nameCtrl.text,
            ignoreSubjectId: existing?.id,
          );
          final activeConflict = serverConflict ?? liveConflict;
          final blocksSave =
              activeConflict != null && !activeConflict.isSecondaryWarning;
          return AlertDialog(
            title: Text(existing == null ? 'Add Subject' : 'Edit Subject'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: codeCtrl,
                    onChanged: (_) => setModalState(() {
                      serverConflict = null;
                      error = null;
                    }),
                    decoration: const InputDecoration(
                      labelText: 'Subject Code * (e.g. MATH, KISW)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    onChanged: (_) => setModalState(() {
                      serverConflict = null;
                      error = null;
                    }),
                    decoration: const InputDecoration(
                      labelText: 'Subject Name * (e.g. Mathematics)',
                    ),
                  ),
                  if (activeConflict != null) ...[
                    const SizedBox(height: 10),
                    UniqueConflictBanner(
                      conflict: activeConflict,
                      busy: isSubmitting,
                      restoreLabel: 'Restore Archived Subject',
                      onRestoreArchived: activeConflict.isArchived
                          ? () async {
                              setModalState(() => isSubmitting = true);
                              final restoreErr = await notifier.restoreSubject(
                                activeConflict.conflictingEntityId,
                              );
                              if (restoreErr != null) {
                                if (ctx.mounted) {
                                  setModalState(() {
                                    isSubmitting = false;
                                    serverConflict = restoreErr;
                                  });
                                }
                                return;
                              }
                              if (ctx.mounted) Navigator.pop(ctx);
                              if (context.mounted) {
                                showActionSnackBar(
                                  context,
                                  kind: ActionFeedbackKind.success,
                                  message:
                                      'Restored ${activeConflict.ownerLabel} from archive.',
                                );
                              }
                            }
                          : null,
                    ),
                  ],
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
            actions: [
              TextButton(
                onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: isSubmitting || blocksSave
                    ? null
                    : () async {
                        final code = codeCtrl.text.trim().toUpperCase();
                        final name = nameCtrl.text.trim();
                        if (code.isEmpty || name.isEmpty) {
                          setModalState(() {
                            error =
                                'Enter both a subject code and subject name.';
                          });
                          return;
                        }
                        setModalState(() {
                          isSubmitting = true;
                          error = null;
                          serverConflict = null;
                        });
                        final subj = SubjectEntity(
                          id:
                              existing?.id ??
                              'sub_${DateTime.now().millisecondsSinceEpoch}',
                          code: code,
                          name: name,
                        );
                        final conflict = await notifier.upsertSubject(subj);
                        if (conflict != null) {
                          if (ctx.mounted) {
                            setModalState(() {
                              isSubmitting = false;
                              serverConflict = conflict;
                            });
                          }
                          return;
                        }
                        if (ctx.mounted) {
                          Navigator.pop(ctx);
                        }
                        if (context.mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.success,
                            message: 'Subject "${subj.name}" saved.',
                          );
                        }
                      },
                child: Text(isSubmitting ? 'Saving...' : 'Save Subject'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showClassroomDialog(
    BuildContext context,
    SchoolEcsNotifier notifier,
    ClassroomEntity? existing, {
    String? presetGrade,
  }) {
    final initialNormalized = normalizeGradeLevel(
      existing?.gradeLevel ?? presetGrade ?? 'Creche',
    );
    String selectedGrade = isValidStaticGradeLevel(initialNormalized)
        ? initialNormalized
        : 'Creche';
    final streamCtrl = TextEditingController(
      text: existing != null ? extractStreamName(existing) : '',
    );
    final roomCtrl = TextEditingController(text: existing?.roomCode ?? 'B2-01');
    String? error;
    UniqueConflict? serverConflict;
    var isSubmitting = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final dp = modalCtx.schola;
          final streamText = streamCtrl.text.trim();
          final previewLabel = formatClassroomStreamName(
            selectedGrade,
            streamText.isEmpty ? 'Stream' : streamText,
          );
          final liveConflict = UniquenessRegistry.checkClassroom(
            ref.read(schoolEcsProvider),
            gradeLevel: selectedGrade,
            streamOrName: streamText,
            ignoreClassroomId: existing?.id,
          );
          final activeConflict = serverConflict ?? liveConflict;
          return AlertDialog(
            title: Text(
              existing == null ? 'Add Class Stream' : 'Edit Class Stream',
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      key: ValueKey(('cls_grade', selectedGrade)),
                      initialValue: selectedGrade,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Static Class / Grade Level *',
                      ),
                      items: staticGradeLevels
                          .map(
                            (g) => DropdownMenuItem<String>(
                              value: g.label,
                              child: Text(
                                '${g.label} (${g.band})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: isSubmitting
                          ? null
                          : (val) {
                              if (val != null) {
                                setModalState(() {
                                  selectedGrade = val;
                                  serverConflict = null;
                                  error = null;
                                });
                              }
                            },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: streamCtrl,
                      onChanged: (_) => setModalState(() {
                        serverConflict = null;
                        error = null;
                      }),
                      decoration: const InputDecoration(
                        labelText:
                            'Stream Name / Label * (e.g. Lions, R, Acacia)',
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Class label preview: $previewLabel',
                      style: TextStyle(fontSize: 11.5, color: dp.textMuted),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: roomCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Home Room Code * (e.g. B2-04)',
                      ),
                    ),
                    if (activeConflict != null) ...[
                      const SizedBox(height: 10),
                      UniqueConflictBanner(
                        conflict: activeConflict,
                        busy: isSubmitting,
                        restoreLabel: 'Restore Archived Stream',
                        onRestoreArchived: activeConflict.isArchived
                            ? () async {
                                setModalState(() => isSubmitting = true);
                                final restoreErr = await notifier
                                    .restoreClassroom(
                                      activeConflict.conflictingEntityId,
                                    );
                                if (restoreErr != null) {
                                  if (ctx.mounted) {
                                    setModalState(() {
                                      isSubmitting = false;
                                      serverConflict = restoreErr;
                                    });
                                  }
                                  return;
                                }
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (context.mounted) {
                                  showActionSnackBar(
                                    context,
                                    kind: ActionFeedbackKind.success,
                                    message:
                                        'Restored ${activeConflict.ownerLabel} from archive.',
                                  );
                                }
                              }
                            : null,
                      ),
                    ],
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
                onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: isSubmitting || liveConflict != null
                    ? null
                    : () async {
                        final stream = streamCtrl.text.trim();
                        final room = roomCtrl.text.trim();
                        if (stream.isEmpty || room.isEmpty) {
                          setModalState(() {
                            error =
                                'Enter a stream name/label (e.g. Lions, R) and room code.';
                          });
                          return;
                        }
                        setModalState(() {
                          isSubmitting = true;
                          error = null;
                          serverConflict = null;
                        });
                        final cls = ClassroomEntity(
                          id:
                              existing?.id ??
                              'cls_${DateTime.now().millisecondsSinceEpoch}',
                          name: formatClassroomStreamName(
                            selectedGrade,
                            stream,
                          ),
                          gradeLevel: selectedGrade,
                          streamName: stream,
                          roomCode: room,
                          classTeacherId: existing?.classTeacherId,
                        );
                        final err = await notifier.upsertClassroom(cls);
                        if (err != null) {
                          if (ctx.mounted) {
                            setModalState(() {
                              isSubmitting = false;
                              error = err;
                            });
                          }
                          return;
                        }
                        if (ctx.mounted) {
                          Navigator.pop(ctx);
                        }
                        if (context.mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.success,
                            message: 'Stream "${cls.name}" saved.',
                          );
                        }
                      },
                child: Text(isSubmitting ? 'Saving...' : 'Save Stream'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showTeacherDialog(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
    TeacherEntity? existing,
  ) {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final selectedSubjects = <String>{...?existing?.subjectIds};
    final initialClassroomId = ecs.classrooms
        .where((c) => c.classTeacherId == existing?.id)
        .firstOrNull
        ?.id;
    String? assignedClassroomId = initialClassroomId;
    String? error;
    UniqueConflict? serverConflict;
    var isSubmitting = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final p = modalCtx.schola;
          final liveConflict = UniquenessRegistry.checkTeacherEmail(
            ref.read(schoolEcsProvider),
            emailCtrl.text,
            ignoreTeacherId: existing?.id,
          );
          final activeConflict = serverConflict ?? liveConflict;
          return AlertDialog(
            title: Text(existing == null ? 'Add Teacher' : 'Edit Teacher'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Teacher Name *',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: emailCtrl,
                      onChanged: (_) => setModalState(() {
                        serverConflict = null;
                        error = null;
                      }),
                      decoration: const InputDecoration(
                        labelText: 'Staff Email *',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String?>(
                      key: ValueKey(('dd_52', assignedClassroomId)),
                      initialValue: assignedClassroomId,
                      decoration: const InputDecoration(
                        labelText: 'Homeroom Class Teacher',
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('No Class Teacher Role'),
                        ),
                        ...ecs.classrooms.map(
                          (c) => DropdownMenuItem<String?>(
                            value: c.id,
                            child: Text(c.name),
                          ),
                        ),
                      ],
                      onChanged: (v) =>
                          setModalState(() => assignedClassroomId = v),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Subject Specialties',
                      style: TextStyle(
                        fontWeight: FontWeight.w600,
                        fontSize: 13,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: ecs.subjects.map((s) {
                        final isSelected = selectedSubjects.contains(s.id);
                        return Material(
                          color: isSelected ? p.primarySoftBg : p.surfaceSubtle,
                          borderRadius: BorderRadius.circular(8),
                          child: InkWell(
                            borderRadius: BorderRadius.circular(8),
                            onTap: () {
                              setModalState(() {
                                if (isSelected) {
                                  selectedSubjects.remove(s.id);
                                } else {
                                  selectedSubjects.add(s.id);
                                }
                              });
                            },
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: isSelected
                                      ? p.primarySoftBorder
                                      : p.border,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (isSelected) ...[
                                    Icon(
                                      Icons.check,
                                      size: 13,
                                      color: p.primary,
                                    ),
                                    const SizedBox(width: 4),
                                  ],
                                  Text(
                                    s.name,
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: isSelected
                                          ? p.primary
                                          : p.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                    if (activeConflict != null) ...[
                      const SizedBox(height: 10),
                      UniqueConflictBanner(
                        conflict: activeConflict,
                        busy: isSubmitting,
                        restoreLabel: 'Restore Archived Teacher',
                        onRestoreArchived: activeConflict.isArchived
                            ? () async {
                                setModalState(() => isSubmitting = true);
                                final restoreErr = await notifier
                                    .restoreTeacher(
                                      activeConflict.conflictingEntityId,
                                    );
                                if (restoreErr != null) {
                                  if (ctx.mounted) {
                                    setModalState(() {
                                      isSubmitting = false;
                                      serverConflict = restoreErr;
                                    });
                                  }
                                  return;
                                }
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (context.mounted) {
                                  showActionSnackBar(
                                    context,
                                    kind: ActionFeedbackKind.success,
                                    message:
                                        'Restored ${activeConflict.ownerLabel} from archive.',
                                  );
                                }
                              }
                            : null,
                      ),
                    ],
                    if (error != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: p.dangerSoftBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.dangerBorder),
                        ),
                        child: Text(
                          error!,
                          style: TextStyle(
                            color: p.danger,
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
                onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: isSubmitting || liveConflict != null
                    ? null
                    : () async {
                        final name = nameCtrl.text.trim();
                        final email = emailCtrl.text.trim();
                        if (name.isEmpty || !email.contains('@')) {
                          setModalState(() {
                            error =
                                'Enter the teacher name and a valid staff email address.';
                          });
                          return;
                        }
                        var homeroomDecision = const HomeroomCollisionDecision(
                          confirmed: true,
                          reassignFromOtherClassrooms: false,
                        );
                        final homeroomChanged =
                            assignedClassroomId != initialClassroomId;
                        if (homeroomChanged) {
                          if (assignedClassroomId != null) {
                            homeroomDecision =
                                await confirmHomeroomReassignment(
                                  context: ctx,
                                  ecs: ref.read(schoolEcsProvider),
                                  targetClassroomId: assignedClassroomId!,
                                  nextTeacherId:
                                      existing?.id ?? '__pending_teacher__',
                                  nextTeacherName: name,
                                );
                            if (!homeroomDecision.confirmed) {
                              return;
                            }
                          } else if (initialClassroomId != null) {
                            homeroomDecision =
                                await confirmHomeroomReassignment(
                                  context: ctx,
                                  ecs: ref.read(schoolEcsProvider),
                                  targetClassroomId: initialClassroomId,
                                  nextTeacherId: null,
                                );
                            if (!homeroomDecision.confirmed) {
                              return;
                            }
                          }
                        }
                        if (!ctx.mounted) {
                          return;
                        }
                        setModalState(() {
                          isSubmitting = true;
                          error = null;
                          serverConflict = null;
                        });
                        final teacher = TeacherEntity(
                          id:
                              existing?.id ??
                              'tch_${DateTime.now().millisecondsSinceEpoch}',
                          name: name,
                          email: email,
                          subjectIds: selectedSubjects.toList(),
                        );
                        final conflict = await notifier.upsertTeacher(teacher);
                        if (conflict != null) {
                          if (ctx.mounted) {
                            setModalState(() {
                              isSubmitting = false;
                              serverConflict = conflict;
                            });
                          }
                          return;
                        }
                        if (homeroomChanged) {
                          if (assignedClassroomId != null) {
                            await notifier.assignClassTeacher(
                              classroomId: assignedClassroomId!,
                              teacherId: teacher.id,
                              reassignFromOtherClassrooms:
                                  homeroomDecision.reassignFromOtherClassrooms,
                            );
                          } else if (initialClassroomId != null) {
                            await notifier.assignClassTeacher(
                              classroomId: initialClassroomId,
                              teacherId: null,
                            );
                          }
                        }
                        if (ctx.mounted) {
                          Navigator.pop(ctx);
                        }
                        if (context.mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.success,
                            message: 'Teacher "${teacher.name}" saved.',
                          );
                        }
                      },
                child: Text(isSubmitting ? 'Saving...' : 'Save Teacher'),
              ),
            ],
          );
        },
      ),
    );
  }

  void _showLearnerDialog(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
    LearnerEntity? existing,
  ) {
    if (ecs.classrooms.isEmpty) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.warning,
        message:
            'Please create at least one classroom before enrolling learners.',
      );
      return;
    }
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final totalSequence =
        ecs.learners.length +
        ecs.graduatedLearners.length +
        ecs.transferredLearners.length +
        1;
    final admCtrl = TextEditingController(
      text:
          existing?.admissionNo ??
          'ADM-${ecs.activeAcademicYear}-${totalSequence.toString().padLeft(3, "0")}',
    );
    var selectedClassId = existing?.classroomId ?? ecs.classrooms.first.id;
    String? selectedLocationId = existing?.locationId;
    final parentCtrl = TextEditingController(text: existing?.parentName ?? '');
    final emailCtrl = TextEditingController(text: existing?.parentEmail ?? '');
    final phoneCtrl = TextEditingController(
      text: existing?.guardianPhone ?? '+254 7',
    );
    String? error;
    UniqueConflict? serverConflict;
    var isSubmitting = false;

    showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final dp = modalCtx.schola;
          final liveConflict = UniquenessRegistry.checkLearnerAdm(
            ref.read(schoolEcsProvider),
            admCtrl.text,
            ignoreLearnerId: existing?.id,
          );
          final activeConflict = serverConflict ?? liveConflict;
          return AlertDialog(
            title: Text(
              existing == null ? 'Enroll New Learner' : 'Edit Learner',
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Learner Full Name *',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: admCtrl,
                      onChanged: (_) => setModalState(() {
                        serverConflict = null;
                        error = null;
                      }),
                      decoration: const InputDecoration(
                        labelText: 'Admission Number *',
                      ),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String>(
                      key: ValueKey(('dd_53', selectedClassId)),
                      initialValue: selectedClassId,
                      decoration: const InputDecoration(
                        labelText: 'Assigned Classroom',
                      ),
                      items: ecs.classrooms
                          .map(
                            (c) => DropdownMenuItem(
                              value: c.id,
                              child: Text(c.name),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setModalState(() => selectedClassId = v);
                        }
                      },
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<String?>(
                      key: ValueKey(('dd_54', selectedLocationId)),
                      initialValue: selectedLocationId,
                      decoration: const InputDecoration(
                        labelText: 'Catchment / Bus Zone',
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Unassigned Route'),
                        ),
                        ...ecs.locations.map(
                          (loc) => DropdownMenuItem<String?>(
                            value: loc.id,
                            child: Text(loc.name),
                          ),
                        ),
                      ],
                      onChanged: (v) =>
                          setModalState(() => selectedLocationId = v),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: parentCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Primary Guardian Name *',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: emailCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Guardian Email',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: phoneCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Guardian Phone',
                      ),
                    ),
                    if (activeConflict != null) ...[
                      const SizedBox(height: 10),
                      UniqueConflictBanner(
                        conflict: activeConflict,
                        busy: isSubmitting,
                        restoreLabel:
                            ecs.findExitedLearnerById(
                                  activeConflict.conflictingEntityId,
                                ) !=
                                null
                            ? 'Re-enroll Learner'
                            : 'Restore Archived Learner',
                        onRestoreArchived: activeConflict.isArchived
                            ? () async {
                                setModalState(() => isSubmitting = true);
                                final isExited =
                                    ecs.findExitedLearnerById(
                                      activeConflict.conflictingEntityId,
                                    ) !=
                                    null;
                                final restoreErr = isExited
                                    ? await notifier
                                          .restoreExitedLearnerToActive(
                                            learnerId: activeConflict
                                                .conflictingEntityId,
                                          )
                                    : await notifier.restoreLearner(
                                        activeConflict.conflictingEntityId,
                                      );
                                if (restoreErr != null) {
                                  if (ctx.mounted) {
                                    setModalState(() {
                                      isSubmitting = false;
                                      serverConflict = restoreErr;
                                    });
                                  }
                                  return;
                                }
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (context.mounted) {
                                  showActionSnackBar(
                                    context,
                                    kind: ActionFeedbackKind.success,
                                    message: isExited
                                        ? 'Re-enrolled ${activeConflict.ownerLabel} to active learners.'
                                        : 'Restored ${activeConflict.ownerLabel} from archive.',
                                  );
                                }
                              }
                            : null,
                      ),
                    ],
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
                onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: isSubmitting || liveConflict != null
                    ? null
                    : () async {
                        final name = nameCtrl.text.trim();
                        final adm = admCtrl.text.trim();
                        final parent = parentCtrl.text.trim();
                        if (name.isEmpty || adm.isEmpty || parent.isEmpty) {
                          setModalState(() {
                            error =
                                'Enter learner name, admission number, and guardian name.';
                          });
                          return;
                        }
                        setModalState(() {
                          isSubmitting = true;
                          error = null;
                          serverConflict = null;
                        });
                        final learner = LearnerEntity(
                          id:
                              existing?.id ??
                              'lrn_${DateTime.now().millisecondsSinceEpoch}',
                          name: name,
                          admissionNo: adm,
                          classroomId: selectedClassId,
                          locationId: selectedLocationId,
                          parentName: parent,
                          parentEmail: emailCtrl.text.trim().isEmpty
                              ? 'parent@school.org'
                              : emailCtrl.text.trim(),
                          guardianPhone: phoneCtrl.text.trim(),
                          registeredAt:
                              existing?.registeredAt ??
                              DateTime.now().toIso8601String().substring(0, 10),
                          enrollmentStatus:
                              existing?.enrollmentStatus ?? 'Active',
                          internalHealthNote:
                              existing?.internalHealthNote ?? '',
                          customFields: existing?.customFields ?? const {},
                        );
                        final conflict = await notifier.upsertLearner(learner);
                        if (conflict != null) {
                          if (ctx.mounted) {
                            setModalState(() {
                              isSubmitting = false;
                              serverConflict = conflict;
                            });
                          }
                          return;
                        }
                        if (ctx.mounted) {
                          Navigator.pop(ctx);
                        }
                        if (context.mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.success,
                            message: 'Learner "${learner.name}" saved.',
                          );
                        }
                      },
                child: Text(isSubmitting ? 'Saving...' : 'Save Learner'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showCsvImportDialog(
    BuildContext context,
    SchoolEcsState ecs,
    SchoolEcsNotifier notifier,
  ) async {
    if (ecs.classrooms.isEmpty) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.warning,
        message: 'Create classrooms first before importing learners.',
      );
      return;
    }
    final prefilled = buildLearnerEntryTemplateCsv(ecs);
    await showSpreadsheetImportDialog(
      context: context,
      title: 'Import Learners Roster (Excel / CSV / Paste)',
      subtitle:
          'Upload a CSV/TSV file or paste rows from Microsoft Excel / Google Sheets. Duplicate admission numbers and archived records are highlighted before saving.',
      requiredColumns: const ['admission_no', 'name'],
      optionalColumns: const [
        'classroom',
        'parent_name',
        'parent_email',
        'guardian_phone',
        'registered_at',
        'status',
      ],
      noun: 'learner',
      templateCsv: learnerCsvTemplate,
      templateFileName: 'learners-roster-template.csv',
      prefilledTemplateCsv: prefilled != learnerCsvTemplate ? prefilled : null,
      prefilledTemplateFileName: 'learners-school-template.csv',
      referenceState: ecs,
      referenceFocusTemplateId: 'learners',
      supportsConflictResolution: true,
      onPreviewWithMode: (rawText, mode) {
        final latestEcs = ref.read(schoolEcsProvider);
        final plan = planLearnerImport(
          latestEcs,
          rawText,
          fallbackClassroomId: latestEcs.classrooms.firstOrNull?.id,
          conflictMode: mode,
        );
        return SpreadsheetPreviewSummary(
          validCount: plan.learners.length,
          errors: plan.errors,
          warnings: plan.warnings,
          conflicts: plan.conflicts,
          metrics: [
            SpreadsheetMetric(
              label: 'New Enrollments',
              value: '${plan.newCount}',
              tone: SpreadsheetMetricTone.success,
            ),
            SpreadsheetMetric(
              label: 'Updated Learners',
              value: '${plan.updatedCount}',
              tone: SpreadsheetMetricTone.primary,
            ),
            if (plan.skippedConflictsCount > 0)
              SpreadsheetMetric(
                label: 'Skipped Conflicts',
                value: '${plan.skippedConflictsCount}',
                tone: SpreadsheetMetricTone.warning,
              ),
          ],
          sampleLines: [
            for (final l in plan.learners.take(4))
              '${l.admissionNo} · ${l.name} (${l.enrollmentStatus})',
          ],
        );
      },
      onImportWithMode: (rawText, mode) async {
        final latestEcs = ref.read(schoolEcsProvider);
        final plan = planLearnerImport(
          latestEcs,
          rawText,
          fallbackClassroomId: latestEcs.classrooms.firstOrNull?.id,
          conflictMode: mode,
        );
        if (plan.learners.isEmpty) {
          return CsvImportOutcome(0, plan.errors);
        }
        final saved = await notifier.upsertLearners(plan.learners);
        if (mounted) {
          showActionSnackBar(
            context,
            kind: ActionFeedbackKind.success,
            message: plan.skippedConflictsCount > 0
                ? 'Imported $saved learners (${plan.skippedConflictsCount} conflict(s) skipped).'
                : 'Imported $saved learners via spreadsheet.',
          );
        }
        return CsvImportOutcome(saved, plan.errors);
      },
    );
  }
}
