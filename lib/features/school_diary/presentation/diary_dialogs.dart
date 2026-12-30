import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schola_ecs/features/schemes/domain/scheme_nodes.dart';
import '../../../app/app_theme.dart';
import '../../../core/ecs/dynamic_field_factory.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/teacher_scope.dart';
import '../../../core/ecs/uniqueness_engine.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/ai_draft_dialogs.dart';
import '../../../core/widgets/lottie_loading_widgets.dart';
import '../../../core/widgets/reusable_catalog_pickers.dart';
import '../../../core/widgets/unique_conflict_banner.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../domain/cbe_curriculum_reference.dart';
import '../domain/diary_entry.dart';

Future<void> showDiaryEntryDialog({
  required BuildContext context,
  required WidgetRef ref,
  required PortalRole role,
  required String teacherId,
  String? initialLearnerId,
}) async {
  final state = ref.read(schoolEcsProvider);
  final scope = TeacherScope.resolve(
    state,
    role: role,
    user: ref.read(currentUserProvider).value,
  );
  if (scope.isTeacher &&
      (!scope.hasTeacherProfile || teacherId.trim().isEmpty)) {
    if (context.mounted) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.warning,
        message: 'No teacher profile linked to publish a diary entry.',
      );
    }
    return;
  }
  final preselectedLearner = initialLearnerId != null
      ? state.findAnyLearnerById(initialLearnerId)
      : null;
  final scopedActiveLearners = scope.visibleLearners(state.activeLearners);
  final allowedPreselected =
      (preselectedLearner != null && scope.canViewLearner(preselectedLearner))
      ? preselectedLearner
      : null;
  final selectableLearners = [
    ...scopedActiveLearners,
    if (allowedPreselected != null &&
        !scopedActiveLearners.any((l) => l.id == allowedPreselected.id))
      allowedPreselected,
  ];
  if (selectableLearners.isEmpty) {
    if (context.mounted) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.warning,
        message: scope.isTeacher
            ? 'No homeroom learners assigned to your teacher profile.'
            : 'No learners available for a diary entry.',
      );
    }
    return;
  }
  final selectableSubjects = scope.visibleSubjects(state);
  final scopedTemplates = CbeCurriculumReference.preexistingDiaryTemplates
      .where((tpl) => !scope.isTeacher || scope.canViewSubject(tpl.subjectId))
      .toList();
  var selectedLearnerId =
      (initialLearnerId != null &&
          selectableLearners.any((l) => l.id == initialLearnerId))
      ? initialLearnerId
      : selectableLearners.first.id;
  String? selectedTemplateId;
  String? selectedSubjectId = selectableSubjects.isNotEmpty
      ? selectableSubjects.first.id
      : null;
  String? selectedStrandId;
  String? selectedSubstrandId;
  var selectedCompetency = defaultCurriculumTagCode(
    state.curriculumTags,
    CurriculumTagKind.competency,
  );
  var selectedValue = defaultCurriculumTagCode(
    state.curriculumTags,
    CurriculumTagKind.coreValue,
    preferCode: 'CV-RSP',
  );
  var selectedPci = defaultCurriculumTagCode(
    state.curriculumTags,
    CurriculumTagKind.pci,
  );

  final yearStrands = state.strands
      .where(scope.canViewSchemeStrand)
      .toList();
  final yearSubstrands = state.substrands
      .where(scope.canViewSchemeSubstrand)
      .toList();

  final initialLearner = selectableLearners
      .where((l) => l.id == selectedLearnerId)
      .firstOrNull;
  final initialLearnerCls = initialLearner == null
      ? null
      : state.classrooms
            .where((c) => c.id == initialLearner.classroomId)
            .firstOrNull;
  final initialGradeStrands = yearStrands
      .where(
        (s) =>
            (selectedSubjectId == null || s.subjectId == selectedSubjectId) &&
            (initialLearnerCls == null ||
                s.appliesToClassroom(
                  initialLearnerCls,
                  allClassrooms: state.classrooms,
                )),
      )
      .toList();
  final initialStrand =
      (initialGradeStrands.isNotEmpty
              ? initialGradeStrands
              : yearStrands
                    .where(
                      (s) =>
                          selectedSubjectId == null ||
                          s.subjectId == selectedSubjectId,
                    )
                    .toList())
          .firstOrNull;
  selectedStrandId = initialStrand?.id;
  selectedSubstrandId = yearSubstrands
      .where(
        (sub) => selectedStrandId != null && sub.strandId == selectedStrandId,
      )
      .firstOrNull
      ?.id;

  final nowIso = DateTime.now().toIso8601String().substring(0, 10);
  final defaultDate = state.activeAcademicYear == nowIso.substring(0, 4)
      ? nowIso
      : '${state.activeAcademicYear}-11-25';
  final dateCtrl = TextEditingController(text: defaultDate);
  final hwCtrl = TextEditingController();
  final cslCtrl = TextEditingController();
  final noteCtrl = TextEditingController();
  final customValues = <String, dynamic>{};
  String? error;
  var isSubmitting = false;

  final diaryFields = state.dynamicFields
      .where((f) => !f.archived && f.targetEntityType == EntityType.diaryEntry)
      .toList();

  await showDialog<void>(
    context: context,
    builder: (dialogCtx) {
      return Consumer(
        builder: (consumerCtx, dialogRef, _) {
          final liveState = dialogRef.watch(schoolEcsProvider);
          final liveYearStrands = liveState.strands
              .where(scope.canViewSchemeStrand)
              .toList();
          final liveYearSubstrands = liveState.substrands
              .where(scope.canViewSchemeSubstrand)
              .toList();
          final isSchemesLoading = liveState.isScopeLoading('schemes:ALL');
          final needsSchemesFetch = liveState.isLiveSynced &&
              !liveState.isScopeLoaded('schemes:ALL');
          return StatefulBuilder(
            builder: (ctx, setState) {
              final currentLearner = selectableLearners
                  .where((l) => l.id == selectedLearnerId)
                  .firstOrNull;
              final currentCls = currentLearner == null
                  ? null
                  : liveState.classrooms
                        .where((c) => c.id == currentLearner.classroomId)
                        .firstOrNull;
              List<SchemeStrandEntity> resolveStrandsFor(
                String? subjectId,
                ClassroomEntity? cls,
              ) {
                final bySubject = liveYearStrands
                    .where((s) => subjectId == null || s.subjectId == subjectId)
                    .toList();
                if (cls == null) return bySubject;
                final scoped = bySubject
                    .where(
                      (s) => s.appliesToClassroom(
                        cls,
                        allClassrooms: liveState.classrooms,
                      ),
                    )
                    .toList();
                return scoped.isNotEmpty ? scoped : bySubject;
              }

              final matchingStrands = resolveStrandsFor(
                selectedSubjectId,
                currentCls,
              );
              final matchingSubstrands = liveYearSubstrands
                  .where(
                    (sub) =>
                        selectedStrandId != null &&
                        sub.strandId == selectedStrandId,
                  )
                  .toList();

          return AlertDialog(
            title: Row(
              children: [
                const Expanded(child: Text('Add Daily Diary Note')),
                TextButton.icon(
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          final subjName = selectableSubjects
                                  .where((s) => s.id == selectedSubjectId)
                                  .firstOrNull
                                  ?.name ??
                              'General';
                          final strandTitle = matchingStrands
                              .where((s) => s.id == selectedStrandId)
                              .firstOrNull
                              ?.title;
                          final substrandTitle = matchingSubstrands
                              .where((s) => s.id == selectedSubstrandId)
                              .firstOrNull
                              ?.title;
                          final draft = await showAiDiaryDraftDialog(
                            context: ctx,
                            classroomLabel: currentCls?.name ?? 'Class',
                            subjectName: subjName,
                            strandTitle: strandTitle,
                            substrandTitle: substrandTitle,
                            isClassBroadcast: false,
                          );
                          if (draft == null) return;
                          setState(() {
                            hwCtrl.text = draft.homeworkSummary;
                            if (draft.cslActivity.isNotEmpty) {
                              cslCtrl.text = draft.cslActivity;
                            }
                            noteCtrl.text = draft.teacherNote;
                            error = null;
                          });
                        },
                  icon: const Icon(Icons.auto_awesome_outlined, size: 15),
                  label: const Text('Draft with AI'),
                ),
              ],
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String?>(
                      key: ValueKey(('dd_tpl_single', selectedTemplateId)),
                      initialValue: selectedTemplateId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Use a Ready Template (Optional)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Write Your Own Note'),
                        ),
                        ...scopedTemplates.map(
                          (tpl) => DropdownMenuItem<String?>(
                            value: tpl.id,
                            child: Text(
                              '${tpl.learningAreaLabel} · ${tpl.title}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (tplId) {
                        setState(() {
                          selectedTemplateId = tplId;
                          if (tplId == null) {
                            return;
                          }
                          final tpl = scopedTemplates
                              .where((t) => t.id == tplId)
                              .firstOrNull;
                          if (tpl == null) {
                            return;
                          }
                          if (selectableSubjects.any(
                            (s) => s.id == tpl.subjectId,
                          )) {
                            selectedSubjectId = tpl.subjectId;
                            final str = resolveStrandsFor(
                              selectedSubjectId,
                              currentCls,
                            ).firstOrNull;
                            selectedStrandId = str?.id;
                            selectedSubstrandId = selectedStrandId == null
                                ? null
                                : yearSubstrands
                                      .where(
                                        (sb) => sb.strandId == selectedStrandId,
                                      )
                                      .firstOrNull
                                      ?.id;
                          }
                          selectedCompetency = curriculumTagCodeFor(
                            state.curriculumTags,
                            CurriculumTagKind.competency,
                            tpl.coreCompetency,
                          );
                          selectedValue = curriculumTagCodeFor(
                            state.curriculumTags,
                            CurriculumTagKind.coreValue,
                            tpl.coreValue,
                          );
                          selectedPci = curriculumTagCodeFor(
                            state.curriculumTags,
                            CurriculumTagKind.pci,
                            tpl.pciFocus,
                          );
                          hwCtrl.text = tpl.homeworkSummary;
                          cslCtrl.text = tpl.cslActivity;
                          noteCtrl.text = tpl.teacherNote;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    ScholaLottieDropdownField(
                      isLoading: liveState.isScopeLoading('learners:ALL'),
                      loadingMessage: 'Loading learners...',
                      labelText: 'Learner',
                      isDense: true,
                      child: DropdownButtonFormField<String>(
                        key: ValueKey(('dd_49', selectedLearnerId)),
                        initialValue: selectedLearnerId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Learner',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: selectableLearners
                            .map(
                              (l) => DropdownMenuItem(
                                value: l.id,
                                child: Text(
                                  '${l.name} (${l.admissionNo})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setState(() {
                              selectedLearnerId = v;
                              final nextLearner = selectableLearners
                                  .where((l) => l.id == v)
                                  .firstOrNull;
                              final nextCls = nextLearner == null
                                  ? null
                                  : liveState.classrooms
                                        .where(
                                          (c) => c.id == nextLearner.classroomId,
                                        )
                                        .firstOrNull;
                              final nextStrands = resolveStrandsFor(
                                selectedSubjectId,
                                nextCls,
                              );
                              if (!nextStrands.any(
                                (s) => s.id == selectedStrandId,
                              )) {
                                selectedStrandId = nextStrands.firstOrNull?.id;
                                selectedSubstrandId = selectedStrandId == null
                                    ? null
                                    : liveYearSubstrands
                                          .where(
                                            (sb) =>
                                                sb.strandId == selectedStrandId,
                                          )
                                          .firstOrNull
                                          ?.id;
                              }
                            });
                          }
                        },
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: dateCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Date (YYYY-MM-DD)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ScholaLottieDropdownField(
                            isLoading: liveState.hasAnyLoadingScope &&
                                selectableSubjects.isEmpty,
                            loadingMessage: 'Loading subjects...',
                            labelText: 'Learning Area',
                            isDense: true,
                            child: DropdownButtonFormField<String?>(
                              key: ValueKey((
                                'dd_subj_single',
                                selectedSubjectId,
                              )),
                              initialValue: selectedSubjectId,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Learning Area',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: [
                                const DropdownMenuItem<String?>(
                                  value: null,
                                  child: Text('General'),
                                ),
                                ...selectableSubjects.map(
                                  (s) => DropdownMenuItem<String?>(
                                    value: s.id,
                                    child: Text(
                                      s.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ],
                              onChanged: (v) {
                                setState(() {
                                  selectedSubjectId = v;
                                  final firstStr = resolveStrandsFor(
                                    v,
                                    currentCls,
                                  ).firstOrNull;
                                  selectedStrandId = firstStr?.id;
                                  selectedSubstrandId = selectedStrandId == null
                                      ? null
                                      : liveYearSubstrands
                                            .where(
                                              (sb) =>
                                                  sb.strandId == selectedStrandId,
                                            )
                                            .firstOrNull
                                            ?.id;
                                });
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (matchingStrands.isNotEmpty ||
                        isSchemesLoading ||
                        needsSchemesFetch) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: ScholaLottieDropdownField(
                              isLoading: isSchemesLoading,
                              needsFetch:
                                  needsSchemesFetch && matchingStrands.isEmpty,
                              onBeforeOpenFetch: () => dialogRef
                                  .read(schoolEcsProvider.notifier)
                                  .ensureSchemesLoaded(
                                    gradeLevel: currentCls?.gradeLevel,
                                    subjectId: selectedSubjectId,
                                  ),
                              loadingMessage: 'Loading strands...',
                              labelText: 'CBE Strand',
                              isDense: true,
                              child: DropdownButtonFormField<String?>(
                                key: ValueKey((
                                  'dd_str_single',
                                  selectedStrandId,
                                )),
                                initialValue:
                                    matchingStrands.any(
                                      (s) => s.id == selectedStrandId,
                                    )
                                    ? selectedStrandId
                                    : null,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'CBE Strand',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: [
                                  const DropdownMenuItem<String?>(
                                    value: null,
                                    child: Text('None'),
                                  ),
                                  ...matchingStrands.map(
                                    (s) => DropdownMenuItem<String?>(
                                      value: s.id,
                                      child: Text(
                                        '${s.code}: ${s.title}',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                ],
                                onChanged: (v) {
                                  setState(() {
                                    selectedStrandId = v;
                                    selectedSubstrandId = v == null
                                        ? null
                                        : liveYearSubstrands
                                              .where((sb) => sb.strandId == v)
                                              .firstOrNull
                                              ?.id;
                                  });
                                },
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ScholaLottieDropdownField(
                              isLoading: isSchemesLoading,
                              needsFetch: needsSchemesFetch &&
                                  matchingSubstrands.isEmpty,
                              onBeforeOpenFetch: () => dialogRef
                                  .read(schoolEcsProvider.notifier)
                                  .ensureSchemesLoaded(
                                    gradeLevel: currentCls?.gradeLevel,
                                    subjectId: selectedSubjectId,
                                  ),
                              loadingMessage: 'Loading sub-strands...',
                              labelText: 'Sub-strand',
                              isDense: true,
                              child: DropdownButtonFormField<String?>(
                                key: ValueKey((
                                  'dd_sub_single',
                                  selectedSubstrandId,
                                )),
                                initialValue:
                                    matchingSubstrands.any(
                                      (s) => s.id == selectedSubstrandId,
                                    )
                                    ? selectedSubstrandId
                                    : null,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Sub-strand',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: [
                                  const DropdownMenuItem<String?>(
                                    value: null,
                                    child: Text('None'),
                                  ),
                                  ...matchingSubstrands.map(
                                    (sb) => DropdownMenuItem<String?>(
                                      value: sb.id,
                                      child: Text(
                                        '${sb.code}: ${sb.title}',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                ],
                                onChanged: (v) =>
                                    setState(() => selectedSubstrandId = v),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey(('dd_comp_single', selectedCompetency)),
                      initialValue: selectedCompetency,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Key Skill',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: curriculumTagDropdownItems(
                        state.curriculumTags,
                        CurriculumTagKind.competency,
                        selectedCompetency,
                      ),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => selectedCompetency = v);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: ValueKey(('dd_val_single', selectedValue)),
                            initialValue: selectedValue,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Core Value',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: curriculumTagDropdownItems(
                              state.curriculumTags,
                              CurriculumTagKind.coreValue,
                              selectedValue,
                            ),
                            onChanged: (v) {
                              if (v != null) {
                                setState(() => selectedValue = v);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: ValueKey(('dd_pci_single', selectedPci)),
                            initialValue: selectedPci,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Life Topic',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: curriculumTagDropdownItems(
                              state.curriculumTags,
                              CurriculumTagKind.pci,
                              selectedPci,
                            ),
                            onChanged: (v) {
                              if (v != null) {
                                setState(() => selectedPci = v);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: hwCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Homework / Class Task *',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: cslCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Home Activity (Optional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Teacher Note',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    DynamicFieldInputs(
                      fields: diaryFields,
                      values: customValues,
                      role: role,
                      onChanged: (k, v) => customValues[k] = v,
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        error!,
                        style: TextStyle(
                          color: ctx.schola.danger,
                          fontSize: 12,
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
                onPressed: isSubmitting
                    ? null
                    : () async {
                        if (hwCtrl.text.trim().isEmpty) {
                          setState(
                            () => error = 'Homework summary is required.',
                          );
                          return;
                        }
                        setState(() {
                          error = null;
                          isSubmitting = true;
                        });
                        try {
                          final learner =
                              state.findAnyLearnerById(selectedLearnerId) ??
                              selectableLearners.first;
                          await ref
                              .read(schoolEcsProvider.notifier)
                              .addDiaryEntry(
                                DiaryEntryEntity(
                                  id: 'dry_${DateTime.now().millisecondsSinceEpoch}',
                                  learnerId: learner.id,
                                  classroomId: learner.classroomId,
                                  teacherId: teacherId,
                                  date: dateCtrl.text.trim(),
                                  subjectId: selectedSubjectId,
                                  strandId: selectedStrandId,
                                  substrandId: selectedSubstrandId,
                                  coreCompetency: selectedCompetency,
                                  coreValue: selectedValue,
                                  pciFocus: selectedPci,
                                  homeworkSummary: hwCtrl.text.trim(),
                                  cslActivity: cslCtrl.text.trim().isNotEmpty
                                      ? cslCtrl.text.trim()
                                      : null,
                                  teacherNote: noteCtrl.text.trim(),
                                  parentAcknowledged: false,
                                  customFields: Map<String, dynamic>.from(
                                    customValues,
                                  ),
                                  academicYear: state.activeAcademicYear,
                                ),
                              );
                          if (dialogCtx.mounted) {
                            Navigator.of(dialogCtx).pop();
                          }
                          if (context.mounted) {
                            showActionSnackBar(
                              context,
                              kind: ActionFeedbackKind.success,
                              message:
                                  'CBE diary entry logged for ${learner.name}.',
                            );
                          }
                        } catch (e) {
                          setState(() {
                            isSubmitting = false;
                            error = 'Failed to save diary entry: $e';
                          });
                        }
                      },
                child: Text(
                  isSubmitting ? 'Saving...' : 'Save Diary Note',
                ),
              ),
            ],
          );
            },
          );
        },
      );
    },
  );
}

Future<void> showAddDiaryFieldDialog({
  required BuildContext context,
  required WidgetRef ref,
}) async {
  final labelCtrl = TextEditingController();
  final optsCtrl = TextEditingController();
  var fieldType = DynamicFieldType.text;
  var parentVisible = true;
  String? error;
  UniqueConflict? serverConflict;
  var isSubmitting = false;

  await showDialog<void>(
    context: context,
    builder: (dialogCtx) {
      return StatefulBuilder(
        builder: (ctx, setState) {
          final ecs = ref.read(schoolEcsProvider);
          final candidateKey = slugifyFieldKey(labelCtrl.text);
          final liveConflict = candidateKey.isEmpty
              ? null
              : UniquenessRegistry.checkDynamicField(
                  ecs,
                  targetEntityType: EntityType.diaryEntry,
                  key: candidateKey,
                );
          final activeConflict = serverConflict ?? liveConflict;
          return AlertDialog(
            title: const Text('Add Custom Diary Field'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: labelCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Field Label * (e.g. Citizenship Merit)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (_) {
                        setState(() {
                          serverConflict = null;
                          error = null;
                        });
                      },
                    ),
                    if (activeConflict != null) ...[
                      const SizedBox(height: 10),
                      UniqueConflictBanner(
                        conflict: activeConflict,
                        busy: isSubmitting,
                        restoreLabel: 'Restore Archived Field',
                        onRestoreArchived: activeConflict.isArchived
                            ? () async {
                                setState(() => isSubmitting = true);
                                try {
                                  final restoreConflict = await ref
                                      .read(schoolEcsProvider.notifier)
                                      .restoreDynamicField(
                                        activeConflict.conflictingEntityId,
                                      );
                                  if (!dialogCtx.mounted) return;
                                  if (restoreConflict != null) {
                                    setState(() {
                                      isSubmitting = false;
                                      serverConflict = restoreConflict;
                                    });
                                    return;
                                  }
                                  Navigator.of(dialogCtx).pop();
                                  if (context.mounted) {
                                    showActionSnackBar(
                                      context,
                                      kind: ActionFeedbackKind.success,
                                      message:
                                          'Restored diary field "${activeConflict.ownerLabel}".',
                                    );
                                  }
                                } catch (e) {
                                  if (dialogCtx.mounted) {
                                    setState(() {
                                      isSubmitting = false;
                                      error = 'Failed to restore field: $e';
                                    });
                                  }
                                }
                              }
                            : null,
                      ),
                    ],
                    const SizedBox(height: 12),
                    DropdownButtonFormField<DynamicFieldType>(
                      key: ValueKey(('dd_50', fieldType)),
                      initialValue: fieldType,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Data Type',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: DynamicFieldType.values
                          .map(
                            (t) => DropdownMenuItem(
                              value: t,
                              child: Text(
                                t.key,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            fieldType = v;
                          });
                        }
                      },
                    ),
                    if (fieldType == DynamicFieldType.select) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: optsCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Options (comma-separated)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                      ),
                    ],
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text(
                        'Visible in Parent Portal',
                        style: TextStyle(fontSize: 13),
                      ),
                      value: parentVisible,
                      onChanged: (v) =>
                          setState(() => parentVisible = v ?? true),
                    ),
                    if (error != null)
                      Text(
                        error!,
                        style: TextStyle(
                          color: ctx.schola.danger,
                          fontSize: 12,
                        ),
                      ),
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
                onPressed: (isSubmitting || activeConflict != null)
                    ? null
                    : () async {
                        final key = slugifyFieldKey(labelCtrl.text);
                        if (key.isEmpty) {
                          setState(() => error = 'Enter a valid field label.');
                          return;
                        }
                        final currentEcs = ref.read(schoolEcsProvider);
                        final check = UniquenessRegistry.checkDynamicField(
                          currentEcs,
                          targetEntityType: EntityType.diaryEntry,
                          key: key,
                        );
                        if (check != null) {
                          setState(() => serverConflict = check);
                          return;
                        }
                        setState(() {
                          error = null;
                          isSubmitting = true;
                        });
                        try {
                          final fieldLabel = labelCtrl.text.trim();
                          final conflict = await ref
                              .read(schoolEcsProvider.notifier)
                              .registerDynamicField(
                                DynamicFieldDefinition(
                                  id: 'fld_${DateTime.now().millisecondsSinceEpoch}',
                                  targetEntityType: EntityType.diaryEntry,
                                  key: key,
                                  label: fieldLabel,
                                  fieldType: fieldType,
                                  options: fieldType == DynamicFieldType.select
                                      ? optsCtrl.text
                                            .split(',')
                                            .map((e) => e.trim())
                                            .where((e) => e.isNotEmpty)
                                            .toList()
                                      : const [],
                                  visibleTo: parentVisible
                                      ? const [
                                          PortalRole.admin,
                                          PortalRole.teacher,
                                          PortalRole.parent,
                                        ]
                                      : const [
                                          PortalRole.admin,
                                          PortalRole.teacher,
                                        ],
                                  editableBy: const [
                                    PortalRole.admin,
                                    PortalRole.teacher,
                                  ],
                                  description: 'Custom diary field',
                                ),
                              );
                          if (!dialogCtx.mounted) return;
                          if (conflict != null) {
                            setState(() {
                              isSubmitting = false;
                              serverConflict = conflict;
                            });
                            return;
                          }
                          Navigator.of(dialogCtx).pop();
                          if (context.mounted) {
                            showActionSnackBar(
                              context,
                              kind: ActionFeedbackKind.success,
                              message:
                                  'Custom diary field "$fieldLabel" added.',
                            );
                          }
                        } catch (e) {
                          if (dialogCtx.mounted) {
                            setState(() {
                              isSubmitting = false;
                              error = 'Failed to add field: $e';
                            });
                          }
                        }
                      },
                child: Text(isSubmitting ? 'Saving...' : 'Register Field'),
              ),
            ],
          );
        },
      );
    },
  );
}

Future<void> showBroadcastDiaryDialog({
  required BuildContext context,
  required WidgetRef ref,
  required PortalRole role,
  required String teacherId,
}) async {
  final state = ref.read(schoolEcsProvider);
  final scope = TeacherScope.resolve(
    state,
    role: role,
    user: ref.read(currentUserProvider).value,
  );
  if (scope.isTeacher &&
      (!scope.hasTeacherProfile || teacherId.trim().isEmpty)) {
    if (context.mounted) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.warning,
        message: 'No teacher profile linked to broadcast a diary entry.',
      );
    }
    return;
  }
  final selectableClassrooms = scope.visibleClassrooms(state);
  if (selectableClassrooms.isEmpty) {
    if (context.mounted) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.warning,
        message: scope.isTeacher
            ? 'No homeroom class assigned to your teacher profile.'
            : 'No classrooms available for broadcast.',
      );
    }
    return;
  }
  final selectableSubjects = scope.visibleSubjects(state);
  final scopedTemplates = CbeCurriculumReference.preexistingDiaryTemplates
      .where((tpl) => !scope.isTeacher || scope.canViewSubject(tpl.subjectId))
      .toList();
  var selectedClassroomId = selectableClassrooms.first.id;
  final selectedLearnerIds = <String>{
    for (final l in state.activeLearners)
      if (l.classroomId == selectedClassroomId) l.id,
  };
  final learnerSearchCtrl = TextEditingController();
  var learnerSearch = '';
  String? initializedClassForSelection = selectedClassroomId;
  String? selectedTemplateId;
  String? selectedSubjectId = selectableSubjects.isNotEmpty
      ? selectableSubjects.first.id
      : null;
  String? selectedStrandId;
  String? selectedSubstrandId;
  var selectedCompetency = defaultCurriculumTagCode(
    state.curriculumTags,
    CurriculumTagKind.competency,
  );
  var selectedValue = defaultCurriculumTagCode(
    state.curriculumTags,
    CurriculumTagKind.coreValue,
    preferCode: 'CV-RSP',
  );
  var selectedPci = defaultCurriculumTagCode(
    state.curriculumTags,
    CurriculumTagKind.pci,
  );

  final yearStrands = state.strands
      .where(scope.canViewSchemeStrand)
      .toList();
  final yearSubstrands = state.substrands
      .where(scope.canViewSchemeSubstrand)
      .toList();

  final initialBroadcastClass = state.classrooms
      .where((c) => c.id == selectedClassroomId)
      .firstOrNull;
  final initialClassStrands = initialBroadcastClass == null
      ? yearStrands.where((_) => false).toList()
      : yearStrands
            .where(
              (s) =>
                  (selectedSubjectId == null ||
                      s.subjectId == selectedSubjectId) &&
                  s.appliesToClassroom(
                    initialBroadcastClass,
                    allClassrooms: state.classrooms,
                  ),
            )
            .toList();
  final initialStrand =
      (initialClassStrands.isNotEmpty
              ? initialClassStrands
              : yearStrands
                    .where(
                      (s) =>
                          selectedSubjectId == null ||
                          s.subjectId == selectedSubjectId,
                    )
                    .toList())
          .firstOrNull;
  selectedStrandId = initialStrand?.id;
  selectedSubstrandId = selectedStrandId == null
      ? null
      : yearSubstrands
            .where((sb) => sb.strandId == selectedStrandId)
            .firstOrNull
            ?.id;

  final nowIso = DateTime.now().toIso8601String().substring(0, 10);
  final defaultDate = state.activeAcademicYear == nowIso.substring(0, 4)
      ? nowIso
      : '${state.activeAcademicYear}-11-25';
  final dateCtrl = TextEditingController(text: defaultDate);
  final hwCtrl = TextEditingController();
  final cslCtrl = TextEditingController();
  final noteCtrl = TextEditingController();
  final customValues = <String, dynamic>{};
  String? error;
  var isSubmitting = false;

  final diaryFields = state.dynamicFields
      .where((f) => !f.archived && f.targetEntityType == EntityType.diaryEntry)
      .toList();

  await showDialog<void>(
    context: context,
    builder: (dialogCtx) {
      return Consumer(
        builder: (consumerCtx, dialogRef, _) {
          final liveState = dialogRef.watch(schoolEcsProvider);
          final liveYearStrands = liveState.strands
              .where(scope.canViewSchemeStrand)
              .toList();
          final liveYearSubstrands = liveState.substrands
              .where(scope.canViewSchemeSubstrand)
              .toList();
          final isSchemesLoading = liveState.isScopeLoading('schemes:ALL');
          final needsSchemesFetch = liveState.isLiveSynced &&
              !liveState.isScopeLoaded('schemes:ALL');
          final isLearnersLoading =
              liveState.isScopeLoading('learners:ALL') ||
              liveState.isScopeLoading('learners:$selectedClassroomId');
          return StatefulBuilder(
            builder: (ctx, setState) {
              final classLearners = liveState.activeLearners
                  .where((l) => l.classroomId == selectedClassroomId)
                  .toList()
                ..sort(
                  (a, b) =>
                      a.name.toLowerCase().compareTo(b.name.toLowerCase()),
                );
              if (initializedClassForSelection != selectedClassroomId &&
                  classLearners.isNotEmpty) {
                selectedLearnerIds
                  ..clear()
                  ..addAll(classLearners.map((l) => l.id));
                initializedClassForSelection = selectedClassroomId;
              }
              final classLearnerIdSet =
                  classLearners.map((l) => l.id).toSet();
              final checkedLearnerIds = selectedLearnerIds
                  .where(classLearnerIdSet.contains)
                  .toList();
              final targetCount = checkedLearnerIds.length;
              final searchTerm = learnerSearch.trim().toLowerCase();
              final visibleClassLearners = searchTerm.isEmpty
                  ? classLearners
                  : classLearners
                      .where(
                        (l) =>
                            l.name.toLowerCase().contains(searchTerm) ||
                            l.admissionNo.toLowerCase().contains(searchTerm),
                      )
                      .toList();
              final targetCls = liveState.classrooms
                  .where((c) => c.id == selectedClassroomId)
                  .firstOrNull;
              List<SchemeStrandEntity> resolveBroadcastStrandsFor(
                String? subjectId,
                ClassroomEntity? cls,
              ) {
                final bySubject = liveYearStrands
                    .where((s) => subjectId == null || s.subjectId == subjectId)
                    .toList();
                if (cls == null) return bySubject;
                final scoped = bySubject
                    .where(
                      (s) => s.appliesToClassroom(
                        cls,
                        allClassrooms: liveState.classrooms,
                      ),
                    )
                    .toList();
                return scoped.isNotEmpty ? scoped : bySubject;
              }

              final matchingStrands = resolveBroadcastStrandsFor(
                selectedSubjectId,
                targetCls,
              );
              final matchingSubstrands = liveYearSubstrands
                  .where(
                    (sb) =>
                        selectedStrandId != null &&
                        sb.strandId == selectedStrandId,
                  )
                  .toList();

          return AlertDialog(
            title: Row(
              children: [
                const Expanded(child: Text('Send Diary Note to Class')),
                TextButton.icon(
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          final subjName = selectableSubjects
                                  .where((s) => s.id == selectedSubjectId)
                                  .firstOrNull
                                  ?.name ??
                              'General';
                          final strandTitle = matchingStrands
                              .where((s) => s.id == selectedStrandId)
                              .firstOrNull
                              ?.title;
                          final substrandTitle = matchingSubstrands
                              .where((s) => s.id == selectedSubstrandId)
                              .firstOrNull
                              ?.title;
                          final draft = await showAiDiaryDraftDialog(
                            context: ctx,
                            classroomLabel:
                                targetCls?.name ?? selectedClassroomId,
                            subjectName: subjName,
                            strandTitle: strandTitle,
                            substrandTitle: substrandTitle,
                            isClassBroadcast: true,
                          );
                          if (draft == null) return;
                          setState(() {
                            hwCtrl.text = draft.homeworkSummary;
                            if (draft.cslActivity.isNotEmpty) {
                              cslCtrl.text = draft.cslActivity;
                            }
                            noteCtrl.text = draft.teacherNote;
                            error = null;
                          });
                        },
                  icon: const Icon(Icons.auto_awesome_outlined, size: 15),
                  label: const Text('Draft with AI'),
                ),
              ],
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String?>(
                      key: ValueKey(('dd_tpl_bc', selectedTemplateId)),
                      initialValue: selectedTemplateId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Use a Ready Template (Optional)',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('Write Your Own Note'),
                        ),
                        ...scopedTemplates.map(
                          (tpl) => DropdownMenuItem<String?>(
                            value: tpl.id,
                            child: Text(
                              '${tpl.learningAreaLabel} · ${tpl.title}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (tplId) {
                        setState(() {
                          selectedTemplateId = tplId;
                          if (tplId == null) {
                            return;
                          }
                          final tpl = scopedTemplates
                              .where((t) => t.id == tplId)
                              .firstOrNull;
                          if (tpl == null) {
                            return;
                          }
                          if (selectableSubjects.any(
                            (s) => s.id == tpl.subjectId,
                          )) {
                            selectedSubjectId = tpl.subjectId;
                            final str = resolveBroadcastStrandsFor(
                              selectedSubjectId,
                              targetCls,
                            ).firstOrNull;
                            selectedStrandId = str?.id;
                            selectedSubstrandId = selectedStrandId == null
                                ? null
                                : yearSubstrands
                                      .where(
                                        (sb) => sb.strandId == selectedStrandId,
                                      )
                                      .firstOrNull
                                      ?.id;
                          }
                          selectedCompetency = curriculumTagCodeFor(
                            state.curriculumTags,
                            CurriculumTagKind.competency,
                            tpl.coreCompetency,
                          );
                          selectedValue = curriculumTagCodeFor(
                            state.curriculumTags,
                            CurriculumTagKind.coreValue,
                            tpl.coreValue,
                          );
                          selectedPci = curriculumTagCodeFor(
                            state.curriculumTags,
                            CurriculumTagKind.pci,
                            tpl.pciFocus,
                          );
                          hwCtrl.text = tpl.homeworkSummary;
                          cslCtrl.text = tpl.cslActivity;
                          noteCtrl.text = tpl.teacherNote;
                        });
                      },
                    ),
                    const SizedBox(height: 12),
                    ScholaLottieDropdownField(
                      isLoading: liveState.hasAnyLoadingScope &&
                          selectableClassrooms.isEmpty,
                      loadingMessage: 'Loading classes...',
                      labelText: 'Class / Stream',
                      isDense: true,
                      child: DropdownButtonFormField<String>(
                        key: ValueKey(('dd_51', selectedClassroomId)),
                        initialValue: selectedClassroomId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Class / Stream',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: selectableClassrooms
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
                            final nextLearners = liveState.activeLearners
                                .where((l) => l.classroomId == v)
                                .toList();
                            setState(() {
                              selectedClassroomId = v;
                              learnerSearch = '';
                              learnerSearchCtrl.clear();
                              selectedLearnerIds
                                ..clear()
                                ..addAll(nextLearners.map((l) => l.id));
                              initializedClassForSelection =
                                  nextLearners.isNotEmpty ? v : null;
                              final nextCls = liveState.classrooms
                                  .where((c) => c.id == v)
                                  .firstOrNull;
                              final nextStrands = resolveBroadcastStrandsFor(
                                selectedSubjectId,
                                nextCls,
                              );
                              if (!nextStrands.any(
                                (s) => s.id == selectedStrandId,
                              )) {
                                selectedStrandId = nextStrands.firstOrNull?.id;
                                selectedSubstrandId = selectedStrandId == null
                                    ? null
                                    : liveYearSubstrands
                                          .where(
                                            (sb) =>
                                                sb.strandId == selectedStrandId,
                                          )
                                          .firstOrNull
                                          ?.id;
                              }
                            });
                            if (liveState.isLiveSynced &&
                                !liveState.isScopeLoaded('learners:ALL') &&
                                !liveState.isScopeLoaded('learners:$v')) {
                              dialogRef
                                  .read(schoolEcsProvider.notifier)
                                  .ensureLearnersLoaded(classroomId: v);
                            }
                          }
                        },
                      ),
                    ),
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: ctx.schola.surfaceSubtle,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: ctx.schola.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    'Choose Learners',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w700,
                                      color: ctx.schola.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  ScholaBadge(
                                    label:
                                        '$targetCount of ${classLearners.length} selected',
                                    foreground: targetCount > 0
                                        ? ctx.schola.primary
                                        : ctx.schola.warning,
                                    background: targetCount > 0
                                        ? ctx.schola.primarySoftBg
                                        : ctx.schola.warningSoftBg,
                                    borderColor: targetCount > 0
                                        ? ctx.schola.primarySoftBorder
                                        : ctx.schola.warningBorder,
                                  ),
                                ],
                              ),
                              Wrap(
                                spacing: 4,
                                children: [
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                    ),
                                    onPressed: (isSubmitting ||
                                            classLearners.isEmpty ||
                                            targetCount == classLearners.length)
                                        ? null
                                        : () => setState(() {
                                              selectedLearnerIds.addAll(
                                                classLearners.map((l) => l.id),
                                              );
                                            }),
                                    child: const Text(
                                      'Check all',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                  TextButton(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 2,
                                      ),
                                    ),
                                    onPressed:
                                        (isSubmitting || targetCount == 0)
                                        ? null
                                        : () => setState(() {
                                              selectedLearnerIds.removeAll(
                                                classLearnerIdSet,
                                              );
                                            }),
                                    child: const Text(
                                      'Clear all',
                                      style: TextStyle(fontSize: 12),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          if (classLearners.length > 6) ...[
                            const SizedBox(height: 8),
                            TextField(
                              controller: learnerSearchCtrl,
                              decoration: InputDecoration(
                                hintText: 'Find a learner by name or Adm No...',
                                prefixIcon: const Icon(Icons.search, size: 17),
                                isDense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 8,
                                ),
                                suffixIcon: learnerSearch.isNotEmpty
                                    ? IconButton(
                                        tooltip: 'Clear search',
                                        icon: const Icon(Icons.close, size: 15),
                                        onPressed: () {
                                          learnerSearchCtrl.clear();
                                          setState(() => learnerSearch = '');
                                        },
                                      )
                                    : null,
                              ),
                              onChanged: (v) =>
                                  setState(() => learnerSearch = v),
                            ),
                          ],
                          const SizedBox(height: 6),
                          if (isLearnersLoading && classLearners.isEmpty)
                            const Padding(
                              padding: EdgeInsets.symmetric(vertical: 12),
                              child: ScholaLottiePlaceholder(
                                compact: true,
                                loaderSize: 40,
                                title: 'Loading class learners...',
                                subtitle: 'Getting the list for this class...',
                              ),
                            )
                          else if (classLearners.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Text(
                                'No active learners in this class yet.',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: ctx.schola.textMuted,
                                ),
                              ),
                            )
                          else if (visibleClassLearners.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              child: Text(
                                'No learners match "$learnerSearch".',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: ctx.schola.textMuted,
                                ),
                              ),
                            )
                          else
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxHeight: 200),
                              child: SingleChildScrollView(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: visibleClassLearners.map((learner) {
                                    final checked = selectedLearnerIds.contains(
                                      learner.id,
                                    );
                                    return CheckboxListTile(
                                      dense: true,
                                      visualDensity: VisualDensity.compact,
                                      controlAffinity:
                                          ListTileControlAffinity.leading,
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                            horizontal: 4,
                                          ),
                                      value: checked,
                                      title: Text(
                                        learner.name,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 13,
                                          fontWeight: FontWeight.w600,
                                          color: ctx.schola.textPrimary,
                                        ),
                                      ),
                                      subtitle: Text(
                                        learner.admissionNo,
                                        style: TextStyle(
                                          fontSize: 11.5,
                                          color: ctx.schola.textMuted,
                                        ),
                                      ),
                                      onChanged: isSubmitting
                                          ? null
                                          : (val) => setState(() {
                                                if (val == true) {
                                                  selectedLearnerIds.add(
                                                    learner.id,
                                                  );
                                                } else {
                                                  selectedLearnerIds.remove(
                                                    learner.id,
                                                  );
                                                }
                                              }),
                                    );
                                  }).toList(),
                                ),
                              ),
                            ),
                          if (classLearners.isNotEmpty && targetCount == 0) ...[
                            const SizedBox(height: 4),
                            Text(
                              'Check at least one learner to send this note.',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: ctx.schola.warning,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: dateCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Date (YYYY-MM-DD)',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: ScholaLottieDropdownField(
                            isLoading: liveState.hasAnyLoadingScope &&
                                selectableSubjects.isEmpty,
                            loadingMessage: 'Loading subjects...',
                            labelText: 'Learning Area',
                            isDense: true,
                            child: DropdownButtonFormField<String?>(
                              key: ValueKey(('dd_subj_bc', selectedSubjectId)),
                              initialValue: selectedSubjectId,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                labelText: 'Learning Area',
                                border: OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: [
                                const DropdownMenuItem<String?>(
                                  value: null,
                                  child: Text('General'),
                                ),
                                ...selectableSubjects.map(
                                  (s) => DropdownMenuItem<String?>(
                                    value: s.id,
                                    child: Text(
                                      s.name,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ),
                              ],
                              onChanged: (v) {
                                setState(() {
                                  selectedSubjectId = v;
                                  final firstStr = resolveBroadcastStrandsFor(
                                    v,
                                    targetCls,
                                  ).firstOrNull;
                                  selectedStrandId = firstStr?.id;
                                  selectedSubstrandId = selectedStrandId == null
                                      ? null
                                      : liveYearSubstrands
                                            .where(
                                              (sb) =>
                                                  sb.strandId == selectedStrandId,
                                            )
                                            .firstOrNull
                                            ?.id;
                                });
                              },
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (matchingStrands.isNotEmpty ||
                        isSchemesLoading ||
                        needsSchemesFetch) ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: ScholaLottieDropdownField(
                              isLoading: isSchemesLoading,
                              needsFetch:
                                  needsSchemesFetch && matchingStrands.isEmpty,
                              onBeforeOpenFetch: () => dialogRef
                                  .read(schoolEcsProvider.notifier)
                                  .ensureSchemesLoaded(
                                    gradeLevel: liveState.classrooms
                                        .where((c) => c.id == selectedClassroomId)
                                        .firstOrNull
                                        ?.gradeLevel,
                                    subjectId: selectedSubjectId,
                                  ),
                              loadingMessage: 'Loading strands...',
                              labelText: 'CBE Strand',
                              isDense: true,
                              child: DropdownButtonFormField<String?>(
                                key: ValueKey(('dd_str_bc', selectedStrandId)),
                                initialValue:
                                    matchingStrands.any(
                                      (s) => s.id == selectedStrandId,
                                    )
                                    ? selectedStrandId
                                    : null,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'CBE Strand',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: [
                                  const DropdownMenuItem<String?>(
                                    value: null,
                                    child: Text('None'),
                                  ),
                                  ...matchingStrands.map(
                                    (s) => DropdownMenuItem<String?>(
                                      value: s.id,
                                      child: Text(
                                        '${s.code}: ${s.title}',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                ],
                                onChanged: (v) {
                                  setState(() {
                                    selectedStrandId = v;
                                    selectedSubstrandId = v == null
                                        ? null
                                        : liveYearSubstrands
                                              .where((sb) => sb.strandId == v)
                                              .firstOrNull
                                              ?.id;
                                  });
                                },
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: ScholaLottieDropdownField(
                              isLoading: isSchemesLoading,
                              needsFetch: needsSchemesFetch &&
                                  matchingSubstrands.isEmpty,
                              onBeforeOpenFetch: () => dialogRef
                                  .read(schoolEcsProvider.notifier)
                                  .ensureSchemesLoaded(
                                    gradeLevel: liveState.classrooms
                                        .where((c) => c.id == selectedClassroomId)
                                        .firstOrNull
                                        ?.gradeLevel,
                                    subjectId: selectedSubjectId,
                                  ),
                              loadingMessage: 'Loading sub-strands...',
                              labelText: 'Sub-strand',
                              isDense: true,
                              child: DropdownButtonFormField<String?>(
                                key: ValueKey(('dd_sub_bc', selectedSubstrandId)),
                                initialValue:
                                    matchingSubstrands.any(
                                      (s) => s.id == selectedSubstrandId,
                                    )
                                    ? selectedSubstrandId
                                    : null,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                  labelText: 'Sub-strand',
                                  border: OutlineInputBorder(),
                                  isDense: true,
                                ),
                                items: [
                                  const DropdownMenuItem<String?>(
                                    value: null,
                                    child: Text('None'),
                                  ),
                                  ...matchingSubstrands.map(
                                    (sb) => DropdownMenuItem<String?>(
                                      value: sb.id,
                                      child: Text(
                                        '${sb.code}: ${sb.title}',
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                  ),
                                ],
                                onChanged: (v) =>
                                    setState(() => selectedSubstrandId = v),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey(('dd_comp_bc', selectedCompetency)),
                      initialValue: selectedCompetency,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Key Skill',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: curriculumTagDropdownItems(
                        state.curriculumTags,
                        CurriculumTagKind.competency,
                        selectedCompetency,
                      ),
                      onChanged: (v) {
                        if (v != null) {
                          setState(() => selectedCompetency = v);
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: ValueKey(('dd_val_bc', selectedValue)),
                            initialValue: selectedValue,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Core Value',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: curriculumTagDropdownItems(
                              state.curriculumTags,
                              CurriculumTagKind.coreValue,
                              selectedValue,
                            ),
                            onChanged: (v) {
                              if (v != null) {
                                setState(() => selectedValue = v);
                              }
                            },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: ValueKey(('dd_pci_bc', selectedPci)),
                            initialValue: selectedPci,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Life Topic',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: curriculumTagDropdownItems(
                              state.curriculumTags,
                              CurriculumTagKind.pci,
                              selectedPci,
                            ),
                            onChanged: (v) {
                              if (v != null) {
                                setState(() => selectedPci = v);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: hwCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Homework / Class Task *',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: cslCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Home Activity (Optional)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: noteCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Teacher Note',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                    const SizedBox(height: 12),
                    DynamicFieldInputs(
                      fields: diaryFields,
                      values: customValues,
                      role: role,
                      onChanged: (k, v) => customValues[k] = v,
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        error!,
                        style: TextStyle(
                          color: ctx.schola.danger,
                          fontSize: 12,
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
                onPressed: (isSubmitting || targetCount == 0)
                    ? null
                    : () async {
                        if (hwCtrl.text.trim().isEmpty) {
                          setState(
                            () => error = 'Please write the homework or class task.',
                          );
                          return;
                        }
                        if (checkedLearnerIds.isEmpty) {
                          setState(
                            () => error = 'Check at least one learner to send this note.',
                          );
                          return;
                        }
                        setState(() {
                          error = null;
                          isSubmitting = true;
                        });
                        try {
                          final count = await ref
                              .read(schoolEcsProvider.notifier)
                              .broadcastClassroomDiary(
                                classroomId: selectedClassroomId,
                                learnerIds: checkedLearnerIds,
                                teacherId: teacherId,
                                date: dateCtrl.text.trim(),
                                subjectId: selectedSubjectId,
                                strandId: selectedStrandId,
                                substrandId: selectedSubstrandId,
                                coreCompetency: selectedCompetency,
                                coreValue: selectedValue,
                                pciFocus: selectedPci,
                                homeworkSummary: hwCtrl.text.trim(),
                                cslActivity: cslCtrl.text.trim(),
                                teacherNote: noteCtrl.text.trim(),
                                customFields: customValues,
                                academicYear: state.activeAcademicYear,
                              );
                          if (dialogCtx.mounted) {
                            Navigator.of(dialogCtx).pop();
                          }
                          if (context.mounted) {
                            showActionSnackBar(
                              context,
                              kind: ActionFeedbackKind.success,
                              message:
                                  'Diary note sent to $count learner${count == 1 ? '' : 's'}.',
                            );
                          }
                        } catch (e) {
                          setState(() {
                            isSubmitting = false;
                            error = 'Could not send note: $e';
                          });
                        }
                      },
                child: Text(
                  isSubmitting
                      ? 'Sending...'
                      : 'Send to $targetCount Learner${targetCount == 1 ? '' : 's'}',
                ),
              ),
            ],
          );
            },
          );
        },
      );
    },
  );
}
