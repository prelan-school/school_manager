import 'dart:math' as math;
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
import '../../../core/widgets/reusable_catalog_pickers.dart';
import '../../../core/widgets/unique_conflict_banner.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../../school_diary/presentation/diary_dialogs.dart';
import '../domain/lesson_plan.dart';

class LessonPlansPage extends ConsumerStatefulWidget {
  const LessonPlansPage({super.key});

  @override
  ConsumerState<LessonPlansPage> createState() => _LessonPlansPageState();
}

class _LessonPlansPageState extends ConsumerState<LessonPlansPage> {
  String _filterMode = 'all'; // 'all' | 'planned' | 'in_progress' | 'taught'
  String _classroomFilter = 'ALL';
  String _subjectFilter = 'ALL';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadLessonPlansData();
    });
  }

  Future<void> _loadLessonPlansData({
    String? classroomId,
    bool forceRefresh = false,
  }) async {
    final cleanClass =
        (classroomId == null || classroomId == 'ALL') ? null : classroomId;
    final notifier = ref.read(schoolEcsProvider.notifier);
    await Future.wait([
      notifier.ensureCatalogLoaded(forceRefresh: forceRefresh),
      notifier.ensureLessonPlansLoaded(
        classroomId: cleanClass,
        forceRefresh: forceRefresh,
      ),
      notifier.ensureSchemesLoaded(
        classroomId: cleanClass,
        forceRefresh: forceRefresh,
      ),
    ]);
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

  Future<void> _openLessonDialog({
    required PortalRole role,
    required String defaultTeacherId,
    required TeacherScope scope,
    LessonPlanEntity? existing,
  }) async {
    final ecs = ref.read(schoolEcsProvider);
    final yearSubstrands = scope.isTeacher
        ? ecs.substrands.where(scope.canViewSchemeSubstrand).toList()
        : ecs.substrands;
    final yearStrands = scope.isTeacher
        ? ecs.strands.where(scope.canViewSchemeStrand).toList()
        : ecs.strands;
    final baseClassrooms = scope.visibleTeachingClassrooms(ecs);
    final dialogClassrooms = <ClassroomEntity>[
      ...baseClassrooms,
      if (existing != null &&
          !baseClassrooms.any((c) => c.id == existing.classroomId))
        ...ecs.classrooms.where((c) => c.id == existing.classroomId),
    ];
    final dialogTeachers = scope.visibleTeachers(ecs);
    if (yearSubstrands.isEmpty ||
        dialogClassrooms.isEmpty ||
        dialogTeachers.isEmpty) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.warning,
        message: scope.isTeacher
            ? 'Ensure your teacher profile has at least one assigned homeroom or timetabled stream and scheme substrand for your subjects.'
            : 'Configure classrooms, teachers, and scheme substrands before creating lesson plans.',
      );
      return;
    }

    final baseSubjects = scope.visibleSubjects(ecs);
    final dialogSubjects = <SubjectEntity>[
      ...baseSubjects,
      if (existing != null &&
          !baseSubjects.any((s) => s.id == existing.subjectId))
        ...ecs.subjects.where((s) => s.id == existing.subjectId),
    ];

    var selectedSubjectId = existing?.subjectId ??
        (scope.isTeacher && baseSubjects.length == 1
            ? baseSubjects.first.id
            : 'ALL');
    var classroomId = existing?.classroomId ?? dialogClassrooms.first.id;
    var teacherId = existing?.teacherId ?? defaultTeacherId;
    if (!dialogTeachers.any((t) => t.id == teacherId)) {
      teacherId = dialogTeachers.first.id;
    }
    var status = existing?.status ?? LessonStatus.planned;

    final initialClass =
        ecs.classrooms.where((c) => c.id == classroomId).firstOrNull;
    final initialClassStrandIds = initialClass == null
        ? <String>{}
        : yearStrands
            .where(
              (st) => st.appliesToClassroom(
                initialClass,
                allClassrooms: ecs.classrooms,
              ),
            )
            .map((st) => st.id)
            .toSet();
    final initialClassSubs = yearSubstrands
        .where((sub) => initialClassStrandIds.contains(sub.strandId))
        .toList();
    final initialPool =
        initialClassSubs.isNotEmpty ? initialClassSubs : yearSubstrands;
    final initialSubjectPool =
        (selectedSubjectId == 'ALL' || selectedSubjectId.isEmpty)
            ? initialPool
            : initialPool
                .where((s) => s.subjectId == selectedSubjectId)
                .toList();
    final initialAvailable = initialSubjectPool.isNotEmpty
        ? initialSubjectPool
        : (selectedSubjectId != 'ALL'
            ? yearSubstrands
                .where((s) => s.subjectId == selectedSubjectId)
                .toList()
            : initialPool);

    var substrandId = existing?.substrandId ??
        (initialAvailable.isNotEmpty
            ? initialAvailable.first.id
            : yearSubstrands.first.id);

    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final dateCtrl = TextEditingController(
      text: existing?.scheduledDate.isNotEmpty == true
          ? existing!.scheduledDate
          : '${ecs.activeAcademicYear}-11-26',
    );
    final deliveredCtrl = TextEditingController(
      text: '${existing?.lessonsDelivered ?? 0}',
    );
    final reflectionCtrl = TextEditingController(
      text: existing?.reflectionNote ?? '',
    );
    var selectedWeek =
        existing != null && existing.weekNumber.trim().isNotEmpty
            ? normalizeWeekLabel(existing.weekNumber)
            : '';
    var selectedPeriods = existing?.periodsAllocated ?? 1;
    if (selectedPeriods <= 0) selectedPeriods = 1;
    final outcomeCtrl = TextEditingController(
      text: existing?.specificLearningOutcomes ?? '',
    );
    final experiencesCtrl = TextEditingController(
      text: existing?.learningExperiences ?? '',
    );

    final initialSub =
        yearSubstrands.where((s) => s.id == substrandId).firstOrNull;
    var selectedResources = canonicalizeLearningResourceTokens(
      ecs.learningResources,
      existing?.learningResources ?? (initialSub?.learningResources ?? const []),
    ).canonical;
    var selectedMethods = canonicalizeAssessmentMethodTokens(
      ecs.assessmentMethods,
      existing?.assessmentMethods ?? (initialSub?.assessmentMethods ?? const []),
    ).canonical;
    final assessmentActivityCtrl = TextEditingController(
      text: existing?.assessmentActivity ?? '',
    );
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
          final periodOptions =
              buildPredictableLessonCountOptions(selectedPeriods);

          return StatefulBuilder(
            builder: (ctx, setModalState) {
              final dp = ctx.schola;
              final activeClass = liveEcs.classrooms
                  .where((c) => c.id == classroomId)
                  .firstOrNull;
              final classStrandIds = activeClass == null
                  ? <String>{}
                  : yearStrands
                      .where(
                        (st) => st.appliesToClassroom(
                          activeClass,
                          allClassrooms: liveEcs.classrooms,
                        ),
                      )
                      .map((st) => st.id)
                      .toSet();
              final classSubstrands = yearSubstrands
                  .where((sub) => classStrandIds.contains(sub.strandId))
                  .toList();
              final poolSubstrands =
                  classSubstrands.isNotEmpty ? classSubstrands : yearSubstrands;

              final filteredBySubject =
                  (selectedSubjectId == 'ALL' || selectedSubjectId.isEmpty)
                      ? poolSubstrands
                      : poolSubstrands
                          .where((s) => s.subjectId == selectedSubjectId)
                          .toList();

              final availableSubstrands = filteredBySubject.isNotEmpty
                  ? filteredBySubject
                  : (selectedSubjectId != 'ALL'
                      ? yearSubstrands
                          .where((s) => s.subjectId == selectedSubjectId)
                          .toList()
                      : poolSubstrands);

              if (!availableSubstrands.any((s) => s.id == substrandId) &&
                  availableSubstrands.isNotEmpty) {
                substrandId = availableSubstrands.first.id;
              }
              final activeSub = availableSubstrands
                      .where((s) => s.id == substrandId)
                      .firstOrNull ??
                  yearSubstrands.where((s) => s.id == substrandId).firstOrNull;

              final candidateSub = activeSub;
              final previewDate = dateCtrl.text.trim().isEmpty
                  ? '${liveEcs.activeAcademicYear}-11-26'
                  : dateCtrl.text.trim();
              final previewYear = RegExp(r'^\d{4}').hasMatch(previewDate)
                  ? previewDate.substring(0, 4)
                  : (existing?.effectiveAcademicYear ??
                      liveEcs.activeAcademicYear);
              final liveConflict = (candidateSub == null ||
                      titleCtrl.text.trim().isEmpty)
                  ? null
                  : UniquenessRegistry.checkLessonPlan(
                      liveEcs,
                      LessonPlanEntity(
                        id: existing?.id ?? 'preview_lp',
                        teacherId: teacherId,
                        classroomId: classroomId,
                        subjectId: candidateSub.subjectId,
                        strandId: candidateSub.strandId,
                        substrandId: candidateSub.id,
                        title: titleCtrl.text.trim(),
                        scheduledDate: previewDate,
                        lessonsDelivered: 0,
                        status: status,
                        reflectionNote: '',
                        academicYear: previewYear,
                      ),
                      ignorePlanId: existing?.id,
                    );
              final activeConflict = serverConflict ?? liveConflict;

              final double dialogWidth = math.min(
                560.0,
                math.max(280.0, MediaQuery.sizeOf(ctx).width - 64),
              );

              return AlertDialog(
                title: Row(
                  children: [
                    Icon(
                      existing == null
                          ? Icons.add_circle_outline
                          : Icons.edit_note,
                      color: dp.primary,
                      size: 22,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        existing == null
                            ? 'Register Lesson Plan'
                            : 'Edit Registered Lesson',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                content: SizedBox(
                  width: dialogWidth,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                key: ValueKey(('dd_26', classroomId)),
                                initialValue: classroomId,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Classroom',
                                  prefixIcon:
                                      Icon(Icons.meeting_room_outlined, size: 18),
                                ),
                                items: dialogClassrooms
                                    .map(
                                      (c) => DropdownMenuItem(
                                        value: c.id,
                                        child: Text(
                                          c.name,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) {
                                    setModalState(() {
                                      classroomId = v;
                                      final nextClass = liveEcs.classrooms
                                          .where((c) => c.id == v)
                                          .firstOrNull;
                                      final nextStrandIds = nextClass == null
                                          ? <String>{}
                                          : yearStrands
                                              .where(
                                                (st) => st.appliesToClassroom(
                                                  nextClass,
                                                  allClassrooms:
                                                      liveEcs.classrooms,
                                                ),
                                              )
                                              .map((st) => st.id)
                                              .toSet();
                                      final nextPool = yearSubstrands
                                          .where(
                                            (sub) => nextStrandIds
                                                .contains(sub.strandId),
                                          )
                                          .toList();
                                      final pool = nextPool.isNotEmpty
                                          ? nextPool
                                          : yearSubstrands;
                                      final filtered = (selectedSubjectId ==
                                                  'ALL' ||
                                              selectedSubjectId.isEmpty)
                                          ? pool
                                          : pool
                                              .where(
                                                (s) =>
                                                    s.subjectId ==
                                                    selectedSubjectId,
                                              )
                                              .toList();
                                      final nextSubs = filtered.isNotEmpty
                                          ? filtered
                                          : pool;
                                      if (nextSubs.isNotEmpty) {
                                        substrandId = nextSubs.first.id;
                                        if (existing == null &&
                                            nextSubs.first.assessmentMethods
                                                .isNotEmpty) {
                                          selectedMethods =
                                              canonicalizeAssessmentMethodTokens(
                                            liveEcs.assessmentMethods,
                                            nextSubs.first.assessmentMethods,
                                          ).canonical;
                                        }
                                      }
                                    });
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: DropdownButtonFormField<String>(
                                key: ValueKey(('dd_27', teacherId)),
                                initialValue: teacherId,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Assigned Teacher',
                                  prefixIcon:
                                      Icon(Icons.person_outline, size: 18),
                                ),
                                items: dialogTeachers
                                    .map(
                                      (t) => DropdownMenuItem(
                                        value: t.id,
                                        child: Text(
                                          t.name,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: role == PortalRole.admin
                                    ? (v) {
                                        if (v != null) {
                                          setModalState(() => teacherId = v);
                                        }
                                      }
                                    : null,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          key: ValueKey(('dd_lp_subj', selectedSubjectId)),
                          initialValue: (selectedSubjectId == 'ALL' ||
                                  dialogSubjects.any(
                                    (s) => s.id == selectedSubjectId,
                                  ))
                              ? selectedSubjectId
                              : 'ALL',
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Learning Area / Subject Filter',
                            prefixIcon: Icon(Icons.school_outlined, size: 18),
                          ),
                          items: [
                            const DropdownMenuItem(
                              value: 'ALL',
                              child: Text(
                                'All Learning Areas / Subjects',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            ...dialogSubjects.map(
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
                              setModalState(() {
                                selectedSubjectId = v;
                                final nextPool = classSubstrands.isNotEmpty
                                    ? classSubstrands
                                    : yearSubstrands;
                                final nextSubs = (v == 'ALL' || v.isEmpty)
                                    ? nextPool
                                    : nextPool
                                        .where((s) => s.subjectId == v)
                                        .toList();
                                final effectiveSubs = nextSubs.isNotEmpty
                                    ? nextSubs
                                    : (v != 'ALL'
                                        ? yearSubstrands
                                            .where((s) => s.subjectId == v)
                                            .toList()
                                        : nextPool);
                                if (effectiveSubs.isNotEmpty &&
                                    !effectiveSubs
                                        .any((s) => s.id == substrandId)) {
                                  substrandId = effectiveSubs.first.id;
                                  final newSub = effectiveSubs.first;
                                  if (existing == null &&
                                      newSub.assessmentMethods.isNotEmpty) {
                                    selectedMethods =
                                        canonicalizeAssessmentMethodTokens(
                                      liveEcs.assessmentMethods,
                                      newSub.assessmentMethods,
                                    ).canonical;
                                  }
                                }
                              });
                            }
                          },
                        ),
                        const SizedBox(height: 12),
                        DropdownButtonFormField<String>(
                          key: ValueKey((
                            'dd_28',
                            '$classroomId-$selectedSubjectId-$substrandId',
                          )),
                          initialValue:
                              availableSubstrands.any((s) => s.id == substrandId)
                                  ? substrandId
                                  : (availableSubstrands.firstOrNull?.id),
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: selectedSubjectId != 'ALL'
                                ? 'Linked Substrand (${dialogSubjects.where((s) => s.id == selectedSubjectId).firstOrNull?.code ?? 'Selected Subject'})'
                                : (classSubstrands.isNotEmpty
                                    ? 'Linked Substrand (Class Scheme)'
                                    : 'Linked Substrand (All Schemes)'),
                            prefixIcon:
                                const Icon(Icons.bookmark_outline, size: 18),
                          ),
                          items: availableSubstrands.map((s) {
                            final subSubj = liveEcs.subjects
                                .where((sub) => sub.id == s.subjectId)
                                .firstOrNull;
                            final prefix =
                                (selectedSubjectId == 'ALL' && subSubj != null)
                                    ? '[${subSubj.code}] '
                                    : '';
                            return DropdownMenuItem(
                              value: s.id,
                              child: Text(
                                '$prefix${s.code} — ${s.title}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }).toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setModalState(() {
                                substrandId = v;
                                final newSub = availableSubstrands
                                    .where((s) => s.id == v)
                                    .firstOrNull;
                                if (newSub != null &&
                                    existing == null &&
                                    newSub.assessmentMethods.isNotEmpty) {
                                  selectedMethods =
                                      canonicalizeAssessmentMethodTokens(
                                    liveEcs.assessmentMethods,
                                    newSub.assessmentMethods,
                                  ).canonical;
                                }
                              });
                            }
                          },
                        ),
                        if (activeSub != null) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: dp.primarySoftBg,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: dp.primarySoftBorder),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    ScholaBadge(
                                      label: activeSub.code,
                                      foreground: dp.primary,
                                      background: dp.surface,
                                      borderColor: dp.primarySoftBorder,
                                    ),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        activeSub.title,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: dp.primary,
                                        ),
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (activeSub.targetLessons > 0)
                                      ScholaBadge(
                                        label:
                                            '${activeSub.targetLessons} lessons',
                                        foreground: dp.textSecondary,
                                        background: dp.surfaceMuted,
                                        borderColor: dp.border,
                                      ),
                                  ],
                                ),
                                if (activeSub.learningOutcome.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Text(
                                    'Outcome: ${activeSub.learningOutcome}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: dp.textPrimary,
                                    ),
                                  ),
                                ],
                                if (activeSub
                                    .keyInquiryQuestions.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    'Inquiry: ${activeSub.keyInquiryQuestions.join(' · ')}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: dp.textSecondary,
                                    ),
                                  ),
                                ],
                                if (activeSub.assessmentMethods.isNotEmpty) ...[
                                  const SizedBox(height: 4),
                                  Text(
                                    'Scheme Methods: ${resolveAssessmentMethodDisplays(activeSub.assessmentMethods, methodCatalog).join(', ')}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                      color: dp.primary,
                                    ),
                                  ),
                                ],
                                if (activeSub.learningResources.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    'Scheme Resources: ${resolveLearningResourceDisplays(activeSub.learningResources, resourceCatalog).join(', ')}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: dp.textSecondary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextField(
                          controller: titleCtrl,
                          onChanged: (_) => setModalState(() {
                            serverConflict = null;
                            error = null;
                          }),
                          decoration: const InputDecoration(
                            labelText: 'Lesson Focus Title *',
                            prefixIcon: Icon(Icons.title, size: 18),
                          ),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              flex: 3,
                              child: TextField(
                                controller: dateCtrl,
                                onChanged: (_) => setModalState(() {
                                  serverConflict = null;
                                  error = null;
                                }),
                                decoration: InputDecoration(
                                  labelText: 'Scheduled Date (YYYY-MM-DD) *',
                                  prefixIcon: const Icon(
                                    Icons.event_outlined,
                                    size: 18,
                                  ),
                                  suffixIcon: IconButton(
                                    tooltip: 'Pick date',
                                    icon: const Icon(
                                      Icons.calendar_month_outlined,
                                      size: 18,
                                    ),
                                    onPressed: isSubmitting
                                        ? null
                                        : () async {
                                            final parsed = DateTime.tryParse(
                                                  dateCtrl.text.trim(),
                                                ) ??
                                                DateTime.now();
                                            final picked = await showDatePicker(
                                              context: ctx,
                                              initialDate: parsed,
                                              firstDate: DateTime(2020),
                                              lastDate: DateTime(2035),
                                            );
                                            if (picked != null && ctx.mounted) {
                                              final y = picked.year
                                                  .toString()
                                                  .padLeft(4, '0');
                                              final m = picked.month
                                                  .toString()
                                                  .padLeft(2, '0');
                                              final d = picked.day
                                                  .toString()
                                                  .padLeft(2, '0');
                                              dateCtrl.text = '$y-$m-$d';
                                              setModalState(() {
                                                serverConflict = null;
                                                error = null;
                                              });
                                            }
                                          },
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              flex: 2,
                              child: DropdownButtonFormField<String>(
                                key: ValueKey(('dd_lp_wk', selectedWeek)),
                                initialValue: selectedWeek,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Week Window',
                                ),
                                items: [
                                  DropdownMenuItem(
                                    value: '',
                                    child: Text(
                                      'Inherit (${activeSub?.weekLabel.isNotEmpty == true ? activeSub!.weekLabel : 'Auto'})',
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
                                          setModalState(
                                            () => selectedWeek = v,
                                          );
                                        }
                                      },
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            Expanded(
                              flex: 2,
                              child: DropdownButtonFormField<int>(
                                key: ValueKey(('dd_lp_prd', selectedPeriods)),
                                initialValue: selectedPeriods,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Planned Periods',
                                ),
                                items: periodOptions
                                    .map(
                                      (n) => DropdownMenuItem(
                                        value: n,
                                        child: Text(
                                          '$n period${n == 1 ? '' : 's'}',
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: isSubmitting
                                    ? null
                                    : (v) {
                                        if (v != null) {
                                          setModalState(
                                            () => selectedPeriods = v,
                                          );
                                        }
                                      },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 2,
                              child: DropdownButtonFormField<LessonStatus>(
                                key: ValueKey(('dd_30', status)),
                                initialValue: status,
                                isExpanded: true,
                                decoration:
                                    const InputDecoration(labelText: 'Status'),
                                items: LessonStatus.values
                                    .map(
                                      (st) => DropdownMenuItem(
                                        value: st,
                                        child: Text(
                                          st.label,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (v) {
                                  if (v != null) {
                                    setModalState(() {
                                      status = v;
                                    });
                                  }
                                },
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              flex: 1,
                              child: TextField(
                                controller: deliveredCtrl,
                                keyboardType: TextInputType.number,
                                decoration: const InputDecoration(
                                  labelText: 'Delivered',
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        // Assessment Methods Direct Interactive Selector
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        'Assessment Methods',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: dp.textSecondary,
                                        ),
                                      ),
                                      if (selectedMethods.isNotEmpty)
                                        ScholaBadge(
                                          label:
                                              '${selectedMethods.length} selected',
                                          foreground: dp.primary,
                                          background: dp.primarySoftBg,
                                          borderColor: dp.primarySoftBorder,
                                        )
                                      else
                                        Text(
                                          '(Blank inherits Scheme)',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: dp.textMuted,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Wrap(
                                  spacing: 4,
                                  runSpacing: 4,
                                  children: [
                                    if (activeSub != null &&
                                        activeSub.assessmentMethods.isNotEmpty)
                                      TextButton.icon(
                                        style: TextButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                        ),
                                        onPressed: isSubmitting
                                            ? null
                                            : () {
                                                setModalState(() {
                                                  selectedMethods =
                                                      canonicalizeAssessmentMethodTokens(
                                                    liveEcs.assessmentMethods,
                                                    activeSub.assessmentMethods,
                                                  ).canonical;
                                                });
                                              },
                                        icon: const Icon(Icons.sync, size: 14),
                                        label: Text(
                                          'Use Scheme (${activeSub.assessmentMethods.length})',
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                      ),
                                    TextButton.icon(
                                      style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                      ),
                                      onPressed: isSubmitting
                                          ? null
                                          : () async {
                                              final picked =
                                                  await showAssessmentMethodMultiSelectDialog(
                                                context,
                                                dialogRef,
                                                initialSelected:
                                                    selectedMethods,
                                                title:
                                                    'Select Assessment Methods',
                                              );
                                              if (picked != null &&
                                                  ctx.mounted) {
                                                setModalState(
                                                  () => selectedMethods =
                                                      picked,
                                                );
                                              }
                                            },
                                      icon: const Icon(
                                        Icons.fact_check_outlined,
                                        size: 14,
                                      ),
                                      label: const Text(
                                        'Catalog',
                                        style: TextStyle(fontSize: 11),
                                      ),
                                    ),
                                    if (selectedMethods.isNotEmpty)
                                      TextButton(
                                        style: TextButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                        ),
                                        onPressed: isSubmitting
                                            ? null
                                            : () => setModalState(
                                                  () => selectedMethods = [],
                                                ),
                                        child: const Text(
                                          'Clear',
                                          style: TextStyle(fontSize: 11),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: dp.surfaceMuted,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: dp.border),
                              ),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final m in methodCatalog) () {
                                    final isChosen = selectedMethods.any(
                                      (t) =>
                                          t.toLowerCase() ==
                                              m.code.toLowerCase() ||
                                          t.toLowerCase() ==
                                              m.name.toLowerCase(),
                                    );
                                    return FilterChip(
                                      label: Text('${m.code} · ${m.name}'),
                                      selected: isChosen,
                                      onSelected: isSubmitting
                                          ? null
                                          : (bool checked) {
                                              setModalState(() {
                                                selectedMethods =
                                                    selectedMethods
                                                        .where(
                                                          (t) =>
                                                              t.toLowerCase() !=
                                                                  m.code
                                                                      .toLowerCase() &&
                                                              t.toLowerCase() !=
                                                                  m.name
                                                                      .toLowerCase(),
                                                        )
                                                        .toList();
                                                if (checked) {
                                                  selectedMethods.add(m.code);
                                                }
                                              });
                                            },
                                      selectedColor: dp.primarySoftBg,
                                      checkmarkColor: dp.primary,
                                      labelStyle: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: isChosen
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                        color: isChosen
                                            ? dp.primary
                                            : dp.textPrimary,
                                      ),
                                      side: BorderSide(
                                        color: isChosen ? dp.primary : dp.border,
                                        width: isChosen ? 1.5 : 1.0,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    );
                                  }(),
                                  for (final customToken
                                      in selectedMethods.where(
                                    (t) => !methodCatalog.any(
                                      (m) =>
                                          m.code.toLowerCase() ==
                                              t.toLowerCase() ||
                                          m.name.toLowerCase() ==
                                              t.toLowerCase(),
                                    ),
                                  ))
                                    InputChip(
                                      label: Text(customToken),
                                      selected: true,
                                      onDeleted: isSubmitting
                                          ? null
                                          : () => setModalState(() {
                                                selectedMethods
                                                    .remove(customToken);
                                              }),
                                      visualDensity: VisualDensity.compact,
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        // Learning Resources Selector
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.center,
                              children: [
                                Expanded(
                                  child: Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        'Learning Resources',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: dp.textSecondary,
                                        ),
                                      ),
                                      if (selectedResources.isNotEmpty)
                                        ScholaBadge(
                                          label:
                                              '${selectedResources.length} selected',
                                          foreground: dp.textPrimary,
                                          background: dp.surfaceMuted,
                                          borderColor: dp.border,
                                        )
                                      else
                                        Text(
                                          '(Blank inherits Scheme)',
                                          style: TextStyle(
                                            fontSize: 11,
                                            color: dp.textMuted,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Wrap(
                                  spacing: 4,
                                  runSpacing: 4,
                                  children: [
                                    if (activeSub != null &&
                                        activeSub.learningResources.isNotEmpty)
                                      TextButton.icon(
                                        style: TextButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 2,
                                          ),
                                        ),
                                        onPressed: isSubmitting
                                            ? null
                                            : () {
                                                setModalState(() {
                                                  selectedResources =
                                                      canonicalizeLearningResourceTokens(
                                                    liveEcs.learningResources,
                                                    activeSub.learningResources,
                                                  ).canonical;
                                                });
                                              },
                                        icon: const Icon(Icons.sync, size: 14),
                                        label: Text(
                                          'Use Scheme (${activeSub.learningResources.length})',
                                          style: const TextStyle(fontSize: 11),
                                        ),
                                      ),
                                    TextButton.icon(
                                      style: TextButton.styleFrom(
                                        visualDensity: VisualDensity.compact,
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 2,
                                        ),
                                      ),
                                      onPressed: isSubmitting
                                          ? null
                                          : () async {
                                              final picked =
                                                  await showLearningResourceMultiSelectDialog(
                                                context,
                                                dialogRef,
                                                initialSelected:
                                                    selectedResources,
                                                title:
                                                    'Select Learning Resources',
                                              );
                                              if (picked != null &&
                                                  ctx.mounted) {
                                                setModalState(
                                                  () => selectedResources =
                                                      picked,
                                                );
                                              }
                                            },
                                      icon: const Icon(
                                        Icons.inventory_2_outlined,
                                        size: 14,
                                      ),
                                      label: const Text(
                                        'Catalog',
                                        style: TextStyle(fontSize: 11),
                                      ),
                                    ),
                                    if (selectedResources.isNotEmpty)
                                      TextButton(
                                        style: TextButton.styleFrom(
                                          visualDensity: VisualDensity.compact,
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 6,
                                            vertical: 2,
                                          ),
                                        ),
                                        onPressed: isSubmitting
                                            ? null
                                            : () => setModalState(
                                                  () => selectedResources = [],
                                                ),
                                        child: const Text(
                                          'Clear',
                                          style: TextStyle(fontSize: 11),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: dp.surfaceMuted,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: dp.border),
                              ),
                              child: Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  for (final r in resourceCatalog.take(12)) () {
                                    final isChosen = selectedResources.any(
                                      (t) =>
                                          t.toLowerCase() ==
                                              r.code.toLowerCase() ||
                                          t.toLowerCase() ==
                                              r.name.toLowerCase(),
                                    );
                                    return FilterChip(
                                      label: Text('${r.code} · ${r.name}'),
                                      selected: isChosen,
                                      onSelected: isSubmitting
                                          ? null
                                          : (bool checked) {
                                              setModalState(() {
                                                selectedResources =
                                                    selectedResources
                                                        .where(
                                                          (t) =>
                                                              t.toLowerCase() !=
                                                                  r.code
                                                                      .toLowerCase() &&
                                                              t.toLowerCase() !=
                                                                  r.name
                                                                      .toLowerCase(),
                                                        )
                                                        .toList();
                                                if (checked) {
                                                  selectedResources.add(r.code);
                                                }
                                              });
                                            },
                                      selectedColor: dp.primarySoftBg,
                                      checkmarkColor: dp.primary,
                                      labelStyle: TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: isChosen
                                            ? FontWeight.w600
                                            : FontWeight.w400,
                                        color: isChosen
                                            ? dp.primary
                                            : dp.textPrimary,
                                      ),
                                      side: BorderSide(
                                        color: isChosen ? dp.primary : dp.border,
                                        width: isChosen ? 1.5 : 1.0,
                                      ),
                                      visualDensity: VisualDensity.compact,
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    );
                                  }(),
                                  for (final token in selectedResources.where(
                                    (t) => !resourceCatalog.take(12).any(
                                      (r) =>
                                          r.code.toLowerCase() ==
                                              t.toLowerCase() ||
                                          r.name.toLowerCase() ==
                                              t.toLowerCase(),
                                    ),
                                  ))
                                    InputChip(
                                      label: Text(
                                        formatLearningResourceLabel(
                                          token,
                                          resourceCatalog,
                                        ),
                                      ),
                                      selected: true,
                                      onDeleted: isSubmitting
                                          ? null
                                          : () => setModalState(() {
                                                selectedResources.remove(token);
                                              }),
                                      visualDensity: VisualDensity.compact,
                                      materialTapTargetSize:
                                          MaterialTapTargetSize.shrinkWrap,
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: reflectionCtrl,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Teaching Reflection / Notes',
                            prefixIcon: Icon(Icons.note_alt_outlined, size: 18),
                          ),
                        ),
                        const SizedBox(height: 10),
                        ExpansionTile(
                          tilePadding: EdgeInsets.zero,
                          title: Text(
                            'Optional Curriculum Overrides (Blank fields inherit from Scheme)',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: dp.primary,
                            ),
                          ),
                          children: [
                            const SizedBox(height: 6),
                            TextField(
                              controller: outcomeCtrl,
                              maxLines: 2,
                              decoration: const InputDecoration(
                                labelText:
                                    'Specific Learning Outcomes (optional)',
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: experiencesCtrl,
                              maxLines: 2,
                              decoration: const InputDecoration(
                                labelText: 'Learning Experiences (optional)',
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: assessmentActivityCtrl,
                              decoration: const InputDecoration(
                                labelText:
                                    'Assessment Activity / Evidence (optional)',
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
                            width: double.infinity,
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
                    onPressed: isSubmitting || liveConflict != null
                        ? null
                        : () async {
                            final cleanTitle = titleCtrl.text.trim();
                            if (cleanTitle.isEmpty) {
                              setModalState(() {
                                error =
                                    'Enter a lesson focus title before saving.';
                              });
                              return;
                            }
                            final delivered =
                                int.tryParse(deliveredCtrl.text.trim());
                            if (delivered == null || delivered < 0) {
                              setModalState(() {
                                error =
                                    'Delivered periods must be 0 or higher.';
                              });
                              return;
                            }
                            setModalState(() {
                              isSubmitting = true;
                              error = null;
                              serverConflict = null;
                            });
                            final sub = candidateSub ??
                                yearSubstrands
                                    .firstWhere((s) => s.id == substrandId);
                            final payload = LessonPlanEntity(
                              id: existing?.id ??
                                  'lp_${DateTime.now().millisecondsSinceEpoch}',
                              teacherId: teacherId,
                              classroomId: classroomId,
                              subjectId: sub.subjectId,
                              strandId: sub.strandId,
                              substrandId: sub.id,
                              title: cleanTitle,
                              scheduledDate: dateCtrl.text.trim().isEmpty
                                  ? '${ecs.activeAcademicYear}-11-26'
                                  : dateCtrl.text.trim(),
                              lessonsDelivered: delivered,
                              status: status,
                              reflectionNote: reflectionCtrl.text.trim(),
                              weekNumber: selectedWeek,
                              periodsAllocated: selectedPeriods,
                              specificLearningOutcomes: outcomeCtrl.text.trim(),
                              keyInquiryQuestions:
                                  existing?.keyInquiryQuestions ?? const [],
                              learningExperiences: experiencesCtrl.text.trim(),
                              learningResources: selectedResources,
                              assessmentMethods: selectedMethods,
                              assessmentActivity:
                                  assessmentActivityCtrl.text.trim(),
                              academicYear: existing?.effectiveAcademicYear ??
                                  ecs.activeAcademicYear,
                            ).inheritMissingFromSubstrand(sub);
                            final conflict = existing == null
                                ? await ref
                                    .read(schoolEcsProvider.notifier)
                                    .addLessonPlan(payload)
                                : await ref
                                    .read(schoolEcsProvider.notifier)
                                    .updateLessonPlan(payload);
                            if (conflict != null) {
                              if (dialogCtx.mounted) {
                                setModalState(() {
                                  isSubmitting = false;
                                  serverConflict = conflict;
                                });
                              }
                              return;
                            }
                            if (dialogCtx.mounted) {
                              Navigator.of(dialogCtx).pop();
                            }
                            if (mounted) {
                              showActionSnackBar(
                                context,
                                kind: ActionFeedbackKind.success,
                                message: existing == null
                                    ? 'Registered lesson plan "${payload.title}".'
                                    : 'Updated lesson plan "${payload.title}".',
                              );
                            }
                          },
                    child: Text(
                      isSubmitting
                          ? 'Saving...'
                          : (existing == null
                              ? 'Register Lesson'
                              : 'Save Changes'),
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
            label: const Text('Open Diary Dialog'),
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

    return ScholaPageContainer(
      children: [
        if (ecs.hasAnyLoadingScope) ...[
          const LinearProgressIndicator(minHeight: 3),
          const SizedBox(height: 10),
        ],
        ScholaSectionHeader(
          title: 'Lesson Plans (${ecs.activeAcademicYear})',
          subtitle: role == PortalRole.teacher
              ? 'Prepare curriculum lessons for ${ecs.activeAcademicYear} in your assigned learning areas, inherit scheme targets, and track syllabus delivery.'
              : 'Prepare curriculum lessons for ${ecs.activeAcademicYear}, inherit scheme targets, attach resources and assessment methods, and track taught syllabus progress.',
          actions: [
            OutlinedButton.icon(
              onPressed: () => _loadLessonPlansData(
                classroomId: effectiveClassFilter,
                forceRefresh: true,
              ),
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
                onPressed: () => _openLessonDialog(
                  role: role,
                  defaultTeacherId: defaultTeacherId,
                  scope: scope,
                ),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Register Lesson'),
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
                child: DropdownButtonFormField<String>(
                  key: ValueKey(('dd_36', effectiveClassFilter)),
                  initialValue: effectiveClassFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Classroom Filter'),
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
                      _loadLessonPlansData(classroomId: v);
                    }
                  },
                ),
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 240),
                child: DropdownButtonFormField<String>(
                  key: ValueKey(('dd_sub_flt', effectiveSubjectFilter)),
                  initialValue: effectiveSubjectFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Learning Area Filter'),
                  items: [
                    const DropdownMenuItem(
                      value: 'ALL',
                      child: Text('All Learning Areas', overflow: TextOverflow.ellipsis),
                    ),
                    ...visibleSubjects.map(
                      (s) => DropdownMenuItem(
                        value: s.id,
                        child: Text('${s.code} · ${s.name}', overflow: TextOverflow.ellipsis),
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
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (filtered.isEmpty)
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
                    onPressed: () => _openLessonDialog(
                      role: role,
                      defaultTeacherId: defaultTeacherId,
                      scope: scope,
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Register Lesson'),
                  ),
              ],
            ),
          )
        else
          ...filtered.map(
            (lp) => _buildLessonCard(p, ecs, lp, role, defaultTeacherId, scope),
          ),
      ],
    );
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
                      onPressed: () => _openLessonDialog(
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
