import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/ecs/ecs_providers.dart';
import '../../../../core/ecs/school_entity.dart';
import '../../../../core/ecs/teacher_scope.dart';
import '../../../../core/ecs/uniqueness_engine.dart';
import '../../../../core/widgets/action_feedback.dart';
import '../../../../core/widgets/ai_draft_dialogs.dart';
import '../../../../core/widgets/lottie_loading_widgets.dart';
import '../../../../core/widgets/reusable_catalog_pickers.dart';
import '../../../../core/widgets/unique_conflict_banner.dart';
import '../../domain/lesson_plan.dart';

Future<void> showLessonPlanFormDialog({
  required BuildContext context,
  required WidgetRef ref,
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
  var keyInquiryQuestions = List<String>.from(
    existing?.keyInquiryQuestions ?? const [],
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
                          ? 'Add Lesson Plan'
                          : 'Edit Registered Lesson',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton.icon(
                    onPressed: isSubmitting || candidateSub == null
                        ? null
                        : () async {
                            final subjName = liveEcs.subjects
                                    .where(
                                      (s) => s.id == candidateSub.subjectId,
                                    )
                                    .firstOrNull
                                    ?.name ??
                                candidateSub.subjectId;
                            final strandTitle = liveEcs.strands
                                    .where(
                                      (st) => st.id == candidateSub.strandId,
                                    )
                                    .firstOrNull
                                    ?.title ??
                                '';
                            final clsName = activeClass?.name ?? classroomId;
                            final gradeLevel = activeClass?.gradeLevel ?? '';
                            final draft = await showAiLessonPlanDraftDialog(
                              context: ctx,
                              classroomName: clsName,
                              gradeLevel: gradeLevel,
                              subjectName: subjName,
                              strandTitle: strandTitle,
                              substrand: candidateSub,
                              periodsAllocated: selectedPeriods,
                            );
                            if (draft == null) return;
                            setModalState(() {
                              titleCtrl.text = draft.title;
                              outcomeCtrl.text =
                                  draft.specificLearningOutcomes;
                              experiencesCtrl.text = draft.learningExperiences;
                              assessmentActivityCtrl.text =
                                  draft.assessmentActivity;
                              if (reflectionCtrl.text.trim().isEmpty) {
                                reflectionCtrl.text = draft.reflectionPrompt;
                              }
                              keyInquiryQuestions =
                                  List<String>.from(draft.keyInquiryQuestions);
                              error = null;
                              serverConflict = null;
                            });
                          },
                    icon: const Icon(Icons.auto_awesome_outlined, size: 16),
                    label: const Text('Draft with AI'),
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
                            child: ScholaLottieDropdownField(
                              isLoading: liveEcs.hasAnyLoadingScope &&
                                  dialogClassrooms.isEmpty,
                              loadingMessage: 'Loading classrooms...',
                              labelText: 'Classroom',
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
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ScholaLottieDropdownField(
                              isLoading: liveEcs.hasAnyLoadingScope &&
                                  dialogTeachers.isEmpty,
                              loadingMessage: 'Loading teachers...',
                              labelText: 'Assigned Teacher',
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
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      ScholaLottieDropdownField(
                        isLoading: liveEcs.hasAnyLoadingScope &&
                            dialogSubjects.isEmpty,
                        loadingMessage: 'Loading subjects...',
                        labelText: 'Learning Area / Subject Filter',
                        child: DropdownButtonFormField<String>(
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
                      ),
                      const SizedBox(height: 12),
                      ScholaLottieDropdownField(
                        isLoading: liveEcs.isScopeLoading('schemes:ALL'),
                        needsFetch: liveEcs.isLiveSynced &&
                            !liveEcs.isScopeLoaded('schemes:ALL') &&
                            availableSubstrands.isEmpty,
                        onBeforeOpenFetch: () => dialogRef
                            .read(schoolEcsProvider.notifier)
                            .ensureSchemesLoaded(
                              gradeLevel: activeClass?.gradeLevel,
                              subjectId: selectedSubjectId == 'ALL'
                                  ? null
                                  : selectedSubjectId,
                            ),
                        loadingMessage: 'Loading substrands...',
                        labelText: selectedSubjectId != 'ALL'
                            ? 'Linked Substrand (${dialogSubjects.where((s) => s.id == selectedSubjectId).firstOrNull?.code ?? 'Selected Subject'})'
                            : (classSubstrands.isNotEmpty
                                ? 'Linked Substrand (Class Scheme)'
                                : 'Linked Substrand (All Schemes)'),
                        child: DropdownButtonFormField<String>(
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
                            keyInquiryQuestions: keyInquiryQuestions,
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
                          if (context.mounted) {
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
                            ? 'Add Lesson'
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
