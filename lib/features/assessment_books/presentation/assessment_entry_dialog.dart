import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../core/ecs/dynamic_field_factory.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/teacher_scope.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/ai_draft_dialogs.dart';
import '../../../core/widgets/lottie_loading_widgets.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../domain/assessment_entry.dart';

Future<void> showAssessmentEntryDialog({
  required BuildContext context,
  required WidgetRef ref,
  required PortalRole role,
  required String teacherId,
  String? initialLearnerId,
  String? initialSubjectId,
  String? initialStrandId,
  String? initialSubstrandId,
  AssessmentEntryEntity? existingEntry,
}) async {
  final state = ref.read(schoolEcsProvider);
  final scope = TeacherScope.resolve(
    state,
    role: role,
    user: ref.read(currentUserProvider).value,
  );
  if (scope.isTeacher && (!scope.hasTeacherProfile || teacherId.trim().isEmpty)) {
    if (context.mounted) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.warning,
        message: 'No teacher profile linked to record assessments.',
      );
    }
    return;
  }
  final preselectedId = existingEntry?.learnerId ?? initialLearnerId;
  final preselectedLearner =
      preselectedId != null ? state.findAnyLearnerById(preselectedId) : null;
  final scopedActiveLearners =
      scope.visibleTeachingLearners(state.activeLearners);
  final allowedPreselected =
      (preselectedLearner != null && scope.canTeachLearner(preselectedLearner))
          ? preselectedLearner
          : null;
  final selectableLearners = [
    ...scopedActiveLearners,
    if (allowedPreselected != null &&
        !scopedActiveLearners.any((l) => l.id == allowedPreselected.id))
      allowedPreselected,
  ];
  final selectableSubjects = scope.visibleSubjects(state);
  if (selectableLearners.isEmpty || selectableSubjects.isEmpty) {
    if (context.mounted) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.warning,
        message: scope.isTeacher
            ? 'You need an assigned homeroom or timetabled stream and learning area before recording assessments.'
            : 'Add at least one active learner and subject in School Setup before recording assessments.',
      );
    }
    return;
  }

  var selectedLearnerId = (preselectedId != null &&
          selectableLearners.any((l) => l.id == preselectedId))
      ? preselectedId
      : selectableLearners.first.id;
  final preferredSubjectId = existingEntry?.subjectId ?? initialSubjectId;
  var selectedSubjectId = (preferredSubjectId != null &&
          selectableSubjects.any((s) => s.id == preferredSubjectId))
      ? preferredSubjectId
      : selectableSubjects.first.id;
  var selectedStrandId = existingEntry?.strandId ??
      initialStrandId ??
      state.strands
          .where(
            (s) =>
                scope.canViewSchemeStrand(s) && s.subjectId == selectedSubjectId,
          )
          .firstOrNull
          ?.id ??
      '';
  var selectedSubstrandId = existingEntry?.substrandId ??
      initialSubstrandId ??
      state.substrands
          .where(
            (sub) =>
                scope.canViewSchemeSubstrand(sub) &&
                sub.strandId == selectedStrandId,
          )
          .firstOrNull
          ?.id ??
      '';
  var mastery = existingEntry?.mastery ?? MasteryLevel.meeting;
  var assessmentType =
      existingEntry?.assessmentType ?? AssessmentType.formative;
  final scoreCtrl = TextEditingController(
    text: '${existingEntry?.scorePercent ?? mastery.defaultScore}',
  );
  final commentCtrl = TextEditingController(
    text: existingEntry?.performanceComment ?? '',
  );
  final customValues = Map<String, dynamic>.from(
    existingEntry?.customFields ?? const {},
  );
  String? error;
  var isSubmitting = false;

  final assessFields = state.dynamicFields
      .where(
        (f) => !f.archived && f.targetEntityType == EntityType.assessmentEntry,
      )
      .toList();

  await showDialog<void>(
    context: context,
    barrierDismissible: !isSubmitting,
    builder: (dialogCtx) {
      return Consumer(
        builder: (consumerCtx, dialogRef, _) {
          final liveState = dialogRef.watch(schoolEcsProvider);
          final isSchemesLoading =
              liveState.isScopeLoading('schemes:ALL');
          final needsSchemesFetch = liveState.isLiveSynced &&
              !liveState.isScopeLoaded('schemes:ALL');
          return StatefulBuilder(
            builder: (ctx, setState) {
              final learner = liveState.findAnyLearnerById(selectedLearnerId) ??
                  state.findAnyLearnerById(selectedLearnerId);
              final learnerCls = learner == null
                  ? null
                  : liveState.classrooms
                      .where((c) => c.id == learner.classroomId)
                      .firstOrNull;
              final classStrands = liveState.strands
                  .where(
                    (s) =>
                        scope.canViewSchemeStrand(s) &&
                        s.subjectId == selectedSubjectId &&
                        (learnerCls == null ||
                            s.appliesToClassroom(
                              learnerCls,
                              allClassrooms: liveState.classrooms,
                            )),
                  )
                  .toList();
              final strands = classStrands.isNotEmpty
                  ? classStrands
                  : liveState.strands
                      .where(
                        (s) =>
                            scope.canViewSchemeStrand(s) &&
                            s.subjectId == selectedSubjectId,
                      )
                      .toList();
              if (!strands.any((s) => s.id == selectedStrandId)) {
                selectedStrandId = strands.firstOrNull?.id ?? '';
              }
              final substrands = liveState.substrands
                  .where(
                    (sub) =>
                        scope.canViewSchemeSubstrand(sub) &&
                        sub.strandId == selectedStrandId,
                  )
                  .toList();
              if (!substrands.any((sub) => sub.id == selectedSubstrandId)) {
                selectedSubstrandId = substrands.firstOrNull?.id ?? '';
              }
              final activeSubstrand = substrands
                  .where((sub) => sub.id == selectedSubstrandId)
                  .firstOrNull;

          return AlertDialog(
            title: Text(
              existingEntry != null
                  ? 'Edit CBE Assessment'
                  : 'Record CBE Assessment',
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ScholaLottieDropdownField(
                      isLoading: liveState.isScopeLoading('learners:ALL'),
                      loadingMessage: 'Loading learners...',
                      labelText: learnerCls != null
                          ? 'Learner (${learnerCls.name})'
                          : 'Learner',
                      isDense: true,
                      child: DropdownButtonFormField<String>(
                        key: ValueKey(('dd_14', selectedLearnerId)),
                        initialValue: selectedLearnerId,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: learnerCls != null
                              ? 'Learner (${learnerCls.name})'
                              : 'Learner',
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: selectableLearners
                            .map(
                              (l) => DropdownMenuItem(
                                value: l.id,
                                child: Text(
                                  l.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: isSubmitting
                            ? null
                            : (v) {
                                if (v != null) {
                                  setState(() {
                                    selectedLearnerId = v;
                                  });
                                }
                              },
                      ),
                    ),
                    const SizedBox(height: 12),
                    ScholaLottieDropdownField(
                      isLoading: liveState.hasAnyLoadingScope &&
                          selectableSubjects.isEmpty,
                      loadingMessage: 'Loading subjects...',
                      labelText: 'Learning Area / Subject',
                      isDense: true,
                      child: DropdownButtonFormField<String>(
                        key: ValueKey(('dd_15', selectedSubjectId)),
                        initialValue: selectedSubjectId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Learning Area / Subject',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: selectableSubjects
                            .map(
                              (s) => DropdownMenuItem(
                                value: s.id,
                                child: Text(
                                  '${s.code} · ${s.name}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: isSubmitting
                            ? null
                            : (v) {
                                if (v != null) {
                                  setState(() {
                                    selectedSubjectId = v;
                                  });
                                }
                              },
                      ),
                    ),
                    const SizedBox(height: 12),
                    ScholaLottieDropdownField(
                      isLoading: isSchemesLoading,
                      needsFetch: needsSchemesFetch && strands.isEmpty,
                      onBeforeOpenFetch: () => dialogRef
                          .read(schoolEcsProvider.notifier)
                          .ensureSchemesLoaded(
                            gradeLevel: learnerCls?.gradeLevel,
                            subjectId: selectedSubjectId,
                          ),
                      loadingMessage: 'Loading strands...',
                      labelText: classStrands.isNotEmpty
                          ? 'Strand (${learnerCls?.gradeLevel ?? 'Class'} Scheme)'
                          : 'Strand (Linked)',
                      isDense: true,
                      child: DropdownButtonFormField<String>(
                        key: ValueKey(('dd_16', selectedStrandId.isEmpty ? null : selectedStrandId)),
                        initialValue: selectedStrandId.isEmpty ? null : selectedStrandId,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: classStrands.isNotEmpty
                              ? 'Strand (${learnerCls?.gradeLevel ?? 'Class'} Scheme)'
                              : 'Strand (Linked)',
                          border: const OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: strands
                            .map(
                              (st) => DropdownMenuItem(
                                value: st.id,
                                child: Text(
                                  '${st.code}: ${st.title}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: isSubmitting
                            ? null
                            : (v) {
                                if (v != null) {
                                  setState(() {
                                    selectedStrandId = v;
                                  });
                                }
                              },
                      ),
                    ),
                    const SizedBox(height: 12),
                    ScholaLottieDropdownField(
                      isLoading: isSchemesLoading,
                      needsFetch: needsSchemesFetch && substrands.isEmpty,
                      onBeforeOpenFetch: () => dialogRef
                          .read(schoolEcsProvider.notifier)
                          .ensureSchemesLoaded(
                            gradeLevel: learnerCls?.gradeLevel,
                            subjectId: selectedSubjectId,
                          ),
                      loadingMessage: 'Loading substrands...',
                      labelText: 'Substrand (Linked)',
                      isDense: true,
                      child: DropdownButtonFormField<String>(
                        key: ValueKey(('dd_17', selectedSubstrandId.isEmpty
                            ? null
                            : selectedSubstrandId)),
                        initialValue: selectedSubstrandId.isEmpty
                            ? null
                            : selectedSubstrandId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Substrand (Linked)',
                          border: OutlineInputBorder(),
                          isDense: true,
                        ),
                        items: substrands
                            .map(
                              (sub) => DropdownMenuItem(
                                value: sub.id,
                                child: Text(
                                  '${sub.code}: ${sub.title}',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: isSubmitting
                            ? null
                            : (v) {
                                if (v != null) {
                                  setState(() {
                                    selectedSubstrandId = v;
                                  });
                                }
                              },
                      ),
                    ),
                    if (activeSubstrand != null &&
                        (activeSubstrand.learningOutcome.isNotEmpty ||
                            activeSubstrand.hasRichCurriculumData)) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: ctx.schola.primarySoftBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(
                            color: ctx.schola.primarySoftBorder,
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (activeSubstrand.learningOutcome.isNotEmpty)
                              Text(
                                'Outcome: ${activeSubstrand.learningOutcome}',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: ctx.schola.primary,
                                ),
                              ),
                            if (activeSubstrand.indicators.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                'Indicators: ${activeSubstrand.indicators.join(' · ')}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: ctx.schola.textSecondary,
                                ),
                              ),
                            ],
                            if (activeSubstrand.assessmentMethods.isNotEmpty ||
                                activeSubstrand.suggestedEvidence.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                [
                                  if (activeSubstrand
                                      .assessmentMethods.isNotEmpty)
                                    'Tools: ${activeSubstrand.assessmentMethods.map((m) => formatAssessmentMethodName(m, state.assessmentMethods)).join(', ')}',
                                  if (activeSubstrand
                                      .suggestedEvidence.isNotEmpty)
                                    'Evidence: ${activeSubstrand.suggestedEvidence}',
                                ].join(' · '),
                                style: TextStyle(
                                  fontSize: 11,
                                  color: ctx.schola.textMuted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    DropdownButtonFormField<AssessmentType>(
                      key: ValueKey(('dd_18', assessmentType)),
                      initialValue: assessmentType,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Assessment Type',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: AssessmentType.values
                          .map(
                            (t) => DropdownMenuItem(
                              value: t,
                              child: Text(
                                t.label,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: isSubmitting
                          ? null
                          : (v) {
                              if (v != null) {
                                setState(() {
                                  assessmentType = v;
                                });
                              }
                            },
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          flex: 2,
                          child: DropdownButtonFormField<MasteryLevel>(
                            key: ValueKey(('dd_19', mastery)),
                            initialValue: mastery,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'CBE Mastery Level',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                            items: MasteryLevel.values
                                .map(
                                  (m) => DropdownMenuItem(
                                    value: m,
                                    child: Text(
                                      m.cbeLevelLabel,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                )
                                .toList(),
                            onChanged: isSubmitting
                                ? null
                                : (v) {
                                    if (v != null) {
                                      setState(() {
                                        mastery = v;
                                        scoreCtrl.text = '${v.defaultScore}';
                                      });
                                    }
                                  },
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          flex: 1,
                          child: TextField(
                            controller: scoreCtrl,
                            enabled: !isSubmitting,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Score %',
                              border: OutlineInputBorder(),
                              isDense: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (activeSubstrand != null &&
                        activeSubstrand.resolvedRubricFor(
                              mastery.shortCode,
                              state.rubricDescriptors,
                            ) !=
                            null) ...[
                      const SizedBox(height: 8),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: ctx.schola.surfaceSubtle,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: ctx.schola.border),
                        ),
                        child: Text(
                          'Scheme Rubric (${mastery.shortCode}): ${activeSubstrand.resolvedRubricFor(mastery.shortCode, state.rubricDescriptors)!}',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: ctx.schola.textSecondary,
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        onPressed: isSubmitting || activeSubstrand == null
                            ? null
                            : () async {
                                final subjName = selectableSubjects
                                        .where(
                                          (s) => s.id == selectedSubjectId,
                                        )
                                        .firstOrNull
                                        ?.name ??
                                    selectedSubjectId;
                                final parsedScore =
                                    int.tryParse(scoreCtrl.text.trim()) ??
                                        mastery.defaultScore;
                                final rubric = activeSubstrand.resolvedRubricFor(
                                  mastery.shortCode,
                                  state.rubricDescriptors,
                                );
                                final draft =
                                    await showAiAssessmentCommentDialog(
                                  context: ctx,
                                  subjectName: subjName,
                                  substrandTitle: activeSubstrand.title,
                                  mastery: mastery,
                                  scorePercent: parsedScore.clamp(0, 100),
                                  rubricDescriptor: rubric,
                                );
                                if (draft == null) return;
                                setState(() {
                                  commentCtrl.text =
                                      '${draft.comment} Next step: ${draft.suggestedNextStep}';
                                  error = null;
                                });
                              },
                        icon: const Icon(Icons.auto_awesome_outlined, size: 15),
                        label: const Text('Draft Observation'),
                      ),
                    ),
                    TextField(
                      controller: commentCtrl,
                      enabled: !isSubmitting,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: 'Teacher Observation & Next Steps *',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 12),
                    DynamicFieldInputs(
                      fields: assessFields,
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
                onPressed:
                    isSubmitting ? null : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: (isSubmitting || selectedSubstrandId.isEmpty)
                    ? null
                    : () async {
                        if (commentCtrl.text.trim().isEmpty) {
                          setState(() {
                            error = 'Enter a learner performance observation.';
                          });
                          return;
                        }
                        setState(() {
                          error = null;
                          isSubmitting = true;
                        });
                        try {
                          if (existingEntry != null) {
                            await ref
                                .read(schoolEcsProvider.notifier)
                                .quickRateAssessment(
                                  learnerId: selectedLearnerId,
                                  substrandId: selectedSubstrandId,
                                  teacherId: teacherId,
                                  mastery: mastery,
                                  scorePercent:
                                      (int.tryParse(scoreCtrl.text) ??
                                              mastery.defaultScore)
                                          .clamp(0, 100),
                                  performanceComment: commentCtrl.text.trim(),
                                  assessmentType: assessmentType,
                                );
                          } else {
                            await ref
                                .read(schoolEcsProvider.notifier)
                                .addAssessmentEntry(
                                  AssessmentEntryEntity(
                                    id: 'ass_${DateTime.now().millisecondsSinceEpoch}',
                                    learnerId: selectedLearnerId,
                                    subjectId: selectedSubjectId,
                                    strandId: selectedStrandId,
                                    substrandId: selectedSubstrandId,
                                    teacherId: teacherId,
                                    date:
                                        '${state.activeAcademicYear}-${DateTime.now().toIso8601String().substring(5, 10)}',
                                    academicYear: state.activeAcademicYear,
                                    classroomId: learner?.classroomId,
                                    gradeLevel: learnerCls?.gradeLevel,
                                    mastery: mastery,
                                    scorePercent:
                                        (int.tryParse(scoreCtrl.text) ??
                                                mastery.defaultScore)
                                            .clamp(0, 100),
                                    performanceComment: commentCtrl.text.trim(),
                                    assessmentType: assessmentType,
                                    customFields:
                                        Map<String, dynamic>.from(customValues),
                                  ),
                                );
                          }
                          if (dialogCtx.mounted) {
                            Navigator.of(dialogCtx).pop();
                          }
                          if (context.mounted) {
                            showActionSnackBar(
                              context,
                              kind: ActionFeedbackKind.success,
                              message:
                                  'CBE assessment saved for ${learner?.name ?? selectedLearnerId}.',
                            );
                          }
                        } catch (e) {
                          setState(() {
                            isSubmitting = false;
                            error = 'Could not save assessment: $e';
                          });
                        }
                      },
                child: Text(isSubmitting ? 'Saving...' : 'Save CBE Assessment'),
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
