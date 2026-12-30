import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../core/ecs/csv_imports.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/teacher_scope.dart';
import '../../../core/platform/web_io.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/csv_import_dialog.dart';
import '../../../core/widgets/data_entry_templates_dialog.dart';
import '../../../core/widgets/lottie_loading_widgets.dart';
import '../../../core/widgets/reusable_catalog_pickers.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../domain/scheme_nodes.dart';
import 'widgets/scheme_form_dialogs.dart';

class SchemesPage extends ConsumerStatefulWidget {
  const SchemesPage({super.key});

  @override
  ConsumerState<SchemesPage> createState() => _SchemesPageState();
}

class _SchemesPageState extends ConsumerState<SchemesPage> {
  String _selectedGradeLevel = 'ALL';
  String _selectedSubjectId = 'ALL';
  bool _initialLoading = false;
  bool _pageDataLoading = false;
  bool _hasLoadedSelection = false;
  String? _loadedGradeLevel;
  String? _loadedSubjectId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final ecs = ref.read(schoolEcsProvider);
      if (ecs.isLiveSynced) {
        try {
          await ref.read(schoolEcsProvider.notifier).ensureCatalogLoaded();
        } catch (_) {}
      } else if (mounted) {
        setState(() {
          _hasLoadedSelection = true;
          _loadedGradeLevel = _selectedGradeLevel;
          _loadedSubjectId = _selectedSubjectId;
        });
      }
    });
  }

  Future<void> _loadSchemesData({bool forceRefresh = false}) async {
    if (mounted) {
      setState(() => _pageDataLoading = true);
    }
    try {
      final notifier = ref.read(schoolEcsProvider.notifier);
      await notifier.ensureCatalogLoaded(forceRefresh: forceRefresh);
      await notifier.ensureSchemesLoaded(
        gradeLevel: _selectedGradeLevel == 'ALL' ? null : _selectedGradeLevel,
        subjectId: _selectedSubjectId == 'ALL' ? null : _selectedSubjectId,
        forceRefresh: forceRefresh,
      );
      if (mounted) {
        setState(() {
          _hasLoadedSelection = true;
          _loadedGradeLevel = _selectedGradeLevel;
          _loadedSubjectId = _selectedSubjectId;
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _initialLoading = false;
          _pageDataLoading = false;
        });
      }
    }
  }


  String _exportSlug(String raw) {
    final cleaned = raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return cleaned.isEmpty ? 'all' : cleaned;
  }

  void _exportSchemes({
    required SchoolEcsState ecs,
    required List<SchemeStrandEntity> visibleStrands,
    required List<SchemeSubstrandEntity> visibleSubstrands,
    required String gradeFilter,
    required String subjectFilter,
  }) {
    final selectionLoaded = !ecs.isLiveSynced ||
        (_hasLoadedSelection &&
            _loadedGradeLevel == _selectedGradeLevel &&
            _loadedSubjectId == _selectedSubjectId);
    if (!selectionLoaded) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.info,
        message: 'Click Load Schemes first before exporting.',
      );
      return;
    }

    final bundle = buildSchemeExportCsv(
      ecs,
      strands: visibleStrands,
      substrands: visibleSubstrands,
      gradeLevel: gradeFilter,
      subjectId: subjectFilter,
    );
    if (bundle.substrandCount == 0) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.info,
        message: bundle.skippedEmptyStrandsCount > 0
            ? 'No substrands found to export (${bundle.skippedEmptyStrandsCount} empty strand(s) skipped).'
            : 'No schemes match the current filter to export.',
      );
      return;
    }

    final gradePart = gradeFilter == 'ALL' ? 'all' : _exportSlug(gradeFilter);
    final subjectCode = subjectFilter == 'ALL'
        ? ''
        : (ecs.subjects.where((s) => s.id == subjectFilter).firstOrNull?.code ??
            subjectFilter);
    final filename = subjectCode.isNotEmpty
        ? 'schemes-export-$gradePart-${_exportSlug(subjectCode)}.csv'
        : 'schemes-export-$gradePart.csv';

    downloadTextFile(filename, bundle.csv);

    final skippedNote = bundle.skippedEmptyStrandsCount > 0
        ? ' (${bundle.skippedEmptyStrandsCount} empty strand(s) skipped)'
        : '';
    showActionSnackBar(
      context,
      kind: ActionFeedbackKind.success,
      message:
          'Exported ${bundle.substrandCount} substrand(s) across ${bundle.strandCount} strand(s) to $filename$skippedNote.',
    );
  }

  SchoolEcsState _scopedSchemeEcs(SchoolEcsState rawEcs, TeacherScope scope) {
    if (!scope.isTeacher) return rawEcs;
    return rawEcs.copyWith(
      subjects: scope.visibleSubjects(rawEcs),
      teachers: scope.visibleTeachers(rawEcs),
      strands: rawEcs.strands.where(scope.canViewSchemeStrand).toList(),
      substrands: rawEcs.substrands.where(scope.canViewSchemeSubstrand).toList(),
    );
  }

  Future<void> _openSchemeImportDialog(
    String teacherId,
    TeacherScope scope,
  ) async {
    final initialEcs = ref.read(schoolEcsProvider);
    final scopedInitial = _scopedSchemeEcs(initialEcs, scope);
    if (scope.isTeacher && scopedInitial.subjects.isEmpty) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.warning,
        message: 'No learning areas are assigned to your teacher profile.',
      );
      return;
    }
    final prefilled = buildSchemeEntryTemplateCsv(
      scopedInitial,
      gradeLevel: _selectedGradeLevel,
      subjectId: _selectedSubjectId,
    );
    await showSpreadsheetImportDialog(
      context: context,
      title: 'Import Schemes of Work',
      subtitle:
          'Upload a CSV/TSV file or paste columns from Excel or Google Sheets. Schemes belong to a whole grade and are shared across every stream in that grade.',
      requiredColumns: const [
        'grade',
        'subject',
        'strand_code',
        'strand_title',
        'substrand_code',
        'substrand_title',
        'learning_outcome',
      ],
      optionalColumns: const [
        'term',
        'week',
        'target_lessons',
        'indicators',
        'key_inquiry_questions',
        'learning_experiences',
        'learning_resources',
        'assessment_methods',
        'suggested_evidence',
        'core_competencies',
        'core_values',
        'pci_focus',
        'rubric_ee',
        'rubric_me',
        'rubric_ae',
        'rubric_be',
      ],
      noun: 'scheme record',
      templateCsv: schemeCsvTemplate,
      templateFileName: 'schemes-template.csv',
      prefilledTemplateCsv:
          prefilled != schemeCsvTemplate ? prefilled : null,
      prefilledTemplateFileName: 'schemes-school-template.csv',
      normalizationNote:
          'Normalization rules: Grades accept 1, 01, grade_1, G1, or Grade 1 and apply to all streams of that grade. Terms accept 1, t1, or Term 1; weeks accept 1, w1, or Weeks 1-2. learning_resources, assessment_methods, core_competencies, core_values, pci_focus, and rubric_ee..rubric_be accept registered Content Codes (custom rubric text is also supported).',
      referenceState: scopedInitial.copyWith(
        classrooms: scope.isTeacher ? scope.homeroomClassrooms : null,
        learners: scope.isTeacher ? const [] : null,
      ),
      referenceFocusTemplateId: 'schemes',
      supportsConflictResolution: true,
      onPreviewWithMode: (rawText, mode) {
        final ecs = _scopedSchemeEcs(ref.read(schoolEcsProvider), scope);
        final plan = planSchemeImport(
          ecs,
          rawText,
          defaultTeacherId: teacherId,
          conflictMode: mode,
        );
        final strandById = {for (final st in plan.strands) st.id: st};
        final activeStrandById = {
          for (final st in ecs.strands) st.id: st,
        };
        return SpreadsheetPreviewSummary(
          validCount: plan.substrands.length,
          errors: plan.errors,
          warnings: plan.warnings,
          conflicts: plan.conflicts,
          metrics: [
            SpreadsheetMetric(
              label: 'Grades',
              value: '${plan.resolvedTargets.length}',
              tone: SpreadsheetMetricTone.neutral,
            ),
            SpreadsheetMetric(
              label: 'New Strands',
              value: '${plan.newStrandsCount}',
              tone: SpreadsheetMetricTone.success,
            ),
            SpreadsheetMetric(
              label: 'Updated Strands',
              value: '${plan.updatedStrandsCount}',
              tone: SpreadsheetMetricTone.primary,
            ),
            SpreadsheetMetric(
              label: 'New Substrands',
              value: '${plan.newSubstrandsCount}',
              tone: SpreadsheetMetricTone.success,
            ),
            SpreadsheetMetric(
              label: 'Updated Substrands',
              value: '${plan.updatedSubstrandsCount}',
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
            for (final sub in plan.substrands.take(4))
              () {
                final st =
                    strandById[sub.strandId] ?? activeStrandById[sub.strandId];
                final gradeLabel = (st?.resolvedGradeLevel(ecs.classrooms) ?? '')
                        .isNotEmpty
                    ? st!.resolvedGradeLevel(ecs.classrooms)
                    : normalizeGradeLevel(sub.gradeLevel ?? '');
                final termPart = st != null ? ' · ${st.term}' : '';
                final weekPart =
                    sub.weekLabel.isNotEmpty ? ' · ${sub.weekLabel}' : '';
                return '$gradeLabel$termPart$weekPart · ${sub.code}: ${sub.title} (${sub.targetLessons} lessons)';
              }(),
          ],
        );
      },
      onImportWithMode: (rawText, mode) async {
        final ecs = _scopedSchemeEcs(ref.read(schoolEcsProvider), scope);
        final plan = planSchemeImport(
          ecs,
          rawText,
          defaultTeacherId: teacherId,
          conflictMode: mode,
        );
        if (plan.substrands.isEmpty) {
          return CsvImportOutcome(0, plan.errors);
        }
        final saved = await ref
            .read(schoolEcsProvider.notifier)
            .importSchemeBundle(
              plan.strands,
              plan.substrands,
            );
        if (mounted) {
          showActionSnackBar(
            context,
            kind: ActionFeedbackKind.success,
            message: plan.skippedConflictsCount > 0
                ? 'Imported ${saved.strandsSaved} strands and ${saved.substrandsSaved} substrands (${plan.skippedConflictsCount} existing item(s) skipped).'
                : 'Imported ${saved.strandsSaved} strands and ${saved.substrandsSaved} substrands.',
          );
        }
        return CsvImportOutcome(saved.substrandsSaved, plan.errors);
      },
    );
  }


  Future<void> _assignResourcesToSubstrand(SchemeSubstrandEntity sub) async {
    final picked = await showLearningResourceMultiSelectDialog(
      context,
      ref,
      initialSelected: sub.learningResources,
      title: 'Learning Resources · ${sub.code} ${sub.title}',
    );
    if (picked == null) return;
    await ref
        .read(schoolEcsProvider.notifier)
        .updateSubstrandResourcesAndMethods(
          substrandId: sub.id,
          learningResources: picked,
        );
    if (mounted) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.success,
        message: 'Updated learning resources for substrand "${sub.code}".',
      );
    }
  }

  Future<void> _assignMethodsToSubstrand(SchemeSubstrandEntity sub) async {
    final picked = await showAssessmentMethodMultiSelectDialog(
      context,
      ref,
      initialSelected: sub.assessmentMethods,
      title: 'Assessment Methods · ${sub.code} ${sub.title}',
    );
    if (picked == null) return;
    await ref
        .read(schoolEcsProvider.notifier)
        .updateSubstrandResourcesAndMethods(
          substrandId: sub.id,
          assessmentMethods: picked,
        );
    if (mounted) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.success,
        message: 'Updated assessment methods for substrand "${sub.code}".',
      );
    }
  }

  Future<void> _confirmDeleteStrand(
    BuildContext context,
    SchemeStrandEntity strand,
  ) async {
    final p = context.schola;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Delete Strand?'),
        content: Text(
          'Remove strand "${strand.code}: ${strand.title}" and all its substrands?',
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
      await ref.read(schoolEcsProvider.notifier).deleteSchemeStrand(strand.id);
      if (mounted) {
        showActionSnackBar(
          context,
          kind: ActionFeedbackKind.info,
          message: 'Deleted strand "${strand.code}".',
        );
      }
    }
  }

  Future<void> _confirmDeleteSubstrand(
    BuildContext context,
    SchemeSubstrandEntity sub,
  ) async {
    final p = context.schola;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Delete Substrand?'),
        content: Text(
          'Remove substrand "${sub.code}: ${sub.title}"?',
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
      await ref.read(schoolEcsProvider.notifier).deleteSchemeSubstrand(sub.id);
      if (mounted) {
        showActionSnackBar(
          context,
          kind: ActionFeedbackKind.info,
          message: 'Deleted substrand "${sub.code}".',
        );
      }
    }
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
    final teacherId = role == PortalRole.teacher
        ? (scope.resolvedTeacherId ?? '')
        : (user?.teacherId ?? ecs.teachers.firstOrNull?.id ?? 'tch_amara');

    final visibleSubjects = scope.visibleSubjects(ecs);
    final effectiveSubjectId = (_selectedSubjectId == 'ALL' ||
            visibleSubjects.any((s) => s.id == _selectedSubjectId))
        ? _selectedSubjectId
        : 'ALL';

    final visibleStrands = role == PortalRole.teacher
        ? ecs.strands.where(scope.canViewSchemeStrand).toList()
        : ecs.strands;
    final visibleSubstrands = role == PortalRole.teacher
        ? ecs.substrands.where(scope.canViewSchemeSubstrand).toList()
        : ecs.substrands;
    final yearPlans = role == PortalRole.teacher
        ? ecs.activeYearLessonPlans.where(scope.canViewLessonPlan).toList()
        : ecs.activeYearLessonPlans;
    final yearAssessments = role == PortalRole.teacher
        ? ecs.activeYearAssessments
            .where((a) => scope.canViewAssessment(a, ecs))
            .toList()
        : ecs.activeYearAssessments;
    final allGrades = schemeGradeChoices(ecs, scope: scope);
    final effectiveGradeFilter =
        (_selectedGradeLevel == 'ALL' || allGrades.contains(_selectedGradeLevel))
            ? _selectedGradeLevel
            : 'ALL';
    final visibleGrades = effectiveGradeFilter == 'ALL'
        ? allGrades
        : allGrades.where((g) => g == effectiveGradeFilter).toList();
    final templateClassSource = scope.visibleTeachingClassrooms(ecs);
    final templateInitialClass = effectiveGradeFilter == 'ALL'
        ? null
        : templateClassSource
            .where((c) => normalizeGradeLevel(c.gradeLevel) == effectiveGradeFilter)
            .firstOrNull
            ?.id;

    final showPageOverlay =
        _initialLoading || _pageDataLoading || ecs.hasAnyLoadingScope;

    return ScholaPageContainer(
      children: [
        ScholaLoadingOverlay(
          isLoading: showPageOverlay,
          message: 'Loading schemes of work...',
          subtitle:
              'Syncing grade strands, substrands, and curriculum catalogs...',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScholaSectionHeader(
          title: 'Schemes of Work',
          subtitle: role == PortalRole.teacher
              ? 'View and manage grade-shared strands and substrands strictly for your assigned learning areas.'
              : 'Organize strands and substrands by grade so every stream shares the same scheme; lesson plans and assessment books inherit directly from these schemes.',
          actions: [
            OutlinedButton.icon(
              onPressed: _pageDataLoading
                  ? null
                  : () => _loadSchemesData(forceRefresh: true),
              icon: Icon(
                _hasLoadedSelection ? Icons.refresh : Icons.download_outlined,
                size: 16,
              ),
              label: Text(
                _hasLoadedSelection ? 'Refresh' : 'Load Schemes',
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
                  initialClassroomId: templateInitialClass,
                  initialSubjectId: effectiveSubjectId,
                  teacherScope: scope,
                ),
                icon: const Icon(Icons.download_outlined, size: 16),
                label: const Text('Templates'),
              ),
              OutlinedButton.icon(
                onPressed: _pageDataLoading
                    ? null
                    : () => _exportSchemes(
                          ecs: ecs,
                          visibleStrands: visibleStrands,
                          visibleSubstrands: visibleSubstrands,
                          gradeFilter: effectiveGradeFilter,
                          subjectFilter: effectiveSubjectId,
                        ),
                icon: const Icon(Icons.file_download_outlined, size: 16),
                label: const Text('Export CSV'),
              ),
              OutlinedButton.icon(
                onPressed: () => _openSchemeImportDialog(teacherId, scope),
                icon: const Icon(Icons.upload_file_outlined, size: 16),
                label: const Text('Import Excel / CSV'),
              ),
              OutlinedButton.icon(
                onPressed: () => showSchemeStrandDialog(
                  context,
                  ref,
                  teacherId,
                  selectedGradeFilter: _selectedGradeLevel,
                  selectedSubjectFilter: _selectedSubjectId,
                  scope: scope,
                  initialGradeLevel: effectiveGradeFilter == 'ALL'
                      ? null
                      : effectiveGradeFilter,
                ),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Strand'),
              ),
              FilledButton.icon(
                onPressed: visibleStrands.isEmpty
                    ? null
                    : () => showSchemeSubstrandDialog(
                          context,
                          ref,
                          selectedGradeFilter: _selectedGradeLevel,
                          scope: scope,
                          initialGradeLevel: effectiveGradeFilter == 'ALL'
                              ? null
                              : effectiveGradeFilter,
                        ),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Substrand'),
              ),
            ],
          ],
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
                selected: effectiveGradeFilter,
                onChanged: (v) {
                  setState(() {
                    _selectedGradeLevel = v;
                    _hasLoadedSelection =
                        !ecs.isLiveSynced ||
                        (_loadedGradeLevel == v &&
                            _loadedSubjectId == _selectedSubjectId);
                  });
                },
                options: [
                  ScholaSegmentOption(
                    value: 'ALL',
                    label: 'All Grades (${visibleStrands.length})',
                  ),
                  ...allGrades.map((grade) {
                    final count = visibleStrands
                        .where(
                          (st) => st.appliesToGrade(
                            grade,
                            classrooms: ecs.classrooms,
                          ),
                        )
                        .length;
                    return ScholaSegmentOption(
                      value: grade,
                      label: '$grade ($count)',
                    );
                  }),
                ],
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 210),
                child: ScholaLottieDropdownField(
                  isLoading: ecs.hasAnyLoadingScope && visibleSubjects.isEmpty,
                  labelText: 'Subject Filter',
                  loadingMessage: 'Loading subjects...',
                  child: DropdownButtonFormField<String>(
                    key: ValueKey(('dd_48', effectiveSubjectId)),
                    initialValue: effectiveSubjectId,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Subject Filter',
                    ),
                    items: [
                      DropdownMenuItem(
                        value: 'ALL',
                        child: Text(
                          role == PortalRole.teacher
                              ? 'All Assigned Subjects'
                              : 'All Subjects',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      ...visibleSubjects.map(
                        (s) => DropdownMenuItem(
                          value: s.id,
                          child: Text(s.name, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setState(() {
                          _selectedSubjectId = v;
                          _hasLoadedSelection =
                              !ecs.isLiveSynced ||
                              (_loadedGradeLevel == _selectedGradeLevel &&
                                  _loadedSubjectId == v);
                        });
                      }
                    },
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: _pageDataLoading
                    ? null
                    : () => _loadSchemesData(forceRefresh: true),
                icon: Icon(
                  (_hasLoadedSelection &&
                          _loadedGradeLevel == _selectedGradeLevel &&
                          _loadedSubjectId == _selectedSubjectId)
                      ? Icons.refresh
                      : Icons.download_outlined,
                  size: 16,
                ),
                label: Text(
                  _pageDataLoading
                      ? 'Loading...'
                      : ((_hasLoadedSelection &&
                              _loadedGradeLevel == _selectedGradeLevel &&
                              _loadedSubjectId == _selectedSubjectId)
                          ? 'Refresh Schemes'
                          : 'Load Schemes'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ScholaTabLoadingGate(
          tabKey: 'schemes_$effectiveGradeFilter',
          loadingMessage: effectiveGradeFilter == 'ALL'
              ? 'Loading all grade schemes...'
              : 'Loading $effectiveGradeFilter schemes...',
          isDataLoading: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (ecs.isLiveSynced &&
                  !(_hasLoadedSelection &&
                      _loadedGradeLevel == _selectedGradeLevel &&
                      _loadedSubjectId == _selectedSubjectId))
                ScholaEmptyState(
                  icon: Icons.cloud_download_outlined,
                  title: 'Ready to load schemes of work',
                  message:
                      'Pick a grade and subject above, then click Load Schemes.',
                  action: FilledButton.icon(
                    onPressed: _pageDataLoading
                        ? null
                        : () => _loadSchemesData(forceRefresh: true),
                    icon: const Icon(Icons.download_outlined, size: 16),
                    label: const Text('Load Schemes'),
                  ),
                )
              else if (role == PortalRole.teacher &&
            (!scope.hasTeacherProfile || scope.assignedSubjects.isEmpty))
          const ScholaEmptyState(
            icon: Icons.menu_book_outlined,
            title: 'No Assigned Learning Areas',
            message:
                'No subjects are assigned to your teacher profile yet. Ask a school administrator to map your subjects to view Schemes of Work.',
          )
        else if (visibleGrades.isEmpty)
          const ScholaEmptyState(
            icon: Icons.school_outlined,
            title: 'No grades or schemes configured',
            message:
                'Register a grade scheme above or add a classroom in School Setup.',
          )
        else
          ...visibleGrades.asMap().entries.map((entry) {
            final index = entry.key;
            final gradeLabel = entry.value;
            final gradeBand =
                staticGradeLevelFor(gradeLabel)?.band ?? 'School Grade';
            final gradeStreams = sortClassroomsByGrade(
              ecs.classrooms
                  .where((c) => normalizeGradeLevel(c.gradeLevel) == gradeLabel)
                  .toList(),
            );
            final gradeClassIds = gradeStreams.map((c) => c.id).toSet();
            final gradeStrands = visibleStrands.where((st) {
              final matchesGrade = st.appliesToGrade(
                gradeLabel,
                classrooms: ecs.classrooms,
              );
              final matchesSubj = effectiveSubjectId == 'ALL' ||
                  st.subjectId == effectiveSubjectId;
              return matchesGrade && matchesSubj;
            }).toList();

            final subtitleText = role == PortalRole.teacher
                ? 'Grade-shared scheme · Assigned subjects'
                : (gradeStreams.isEmpty
                    ? 'Shared grade scheme · No streams assigned yet'
                    : 'Shared across streams: ${gradeStreams.map((c) => c.name).join(', ')}');

            return Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: ScholaCollapsibleSection(
                key: ValueKey(('scheme_grade', gradeLabel, effectiveGradeFilter)),
                icon: Icons.menu_book_outlined,
                title: '$gradeLabel ($gradeBand)',
                subtitle: subtitleText,
                badgeText: '${gradeStrands.length} Strands',
                initiallyExpanded: effectiveGradeFilter != 'ALL' || index == 0,
                trailing: Wrap(
                  spacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    if (gradeStrands.isNotEmpty)
                      IconButton(
                        tooltip: 'Export $gradeLabel CSV',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          Icons.file_download_outlined,
                          size: 18,
                          color: p.textSecondary,
                        ),
                        onPressed: () => _exportSchemes(
                          ecs: ecs,
                          visibleStrands: visibleStrands,
                          visibleSubstrands: visibleSubstrands,
                          gradeFilter: gradeLabel,
                          subjectFilter: effectiveSubjectId,
                        ),
                      ),
                    if (canEdit)
                      OutlinedButton.icon(
                        onPressed: () => showSchemeStrandDialog(
                          context,
                          ref,
                          teacherId,
                          selectedGradeFilter: _selectedGradeLevel,
                          selectedSubjectFilter: _selectedSubjectId,
                          scope: scope,
                          initialGradeLevel: gradeLabel,
                        ),
                        icon: const Icon(Icons.add, size: 15),
                        label: const Text('Add Strand'),
                      ),
                  ],
                ),
                child: gradeStrands.isEmpty
                    ? ScholaEmptyState(
                        icon: Icons.library_books_outlined,
                        title: 'No strands in $gradeLabel',
                        message: effectiveSubjectId == 'ALL'
                            ? 'No curriculum strands are registered for $gradeLabel yet.'
                            : 'No strands match the selected subject filter in $gradeLabel.',
                        action: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            if (effectiveSubjectId != 'ALL')
                              OutlinedButton(
                                onPressed: () =>
                                    setState(() => _selectedSubjectId = 'ALL'),
                                child: const Text('Clear Subject Filter'),
                              ),
                            if (canEdit)
                              FilledButton.icon(
                                onPressed: () => showSchemeStrandDialog(
                                  context,
                                  ref,
                                  teacherId,
                                  selectedGradeFilter: _selectedGradeLevel,
                                  selectedSubjectFilter: _selectedSubjectId,
                                  scope: scope,
                                  initialGradeLevel: gradeLabel,
                                ),
                                icon: const Icon(Icons.add, size: 16),
                                label: const Text('Add Strand'),
                              ),
                          ],
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: gradeStrands.map((strand) {
                          final subj = ecs.subjects
                              .where((s) => s.id == strand.subjectId)
                              .firstOrNull;
                          final children = visibleSubstrands
                              .where((sub) => sub.strandId == strand.id)
                              .toList();
                          final strandGrade =
                              strand.resolvedGradeLevel(ecs.classrooms);
                          final displayGrade =
                              strandGrade.isNotEmpty ? strandGrade : gradeLabel;
                          return ScholaCard(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(14),
                            color: p.surfaceSubtle,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              ScholaBadge(
                                                label: strand.term,
                                                foreground: p.primary,
                                                background: p.primarySoftBg,
                                                borderColor: p.primarySoftBorder,
                                              ),
                                              const SizedBox(width: 8),
                                              Flexible(
                                                child: Text(
                                                  '$displayGrade (Shared) · ${subj?.name ?? ''}',
                                                  overflow: TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: p.textMuted,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            '${strand.code}: ${strand.title}',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (canEdit) ...[
                                      const SizedBox(width: 8),
                                      TextButton(
                                        onPressed: () => showSchemeSubstrandDialog(
                                          context,
                                          ref,
                                          selectedGradeFilter: _selectedGradeLevel,
                                          scope: scope,
                                          initialStrandId: strand.id,
                                          initialGradeLevel: displayGrade,
                                        ),
                                        child: const Text('+ Add Substrand'),
                                      ),
                                      IconButton(
                                        tooltip: 'Edit Strand',
                                        visualDensity: VisualDensity.compact,
                                        icon: Icon(
                                          Icons.edit_outlined,
                                          size: 17,
                                          color: p.textSecondary,
                                        ),
                                        onPressed: () => showSchemeStrandDialog(
                                          context,
                                          ref,
                                          teacherId,
                                          selectedGradeFilter: _selectedGradeLevel,
                                          selectedSubjectFilter: _selectedSubjectId,
                                          scope: scope,
                                          existing: strand,
                                        ),
                                      ),
                                      if (isAdmin)
                                        IconButton(
                                          tooltip: 'Delete Strand',
                                          visualDensity: VisualDensity.compact,
                                          icon: Icon(
                                            Icons.delete_outline,
                                            size: 17,
                                            color: p.danger,
                                          ),
                                          onPressed: () =>
                                              _confirmDeleteStrand(context, strand),
                                        ),
                                    ],
                                  ],
                                ),
                                const Divider(height: 18),
                                if (children.isEmpty)
                                  Text(
                                    'No substrands added under this strand yet.',
                                    style: TextStyle(
                                        fontSize: 12, color: p.textMuted),
                                  )
                                else
                                  ...children.map((sub) {
                                    final planCount = yearPlans
                                        .where((lp) =>
                                            lp.substrandId == sub.id &&
                                            (gradeClassIds.isEmpty ||
                                                gradeClassIds.contains(lp.classroomId)))
                                        .length;
                                    final assessCount = yearAssessments
                                        .where((a) =>
                                            a.substrandId == sub.id &&
                                            (gradeClassIds.isEmpty ||
                                                a.classroomId == null ||
                                                gradeClassIds.contains(a.classroomId)))
                                        .length;
                                    return Container(
                                      margin: const EdgeInsets.only(bottom: 10),
                                      padding: const EdgeInsets.all(12),
                                      decoration: BoxDecoration(
                                        color: p.surface,
                                        borderRadius: BorderRadius.circular(8),
                                        border: Border.all(color: p.border),
                                      ),
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Expanded(
                                                child: Column(
                                                  crossAxisAlignment:
                                                      CrossAxisAlignment.start,
                                                  children: [
                                                    Wrap(
                                                      spacing: 8,
                                                      runSpacing: 4,
                                                      crossAxisAlignment:
                                                          WrapCrossAlignment
                                                              .center,
                                                      children: [
                                                        Text(
                                                          '${sub.code}: ${sub.title}',
                                                          style: TextStyle(
                                                            fontSize: 13,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                            color: p.textPrimary,
                                                          ),
                                                        ),
                                                        if (sub.weekLabel
                                                            .isNotEmpty)
                                                          ScholaBadge(
                                                            label: sub.weekLabel,
                                                            foreground: p.indigo,
                                                            background:
                                                                p.indigoSoftBg,
                                                            borderColor:
                                                                p.indigoSoftBorder,
                                                          ),
                                                      ],
                                                    ),
                                                    const SizedBox(height: 3),
                                                    Text(
                                                      sub.learningOutcome,
                                                      style: TextStyle(
                                                        fontSize: 12,
                                                        color: p.textSecondary,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(width: 10),
                                              Wrap(
                                                spacing: 4,
                                                crossAxisAlignment:
                                                    WrapCrossAlignment.center,
                                                children: [
                                                  ScholaBadge(
                                                    label:
                                                        '${sub.targetLessons} lessons · $planCount plans · $assessCount assessments',
                                                    foreground: p.textSecondary,
                                                    background: p.surfaceMuted,
                                                    borderColor: p.border,
                                                  ),
                                                  if (canEdit) ...[
                                                    IconButton(
                                                      tooltip: 'Edit Substrand',
                                                      visualDensity:
                                                          VisualDensity.compact,
                                                      icon: Icon(
                                                        Icons.edit_outlined,
                                                        size: 16,
                                                        color: p.textSecondary,
                                                      ),
                                                      onPressed: () =>
                                                          showSchemeSubstrandDialog(
                                                        context,
                                                        ref,
                                                        selectedGradeFilter: _selectedGradeLevel,
                                                        scope: scope,
                                                        existing: sub,
                                                      ),
                                                    ),
                                                    if (isAdmin)
                                                      IconButton(
                                                        tooltip:
                                                            'Delete Substrand',
                                                        visualDensity:
                                                            VisualDensity.compact,
                                                        icon: Icon(
                                                          Icons.delete_outline,
                                                          size: 16,
                                                          color: p.danger,
                                                        ),
                                                        onPressed: () =>
                                                            _confirmDeleteSubstrand(
                                                          context,
                                                          sub,
                                                        ),
                                                      ),
                                                  ],
                                                ],
                                              ),
                                            ],
                                          ),
                                          if (sub.coreCompetencies.isNotEmpty ||
                                              sub.coreValues.isNotEmpty ||
                                              sub.pciFocus.isNotEmpty ||
                                              sub.learningResources
                                                  .isNotEmpty ||
                                              sub.assessmentMethods
                                                  .isNotEmpty ||
                                              canEdit) ...[
                                            const SizedBox(height: 8),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 6,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                for (final comp
                                                    in sub.coreCompetencies
                                                        .take(3))
                                                  ScholaBadge(
                                                    label:
                                                        formatCurriculumTagName(
                                                      comp,
                                                      ecs.curriculumTags,
                                                      CurriculumTagKind
                                                          .competency,
                                                    ),
                                                    foreground: p.primary,
                                                    background: p.primarySoftBg,
                                                    borderColor:
                                                        p.primarySoftBorder,
                                                  ),
                                                for (final val
                                                    in sub.coreValues.take(3))
                                                  ScholaBadge(
                                                    label:
                                                        formatCurriculumTagName(
                                                      val,
                                                      ecs.curriculumTags,
                                                      CurriculumTagKind
                                                          .coreValue,
                                                    ),
                                                    foreground: p.success,
                                                    background: p.successSoftBg,
                                                    borderColor:
                                                        p.successBorder,
                                                  ),
                                                for (final pci
                                                    in sub.pciFocus.take(2))
                                                  ScholaBadge(
                                                    label:
                                                        formatCurriculumTagName(
                                                      pci,
                                                      ecs.curriculumTags,
                                                      CurriculumTagKind.pci,
                                                    ),
                                                    foreground: p.warning,
                                                    background: p.warningSoftBg,
                                                    borderColor:
                                                        p.warningBorder,
                                                  ),
                                                for (final res
                                                    in sub.learningResources)
                                                  ScholaBadge(
                                                    label:
                                                        formatLearningResourceLabel(
                                                      res,
                                                      ecs.learningResources,
                                                    ),
                                                    foreground: p.indigo,
                                                    background: p.indigoSoftBg,
                                                    borderColor:
                                                        p.indigoSoftBorder,
                                                  ),
                                                for (final tool
                                                    in sub.assessmentMethods)
                                                  ScholaBadge(
                                                    label:
                                                        formatAssessmentMethodLabel(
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
                                                      sub.learningResources
                                                              .isEmpty
                                                          ? 'Select Resources'
                                                          : 'Resources (${sub.learningResources.length})',
                                                      style: const TextStyle(
                                                        fontSize: 11.5,
                                                      ),
                                                    ),
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    onPressed: () =>
                                                        _assignResourcesToSubstrand(
                                                      sub,
                                                    ),
                                                  ),
                                                  ActionChip(
                                                    avatar: const Icon(
                                                      Icons.fact_check_outlined,
                                                      size: 14,
                                                    ),
                                                    label: Text(
                                                      sub.assessmentMethods
                                                              .isEmpty
                                                          ? 'Select Methods'
                                                          : 'Methods (${sub.assessmentMethods.length})',
                                                      style: const TextStyle(
                                                        fontSize: 11.5,
                                                      ),
                                                    ),
                                                    visualDensity:
                                                        VisualDensity.compact,
                                                    onPressed: () =>
                                                        _assignMethodsToSubstrand(
                                                      sub,
                                                    ),
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ],
                                          if (sub.learningExperiences
                                              .isNotEmpty) ...[
                                            const SizedBox(height: 6),
                                            Text(
                                              'Experiences: ${sub.learningExperiences}',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: p.textSecondary,
                                              ),
                                            ),
                                          ],
                                          if (sub.keyInquiryQuestions
                                              .isNotEmpty) ...[
                                            const SizedBox(height: 6),
                                            Text(
                                              'Key Inquiry: ${sub.keyInquiryQuestions.join(' · ')}',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: p.textMuted,
                                              ),
                                            ),
                                          ],
                                          if (sub.rubrics.isNotEmpty) ...[
                                            const SizedBox(height: 8),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 6,
                                              children: [
                                                for (final code in [
                                                  'EE',
                                                  'ME',
                                                  'AE',
                                                  'BE'
                                                ])
                                                  if (sub.resolvedRubricFor(
                                                        code,
                                                        ecs.rubricDescriptors,
                                                      ) !=
                                                      null)
                                                    () {
                                                      final matched = sub
                                                          .matchedRubricDescriptor(
                                                        code,
                                                        ecs.rubricDescriptors,
                                                      );
                                                      final resolvedText = sub
                                                          .resolvedRubricFor(
                                                        code,
                                                        ecs.rubricDescriptors,
                                                      )!;
                                                      final prefix = matched !=
                                                              null
                                                          ? '$code (${matched.code})'
                                                          : code;
                                                      return Container(
                                                        constraints:
                                                            const BoxConstraints(
                                                          maxWidth: 320,
                                                        ),
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                          horizontal: 8,
                                                          vertical: 5,
                                                        ),
                                                        decoration:
                                                            BoxDecoration(
                                                          color:
                                                              p.surfaceSubtle,
                                                          borderRadius:
                                                              BorderRadius
                                                                  .circular(6),
                                                          border: Border.all(
                                                            color: p.border,
                                                          ),
                                                        ),
                                                        child: Text(
                                                          '$prefix: $resolvedText',
                                                          style: TextStyle(
                                                            fontSize: 11,
                                                            color:
                                                                p.textSecondary,
                                                          ),
                                                        ),
                                                      );
                                                    }(),
                                              ],
                                            ),
                                          ],
                                        ],
                                      ),
                                    );
                                  }),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
              ),
            );
          }),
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
