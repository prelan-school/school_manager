import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../core/ecs/csv_imports.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/uniqueness_engine.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/analytics_charts.dart';
import '../../../core/widgets/collision_confirm_dialogs.dart';
import '../../../core/widgets/csv_import_dialog.dart';
import '../../../core/widgets/data_entry_templates_dialog.dart';
import '../../../core/widgets/reusable_catalog_pickers.dart';
import '../../../core/widgets/unique_conflict_banner.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../../school_diary/presentation/diary_dialogs.dart';
import '../../timetable/domain/timetable_slot.dart';
import '../domain/lesson_plan.dart';

class LessonPlansPage extends ConsumerStatefulWidget {
  const LessonPlansPage({super.key});

  @override
  ConsumerState<LessonPlansPage> createState() => _LessonPlansPageState();
}

class _LessonPlansPageState extends ConsumerState<LessonPlansPage> {
  String _filterMode = 'all'; // 'all' | 'unassigned'
  String _classroomFilter = 'ALL';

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
      notifier.ensureTimetableLoaded(
        classroomId: cleanClass,
        forceRefresh: forceRefresh,
      ),
    ]);
  }

  Future<void> _openLessonImportDialog(String defaultTeacherId) async {
    final initialEcs = ref.read(schoolEcsProvider);
    final prefilled = buildLessonPlanEntryTemplateCsv(
      initialEcs,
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
      referenceState: initialEcs,
      referenceFocusTemplateId: 'lessons',
      supportsConflictResolution: true,
      onPreviewWithMode: (rawText, mode) {
        final ecs = ref.read(schoolEcsProvider);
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
        final ecs = ref.read(schoolEcsProvider);
        final plan = planLessonPlanImport(
          ecs,
          rawText,
          defaultTeacherId: defaultTeacherId,
          conflictMode: mode,
        );
        if (plan.plans.isEmpty) {
          return CsvImportOutcome(0, plan.errors);
        }
        try {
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
        } on DuplicateRecordException catch (dup) {
          return CsvImportOutcome(0, [dup.conflict.message, ...plan.errors]);
        }
      },
    );
  }

  Future<void> _openLessonDialog({
    required PortalRole role,
    required String defaultTeacherId,
    LessonPlanEntity? existing,
  }) async {
    final ecs = ref.read(schoolEcsProvider);
    final yearSubstrands = ecs.activeYearSubstrands;
    final yearStrands = ecs.activeYearStrands;
    final yearSlots = ecs.activeYearTimetableSlots;
    if (yearSubstrands.isEmpty || ecs.classrooms.isEmpty || ecs.teachers.isEmpty) {
      return;
    }

    var substrandId = existing?.substrandId ?? yearSubstrands.first.id;
    var classroomId = existing?.classroomId ?? ecs.classrooms.first.id;
    var teacherId = existing?.teacherId ?? defaultTeacherId;
    if (!ecs.teachers.any((t) => t.id == teacherId)) {
      teacherId = ecs.teachers.first.id;
    }
    var slotId = existing?.timetableSlotId ?? '';
    var status = existing?.status ?? LessonStatus.planned;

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
    var selectedResources = canonicalizeLearningResourceTokens(
      ecs.learningResources,
      existing?.learningResources ?? const [],
    ).canonical;
    var selectedMethods = canonicalizeAssessmentMethodTokens(
      ecs.assessmentMethods,
      existing?.assessmentMethods ?? const [],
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
              final availableSubstrands =
                  classSubstrands.isNotEmpty ? classSubstrands : yearSubstrands;
              if (!availableSubstrands.any((s) => s.id == substrandId) &&
                  availableSubstrands.isNotEmpty) {
                substrandId = availableSubstrands.first.id;
              }
              final activeSub = availableSubstrands
                  .where((s) => s.id == substrandId)
                  .firstOrNull;
              final classSlots = yearSlots
                  .where((s) => s.classroomId == classroomId)
                  .toList();
              if (slotId.isNotEmpty &&
                  !classSlots.any((s) => s.id == slotId) &&
                  !yearSlots.any((s) => s.id == slotId)) {
                slotId = '';
              }

              final candidateSub = availableSubstrands
                  .where((s) => s.id == substrandId)
                  .firstOrNull;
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

              return AlertDialog(
                title: Text(
                  existing == null
                      ? 'Register Lesson Plan'
                      : 'Edit Registered Lesson',
                ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: ValueKey(('dd_26', classroomId)),
                            initialValue: classroomId,
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: 'Classroom'),
                            items: ecs.classrooms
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
                                  slotId = '';
                                  final nextClass = liveEcs.classrooms
                                      .where((c) => c.id == v)
                                      .firstOrNull;
                                  final nextStrandIds = nextClass == null
                                      ? <String>{}
                                      : yearStrands
                                          .where(
                                            (st) => st.appliesToClassroom(
                                              nextClass,
                                              allClassrooms: liveEcs.classrooms,
                                            ),
                                          )
                                          .map((st) => st.id)
                                          .toSet();
                                  final nextSubs = yearSubstrands
                                      .where((sub) =>
                                          nextStrandIds.contains(sub.strandId))
                                      .toList();
                                  if (nextSubs.isNotEmpty) {
                                    substrandId = nextSubs.first.id;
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
                            ),
                            items: ecs.teachers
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
                      key: ValueKey(('dd_28', substrandId)),
                      initialValue: substrandId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: classSubstrands.isNotEmpty
                            ? 'Linked Substrand (Class Scheme)'
                            : 'Linked Substrand (All Classes)',
                      ),
                      items: availableSubstrands
                          .map(
                            (s) => DropdownMenuItem(
                              value: s.id,
                              child: Text(
                                '${s.code} — ${s.title}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setModalState(() {
                            substrandId = v;
                          });
                        }
                      },
                    ),
                    if (activeSub != null &&
                        (activeSub.learningOutcome.isNotEmpty ||
                            activeSub.hasRichCurriculumData)) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: dp.primarySoftBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: dp.primarySoftBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Inherited from Scheme (${activeSub.code})',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: dp.primary,
                              ),
                            ),
                            if (activeSub.learningOutcome.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              Text(
                                'Outcome: ${activeSub.learningOutcome}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: dp.textPrimary,
                                ),
                              ),
                            ],
                            if (activeSub.keyInquiryQuestions.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                'Inquiry: ${activeSub.keyInquiryQuestions.join(' · ')}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: dp.textSecondary,
                                ),
                              ),
                            ],
                            if (activeSub.learningResources.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                'Resources: ${resolveLearningResourceDisplays(activeSub.learningResources, resourceCatalog).join(', ')}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: dp.textSecondary,
                                ),
                              ),
                            ],
                            if (activeSub.assessmentMethods.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                'Assessment Methods: ${resolveAssessmentMethodDisplays(activeSub.assessmentMethods, methodCatalog).join(', ')}',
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
                    DropdownButtonFormField<String>(
                      key: ValueKey(('dd_29', slotId)),
                      initialValue: slotId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Timetable Slot (optional)',
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text(
                            'Keep Unassigned in Registry',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        ...classSlots.map((sl) {
                          final subj = ecs.subjects
                              .where((s) => s.id == sl.subjectId)
                              .firstOrNull;
                          return DropdownMenuItem(
                            value: sl.id,
                            child: Text(
                              '${sl.day} P${sl.period} · ${subj?.code ?? ''} (${sl.timeRange}, ${sl.room})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setModalState(() {
                            slotId = v;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: titleCtrl,
                      onChanged: (_) => setModalState(() {
                        serverConflict = null;
                        error = null;
                      }),
                      decoration: const InputDecoration(
                        labelText: 'Lesson Focus Title *',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: DropdownButtonFormField<LessonStatus>(
                            key: ValueKey(('dd_30', status)),
                            initialValue: status,
                            isExpanded: true,
                            decoration: const InputDecoration(labelText: 'Status'),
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
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 1,
                          child: TextField(
                            controller: deliveredCtrl,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Delivered'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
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
                                  'Inherit from Scheme (${activeSub?.weekLabel.isNotEmpty == true ? activeSub!.weekLabel : 'Flexible'})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              ...weekOptions.map(
                                (w) => DropdownMenuItem(
                                  value: w,
                                  child: Text(w, overflow: TextOverflow.ellipsis),
                                ),
                              ),
                            ],
                            onChanged: isSubmitting
                                ? null
                                : (v) {
                                    if (v != null) {
                                      setModalState(() => selectedWeek = v);
                                    }
                                  },
                          ),
                        ),
                        const SizedBox(width: 12),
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
                                      setModalState(() => selectedPeriods = v);
                                    }
                                  },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: dateCtrl,
                      onChanged: (_) => setModalState(() {
                        serverConflict = null;
                        error = null;
                      }),
                      decoration: const InputDecoration(
                        labelText: 'Scheduled Date (YYYY-MM-DD)',
                      ),
                    ),
                    const SizedBox(height: 12),
                    ReusableCatalogMultiSelect(
                      label: 'Learning Resources (Blank inherits from Scheme)',
                      hint: 'Inherit from Scheme or pick resources',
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
                          formatLearningResourceLabel(token, resourceCatalog),
                      onOpenPicker: () => showLearningResourceMultiSelectDialog(
                        ctx,
                        dialogRef,
                        initialSelected: selectedResources,
                        title: 'Select Lesson Learning Resources',
                      ),
                      onQuickRegister: () =>
                          showLearningResourceFormDialog(ctx, dialogRef),
                      onChanged: (next) =>
                          setModalState(() => selectedResources = next),
                    ),
                    const SizedBox(height: 12),
                    ReusableCatalogMultiSelect(
                      label: 'Assessment Methods (Blank inherits from Scheme)',
                      hint: 'Inherit from Scheme or pick assessment methods',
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
                          formatAssessmentMethodLabel(token, methodCatalog),
                      onOpenPicker: () => showAssessmentMethodMultiSelectDialog(
                        ctx,
                        dialogRef,
                        initialSelected: selectedMethods,
                        title: 'Select Lesson Assessment Methods',
                      ),
                      onQuickRegister: () =>
                          showAssessmentMethodFormDialog(ctx, dialogRef),
                      onChanged: (next) =>
                          setModalState(() => selectedMethods = next),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: reflectionCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Teaching Reflection / Notes',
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
                            labelText: 'Specific Learning Outcomes (optional)',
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
                            labelText: 'Assessment Activity / Evidence (optional)',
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
                onPressed: isSubmitting ? null : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: isSubmitting || liveConflict != null
                    ? null
                    : () async {
                        final cleanTitle = titleCtrl.text.trim();
                        if (cleanTitle.isEmpty) {
                          setModalState(() {
                            error = 'Enter a lesson focus title before saving.';
                          });
                          return;
                        }
                        final delivered = int.tryParse(deliveredCtrl.text.trim());
                        if (delivered == null || delivered < 0) {
                          setModalState(() {
                            error = 'Delivered periods must be 0 or higher.';
                          });
                          return;
                        }
                        setModalState(() {
                          isSubmitting = true;
                          error = null;
                          serverConflict = null;
                        });
                        final sub = yearSubstrands.firstWhere((s) => s.id == substrandId);
                        final payload = LessonPlanEntity(
                          id: existing?.id ?? 'lp_${DateTime.now().millisecondsSinceEpoch}',
                          teacherId: teacherId,
                          classroomId: classroomId,
                          subjectId: sub.subjectId,
                          strandId: sub.strandId,
                          substrandId: sub.id,
                          timetableSlotId: slotId.isEmpty ? null : slotId,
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
                          academicYear:
                              existing?.effectiveAcademicYear ?? ecs.activeAcademicYear,
                        ).inheritMissingFromSubstrand(sub);
                        final conflict = existing == null
                            ? await ref.read(schoolEcsProvider.notifier).addLessonPlan(payload)
                            : await ref.read(schoolEcsProvider.notifier).updateLessonPlan(payload);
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
                      : (existing == null ? 'Register Lesson' : 'Save Changes'),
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

  Future<void> _openAssignToTimetableDialog(LessonPlanEntity plan) async {
    final ecs = ref.read(schoolEcsProvider);
    final notifier = ref.read(schoolEcsProvider.notifier);
    final yearSlots = ecs.activeYearTimetableSlots;

    var mode = yearSlots.isEmpty ? 'create' : 'existing';
    var selectedSlotId = plan.timetableSlotId ?? '';
    if (selectedSlotId.isNotEmpty &&
        !yearSlots.any((s) => s.id == selectedSlotId)) {
      selectedSlotId = '';
    }

    var targetClassroomId = plan.classroomId;
    var mappedDays = notifier.scheduleDaysForClassroom(targetClassroomId);
    var dayCode = (mappedDays.isNotEmpty
            ? mappedDays.first.code
            : (ecs.scheduleDays.isNotEmpty ? ecs.scheduleDays.first.code : 'Mon'));
    var period = 1;
    var teacherId = plan.teacherId;
    final classRoomObj = ecs.classrooms
        .where((c) => c.id == targetClassroomId)
        .firstOrNull;
    final timeCtrl = TextEditingController(
      text: mappedDays.isNotEmpty ? mappedDays.first.defaultTimeRange : '08:00 - 08:45',
    );
    final roomCtrl = TextEditingController(text: classRoomObj?.roomCode ?? 'B2-04');
    String? error;
    var isSubmitting = false;

    final isAdmin =
        ref.read(currentUserProvider).value?.role == PortalRole.admin;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final dp = ctx.schola;
          final liveEcs = ref.read(schoolEcsProvider);
          final currentMapped = notifier.scheduleDaysForClassroom(targetClassroomId);
          final availableDays =
              currentMapped.isNotEmpty ? currentMapped : liveEcs.scheduleDays;
          final List<TimetableConflictDetail> liveConflicts;
          if (mode == 'existing') {
            final targetSlot = selectedSlotId.isEmpty
                ? null
                : yearSlots.where((s) => s.id == selectedSlotId).firstOrNull;
            if (targetSlot == null) {
              liveConflicts = const [];
            } else {
              liveConflicts = TimetableConflictValidator.detectConflicts(
                existingSlots: liveEcs.timetableSlotsForYear(
                  targetSlot.effectiveAcademicYear,
                ),
                candidate: targetSlot.copyWith(
                  subjectId: plan.subjectId,
                  teacherId: plan.teacherId,
                ),
                ignoreSlotId: targetSlot.id,
                classrooms: liveEcs.classrooms,
                teachers: liveEcs.teachers,
                subjects: liveEcs.subjects,
              );
            }
          } else {
            final probeDay = availableDays.any((d) => d.code == dayCode)
                ? dayCode
                : (availableDays.isNotEmpty ? availableDays.first.code : 'Mon');
            liveConflicts = TimetableConflictValidator.detectConflicts(
              existingSlots: liveEcs.timetableSlotsForYear(
                plan.effectiveAcademicYear,
              ),
              candidate: TimetableSlotEntity(
                id: 'probe_assign_slot',
                classroomId: targetClassroomId,
                subjectId: plan.subjectId,
                teacherId: teacherId,
                day: probeDay,
                period: period,
                timeRange: timeCtrl.text.trim(),
                room: roomCtrl.text.trim(),
                lessonPlanId: plan.id,
                academicYear: plan.effectiveAcademicYear,
              ),
              classrooms: liveEcs.classrooms,
              teachers: liveEcs.teachers,
              subjects: liveEcs.subjects,
            );
          }

          return AlertDialog(
            title: Text('Assign "${plan.title}" to Timetable'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 500),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ScholaSegmentedSwitch<String>(
                      selected: mode,
                      onChanged: (v) => setModalState(() {
                        mode = v;
                        error = null;
                      }),
                      options: const [
                        ScholaSegmentOption(
                          value: 'existing',
                          label: 'Bind to Existing Slot',
                        ),
                        ScholaSegmentOption(
                          value: 'create',
                          label: 'Create New Slot & Assign',
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    if (mode == 'existing') ...[
                      DropdownButtonFormField<String>(
                        key: ValueKey(('dd_31', selectedSlotId)),
                        initialValue: selectedSlotId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Select Timetable Slot',
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: '',
                            child: Text(
                              'Unassign (Remove from Timetable)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          ...yearSlots.map((sl) {
                            final cls = ecs.classrooms
                                .where((c) => c.id == sl.classroomId)
                                .firstOrNull;
                            final subj = ecs.subjects
                                .where((s) => s.id == sl.subjectId)
                                .firstOrNull;
                            final tch = ecs.teachers
                                .where((t) => t.id == sl.teacherId)
                                .firstOrNull;
                            return DropdownMenuItem(
                              value: sl.id,
                              child: Text(
                                '${cls?.name ?? sl.classroomId} · ${sl.day} P${sl.period} (${sl.timeRange}) · ${subj?.code ?? ''} · ${tch?.name ?? ''}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setModalState(() {
                              selectedSlotId = v;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Binding updates both the Lesson Plan and Timetable Slot automatically.',
                        style: TextStyle(fontSize: 12, color: dp.textMuted),
                      ),
                    ] else ...[
                      DropdownButtonFormField<String>(
                        key: ValueKey(('dd_32', targetClassroomId)),
                        initialValue: targetClassroomId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Classroom'),
                        items: ecs.classrooms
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
                              targetClassroomId = v;
                              final nextDays = notifier.scheduleDaysForClassroom(v);
                              if (nextDays.isNotEmpty &&
                                  !nextDays.any((d) => d.code == dayCode)) {
                                dayCode = nextDays.first.code;
                                timeCtrl.text = nextDays.first.defaultTimeRange;
                              }
                              final clsObj = ecs.classrooms
                                  .where((c) => c.id == v)
                                  .firstOrNull;
                              if (clsObj != null) {
                                roomCtrl.text = clsObj.roomCode;
                              }
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: DropdownButtonFormField<String>(
                              key: ValueKey(('dd_33', availableDays.any((d) => d.code == dayCode)
                                  ? dayCode
                                  : (availableDays.isNotEmpty
                                      ? availableDays.first.code
                                      : 'Mon'))),
                              initialValue: availableDays.any((d) => d.code == dayCode)
                                  ? dayCode
                                  : (availableDays.isNotEmpty
                                      ? availableDays.first.code
                                      : 'Mon'),
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'Mapped Day'),
                              items: availableDays
                                  .map(
                                    (d) => DropdownMenuItem(
                                      value: d.code,
                                      child: Text(
                                        '${d.code} — ${d.label}',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  setModalState(() {
                                    dayCode = v;
                                    final matched = availableDays
                                        .where((d) => d.code == v)
                                        .firstOrNull;
                                    if (matched != null) {
                                      timeCtrl.text = matched.defaultTimeRange;
                                    }
                                  });
                                }
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<int>(
                              key: ValueKey(('dd_34', period)),
                              initialValue: period,
                              isExpanded: true,
                              decoration: const InputDecoration(labelText: 'Period'),
                              items: [1, 2, 3, 4, 5, 6, 7, 8]
                                  .map(
                                    (p) => DropdownMenuItem(
                                      value: p,
                                      child: Text('Period $p'),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) {
                                if (v != null) {
                                  setModalState(() {
                                    period = v;
                                  });
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        key: ValueKey(('dd_35', teacherId)),
                        initialValue: teacherId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Assigned Teacher'),
                        items: ecs.teachers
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
                        onChanged: (v) {
                          if (v != null) {
                            setModalState(() {
                              teacherId = v;
                            });
                          }
                        },
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            flex: 2,
                            child: TextField(
                              controller: timeCtrl,
                              onChanged: (_) => setModalState(() => error = null),
                              decoration: const InputDecoration(
                                labelText: 'Time Range (HH:MM - HH:MM) *',
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 1,
                            child: TextField(
                              controller: roomCtrl,
                              onChanged: (_) => setModalState(() => error = null),
                              decoration: const InputDecoration(labelText: 'Room *'),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (liveConflicts.isNotEmpty) ...[
                      const SizedBox(height: 10),
                      TimetableCollisionBanner(
                        conflicts: liveConflicts,
                        allowOverride: isAdmin,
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
                onPressed: isSubmitting ? null : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: (isSubmitting || (!isAdmin && liveConflicts.isNotEmpty))
                    ? null
                    : () async {
                        if (mode == 'existing') {
                          var resolveConflicts = false;
                          if (liveConflicts.isNotEmpty && isAdmin) {
                            final confirmed =
                                await showTimetableCollisionConfirmDialog(
                              context: dialogCtx,
                              conflicts: liveConflicts,
                              actionSummary:
                                  'Bind "${plan.title}" to selected slot',
                            );
                            if (!confirmed || !dialogCtx.mounted) {
                              return;
                            }
                            resolveConflicts = true;
                          }
                          setModalState(() {
                            isSubmitting = true;
                            error = null;
                          });
                          final err = await notifier.assignLessonToTimetableSlot(
                            lessonPlanId: plan.id,
                            timetableSlotId:
                                selectedSlotId.isEmpty ? null : selectedSlotId,
                            syncSlotSubjectAndTeacher: true,
                            resolveConflicts: resolveConflicts,
                          );
                          if (err != null) {
                            if (dialogCtx.mounted) {
                              setModalState(() {
                                isSubmitting = false;
                                error = err;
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
                              message: selectedSlotId.isEmpty
                                  ? 'Unassigned "${plan.title}" from the timetable.'
                                  : 'Assigned "${plan.title}" to the selected timetable slot.',
                            );
                          }
                          return;
                        }

                        final timeRange = timeCtrl.text.trim();
                        final room = roomCtrl.text.trim();
                        if (timeRange.isEmpty || room.isEmpty) {
                          setModalState(() {
                            error = 'Enter both a time range and room code.';
                          });
                          return;
                        }

                        final resolvedDay = availableDays.any((d) => d.code == dayCode)
                            ? dayCode
                            : (availableDays.isNotEmpty
                                ? availableDays.first.code
                                : 'Mon');
                        final newSlot = TimetableSlotEntity(
                          id: 'tt_${DateTime.now().millisecondsSinceEpoch}',
                          classroomId: targetClassroomId,
                          subjectId: plan.subjectId,
                          teacherId: teacherId,
                          day: resolvedDay,
                          period: period,
                          timeRange: timeRange,
                          room: room,
                          lessonPlanId: plan.id,
                          academicYear: plan.effectiveAcademicYear,
                        );
                        final currentEcs = ref.read(schoolEcsProvider);
                        final conflicts = TimetableConflictValidator.detectConflicts(
                          existingSlots: currentEcs.timetableSlotsForYear(
                            plan.effectiveAcademicYear,
                          ),
                          candidate: newSlot,
                          classrooms: currentEcs.classrooms,
                          teachers: currentEcs.teachers,
                          subjects: currentEcs.subjects,
                        );
                        var resolveConflicts = false;
                        if (conflicts.isNotEmpty) {
                          if (!isAdmin) {
                            setModalState(() {
                              error = conflicts.map((c) => c.message).join('\n');
                            });
                            return;
                          }
                          final confirmed =
                              await showTimetableCollisionConfirmDialog(
                            context: dialogCtx,
                            conflicts: conflicts,
                            actionSummary:
                                'Create $resolvedDay Period $period slot and bind "${plan.title}"',
                          );
                          if (!confirmed || !dialogCtx.mounted) {
                            return;
                          }
                          resolveConflicts = true;
                        }

                        setModalState(() {
                          isSubmitting = true;
                          error = null;
                        });
                        final err = await notifier.upsertTimetableSlot(
                          newSlot,
                          syncLessonBinding: true,
                          resolveConflicts: resolveConflicts,
                        );
                        if (err != null) {
                          if (dialogCtx.mounted) {
                            setModalState(() {
                              isSubmitting = false;
                              error = err;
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
                            message:
                                'Created $resolvedDay Period $period slot and assigned "${plan.title}".',
                          );
                        }
                      },
                child: Text(
                  isSubmitting
                      ? 'Saving...'
                      : (liveConflicts.isNotEmpty
                          ? (isAdmin ? 'Confirm Reassign...' : 'Collision Blocked')
                          : (mode == 'existing'
                              ? 'Save Assignment'
                              : 'Create Slot & Assign')),
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _confirmDeleteLesson(LessonPlanEntity plan) async {
    final p = context.schola;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Delete Registered Lesson?'),
        content: Text(
          'Remove "${plan.title}" from the Lessons Registry? Any linked Timetable slot will remain open.',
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
    final isAdmin = role == PortalRole.admin;
    final canEdit = isAdmin || role == PortalRole.teacher;
    final defaultTeacherId =
        user?.teacherId ?? ecs.teachers.firstOrNull?.id ?? 'tch_default';

    final yearPlans = ecs.activeYearLessonPlans;
    final filtered = yearPlans.where((lp) {
      if (_classroomFilter != 'ALL' && lp.classroomId != _classroomFilter) {
        return false;
      }
      if (_filterMode == 'unassigned' &&
          (lp.timetableSlotId?.trim().isNotEmpty ?? false)) {
        return false;
      }
      return true;
    }).toList();

    final assignedCount = yearPlans
        .where((lp) => lp.timetableSlotId?.trim().isNotEmpty ?? false)
        .length;
    final unassignedCount = yearPlans.length - assignedCount;
    final taughtCount =
        yearPlans.where((lp) => lp.status == LessonStatus.taught).length;

    return ScholaPageContainer(
      children: [
        if (ecs.hasAnyLoadingScope) ...[
          const LinearProgressIndicator(minHeight: 3),
          const SizedBox(height: 10),
        ],
        ScholaSectionHeader(
          title: 'Lesson Plans & Schedule Links (${ecs.activeAcademicYear})',
          subtitle:
              'Prepare curriculum lessons for ${ecs.activeAcademicYear}, inherit scheme targets, assign timetable periods, and track taught syllabus progress.',
          actions: [
            OutlinedButton.icon(
              onPressed: () => _loadLessonPlansData(
                classroomId: _classroomFilter,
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
                  initialClassroomId: _classroomFilter,
                ),
                icon: const Icon(Icons.download_outlined, size: 16),
                label: const Text('Templates'),
              ),
              OutlinedButton.icon(
                onPressed: () => _openLessonImportDialog(defaultTeacherId),
                icon: const Icon(Icons.upload_file_outlined, size: 16),
                label: const Text('Import Excel / CSV'),
              ),
              FilledButton.icon(
                onPressed: () => _openLessonDialog(
                  role: role,
                  defaultTeacherId: defaultTeacherId,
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
                    label: 'Assigned to Timetable',
                    value: '$assignedCount',
                    icon: Icons.event_available_outlined,
                    accentColor: p.primary,
                    softBgColor: p.primarySoftBg,
                  ),
                ),
                SizedBox(
                  width: tileWidth,
                  child: ScholaKpiCard(
                    label: 'Unassigned Ready',
                    value: '$unassignedCount',
                    icon: Icons.schedule_outlined,
                    accentColor: p.warning,
                    softBgColor: p.warningSoftBg,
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
                    label: 'All Registered (${yearPlans.length})',
                  ),
                  ScholaSegmentOption(
                    value: 'unassigned',
                    label: 'Unassigned Only ($unassignedCount)',
                  ),
                ],
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 220),
                child: DropdownButtonFormField<String>(
                  key: ValueKey(('dd_36', _classroomFilter)),
                  initialValue: _classroomFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Classroom Filter'),
                  items: [
                    const DropdownMenuItem(
                      value: 'ALL',
                      child: Text('All Classrooms', overflow: TextOverflow.ellipsis),
                    ),
                    ...ecs.classrooms.map(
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
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (filtered.isEmpty)
          ScholaEmptyState(
            icon: Icons.menu_book_outlined,
            title: 'No matching lesson plans',
            message:
                'No registered lessons match the current status filter and classroom selection.',
            action: Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                if (_filterMode != 'all' || _classroomFilter != 'ALL')
                  OutlinedButton(
                    onPressed: () => setState(() {
                      _filterMode = 'all';
                      _classroomFilter = 'ALL';
                    }),
                    child: const Text('Clear Filters'),
                  ),
                if (canEdit)
                  FilledButton.icon(
                    onPressed: () => _openLessonDialog(
                      role: role,
                      defaultTeacherId: defaultTeacherId,
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Register Lesson'),
                  ),
              ],
            ),
          )
        else
          ...filtered.map((lp) => _buildLessonCard(p, ecs, lp, role, defaultTeacherId)),
      ],
    );
  }

  Widget _buildLessonCard(
    ScholaPalette p,
    SchoolEcsState ecs,
    LessonPlanEntity lp,
    PortalRole role,
    String defaultTeacherId,
  ) {
    final subj = ecs.subjects.where((s) => s.id == lp.subjectId).firstOrNull;
    final sub = ecs.activeYearSubstrands
        .where((s) => s.id == lp.substrandId)
        .firstOrNull;
    final teacher = ecs.teachers.where((t) => t.id == lp.teacherId).firstOrNull;
    final classroom = ecs.classrooms.where((c) => c.id == lp.classroomId).firstOrNull;
    final slot = (lp.timetableSlotId?.trim().isNotEmpty ?? false)
        ? ecs.activeYearTimetableSlots
              .where((s) => s.id == lp.timetableSlotId)
              .firstOrNull
        : null;
    final isAdmin = role == PortalRole.admin;
    final canEdit = isAdmin || role == PortalRole.teacher;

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
          const SizedBox(height: 10),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: slot != null ? p.primarySoftBg : p.warningSoftBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(
                color: slot != null ? p.primarySoftBorder : p.warningBorder,
              ),
            ),
            child: Text(
              slot != null
                  ? 'Assigned Timetable Slot: ${slot.day} Period ${slot.period} · ${slot.timeRange} · Room ${slot.room}'
                  : 'Unassigned in Registry — ready for Admin timetable slot placement',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: slot != null ? p.primary : p.warning,
              ),
            ),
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
                  if (isAdmin)
                    OutlinedButton.icon(
                      onPressed: () => _openAssignToTimetableDialog(lp),
                      icon: const Icon(Icons.calendar_month_outlined, size: 15),
                      label: Text(slot != null ? 'Reassign Slot' : 'Assign to Timetable'),
                    ),
                  if (canEdit)
                    IconButton(
                      tooltip: 'Edit Lesson',
                      onPressed: () => _openLessonDialog(
                        role: role,
                        defaultTeacherId: defaultTeacherId,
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
