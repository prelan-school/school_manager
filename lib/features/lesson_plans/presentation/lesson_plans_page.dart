import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../core/ecs/csv_imports.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/teacher_scope.dart';
import '../../../core/ecs/uniqueness_engine.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/analytics_charts.dart';
import '../../../core/widgets/csv_import_dialog.dart';
import '../../../core/widgets/data_entry_templates_dialog.dart';
import '../../../core/widgets/lottie_loading_widgets.dart';
import '../../../core/widgets/reusable_catalog_pickers.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../../school_diary/presentation/diary_dialogs.dart';
import '../domain/lesson_plan.dart';
import 'widgets/lesson_plan_form_dialog.dart';

class LessonPlansPage extends ConsumerStatefulWidget {
  const LessonPlansPage({super.key});

  @override
  ConsumerState<LessonPlansPage> createState() => _LessonPlansPageState();
}

class _LessonPlansPageState extends ConsumerState<LessonPlansPage> {
  String _filterMode = 'all'; // 'all' | 'planned' | 'in_progress' | 'taught'
  String _classroomFilter = 'ALL';
  String _subjectFilter = 'ALL';
  bool _pageDataLoading = false;
  final Set<String> _loadedClassScopes = {};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final ecs = ref.read(schoolEcsProvider);
      if (ecs.isLiveSynced) {
        await ref.read(schoolEcsProvider.notifier).ensureCatalogLoaded();
      }
    });
  }

  bool _isScopeLoaded(SchoolEcsState ecs, String classKey) =>
      !ecs.isLiveSynced ||
      _loadedClassScopes.contains('ALL') ||
      _loadedClassScopes.contains(classKey);

  Future<void> _loadLessonPlansData({
    String? classroomId,
    bool forceRefresh = false,
  }) async {
    if (mounted) {
      setState(() => _pageDataLoading = true);
    }
    try {
      final scopeKey =
          (classroomId == null || classroomId.isEmpty) ? 'ALL' : classroomId;
      final cleanClass = scopeKey == 'ALL' ? null : scopeKey;
      final notifier = ref.read(schoolEcsProvider.notifier);
      await notifier.ensureCatalogLoaded(forceRefresh: forceRefresh);
      await Future.wait([
        notifier.ensureLessonPlansLoaded(
          classroomId: cleanClass,
          forceRefresh: forceRefresh,
        ),
        notifier.ensureSchemesLoaded(
          classroomId: cleanClass,
          forceRefresh: forceRefresh,
        ),
      ]);
      if (mounted) {
        setState(() => _loadedClassScopes.add(scopeKey));
      }
    } finally {
      if (mounted) {
        setState(() => _pageDataLoading = false);
      }
    }
  }

  SchoolEcsState _scopedEcsFor(SchoolEcsState rawEcs, TeacherScope scope) {
    if (!scope.isTeacher) return rawEcs;
    return rawEcs.copyWith(
      subjects: scope.visibleSubjects(rawEcs),
      classrooms: scope.visibleTeachingClassrooms(rawEcs),
      teachers: scope.visibleTeachers(rawEcs),
      strands: rawEcs.strands.where(scope.canViewSchemeStrand).toList(),
      substrands: rawEcs.substrands.where(scope.canViewSchemeSubstrand).toList(),
      lessonPlans: rawEcs.lessonPlans.where(scope.canViewLessonPlan).toList(),
    );
  }

  Future<void> _openLessonImportDialog(
    String defaultTeacherId,
    TeacherScope scope,
  ) async {
    final initialEcs = ref.read(schoolEcsProvider);
    final scopedInitial = _scopedEcsFor(initialEcs, scope);
    if (scope.isTeacher &&
        (!scope.hasTeacherProfile ||
            scopedInitial.classrooms.isEmpty ||
            scopedInitial.subjects.isEmpty)) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.warning,
        message:
            'Assign at least one homeroom or timetabled stream and learning area before importing lesson plans.',
      );
      return;
    }
    final prefilled = buildLessonPlanEntryTemplateCsv(
      scopedInitial,
      classroomId: _classroomFilter,
    );
    await showSpreadsheetImportDialog(
      context: context,
      title: 'Import Lesson Plans (Excel / CSV / Paste)',
      subtitle:
          'Upload a CSV/TSV file or paste rows from Microsoft Excel / Google Sheets. Leave outcomes, inquiry questions, experiences, resources, or assessment empty to inherit directly from the matched Scheme Substrand.',
      requiredColumns: const [
        'classroom',
        'subject',
        'substrand_code',
        'lesson_title',
        'scheduled_date',
      ],
      optionalColumns: const [
        'week',
        'periods',
        'status',
        'lessons_delivered',
        'teacher',
        'specific_learning_outcomes',
        'key_inquiry_questions',
        'learning_experiences',
        'learning_resources',
        'assessment_methods',
        'assessment_activity',
        'reflection_note',
      ],
      noun: 'lesson plan',
      templateCsv: lessonPlanCsvTemplate,
      templateFileName: 'lesson-plans-template.csv',
      prefilledTemplateCsv:
          prefilled != lessonPlanCsvTemplate ? prefilled : null,
      prefilledTemplateFileName: 'lesson-plans-from-scheme.csv',
      normalizationNote:
          'learning_resources and assessment_methods accept comma-separated reusable codes (e.g. "LR-FRC, LR-PVG" and "OBS, ORL, WRT"). Blank instructional fields inherit automatically from the linked Scheme Substrand.',
      referenceState: scopedInitial,
      referenceFocusTemplateId: 'lessons',
      supportsConflictResolution: true,
      onPreviewWithMode: (rawText, mode) {
        final ecs = _scopedEcsFor(ref.read(schoolEcsProvider), scope);
        final plan = planLessonPlanImport(
          ecs,
          rawText,
          defaultTeacherId: defaultTeacherId,
          conflictMode: mode,
        );
        return SpreadsheetPreviewSummary(
          validCount: plan.plans.length,
          errors: plan.errors,
          warnings: plan.warnings,
          conflicts: plan.conflicts,
          metrics: [
            SpreadsheetMetric(
              label: 'New Lessons',
              value: '${plan.newPlansCount}',
              tone: SpreadsheetMetricTone.success,
            ),
            SpreadsheetMetric(
              label: 'Updated Lessons',
              value: '${plan.updatedPlansCount}',
              tone: SpreadsheetMetricTone.primary,
            ),
            if (plan.skippedConflictsCount > 0)
              SpreadsheetMetric(
                label: 'Skipped Conflicts',
                value: '${plan.skippedConflictsCount}',
                tone: SpreadsheetMetricTone.warning,
              ),
            SpreadsheetMetric(
              label: 'Auto-Inherited Fields',
              value: '${plan.inheritedFieldsCount}',
              tone: SpreadsheetMetricTone.primary,
            ),
          ],
          sampleLines: [
            for (final lp in plan.plans.take(4))
              '${lp.scheduledDate} · ${lp.title} (${lp.periodsAllocated}p${lp.weekNumber.isNotEmpty ? ' · ${lp.weekNumber}' : ''})',
          ],
        );
      },
      onImportWithMode: (rawText, mode) async {
        final ecs = _scopedEcsFor(ref.read(schoolEcsProvider), scope);
        final plan = planLessonPlanImport(
          ecs,
          rawText,
          defaultTeacherId: defaultTeacherId,
          conflictMode: mode,
        );
        if (plan.plans.isEmpty) {
          return CsvImportOutcome(0, plan.errors);
        }
        final saved = await ref
            .read(schoolEcsProvider.notifier)
            .importLessonPlansBatch(plan.plans);
        if (mounted) {
          showActionSnackBar(
            context,
            kind: ActionFeedbackKind.success,
            message: plan.skippedConflictsCount > 0
                ? 'Imported $saved lesson plans (${plan.skippedConflictsCount} existing plan(s) skipped).'
                : 'Imported $saved lesson plans (${plan.inheritedFieldsCount} fields inherited from Schemes).',
          );
        }
        return CsvImportOutcome(saved, plan.errors);
      },
    );
  }


  Future<void> _assignResourcesToLesson(LessonPlanEntity lp) async {
    final picked = await showLearningResourceMultiSelectDialog(
      context,
      ref,
      initialSelected: lp.learningResources,
      title: 'Learning Resources · ${lp.title}',
    );
    if (picked == null) return;
    await ref
        .read(schoolEcsProvider.notifier)
        .updateLessonPlanResourcesAndMethods(
          lessonPlanId: lp.id,
          learningResources: picked,
        );
    if (mounted) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.success,
        message: 'Updated learning resources for "${lp.title}".',
      );
    }
  }

  Future<void> _assignMethodsToLesson(LessonPlanEntity lp) async {
    final picked = await showAssessmentMethodMultiSelectDialog(
      context,
      ref,
      initialSelected: lp.assessmentMethods,
      title: 'Assessment Methods · ${lp.title}',
    );
    if (picked == null) return;
    await ref
        .read(schoolEcsProvider.notifier)
        .updateLessonPlanResourcesAndMethods(
          lessonPlanId: lp.id,
          assessmentMethods: picked,
        );
    if (mounted) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.success,
        message: 'Updated assessment methods for "${lp.title}".',
      );
    }
  }

  Future<void> _confirmDeleteLesson(LessonPlanEntity plan) async {
    final p = context.schola;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Delete Registered Lesson?'),
        content: Text(
          'Remove "${plan.title}" from the Lessons Registry?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: p.danger),
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(schoolEcsProvider.notifier).deleteLessonPlan(plan.id);
      if (mounted) {
        showActionSnackBar(
          context,
          kind: ActionFeedbackKind.info,
          message: 'Lesson plan "${plan.title}" deleted.',
        );
      }
    }
  }

  Future<void> _duplicateLessonPlan(LessonPlanEntity plan) async {
    final currentState = ref.read(schoolEcsProvider);
    final targetDate = DateTime.now().toIso8601String().substring(0, 10);
    var copyTitle = 'Copy of ${plan.title}';
    for (var n = 2;
        UniquenessRegistry.checkLessonPlan(
              currentState,
              plan.copyWith(
                title: copyTitle,
                scheduledDate: targetDate,
              ),
            ) !=
            null;
        n++) {
      copyTitle = 'Copy $n of ${plan.title}';
    }
    final duplicate = LessonPlanEntity(
      id: 'lp_${DateTime.now().millisecondsSinceEpoch}',
      teacherId: plan.teacherId,
      classroomId: plan.classroomId,
      subjectId: plan.subjectId,
      strandId: plan.strandId,
      substrandId: plan.substrandId,
      title: copyTitle,
      scheduledDate: targetDate,
      lessonsDelivered: 0,
      status: LessonStatus.planned,
      reflectionNote: plan.reflectionNote,
      weekNumber: plan.weekNumber,
      periodsAllocated: plan.periodsAllocated,
      specificLearningOutcomes: plan.specificLearningOutcomes,
      keyInquiryQuestions: plan.keyInquiryQuestions,
      learningExperiences: plan.learningExperiences,
      learningResources: plan.learningResources,
      assessmentMethods: plan.assessmentMethods,
      assessmentActivity: plan.assessmentActivity,
      academicYear: plan.effectiveAcademicYear,
    );
    final conflict =
        await ref.read(schoolEcsProvider.notifier).addLessonPlan(duplicate);
    if (!mounted) {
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
      message: 'Duplicated lesson "$copyTitle".',
    );
  }

  void _promptAddHomeworkToDiary(
    LessonPlanEntity plan,
    PortalRole role,
    String teacherId,
  ) {
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Add Homework to Class Diary?'),
        content: Text(
          'Lesson "${plan.title}" was marked Taught. Would you like to log homework for this class in the School Diary now?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogCtx),
            child: const Text('Not Now'),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.book_outlined, size: 16),
            label: const Text('Send Homework Note'),
            onPressed: () {
              Navigator.pop(dialogCtx);
              showBroadcastDiaryDialog(
                context: context,
                ref: ref,
                role: role,
                teacherId: teacherId,
              );
            },
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final user = ref.watch(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final ecs = ref.watch(schoolEcsProvider);
    final scope = TeacherScope.resolve(ecs, role: role, user: user);
    final isAdmin = role == PortalRole.admin;
    final canEdit = isAdmin ||
        (role == PortalRole.teacher &&
            scope.hasTeacherProfile &&
            scope.assignedSubjects.isNotEmpty);
    final defaultTeacherId = role == PortalRole.teacher
        ? (scope.resolvedTeacherId ?? '')
        : (user?.teacherId ?? ecs.teachers.firstOrNull?.id ?? 'tch_default');

    final visibleClassrooms = scope.visibleTeachingClassrooms(ecs);
    final effectiveClassFilter = (_classroomFilter == 'ALL' ||
            visibleClassrooms.any((c) => c.id == _classroomFilter))
        ? _classroomFilter
        : 'ALL';

    final visibleSubjects = scope.visibleSubjects(ecs);
    final effectiveSubjectFilter = (_subjectFilter == 'ALL' ||
            visibleSubjects.any((s) => s.id == _subjectFilter))
        ? _subjectFilter
        : 'ALL';

    final yearPlans = role == PortalRole.teacher
        ? ecs.activeYearLessonPlans.where(scope.canViewLessonPlan).toList()
        : ecs.activeYearLessonPlans;
    final filtered = yearPlans.where((lp) {
      if (effectiveClassFilter != 'ALL' &&
          lp.classroomId != effectiveClassFilter) {
        return false;
      }
      if (effectiveSubjectFilter != 'ALL' &&
          lp.subjectId != effectiveSubjectFilter) {
        return false;
      }
      if (_filterMode == 'planned' && lp.status != LessonStatus.planned) {
        return false;
      }
      if (_filterMode == 'in_progress' &&
          lp.status != LessonStatus.inProgress) {
        return false;
      }
      if (_filterMode == 'taught' && lp.status != LessonStatus.taught) {
        return false;
      }
      return true;
    }).toList();

    final plannedCount =
        yearPlans.where((lp) => lp.status == LessonStatus.planned).length;
    final inProgressCount =
        yearPlans.where((lp) => lp.status == LessonStatus.inProgress).length;
    final taughtCount =
        yearPlans.where((lp) => lp.status == LessonStatus.taught).length;

    final showPageOverlay = _pageDataLoading;

    return ScholaPageContainer(
      children: [
        ScholaLoadingOverlay(
          isLoading: showPageOverlay,
          message: 'Loading lesson plans...',
          subtitle:
              'Syncing registered lessons, scheme targets, and delivery stats...',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScholaSectionHeader(
          title: 'Lesson Plans (${ecs.activeAcademicYear})',
          subtitle: role == PortalRole.teacher
              ? 'Prepare curriculum lessons for ${ecs.activeAcademicYear} in your assigned learning areas, inherit scheme targets, and track syllabus delivery.'
              : 'Prepare curriculum lessons for ${ecs.activeAcademicYear}, inherit scheme targets, attach resources and assessment methods, and track taught syllabus progress.',
          actions: [
            OutlinedButton.icon(
              onPressed: _pageDataLoading
                  ? null
                  : () => _loadLessonPlansData(
                        classroomId: effectiveClassFilter,
                        forceRefresh: _isScopeLoaded(ecs, effectiveClassFilter),
                      ),
              icon: Icon(
                _isScopeLoaded(ecs, effectiveClassFilter)
                    ? Icons.refresh
                    : Icons.download_outlined,
                size: 16,
              ),
              label: Text(
                _pageDataLoading
                    ? 'Loading...'
                    : (_isScopeLoaded(ecs, effectiveClassFilter)
                        ? 'Refresh'
                        : 'Load Plans'),
              ),
            ),
            if (canEdit) ...[
              OutlinedButton.icon(
                onPressed: () => showCatalogRegistryDialog(
                  context,
                  ref,
                  allowDelete: isAdmin,
                ),
                icon: const Icon(Icons.inventory_2_outlined, size: 16),
                label: const Text('Saved Codes'),
              ),
              OutlinedButton.icon(
                onPressed: () => showDataEntryTemplatesDialog(
                  context: context,
                  ecs: ecs,
                  initialClassroomId: effectiveClassFilter,
                  teacherScope: scope,
                ),
                icon: const Icon(Icons.download_outlined, size: 16),
                label: const Text('Templates'),
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    _openLessonImportDialog(defaultTeacherId, scope),
                icon: const Icon(Icons.upload_file_outlined, size: 16),
                label: const Text('Import Excel / CSV'),
              ),
              FilledButton.icon(
                onPressed: () => showLessonPlanFormDialog(
                  context: context,
                  ref: ref,
                  role: role,
                  defaultTeacherId: defaultTeacherId,
                  scope: scope,
                ),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Lesson'),
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, constraints) {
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
                    label: 'Total Registered',
                    value: '${yearPlans.length}',
                    icon: Icons.menu_book_outlined,
                    accentColor: p.textPrimary,
                    softBgColor: p.surfaceMuted,
                  ),
                ),
                SizedBox(
                  width: tileWidth,
                  child: ScholaKpiCard(
                    label: 'Planned',
                    value: '$plannedCount',
                    icon: Icons.schedule_outlined,
                    accentColor: p.warning,
                    softBgColor: p.warningSoftBg,
                  ),
                ),
                SizedBox(
                  width: tileWidth,
                  child: ScholaKpiCard(
                    label: 'In Progress',
                    value: '$inProgressCount',
                    icon: Icons.play_circle_outline,
                    accentColor: p.primary,
                    softBgColor: p.primarySoftBg,
                  ),
                ),
                SizedBox(
                  width: tileWidth,
                  child: ScholaKpiCard(
                    label: 'Taught Plans',
                    value: '$taughtCount',
                    icon: Icons.check_circle_outline,
                    accentColor: p.success,
                    softBgColor: p.successSoftBg,
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        ScholaCard(
          padding: const EdgeInsets.all(14),
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ScholaSegmentedSwitch<String>(
                selected: _filterMode,
                onChanged: (v) => setState(() => _filterMode = v),
                options: [
                  ScholaSegmentOption(
                    value: 'all',
                    label: 'All (${yearPlans.length})',
                  ),
                  ScholaSegmentOption(
                    value: 'planned',
                    label: 'Planned ($plannedCount)',
                  ),
                  ScholaSegmentOption(
                    value: 'in_progress',
                    label: 'In Progress ($inProgressCount)',
                  ),
                  ScholaSegmentOption(
                    value: 'taught',
                    label: 'Taught ($taughtCount)',
                  ),
                ],
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 220),
                child: ScholaLottieDropdownField(
                  isLoading:
                      ecs.hasAnyLoadingScope && visibleClassrooms.isEmpty,
                  labelText: 'Classroom Filter',
                  loadingMessage: 'Loading classrooms...',
                  child: DropdownButtonFormField<String>(
                    key: ValueKey(('dd_36', effectiveClassFilter)),
                    initialValue: effectiveClassFilter,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Classroom Filter',
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'ALL',
                        child: Text(
                          role == PortalRole.teacher
                              ? 'My Classes'
                              : 'All Classrooms',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      ...visibleClassrooms.map(
                        (c) => DropdownMenuItem(
                          value: c.id,
                          child: Text(c.name, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setState(() {
                          _classroomFilter = v;
                        });
                      }
                    },
                  ),
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 240),
                child: ScholaLottieDropdownField(
                  isLoading: ecs.hasAnyLoadingScope && visibleSubjects.isEmpty,
                  labelText: 'Learning Area Filter',
                  loadingMessage: 'Loading learning areas...',
                  child: DropdownButtonFormField<String>(
                    key: ValueKey(('dd_sub_flt', effectiveSubjectFilter)),
                    initialValue: effectiveSubjectFilter,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Learning Area Filter',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: 'ALL',
                        child: Text(
                          'All Learning Areas',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      ...visibleSubjects.map(
                        (s) => DropdownMenuItem(
                          value: s.id,
                          child: Text(
                            '${s.code} · ${s.name}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setState(() {
                          _subjectFilter = v;
                        });
                      }
                    },
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: _pageDataLoading
                    ? null
                    : () => _loadLessonPlansData(
                          classroomId: effectiveClassFilter,
                          forceRefresh:
                              _isScopeLoaded(ecs, effectiveClassFilter),
                        ),
                icon: Icon(
                  _isScopeLoaded(ecs, effectiveClassFilter)
                      ? Icons.refresh
                      : Icons.download_outlined,
                  size: 16,
                ),
                label: Text(
                  _pageDataLoading
                      ? 'Loading...'
                      : (_isScopeLoaded(ecs, effectiveClassFilter)
                          ? 'Refresh Plans'
                          : 'Load Plans'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ScholaTabLoadingGate(
          tabKey: 'lp_$_filterMode',
          loadingMessage: _lessonTabLoadingMessage(_filterMode),
          isDataLoading: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!_isScopeLoaded(ecs, effectiveClassFilter))
                ScholaEmptyState(
                  icon: Icons.menu_book_outlined,
                  title: 'Ready to load lesson plans',
                  message:
                      'Choose a classroom (or All Classrooms) above and click Load Plans to fetch only what you need.',
                  action: FilledButton.icon(
                    onPressed: _pageDataLoading
                        ? null
                        : () => _loadLessonPlansData(
                              classroomId: effectiveClassFilter,
                            ),
                    icon: const Icon(Icons.download_outlined, size: 16),
                    label: const Text('Load Plans'),
                  ),
                )
              else if (filtered.isEmpty)
          ScholaEmptyState(
            icon: Icons.menu_book_outlined,
            title: 'No matching lesson plans',
            message: role == PortalRole.teacher &&
                    (!scope.hasTeacherProfile ||
                        scope.assignedSubjects.isEmpty)
                ? 'No teacher profile or assigned learning areas are linked to your account yet.'
                : 'No registered lessons match the current status filter and classroom selection.',
            action: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                if (_filterMode != 'all' ||
                    effectiveClassFilter != 'ALL' ||
                    effectiveSubjectFilter != 'ALL')
                  OutlinedButton(
                    onPressed: () => setState(() {
                      _filterMode = 'all';
                      _classroomFilter = 'ALL';
                      _subjectFilter = 'ALL';
                    }),
                    child: const Text('Clear Filters'),
                  ),
                if (canEdit)
                  FilledButton.icon(
                    onPressed: () => showLessonPlanFormDialog(
                  context: context,
                  ref: ref,
                      role: role,
                      defaultTeacherId: defaultTeacherId,
                      scope: scope,
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add Lesson'),
                  ),
              ],
            ),
          )
        else
          ...filtered.map(
            (lp) => _buildLessonCard(p, ecs, lp, role, defaultTeacherId, scope),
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

  String _lessonTabLoadingMessage(String filterMode) {
    switch (filterMode) {
      case 'planned':
        return 'Loading planned lesson schedule...';
      case 'in_progress':
        return 'Loading in-progress lessons...';
      case 'taught':
        return 'Loading taught lesson records...';
      default:
        return 'Loading all lesson plans...';
    }
  }

  Widget _buildLessonCard(
    ScholaPalette p,
    SchoolEcsState ecs,
    LessonPlanEntity lp,
    PortalRole role,
    String defaultTeacherId,
    TeacherScope scope,
  ) {
    final subj = ecs.subjects.where((s) => s.id == lp.subjectId).firstOrNull;
    final sub = ecs.substrands
        .where((s) => s.id == lp.substrandId)
        .firstOrNull;
    final teacher = ecs.teachers.where((t) => t.id == lp.teacherId).firstOrNull;
    final classroom = ecs.classrooms.where((c) => c.id == lp.classroomId).firstOrNull;
    final isAdmin = role == PortalRole.admin;
    final canEdit = isAdmin ||
        (role == PortalRole.teacher &&
            scope.hasTeacherProfile &&
            scope.canViewLessonPlan(lp));

    final statusColors = lp.status == LessonStatus.taught
        ? (p.success, p.successSoftBg, p.successBorder)
        : lp.status == LessonStatus.inProgress
            ? (p.primary, p.primarySoftBg, p.primarySoftBorder)
            : (p.textSecondary, p.surfaceMuted, p.border);

    return ScholaCard(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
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
                      '${lp.scheduledDate} · ${classroom?.name ?? lp.classroomId} · ${subj?.name ?? ''} · ${sub?.code ?? ''} ${sub?.title ?? ''}',
                      style: TextStyle(fontSize: 12, color: p.textMuted),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      lp.title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              ScholaBadge(
                label:
                    '${lp.status.label} (${lp.lessonsDelivered}/${sub?.targetLessons ?? 1})',
                foreground: statusColors.$1,
                background: statusColors.$2,
                borderColor: statusColors.$3,
              ),
            ],
          ),
          if (lp.hasCurriculumDetails ||
              lp.periodsAllocated > 1 ||
              (sub?.learningOutcome.isNotEmpty ?? false) ||
              canEdit) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: p.surfaceSubtle,
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: p.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      if (lp.weekNumber.isNotEmpty)
                        ScholaBadge(
                          label: lp.weekNumber,
                          foreground: p.indigo,
                          background: p.indigoSoftBg,
                          borderColor: p.indigoSoftBorder,
                        ),
                      ScholaBadge(
                        label:
                            '${lp.periodsAllocated} period${lp.periodsAllocated == 1 ? '' : 's'}',
                        foreground: p.textSecondary,
                        background: p.surfaceMuted,
                        borderColor: p.border,
                      ),
                      for (final res in lp.learningResources)
                        ScholaBadge(
                          label: formatLearningResourceLabel(
                            res,
                            ecs.learningResources,
                          ),
                          foreground: p.indigo,
                          background: p.indigoSoftBg,
                          borderColor: p.indigoSoftBorder,
                        ),
                      for (final tool in lp.assessmentMethods)
                        ScholaBadge(
                          label: formatAssessmentMethodLabel(
                            tool,
                            ecs.assessmentMethods,
                          ),
                          foreground: p.textSecondary,
                          background: p.surfaceMuted,
                          borderColor: p.border,
                        ),
                      if (canEdit) ...[
                        ActionChip(
                          avatar: const Icon(
                            Icons.inventory_outlined,
                            size: 14,
                          ),
                          label: Text(
                            lp.learningResources.isEmpty
                                ? 'Select Resources'
                                : 'Resources (${lp.learningResources.length})',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _assignResourcesToLesson(lp),
                        ),
                        ActionChip(
                          avatar: const Icon(
                            Icons.fact_check_outlined,
                            size: 14,
                          ),
                          label: Text(
                            lp.assessmentMethods.isEmpty
                                ? 'Select Methods'
                                : 'Methods (${lp.assessmentMethods.length})',
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => _assignMethodsToLesson(lp),
                        ),
                      ],
                    ],
                  ),
                  if (lp.specificLearningOutcomes.isNotEmpty ||
                      (sub?.learningOutcome.isNotEmpty ?? false)) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Learning Outcome: ${lp.specificLearningOutcomes.isNotEmpty ? lp.specificLearningOutcomes : sub!.learningOutcome}',
                      style: TextStyle(
                        fontSize: 12,
                        color: p.textPrimary,
                      ),
                    ),
                  ],
                  if (lp.keyInquiryQuestions.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Inquiry: ${lp.keyInquiryQuestions.join(' · ')}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                  if (lp.learningExperiences.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Experiences: ${lp.learningExperiences}',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                  if (lp.assessmentActivity.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Assessment: ${lp.assessmentActivity}',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: p.primary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
          if (lp.reflectionNote.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              'Reflection: ${lp.reflectionNote}',
              style: TextStyle(fontSize: 12, color: p.textSecondary),
            ),
          ],
          const Divider(height: 20),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Teacher: ${teacher?.name ?? ''}',
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                  AuditAttributionPill(
                    who: ecs.teachers
                            .where((t) => t.id == lp.effectiveTeacherId)
                            .firstOrNull
                            ?.name ??
                        lp.updatedBy ??
                        lp.effectiveTeacherId,
                    when: (lp.taughtAt ?? lp.updatedAt ?? lp.scheduledDate)
                        .replaceFirst('T', ' '),
                  ),
                ],
              ),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  if (canEdit)
                    ScholaSegmentedSwitch<LessonStatus>(
                      compact: true,
                      selected: lp.status,
                      onChanged: (nextStatus) async {
                        final count = nextStatus == LessonStatus.taught
                            ? (lp.lessonsDelivered < 2 ? 2 : lp.lessonsDelivered)
                            : nextStatus == LessonStatus.inProgress
                                ? (lp.lessonsDelivered < 1 ? 1 : lp.lessonsDelivered)
                                : 0;
                        await ref
                            .read(schoolEcsProvider.notifier)
                            .updateLessonPlanStatus(
                              lp.id,
                              nextStatus,
                              count,
                              taughtByTeacherId: role == PortalRole.teacher
                                  ? defaultTeacherId
                                  : lp.teacherId,
                            );
                        if (!mounted) {
                          return;
                        }
                        showActionSnackBar(
                          context,
                          kind: ActionFeedbackKind.success,
                          message:
                              'Lesson "${lp.title}" updated to ${nextStatus.label}.',
                        );
                        if (nextStatus == LessonStatus.taught) {
                          _promptAddHomeworkToDiary(lp, role, defaultTeacherId);
                        }
                      },
                      options: LessonStatus.values
                          .map(
                            (st) => ScholaSegmentOption(
                              value: st,
                              label: st.label,
                            ),
                          )
                          .toList(),
                    ),
                  if (canEdit)
                    IconButton(
                      tooltip: 'Duplicate Lesson',
                      onPressed: () => _duplicateLessonPlan(lp),
                      icon: Icon(
                        Icons.copy_outlined,
                        size: 18,
                        color: p.textSecondary,
                      ),
                    ),
                  if (canEdit)
                    IconButton(
                      tooltip: 'Edit Lesson',
                      onPressed: () => showLessonPlanFormDialog(
                  context: context,
                  ref: ref,
                        role: role,
                        defaultTeacherId: defaultTeacherId,
                        scope: scope,
                        existing: lp,
                      ),
                      icon: Icon(
                        Icons.edit_outlined,
                        size: 18,
                        color: p.textSecondary,
                      ),
                    ),
                  if (isAdmin)
                    IconButton(
                      tooltip: 'Delete Lesson',
                      onPressed: () => _confirmDeleteLesson(lp),
                      icon: Icon(Icons.delete_outline, size: 18, color: p.danger),
                    ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}
