import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../core/ecs/csv_imports.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/teacher_scope.dart';
import '../../../core/ecs/uniqueness_engine.dart';
import '../../../core/utils/csv_parse.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/csv_import_dialog.dart';
import '../../../core/widgets/data_entry_templates_dialog.dart';
import '../../../core/widgets/reusable_catalog_pickers.dart';
import '../../../core/widgets/unique_conflict_banner.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../domain/scheme_nodes.dart';

class SchemesPage extends ConsumerStatefulWidget {
  const SchemesPage({super.key});

  @override
  ConsumerState<SchemesPage> createState() => _SchemesPageState();
}

class _SchemesPageState extends ConsumerState<SchemesPage> {
  String _selectedGradeLevel = 'ALL';
  String _selectedSubjectId = 'ALL';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadSchemesData();
    });
  }

  Future<void> _loadSchemesData({bool forceRefresh = false}) async {
    final notifier = ref.read(schoolEcsProvider.notifier);
    await Future.wait([
      notifier.ensureCatalogLoaded(forceRefresh: forceRefresh),
      notifier.ensureSchemesLoaded(forceRefresh: forceRefresh),
      notifier.ensureLessonPlansLoaded(forceRefresh: forceRefresh),
      notifier.ensureAssessmentsLoaded(forceRefresh: forceRefresh),
    ]);
  }

  List<String> _gradeChoices(
    SchoolEcsState ecs, {
    TeacherScope? scope,
  }) {
    final activeStrands = scope != null && scope.isTeacher
        ? ecs.activeYearStrands.where(scope.canViewSchemeStrand)
        : ecs.activeYearStrands;
    final visibleClassIds = scope != null && scope.isTeacher
        ? {...scope.homeroomClassroomIds, ...scope.timetableClassroomIds}
        : null;
    final grades = <String>{
      for (final c in ecs.classrooms)
        if ((visibleClassIds == null || visibleClassIds.contains(c.id)) &&
            normalizeGradeLevel(c.gradeLevel).isNotEmpty)
          normalizeGradeLevel(c.gradeLevel),
      for (final st in activeStrands)
        if (st.resolvedGradeLevel(ecs.classrooms).isNotEmpty)
          st.resolvedGradeLevel(ecs.classrooms),
    }.toList();
    grades.sort((a, b) => getGradeLevelOrder(a).compareTo(getGradeLevelOrder(b)));
    return grades;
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
      title:
          'Import Schemes of Work (${initialEcs.activeAcademicYear})',
      subtitle:
          'Upload a CSV/TSV file or paste columns from Excel or Google Sheets into Academic Year ${initialEcs.activeAcademicYear}. Schemes belong to a whole grade and are shared across every stream in that grade.',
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
      templateFileName:
          'schemes-${initialEcs.activeAcademicYear}-template.csv',
      prefilledTemplateCsv:
          prefilled != schemeCsvTemplate ? prefilled : null,
      prefilledTemplateFileName:
          'schemes-${initialEcs.activeAcademicYear}-school-template.csv',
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
          for (final st in ecs.strandsForYear(plan.targetAcademicYear)) st.id: st,
        };
        return SpreadsheetPreviewSummary(
          validCount: plan.substrands.length,
          errors: plan.errors,
          warnings: plan.warnings,
          conflicts: plan.conflicts,
          metrics: [
            SpreadsheetMetric(
              label: 'Year',
              value: plan.targetAcademicYear,
              tone: SpreadsheetMetricTone.primary,
            ),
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
        try {
          final saved = await ref
              .read(schoolEcsProvider.notifier)
              .importSchemeBundle(
                plan.strands,
                plan.substrands,
                academicYear: ecs.activeAcademicYear,
              );
          if (mounted) {
            showActionSnackBar(
              context,
              kind: ActionFeedbackKind.success,
              message: plan.skippedConflictsCount > 0
                  ? 'Imported ${saved.strandsSaved} strands and ${saved.substrandsSaved} substrands (${plan.skippedConflictsCount} existing item(s) skipped).'
                  : 'Imported ${saved.strandsSaved} strands and ${saved.substrandsSaved} substrands into ${ecs.activeAcademicYear}.',
            );
          }
          return CsvImportOutcome(saved.substrandsSaved, plan.errors);
        } on DuplicateRecordException catch (dup) {
          return CsvImportOutcome(0, [dup.conflict.message, ...plan.errors]);
        }
      },
    );
  }

  Future<void> _showStrandDialog(
    BuildContext context,
    String teacherId, {
    required TeacherScope scope,
    String? initialGradeLevel,
    SchemeStrandEntity? existing,
  }) async {
    final state = ref.read(schoolEcsProvider);
    final allowedSubjects = scope.visibleSubjects(state);
    if (allowedSubjects.isEmpty) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.warning,
        message: 'No learning areas are assigned to your teacher profile.',
      );
      return;
    }

    final gradeOptions = <String>[
      for (final g in staticGradeLevels) g.label,
    ];
    final existingGrade = existing?.resolvedGradeLevel(state.classrooms) ?? '';
    final defaultClassSource = scope.isTeacher && scope.homeroomClassrooms.isNotEmpty
        ? scope.homeroomClassrooms
        : state.classrooms;
    final defaultClassGrade = defaultClassSource.isNotEmpty
        ? normalizeGradeLevel(
            sortClassroomsByGrade(defaultClassSource).first.gradeLevel,
          )
        : 'Grade 5';
    var selectedGrade = existingGrade.isNotEmpty
        ? existingGrade
        : (initialGradeLevel != null &&
                normalizeGradeLevel(initialGradeLevel).isNotEmpty
            ? normalizeGradeLevel(initialGradeLevel)
            : (_selectedGradeLevel != 'ALL'
                ? _selectedGradeLevel
                : (gradeOptions.contains(defaultClassGrade)
                    ? defaultClassGrade
                    : 'Grade 5')));
    if (!gradeOptions.contains(selectedGrade)) {
      gradeOptions.add(selectedGrade);
    }

    var subjectId = existing != null &&
            allowedSubjects.any((s) => s.id == existing.subjectId)
        ? existing.subjectId
        : (_selectedSubjectId != 'ALL' &&
                allowedSubjects.any((s) => s.id == _selectedSubjectId)
            ? _selectedSubjectId
            : allowedSubjects.first.id);
    var term = existing?.term ?? state.activeYearEntity.activeTerm;
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    String? error;
    UniqueConflict? serverConflict;
    var isSubmitting = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final dp = ctx.schola;
          final liveEcs = ref.read(schoolEcsProvider);
          final targetYear =
              existing?.effectiveAcademicYear ?? liveEcs.activeAcademicYear;
          final liveConflict = UniquenessRegistry.checkSchemeStrand(
            liveEcs,
            academicYear: targetYear,
            subjectId: subjectId,
            code: codeCtrl.text,
            gradeLevel: selectedGrade,
            ignoreStrandId: existing?.id,
          );
          final activeConflict = serverConflict ?? liveConflict;
          return AlertDialog(
            title: Text(
              existing == null
                  ? 'Register Grade-Shared Strand (${state.activeAcademicYear})'
                  : 'Edit Strand (${existing.effectiveAcademicYear})',
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      key: ValueKey(('dd_43', selectedGrade)),
                      initialValue: selectedGrade,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Grade * (Shared across all streams)',
                      ),
                      items: gradeOptions.map((gLabel) {
                        final streamCount = liveEcs.classrooms
                            .where((c) => normalizeGradeLevel(c.gradeLevel) == gLabel)
                            .length;
                        final spec = staticGradeLevelFor(gLabel);
                        final suffix = streamCount > 0
                            ? ' ($streamCount stream${streamCount == 1 ? '' : 's'})'
                            : (spec != null ? ' · ${spec.band}' : '');
                        return DropdownMenuItem(
                          value: gLabel,
                          child: Text(
                            '$gLabel$suffix',
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }).toList(),
                      onChanged: isSubmitting
                          ? null
                          : (v) {
                              if (v != null) {
                                setDialogState(() {
                                  selectedGrade = v;
                                  serverConflict = null;
                                  error = null;
                                });
                              }
                            },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey(('dd_44', subjectId)),
                      initialValue: subjectId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Subject *'),
                      items: allowedSubjects
                          .map(
                            (s) => DropdownMenuItem(
                              value: s.id,
                              child: Text(s.name, overflow: TextOverflow.ellipsis),
                            ),
                          )
                          .toList(),
                      onChanged: isSubmitting
                          ? null
                          : (v) {
                              if (v != null) {
                                setDialogState(() {
                                  subjectId = v;
                                  serverConflict = null;
                                  error = null;
                                });
                              }
                            },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: codeCtrl,
                      onChanged: (_) => setDialogState(() {
                        serverConflict = null;
                        error = null;
                      }),
                      decoration: const InputDecoration(
                        labelText: 'Strand Code * (e.g. STR-6M2)',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: titleCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Strand Title *',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey(('dd_45', term)),
                      initialValue: term,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Term'),
                      items: const ['Term 1', 'Term 2', 'Term 3']
                          .map(
                            (t) => DropdownMenuItem(
                              value: t,
                              child: Text(t, overflow: TextOverflow.ellipsis),
                            ),
                          )
                          .toList(),
                      onChanged: isSubmitting
                          ? null
                          : (v) {
                              if (v != null) {
                                setDialogState(() {
                                  term = v;
                                });
                              }
                            },
                    ),
                    if (activeConflict != null) ...[
                      const SizedBox(height: 10),
                      UniqueConflictBanner(conflict: activeConflict),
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
                onPressed: isSubmitting ? null : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: isSubmitting || liveConflict != null
                    ? null
                    : () async {
                        final code = codeCtrl.text.trim();
                        final title = titleCtrl.text.trim();
                        if (code.isEmpty || title.isEmpty) {
                          setDialogState(() {
                            error = 'Enter both a strand code and strand title.';
                          });
                          return;
                        }
                        setDialogState(() {
                          isSubmitting = true;
                          error = null;
                          serverConflict = null;
                        });
                        final notifier = ref.read(schoolEcsProvider.notifier);
                        final conflict = existing == null
                            ? await notifier.addSchemeStrand(
                                SchemeStrandEntity(
                                  id: 'str_${DateTime.now().millisecondsSinceEpoch}',
                                  classroomId: '',
                                  subjectId: subjectId,
                                  code: code,
                                  title: title,
                                  term: term,
                                  createdByTeacherId: teacherId,
                                  academicYear: state.activeAcademicYear,
                                  gradeLevel: selectedGrade,
                                ),
                              )
                            : await notifier.updateSchemeStrand(
                                existing.copyWith(
                                  classroomId: '',
                                  subjectId: subjectId,
                                  code: code,
                                  title: title,
                                  term: term,
                                  gradeLevel: selectedGrade,
                                ),
                              );
                        if (conflict != null) {
                          if (dialogCtx.mounted) {
                            setDialogState(() {
                              isSubmitting = false;
                              serverConflict = conflict;
                            });
                          }
                          return;
                        }
                        if (dialogCtx.mounted) {
                          Navigator.of(dialogCtx).pop();
                        }
                        if (context.mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.success,
                            message: existing == null
                                ? 'Registered strand "$code: $title" for $selectedGrade.'
                                : 'Updated strand "$code: $title" ($selectedGrade).',
                          );
                        }
                      },
                child: Text(
                  isSubmitting
                      ? 'Saving...'
                      : (existing == null ? 'Register Strand' : 'Save Changes'),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showSubstrandDialog(
    BuildContext context, {
    required TeacherScope scope,
    String? initialStrandId,
    String? initialGradeLevel,
    SchemeSubstrandEntity? existing,
  }) async {
    final state = ref.read(schoolEcsProvider);
    final yearStrands = scope.isTeacher
        ? state.activeYearStrands.where(scope.canViewSchemeStrand).toList()
        : state.activeYearStrands;
    if (yearStrands.isEmpty) {
      return;
    }

    final gradeOptions = _gradeChoices(state, scope: scope);
    final seedStrandId = existing?.strandId ?? initialStrandId;
    final seedStrand = seedStrandId != null
        ? yearStrands.where((s) => s.id == seedStrandId).firstOrNull
        : null;
    final seedGrade = seedStrand?.resolvedGradeLevel(state.classrooms) ?? '';
    var gradeFilterLevel = seedGrade.isNotEmpty
        ? seedGrade
        : (initialGradeLevel != null &&
                normalizeGradeLevel(initialGradeLevel).isNotEmpty
            ? normalizeGradeLevel(initialGradeLevel)
            : (_selectedGradeLevel != 'ALL' ? _selectedGradeLevel : 'ALL'));
    if (gradeFilterLevel != 'ALL' && !gradeOptions.contains(gradeFilterLevel)) {
      gradeOptions.add(gradeFilterLevel);
      gradeOptions.sort(
        (a, b) => getGradeLevelOrder(a).compareTo(getGradeLevelOrder(b)),
      );
    }
    var strandId = seedStrand?.id ??
        yearStrands
            .where(
              (s) =>
                  gradeFilterLevel == 'ALL' ||
                  s.appliesToGrade(
                    gradeFilterLevel,
                    classrooms: state.classrooms,
                  ),
            )
            .firstOrNull
            ?.id ??
        yearStrands.first.id;
    final codeCtrl = TextEditingController(text: existing?.code ?? '');
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final outcomeCtrl =
        TextEditingController(text: existing?.learningOutcome ?? '');
    final expCtrl =
        TextEditingController(text: existing?.learningExperiences ?? '');
    var selectedLessons = existing?.targetLessons ?? 4;
    if (selectedLessons <= 0) selectedLessons = 4;
    var selectedWeek = existing != null && existing.weekLabel.trim().isNotEmpty
        ? normalizeWeekLabel(existing.weekLabel)
        : '';
    final kiqCtrl = TextEditingController(
      text: existing?.keyInquiryQuestions.join('; ') ?? '',
    );
    var selectedResources = canonicalizeLearningResourceTokens(
      state.learningResources,
      existing?.learningResources ?? const [],
    ).canonical;
    var selectedMethods = canonicalizeAssessmentMethodTokens(
      state.assessmentMethods,
      existing?.assessmentMethods ?? const [],
    ).canonical;
    var selectedCompetencies = canonicalizeCurriculumTagTokens(
      state.curriculumTags,
      CurriculumTagKind.competency,
      existing?.coreCompetencies ?? const [],
    ).canonical;
    var selectedValues = canonicalizeCurriculumTagTokens(
      state.curriculumTags,
      CurriculumTagKind.coreValue,
      existing?.coreValues ?? const [],
    ).canonical;
    var selectedPcis = canonicalizeCurriculumTagTokens(
      state.curriculumTags,
      CurriculumTagKind.pci,
      existing?.pciFocus ?? const [],
    ).canonical;
    final evidenceCtrl =
        TextEditingController(text: existing?.suggestedEvidence ?? '');
    var eeValue = canonicalizeRubricToken(
      state.rubricDescriptors,
      RubricLevel.ee,
      existing?.rubricFor('EE') ?? '',
    ).canonical;
    var meValue = canonicalizeRubricToken(
      state.rubricDescriptors,
      RubricLevel.me,
      existing?.rubricFor('ME') ?? '',
    ).canonical;
    var aeValue = canonicalizeRubricToken(
      state.rubricDescriptors,
      RubricLevel.ae,
      existing?.rubricFor('AE') ?? '',
    ).canonical;
    var beValue = canonicalizeRubricToken(
      state.rubricDescriptors,
      RubricLevel.be,
      existing?.rubricFor('BE') ?? '',
    ).canonical;
    String? error;
    UniqueConflict? serverConflict;
    var isSubmitting = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => Consumer(
        builder: (consumerCtx, dialogRef, _) {
          final liveEcs = dialogRef.watch(schoolEcsProvider);
          final resourceCatalog = liveEcs.learningResources.isNotEmpty
              ? liveEcs.learningResources
              : defaultLearningResources;
          final methodCatalog = liveEcs.assessmentMethods.isNotEmpty
              ? liveEcs.assessmentMethods
              : defaultAssessmentMethods;
          final weekOptions = buildPredictableWeekOptions(selectedWeek);
          final lessonOptions =
              buildPredictableLessonCountOptions(selectedLessons);

          return StatefulBuilder(
            builder: (ctx, setDialogState) {
              final dp = ctx.schola;
              final matchingStrands = yearStrands
                  .where(
                    (s) =>
                        gradeFilterLevel == 'ALL' ||
                        s.appliesToGrade(
                          gradeFilterLevel,
                          classrooms: liveEcs.classrooms,
                        ),
                  )
                  .toList();
              if (!matchingStrands.any((s) => s.id == strandId)) {
                strandId = matchingStrands.firstOrNull?.id ?? '';
              }
              final selectedStrand = yearStrands
                  .where((s) => s.id == strandId)
                  .firstOrNull;
              final selectedStrandGrade =
                  selectedStrand?.resolvedGradeLevel(liveEcs.classrooms);
              final liveConflict = selectedStrand == null
                  ? null
                  : UniquenessRegistry.checkSchemeSubstrand(
                      liveEcs,
                      academicYear: selectedStrand.effectiveAcademicYear,
                      strandId: selectedStrand.id,
                      subjectId: selectedStrand.subjectId,
                      code: codeCtrl.text,
                      gradeLevel: selectedStrandGrade,
                      ignoreSubstrandId: existing?.id,
                    );
              final activeConflict = serverConflict ?? liveConflict;

              return AlertDialog(
                title: Text(
                  existing == null
                      ? 'Add Substrand Under Grade Strand'
                      : 'Edit Substrand (${existing.code})',
                ),
                content: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 520),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        DropdownButtonFormField<String>(
                          key: ValueKey(('dd_46', gradeFilterLevel)),
                          initialValue: gradeFilterLevel,
                          isExpanded: true,
                          decoration:
                              const InputDecoration(labelText: 'Grade Filter'),
                          items: [
                            const DropdownMenuItem(
                              value: 'ALL',
                              child: Text('All Grades'),
                            ),
                            ...gradeOptions.map(
                              (gLabel) => DropdownMenuItem(
                                value: gLabel,
                                child: Text(
                                  gLabel,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                          ],
                          onChanged: isSubmitting
                              ? null
                              : (v) {
                                  if (v != null) {
                                    setDialogState(() {
                                      gradeFilterLevel = v;
                                      strandId = yearStrands
                                              .where(
                                                (s) =>
                                                    v == 'ALL' ||
                                                    s.appliesToGrade(
                                                      v,
                                                      classrooms:
                                                          liveEcs.classrooms,
                                                    ),
                                              )
                                              .firstOrNull
                                              ?.id ??
                                          '';
                                      serverConflict = null;
                                      error = null;
                                    });
                                  }
                                },
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          key: ValueKey(
                            ('dd_47', strandId.isEmpty ? null : strandId),
                          ),
                          initialValue: strandId.isEmpty ? null : strandId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Parent Strand (Grade-Shared)',
                          ),
                          items: matchingStrands
                              .map(
                                (st) => DropdownMenuItem(
                                  value: st.id,
                                  child: Text(
                                    '${st.code} — ${st.title} (${st.resolvedGradeLevel(liveEcs.classrooms)})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: isSubmitting
                              ? null
                              : (v) {
                                  if (v != null) {
                                    setDialogState(() {
                                      strandId = v;
                                      serverConflict = null;
                                      error = null;
                                    });
                                  }
                                },
                        ),
                        if (matchingStrands.isEmpty) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Register a strand for this grade first.',
                            style: TextStyle(fontSize: 12, color: dp.warning),
                          ),
                        ],
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: TextField(
                                controller: codeCtrl,
                                onChanged: (_) => setDialogState(() {
                                  serverConflict = null;
                                  error = null;
                                }),
                                decoration: const InputDecoration(
                                  labelText: 'Substrand Code *',
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 3,
                              child: DropdownButtonFormField<String>(
                                key: ValueKey(('dd_wk', selectedWeek)),
                                initialValue: selectedWeek,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Week Window',
                                ),
                                items: [
                                  const DropdownMenuItem(
                                    value: '',
                                    child: Text(
                                      'Flexible / Unassigned',
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  ...weekOptions.map(
                                    (w) => DropdownMenuItem(
                                      value: w,
                                      child: Text(
                                        w,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                ],
                                onChanged: isSubmitting
                                    ? null
                                    : (v) {
                                        if (v != null) {
                                          setDialogState(
                                            () => selectedWeek = v,
                                          );
                                        }
                                      },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 2,
                              child: DropdownButtonFormField<int>(
                                key: ValueKey(('dd_les', selectedLessons)),
                                initialValue: selectedLessons,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Lessons *',
                                ),
                                items: lessonOptions
                                    .map(
                                      (n) => DropdownMenuItem(
                                        value: n,
                                        child: Text('$n lessons'),
                                      ),
                                    )
                                    .toList(),
                                onChanged: isSubmitting
                                    ? null
                                    : (v) {
                                        if (v != null) {
                                          setDialogState(
                                            () => selectedLessons = v,
                                          );
                                        }
                                      },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: titleCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Substrand Title *',
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: outcomeCtrl,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Lesson Learning Outcomes',
                          ),
                        ),
                        const SizedBox(height: 12),
                        ReusableCatalogMultiSelect(
                          label: 'Learning Resources (Reusable Catalog)',
                          hint: 'Select one or more learning resources',
                          selectedTokens: selectedResources,
                          enabled: !isSubmitting,
                          options: [
                            for (final r in resourceCatalog)
                              CatalogPickerOption(
                                code: r.code,
                                name: r.name,
                                subtitle: r.category,
                              ),
                          ],
                          resolveDisplayLabel: (token) =>
                              formatLearningResourceLabel(
                            token,
                            resourceCatalog,
                          ),
                          onOpenPicker: () =>
                              showLearningResourceMultiSelectDialog(
                            ctx,
                            ref,
                            initialSelected: selectedResources,
                            title: 'Select Substrand Learning Resources',
                          ),
                          onQuickRegister: () =>
                              showLearningResourceFormDialog(ctx, ref),
                          onChanged: (next) => setDialogState(
                            () => selectedResources = next,
                          ),
                        ),
                        const SizedBox(height: 12),
                        ReusableCatalogMultiSelect(
                          label: 'Assessment Methods (Reusable Catalog)',
                          hint: 'Select one or more assessment methods',
                          selectedTokens: selectedMethods,
                          enabled: !isSubmitting,
                          options: [
                            for (final m in methodCatalog)
                              CatalogPickerOption(
                                code: m.code,
                                name: m.name,
                                subtitle: m.description,
                              ),
                          ],
                          resolveDisplayLabel: (token) =>
                              formatAssessmentMethodLabel(
                            token,
                            methodCatalog,
                          ),
                          onOpenPicker: () =>
                              showAssessmentMethodMultiSelectDialog(
                            ctx,
                            ref,
                            initialSelected: selectedMethods,
                            title: 'Select Substrand Assessment Methods',
                          ),
                          onQuickRegister: () =>
                              showAssessmentMethodFormDialog(ctx, ref),
                          onChanged: (next) => setDialogState(
                            () => selectedMethods = next,
                          ),
                        ),
                        const SizedBox(height: 12),
                        ReusableCatalogMultiSelect(
                          label: 'Core Competencies (Reusable Catalog)',
                          hint: 'Select core competencies',
                          selectedTokens: selectedCompetencies,
                          enabled: !isSubmitting,
                          options: [
                            for (final t in effectiveCurriculumTags(
                              liveEcs.curriculumTags,
                              CurriculumTagKind.competency,
                            ))
                              CatalogPickerOption(
                                code: t.code,
                                name: t.name,
                                subtitle: t.description,
                              ),
                          ],
                          resolveDisplayLabel: (token) =>
                              formatCurriculumTagLabel(
                            token,
                            liveEcs.curriculumTags,
                            CurriculumTagKind.competency,
                          ),
                          onOpenPicker: () =>
                              showCurriculumTagMultiSelectDialog(
                            ctx,
                            ref,
                            CurriculumTagKind.competency,
                            initialSelected: selectedCompetencies,
                            title: 'Select Substrand Core Competencies',
                          ),
                          onQuickRegister: () => showCurriculumTagFormDialog(
                            ctx,
                            ref,
                            CurriculumTagKind.competency,
                          ),
                          onChanged: (next) => setDialogState(
                            () => selectedCompetencies = next,
                          ),
                        ),
                        const SizedBox(height: 12),
                        ReusableCatalogMultiSelect(
                          label: 'Core Values (Reusable Catalog)',
                          hint: 'Select core values',
                          selectedTokens: selectedValues,
                          enabled: !isSubmitting,
                          options: [
                            for (final t in effectiveCurriculumTags(
                              liveEcs.curriculumTags,
                              CurriculumTagKind.coreValue,
                            ))
                              CatalogPickerOption(
                                code: t.code,
                                name: t.name,
                                subtitle: t.description,
                              ),
                          ],
                          resolveDisplayLabel: (token) =>
                              formatCurriculumTagLabel(
                            token,
                            liveEcs.curriculumTags,
                            CurriculumTagKind.coreValue,
                          ),
                          onOpenPicker: () =>
                              showCurriculumTagMultiSelectDialog(
                            ctx,
                            ref,
                            CurriculumTagKind.coreValue,
                            initialSelected: selectedValues,
                            title: 'Select Substrand Core Values',
                          ),
                          onQuickRegister: () => showCurriculumTagFormDialog(
                            ctx,
                            ref,
                            CurriculumTagKind.coreValue,
                          ),
                          onChanged: (next) => setDialogState(
                            () => selectedValues = next,
                          ),
                        ),
                        const SizedBox(height: 12),
                        ReusableCatalogMultiSelect(
                          label: 'PCI Focus (Reusable Catalog)',
                          hint: 'Select pertinent & contemporary issues',
                          selectedTokens: selectedPcis,
                          enabled: !isSubmitting,
                          options: [
                            for (final t in effectiveCurriculumTags(
                              liveEcs.curriculumTags,
                              CurriculumTagKind.pci,
                            ))
                              CatalogPickerOption(
                                code: t.code,
                                name: t.name,
                                subtitle: t.description,
                              ),
                          ],
                          resolveDisplayLabel: (token) =>
                              formatCurriculumTagLabel(
                            token,
                            liveEcs.curriculumTags,
                            CurriculumTagKind.pci,
                          ),
                          onOpenPicker: () =>
                              showCurriculumTagMultiSelectDialog(
                            ctx,
                            ref,
                            CurriculumTagKind.pci,
                            initialSelected: selectedPcis,
                            title: 'Select Substrand PCIs',
                          ),
                          onQuickRegister: () => showCurriculumTagFormDialog(
                            ctx,
                            ref,
                            CurriculumTagKind.pci,
                          ),
                          onChanged: (next) => setDialogState(
                            () => selectedPcis = next,
                          ),
                        ),
                        const SizedBox(height: 10),
                        ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          title: Text(
                            'Inquiry Questions, Experiences, Evidence & Rubrics',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: dp.primary,
                            ),
                          ),
                          children: [
                            const SizedBox(height: 6),
                            TextField(
                              controller: expCtrl,
                              maxLines: 2,
                              decoration: const InputDecoration(
                                labelText: 'Learning Experiences',
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: kiqCtrl,
                              decoration: const InputDecoration(
                                labelText:
                                    'Key Inquiry Questions (separate with ;)',
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: evidenceCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Suggested Evidence',
                              ),
                            ),
                            const SizedBox(height: 12),
                            ReusableRubricDescriptorField(
                              level: RubricLevel.ee,
                              value: eeValue,
                              catalog: liveEcs.rubricDescriptors,
                              enabled: !isSubmitting,
                              onChanged: (v) =>
                                  setDialogState(() => eeValue = v),
                              onQuickRegister: () =>
                                  showRubricDescriptorFormDialog(
                                ctx,
                                dialogRef,
                                RubricLevel.ee,
                              ),
                              onOpenRegistry: () => showCatalogRegistryDialog(
                                ctx,
                                dialogRef,
                                initialTab: 5,
                              ),
                            ),
                            const SizedBox(height: 12),
                            ReusableRubricDescriptorField(
                              level: RubricLevel.me,
                              value: meValue,
                              catalog: liveEcs.rubricDescriptors,
                              enabled: !isSubmitting,
                              onChanged: (v) =>
                                  setDialogState(() => meValue = v),
                              onQuickRegister: () =>
                                  showRubricDescriptorFormDialog(
                                ctx,
                                dialogRef,
                                RubricLevel.me,
                              ),
                            ),
                            const SizedBox(height: 12),
                            ReusableRubricDescriptorField(
                              level: RubricLevel.ae,
                              value: aeValue,
                              catalog: liveEcs.rubricDescriptors,
                              enabled: !isSubmitting,
                              onChanged: (v) =>
                                  setDialogState(() => aeValue = v),
                              onQuickRegister: () =>
                                  showRubricDescriptorFormDialog(
                                ctx,
                                dialogRef,
                                RubricLevel.ae,
                              ),
                            ),
                            const SizedBox(height: 12),
                            ReusableRubricDescriptorField(
                              level: RubricLevel.be,
                              value: beValue,
                              catalog: liveEcs.rubricDescriptors,
                              enabled: !isSubmitting,
                              onChanged: (v) =>
                                  setDialogState(() => beValue = v),
                              onQuickRegister: () =>
                                  showRubricDescriptorFormDialog(
                                ctx,
                                dialogRef,
                                RubricLevel.be,
                              ),
                            ),
                            const SizedBox(height: 8),
                          ],
                        ),
                        if (activeConflict != null) ...[
                          const SizedBox(height: 10),
                          UniqueConflictBanner(conflict: activeConflict),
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
                    onPressed: isSubmitting
                        ? null
                        : () => Navigator.of(dialogCtx).pop(),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: strandId.isEmpty ||
                            isSubmitting ||
                            liveConflict != null
                        ? null
                        : () async {
                            final code = codeCtrl.text.trim();
                            final title = titleCtrl.text.trim();
                            if (code.isEmpty || title.isEmpty) {
                              setDialogState(() {
                                error =
                                    'Enter both a substrand code and title.';
                              });
                              return;
                            }
                            setDialogState(() {
                              isSubmitting = true;
                              error = null;
                              serverConflict = null;
                            });
                            final strand = yearStrands.firstWhere(
                              (s) => s.id == strandId,
                            );
                            final eeCanon = canonicalizeRubricToken(
                              liveEcs.rubricDescriptors,
                              RubricLevel.ee,
                              eeValue,
                            ).canonical;
                            final meCanon = canonicalizeRubricToken(
                              liveEcs.rubricDescriptors,
                              RubricLevel.me,
                              meValue,
                            ).canonical;
                            final aeCanon = canonicalizeRubricToken(
                              liveEcs.rubricDescriptors,
                              RubricLevel.ae,
                              aeValue,
                            ).canonical;
                            final beCanon = canonicalizeRubricToken(
                              liveEcs.rubricDescriptors,
                              RubricLevel.be,
                              beValue,
                            ).canonical;
                            final rubrics = <String, String>{
                              if (eeCanon.isNotEmpty) 'EE': eeCanon,
                              if (meCanon.isNotEmpty) 'ME': meCanon,
                              if (aeCanon.isNotEmpty) 'AE': aeCanon,
                              if (beCanon.isNotEmpty) 'BE': beCanon,
                            };
                            final notifier =
                                ref.read(schoolEcsProvider.notifier);
                            final strandGrade =
                                strand.resolvedGradeLevel(liveEcs.classrooms);
                            final conflict = existing == null
                                ? await notifier.addSchemeSubstrand(
                                    SchemeSubstrandEntity(
                                      id: 'sub_${DateTime.now().millisecondsSinceEpoch}',
                                      strandId: strand.id,
                                      subjectId: strand.subjectId,
                                      code: code,
                                      title: title,
                                      learningOutcome: outcomeCtrl.text.trim(),
                                      targetLessons: selectedLessons,
                                      weekLabel: selectedWeek,
                                      learningExperiences: expCtrl.text.trim(),
                                      keyInquiryQuestions:
                                          splitMultiValueCell(kiqCtrl.text),
                                      learningResources: selectedResources,
                                      assessmentMethods: selectedMethods,
                                      coreCompetencies: selectedCompetencies,
                                      coreValues: selectedValues,
                                      pciFocus: selectedPcis,
                                      suggestedEvidence:
                                          evidenceCtrl.text.trim(),
                                      rubrics: rubrics,
                                      academicYear:
                                          strand.effectiveAcademicYear,
                                      gradeLevel: strandGrade.isNotEmpty
                                          ? strandGrade
                                          : null,
                                    ),
                                  )
                                : await notifier.updateSchemeSubstrand(
                                    existing.copyWith(
                                      strandId: strand.id,
                                      subjectId: strand.subjectId,
                                      code: code,
                                      title: title,
                                      learningOutcome: outcomeCtrl.text.trim(),
                                      targetLessons: selectedLessons,
                                      weekLabel: selectedWeek,
                                      learningExperiences: expCtrl.text.trim(),
                                      keyInquiryQuestions:
                                          splitMultiValueCell(kiqCtrl.text),
                                      learningResources: selectedResources,
                                      assessmentMethods: selectedMethods,
                                      coreCompetencies: selectedCompetencies,
                                      coreValues: selectedValues,
                                      pciFocus: selectedPcis,
                                      suggestedEvidence:
                                          evidenceCtrl.text.trim(),
                                      rubrics: rubrics,
                                      academicYear:
                                          strand.effectiveAcademicYear,
                                      gradeLevel: strandGrade.isNotEmpty
                                          ? strandGrade
                                          : existing.gradeLevel,
                                    ),
                                  );
                            if (conflict != null) {
                              if (dialogCtx.mounted) {
                                setDialogState(() {
                                  isSubmitting = false;
                                  serverConflict = conflict;
                                });
                              }
                              return;
                            }
                            if (dialogCtx.mounted) {
                              Navigator.of(dialogCtx).pop();
                            }
                            if (context.mounted) {
                              showActionSnackBar(
                                context,
                                kind: ActionFeedbackKind.success,
                                message: existing == null
                                    ? 'Added substrand "$code: $title".'
                                    : 'Updated substrand "$code: $title".',
                              );
                            }
                          },
                    child: Text(
                      isSubmitting
                          ? 'Saving...'
                          : (existing == null ? 'Add Substrand' : 'Save Changes'),
                    ),
                  ),
                ],
              );
            },
          );
        },
      ),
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
          'Remove strand "${strand.code}: ${strand.title}" and all its substrands from ${strand.effectiveAcademicYear}?',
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
      await ref.read(schoolEcsProvider.notifier).deleteSchemeStrand(
            strand.id,
            academicYear: strand.effectiveAcademicYear,
          );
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
          'Remove substrand "${sub.code}: ${sub.title}" from ${sub.effectiveAcademicYear}?',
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
      await ref.read(schoolEcsProvider.notifier).deleteSchemeSubstrand(
            sub.id,
            academicYear: sub.effectiveAcademicYear,
          );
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

    final yearStrands = role == PortalRole.teacher
        ? ecs.activeYearStrands.where(scope.canViewSchemeStrand).toList()
        : ecs.activeYearStrands;
    final yearSubstrands = role == PortalRole.teacher
        ? ecs.activeYearSubstrands.where(scope.canViewSchemeSubstrand).toList()
        : ecs.activeYearSubstrands;
    final yearPlans = role == PortalRole.teacher
        ? ecs.activeYearLessonPlans.where(scope.canViewLessonPlan).toList()
        : ecs.activeYearLessonPlans;
    final yearAssessments = role == PortalRole.teacher
        ? ecs.activeYearAssessments
            .where((a) => scope.canViewAssessment(a, ecs))
            .toList()
        : ecs.activeYearAssessments;
    final allGrades = _gradeChoices(ecs, scope: scope);
    final effectiveGradeFilter =
        (_selectedGradeLevel == 'ALL' || allGrades.contains(_selectedGradeLevel))
            ? _selectedGradeLevel
            : 'ALL';
    final visibleGrades = effectiveGradeFilter == 'ALL'
        ? allGrades
        : allGrades.where((g) => g == effectiveGradeFilter).toList();
    final templateClassSource = scope.visibleClassrooms(ecs);
    final templateInitialClass = effectiveGradeFilter == 'ALL'
        ? null
        : templateClassSource
            .where((c) => normalizeGradeLevel(c.gradeLevel) == effectiveGradeFilter)
            .firstOrNull
            ?.id;

    return ScholaPageContainer(
      children: [
        if (ecs.hasAnyLoadingScope) ...[
          const LinearProgressIndicator(minHeight: 3),
          const SizedBox(height: 10),
        ],
        ScholaSectionHeader(
          title: 'Schemes of Work (${ecs.activeAcademicYear})',
          subtitle: role == PortalRole.teacher
              ? 'View and manage ${ecs.activeAcademicYear} grade-shared strands and substrands strictly for your assigned learning areas.'
              : 'Organize ${ecs.activeAcademicYear} strands and substrands by grade so every stream shares the same scheme; lesson plans and assessment books inherit directly from these schemes.',
          actions: [
            OutlinedButton.icon(
              onPressed: () => _loadSchemesData(forceRefresh: true),
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Refresh'),
            ),
            if (canEdit) ...[
              OutlinedButton.icon(
                onPressed: () => showCatalogRegistryDialog(
                  context,
                  ref,
                  allowDelete: isAdmin,
                ),
                icon: const Icon(Icons.inventory_2_outlined, size: 16),
                label: const Text('Content Codes'),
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
                onPressed: () => _openSchemeImportDialog(teacherId, scope),
                icon: const Icon(Icons.upload_file_outlined, size: 16),
                label: const Text('Import Excel / CSV'),
              ),
              OutlinedButton.icon(
                onPressed: () => _showStrandDialog(
                  context,
                  teacherId,
                  scope: scope,
                  initialGradeLevel: effectiveGradeFilter == 'ALL'
                      ? null
                      : effectiveGradeFilter,
                ),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Register Strand'),
              ),
              FilledButton.icon(
                onPressed: yearStrands.isEmpty
                    ? null
                    : () => _showSubstrandDialog(
                          context,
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
                  setState(() => _selectedGradeLevel = v);
                },
                options: [
                  ScholaSegmentOption(
                    value: 'ALL',
                    label: 'All Grades (${yearStrands.length})',
                  ),
                  ...allGrades.map((grade) {
                    final count = yearStrands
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
                child: DropdownButtonFormField<String>(
                  key: ValueKey(('dd_48', effectiveSubjectId)),
                  initialValue: effectiveSubjectId,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Subject Filter'),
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
                      });
                    }
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (role == PortalRole.teacher &&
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
            final gradeStrands = yearStrands.where((st) {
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
                trailing: canEdit
                    ? OutlinedButton.icon(
                        onPressed: () => _showStrandDialog(
                          context,
                          teacherId,
                          scope: scope,
                          initialGradeLevel: gradeLabel,
                        ),
                        icon: const Icon(Icons.add, size: 15),
                        label: const Text('Add Strand'),
                      )
                    : null,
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
                                onPressed: () => _showStrandDialog(
                                  context,
                                  teacherId,
                                  scope: scope,
                                  initialGradeLevel: gradeLabel,
                                ),
                                icon: const Icon(Icons.add, size: 16),
                                label: const Text('Register Strand'),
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
                          final children = yearSubstrands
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
                                        onPressed: () => _showSubstrandDialog(
                                          context,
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
                                        onPressed: () => _showStrandDialog(
                                          context,
                                          teacherId,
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
                                                          _showSubstrandDialog(
                                                        context,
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
    );
  }
}
