import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../app/app_theme.dart';
import '../../app/router.dart';
import '../../features/assessment_books/domain/assessment_entry.dart';
import '../../features/schemes/domain/scheme_nodes.dart';
import '../../features/timetable/domain/timetable_slot.dart';
import '../ecs/admin_ai_insights.dart';
import '../ecs/ecs_providers.dart';
import '../services/schola_ai_assistant_service.dart';
import 'action_feedback.dart';
import 'blocking_lottie_overlay.dart';

Future<AiLessonPlanDraft?> showAiLessonPlanDraftDialog({
  required BuildContext context,
  required String classroomName,
  required String gradeLevel,
  required String subjectName,
  required String strandTitle,
  required SchemeSubstrandEntity substrand,
  int periodsAllocated = 1,
}) async {
  final focusCtrl = TextEditingController();
  AiLessonPlanDraft? draft;
  var loading = false;

  final result = await showDialog<AiLessonPlanDraft>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final p = ctx.schola;
        Future<void> runDraft() async {
          setModalState(() => loading = true);
          final generated = await ScholaAiAssistantService.draftLessonPlan(
            classroomName: classroomName,
            gradeLevel: gradeLevel,
            subjectName: subjectName,
            strandTitle: strandTitle,
            substrand: substrand,
            teacherFocus: focusCtrl.text,
            periodsAllocated: periodsAllocated,
          );
          if (!ctx.mounted) return;
          setModalState(() {
            draft = generated;
            loading = false;
          });
        }

        return AlertDialog(
          title: Row(
            children: [
              Icon(Icons.auto_awesome_outlined, size: 20, color: p.primary),
              const SizedBox(width: 8),
              const Expanded(child: Text('Draft Lesson Plan')),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '$subjectName · ${substrand.code} ${substrand.title}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: focusCtrl,
                    enabled: !loading,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Optional Teaching Focus',
                      hintText:
                          'e.g. Hands-on paired practice for mixed-ability learners',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.tonalIcon(
                      onPressed: loading ? null : runDraft,
                      icon: loading
                          ? const ScholaLottieLoader(size: 16)
                          : const Icon(Icons.auto_awesome_outlined, size: 16),
                      label: Text(
                        loading
                            ? 'Drafting...'
                            : (draft == null
                                  ? 'Generate Preview'
                                  : 'Regenerate'),
                      ),
                    ),
                  ),
                  if (draft != null) ...[
                    const SizedBox(height: 12),
                    _DraftSourceBadge(
                      p: p,
                      fromAiApi: draft!.fromAiApi,
                      fallbackReason: draft!.fallbackReason,
                    ),
                    const SizedBox(height: 10),
                    _PreviewBlock(
                      p: p,
                      label: 'Title',
                      text: draft!.title,
                    ),
                    _PreviewBlock(
                      p: p,
                      label: 'Specific Learning Outcomes',
                      text: draft!.specificLearningOutcomes,
                    ),
                    if (draft!.keyInquiryQuestions.isNotEmpty)
                      _PreviewBlock(
                        p: p,
                        label: 'Key Inquiry Questions',
                        text: draft!.keyInquiryQuestions
                            .map((q) => '- $q')
                            .join('\n'),
                      ),
                    _PreviewBlock(
                      p: p,
                      label: 'Learning Experiences',
                      text: draft!.learningExperiences,
                    ),
                    _PreviewBlock(
                      p: p,
                      label: 'Assessment Activity / Assignment',
                      text: draft!.assessmentActivity,
                    ),
                    _PreviewBlock(
                      p: p,
                      label: 'Reflection Prompt',
                      text: draft!.reflectionPrompt,
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: loading ? null : () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: draft == null || loading
                  ? null
                  : () => Navigator.of(dialogCtx).pop(draft),
              child: const Text('Apply to Form'),
            ),
          ],
        );
      },
    ),
  );
  focusCtrl.dispose();
  return result;
}

Future<AiDiaryAssignmentDraft?> showAiDiaryDraftDialog({
  required BuildContext context,
  required String classroomLabel,
  required String subjectName,
  String? strandTitle,
  String? substrandTitle,
  required bool isClassBroadcast,
}) async {
  final focusCtrl = TextEditingController();
  AiDiaryAssignmentDraft? draft;
  var loading = false;

  final result = await showDialog<AiDiaryAssignmentDraft>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final p = ctx.schola;
        Future<void> runDraft() async {
          setModalState(() => loading = true);
          final generated = await ScholaAiAssistantService.draftDiaryAssignment(
            classroomLabel: classroomLabel,
            subjectName: subjectName,
            strandTitle: strandTitle,
            substrandTitle: substrandTitle,
            teacherFocus: focusCtrl.text,
            isClassBroadcast: isClassBroadcast,
          );
          if (!ctx.mounted) return;
          setModalState(() {
            draft = generated;
            loading = false;
          });
        }

        return AlertDialog(
          title: Row(
            children: [
              Icon(Icons.auto_awesome_outlined, size: 20, color: p.primary),
              const SizedBox(width: 8),
              const Expanded(child: Text('Draft Homework / Diary Note')),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '$classroomLabel · $subjectName${substrandTitle != null && substrandTitle.isNotEmpty ? ' · $substrandTitle' : ''}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: focusCtrl,
                    enabled: !loading,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'What should learners do?',
                      hintText:
                          'e.g. Complete 5 word problems on fractions and bring signed book',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.tonalIcon(
                      onPressed: loading ? null : runDraft,
                      icon: loading
                          ? const ScholaLottieLoader(size: 16)
                          : const Icon(Icons.auto_awesome_outlined, size: 16),
                      label: Text(
                        loading
                            ? 'Drafting...'
                            : (draft == null
                                  ? 'Generate Preview'
                                  : 'Regenerate'),
                      ),
                    ),
                  ),
                  if (draft != null) ...[
                    const SizedBox(height: 12),
                    _DraftSourceBadge(
                      p: p,
                      fromAiApi: draft!.fromAiApi,
                      fallbackReason: draft!.fallbackReason,
                    ),
                    const SizedBox(height: 10),
                    _PreviewBlock(
                      p: p,
                      label: 'Homework / Assignment Summary',
                      text: draft!.homeworkSummary,
                    ),
                    if (draft!.cslActivity.isNotEmpty)
                      _PreviewBlock(
                        p: p,
                        label: 'Home / CSL Activity',
                        text: draft!.cslActivity,
                      ),
                    _PreviewBlock(
                      p: p,
                      label: 'Parent / Guardian Note',
                      text: draft!.teacherNote,
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: loading ? null : () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: draft == null || loading
                  ? null
                  : () => Navigator.of(dialogCtx).pop(draft),
              child: const Text('Apply to Form'),
            ),
          ],
        );
      },
    ),
  );
  focusCtrl.dispose();
  return result;
}

Future<AiAssessmentCommentDraft?> showAiAssessmentCommentDialog({
  required BuildContext context,
  required String subjectName,
  required String substrandTitle,
  required MasteryLevel mastery,
  required int scorePercent,
  String? rubricDescriptor,
}) async {
  final hintCtrl = TextEditingController();
  AiAssessmentCommentDraft? draft;
  var loading = false;

  final result = await showDialog<AiAssessmentCommentDraft>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final p = ctx.schola;
        Future<void> runDraft() async {
          setModalState(() => loading = true);
          final generated =
              await ScholaAiAssistantService.draftAssessmentComment(
            subjectName: subjectName,
            substrandTitle: substrandTitle,
            mastery: mastery,
            scorePercent: scorePercent,
            rubricDescriptor: rubricDescriptor,
            teacherHint: hintCtrl.text,
          );
          if (!ctx.mounted) return;
          setModalState(() {
            draft = generated;
            loading = false;
          });
        }

        return AlertDialog(
          title: Row(
            children: [
              Icon(Icons.auto_awesome_outlined, size: 20, color: p.primary),
              const SizedBox(width: 8),
              const Expanded(child: Text('Draft Assessment Observation')),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '$subjectName · $substrandTitle · ${mastery.shortCode} ($scorePercent%)',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'No learner name is sent to AI.',
                    style: TextStyle(fontSize: 11.5, color: p.textMuted),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: hintCtrl,
                    enabled: !loading,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Optional Evidence / Observation Hint',
                      hintText:
                          'e.g. Accurate method but rushed final simplification',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: FilledButton.tonalIcon(
                      onPressed: loading ? null : runDraft,
                      icon: loading
                          ? const ScholaLottieLoader(size: 16)
                          : const Icon(Icons.auto_awesome_outlined, size: 16),
                      label: Text(
                        loading
                            ? 'Drafting...'
                            : (draft == null
                                  ? 'Generate Preview'
                                  : 'Regenerate'),
                      ),
                    ),
                  ),
                  if (draft != null) ...[
                    const SizedBox(height: 12),
                    _DraftSourceBadge(
                      p: p,
                      fromAiApi: draft!.fromAiApi,
                      fallbackReason: draft!.fallbackReason,
                    ),
                    const SizedBox(height: 10),
                    _PreviewBlock(
                      p: p,
                      label: 'Observation',
                      text: draft!.comment,
                    ),
                    _PreviewBlock(
                      p: p,
                      label: 'Suggested Next Step',
                      text: draft!.suggestedNextStep,
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: loading ? null : () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: draft == null || loading
                  ? null
                  : () => Navigator.of(dialogCtx).pop(draft),
              child: const Text('Apply to Form'),
            ),
          ],
        );
      },
    ),
  );
  hintCtrl.dispose();
  return result;
}

Future<void> showAdminAiActionPlanDialog({
  required BuildContext context,
  required WidgetRef ref,
  required AdminBriefingReport report,
}) async {
  var activeTab = 'tasks';
  var tasks = ScholaAiAssistantService.buildTasksFromBriefing(report);
  var refining = false;
  var refinedFromAi = false;
  String? notice;

  var loadingTimetable = false;
  String? selectedAbsentTeacherId;
  String? selectedDay;
  String? applyingSlotId;

  await showDialog<void>(
    context: context,
    builder: (dialogCtx) => Consumer(
      builder: (consumerCtx, modalRef, _) {
        final ecs = modalRef.watch(schoolEcsProvider);
        final notifier = modalRef.read(schoolEcsProvider.notifier);

        if (selectedAbsentTeacherId == null && ecs.teachers.isNotEmpty) {
          selectedAbsentTeacherId = ecs.teachers.first.id;
        }
        final availableDays = <String>{
          for (final s in ecs.activeYearTimetableSlots) s.day,
        }.toList()
          ..sort();
        if (selectedDay != null && !availableDays.contains(selectedDay)) {
          selectedDay = null;
        }

        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final p = ctx.schola;

            Future<void> refineWithAi() async {
              setModalState(() {
                refining = true;
                notice = null;
              });
              final res =
                  await ScholaAiAssistantService.refineActionTasksWithAi(tasks);
              if (!ctx.mounted) return;
              setModalState(() {
                tasks = res.tasks;
                refinedFromAi = res.fromAiApi;
                notice = res.notice;
                refining = false;
              });
            }

            Future<void> copyChecklist() async {
              final text = tasks
                  .map(
                    (t) =>
                        '[${t.completed ? 'x' : ' '}] ${t.title} (${t.ownerHint}) - ${t.details}',
                  )
                  .join('\n');
              await Clipboard.setData(ClipboardData(text: text));
              if (context.mounted) {
                showActionSnackBar(
                  context,
                  kind: ActionFeedbackKind.success,
                  message: 'Copied ${tasks.length} action task(s) to clipboard.',
                );
              }
            }

            Future<void> loadTimetableForCover() async {
              setModalState(() => loadingTimetable = true);
              try {
                await Future.wait([
                  notifier.ensureCatalogLoaded(),
                  notifier.ensureTimetableLoaded(),
                ]);
              } finally {
                if (ctx.mounted) {
                  setModalState(() => loadingTimetable = false);
                }
              }
            }

            final matchingSlots = selectedAbsentTeacherId == null
                ? const <TimetableSlotEntity>[]
                : (ecs.activeYearTimetableSlots
                    .where(
                      (s) =>
                          s.isTeachingBlock &&
                          s.teacherId == selectedAbsentTeacherId &&
                          (selectedDay == null || s.day == selectedDay),
                    )
                    .toList()
                  ..sort((a, b) {
                    final dCmp = a.day.compareTo(b.day);
                    if (dCmp != 0) return dCmp;
                    return a.period.compareTo(b.period);
                  }));

            return AlertDialog(
              title: Row(
                children: [
                  Icon(Icons.checklist_outlined, size: 20, color: p.primary),
                  const SizedBox(width: 8),
                  const Expanded(child: Text('Action Plan & Cover Finder')),
                ],
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 640, maxHeight: 540),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ScholaSegmentedSwitch<String>(
                      selected: activeTab,
                      compact: true,
                      onChanged: (next) {
                        setModalState(() => activeTab = next);
                        if (next == 'cover' &&
                            !ecs.isScopeLoaded('timetable:ALL')) {
                          loadTimetableForCover();
                        }
                      },
                      options: const [
                        ScholaSegmentOption(
                          value: 'tasks',
                          label: 'Action Checklist',
                          icon: Icons.task_alt_outlined,
                        ),
                        ScholaSegmentOption(
                          value: 'cover',
                          label: 'Quick Cover Finder',
                          icon: Icons.swap_horiz_outlined,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Flexible(
                      child: SingleChildScrollView(
                        child: activeTab == 'tasks'
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    alignment: WrapAlignment.spaceBetween,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      ScholaBadge(
                                        label: refinedFromAi
                                            ? 'Refined by Gemini'
                                            : 'From Briefing Alerts',
                                        foreground: refinedFromAi
                                            ? p.primary
                                            : p.textSecondary,
                                        background: refinedFromAi
                                            ? p.primarySoftBg
                                            : p.surfaceMuted,
                                        borderColor: refinedFromAi
                                            ? p.primarySoftBorder
                                            : p.border,
                                      ),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        children: [
                                          OutlinedButton.icon(
                                            onPressed: tasks.isEmpty
                                                ? null
                                                : copyChecklist,
                                            icon: const Icon(
                                              Icons.copy_outlined,
                                              size: 14,
                                            ),
                                            label: const Text('Copy List'),
                                          ),
                                          FilledButton.tonalIcon(
                                            onPressed:
                                                refining || tasks.isEmpty
                                                    ? null
                                                    : refineWithAi,
                                            icon: refining
                                                ? const ScholaLottieLoader(
                                                    size: 14,
                                                  )
                                                : const Icon(
                                                    Icons.auto_awesome_outlined,
                                                    size: 14,
                                                  ),
                                            label: Text(
                                              refining
                                                  ? 'Refining...'
                                                  : 'Refine with AI',
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                  if (notice != null) ...[
                                    const SizedBox(height: 8),
                                    Text(
                                      notice!,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: p.warning,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                  const SizedBox(height: 10),
                                  if (tasks.isEmpty)
                                    Text(
                                      'No urgent briefing alerts to convert into tasks right now.',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: p.textSecondary,
                                      ),
                                    )
                                  else
                                    ...tasks.asMap().entries.map((entry) {
                                      final idx = entry.key;
                                      final task = entry.value;
                                      return Container(
                                        margin: const EdgeInsets.only(bottom: 8),
                                        padding: const EdgeInsets.all(10),
                                        decoration: BoxDecoration(
                                          color: task.completed
                                              ? p.successSoftBg
                                              : p.surfaceSubtle,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(
                                            color: task.completed
                                                ? p.successBorder
                                                : p.border,
                                          ),
                                        ),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Checkbox(
                                              value: task.completed,
                                              onChanged: (v) {
                                                setModalState(() {
                                                  tasks = [
                                                    ...tasks.sublist(0, idx),
                                                    task.copyWith(
                                                      completed: v ?? false,
                                                    ),
                                                    ...tasks.sublist(idx + 1),
                                                  ];
                                                });
                                              },
                                            ),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    task.title,
                                                    style: TextStyle(
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      decoration: task.completed
                                                          ? TextDecoration
                                                              .lineThrough
                                                          : null,
                                                      color: p.textPrimary,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    'Owner: ${task.ownerHint}',
                                                    style: TextStyle(
                                                      fontSize: 11.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: p.primary,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 3),
                                                  Text(
                                                    task.details,
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      color: p.textSecondary,
                                                      height: 1.35,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            TextButton(
                                              onPressed: () {
                                                Navigator.of(dialogCtx).pop();
                                                PortalNavigator.go(
                                                  context,
                                                  task.targetRoute,
                                                );
                                              },
                                              child: const Text('Open'),
                                            ),
                                          ],
                                        ),
                                      );
                                    }),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Text(
                                    'Pick a teacher to view their scheduled lessons and assign a clash-free substitute. Nothing changes until you click Assign Cover.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                  const SizedBox(height: 10),
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 10,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      SizedBox(
                                        width: 240,
                                        child: DropdownButtonFormField<String>(
                                          key: ValueKey(
                                            (
                                              'cover_teacher',
                                              selectedAbsentTeacherId,
                                            ),
                                          ),
                                          initialValue: ecs.teachers.any(
                                            (t) =>
                                                t.id == selectedAbsentTeacherId,
                                          )
                                              ? selectedAbsentTeacherId
                                              : null,
                                          isExpanded: true,
                                          decoration: const InputDecoration(
                                            labelText: 'Absent Teacher',
                                            border: OutlineInputBorder(),
                                            isDense: true,
                                          ),
                                          items: ecs.teachers
                                              .map(
                                                (t) => DropdownMenuItem(
                                                  value: t.id,
                                                  child: Text(
                                                    t.name,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                  ),
                                                ),
                                              )
                                              .toList(),
                                          onChanged: (v) => setModalState(
                                            () => selectedAbsentTeacherId = v,
                                          ),
                                        ),
                                      ),
                                      SizedBox(
                                        width: 150,
                                        child: DropdownButtonFormField<String?>(
                                          key: ValueKey(
                                            ('cover_day', selectedDay),
                                          ),
                                          initialValue: selectedDay,
                                          isExpanded: true,
                                          decoration: const InputDecoration(
                                            labelText: 'Day Filter',
                                            border: OutlineInputBorder(),
                                            isDense: true,
                                          ),
                                          items: [
                                            const DropdownMenuItem<String?>(
                                              value: null,
                                              child: Text('All Days'),
                                            ),
                                            ...availableDays.map(
                                              (d) => DropdownMenuItem<String?>(
                                                value: d,
                                                child: Text(d),
                                              ),
                                            ),
                                          ],
                                          onChanged: (v) => setModalState(
                                            () => selectedDay = v,
                                          ),
                                        ),
                                      ),
                                      OutlinedButton.icon(
                                        onPressed: loadingTimetable
                                            ? null
                                            : loadTimetableForCover,
                                        icon: const Icon(
                                          Icons.refresh,
                                          size: 14,
                                        ),
                                        label: const Text('Load Timetable'),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 12),
                                  if (loadingTimetable)
                                    const Padding(
                                      padding:
                                          EdgeInsets.symmetric(vertical: 20),
                                      child: Center(
                                        child: ScholaLottieLoader(size: 36),
                                      ),
                                    )
                                  else if (matchingSlots.isEmpty)
                                    Text(
                                      ecs.activeYearTimetableSlots.isEmpty
                                          ? 'Timetable slots are not loaded yet. Click Load Timetable above.'
                                          : 'No scheduled teaching slots found for this teacher and filter.',
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        color: p.textSecondary,
                                      ),
                                    )
                                  else
                                    ...matchingSlots.map((slot) {
                                      final clsName = ecs.classrooms
                                              .where(
                                                (c) => c.id == slot.classroomId,
                                              )
                                              .firstOrNull
                                              ?.name ??
                                          slot.classroomId;
                                      final subjName = ecs.subjects
                                              .where(
                                                (s) => s.id == slot.subjectId,
                                              )
                                              .firstOrNull
                                              ?.name ??
                                          slot.subjectId;
                                      final currentCover = slot
                                              .hasSubstituteCover
                                          ? ecs.teachers
                                              .where(
                                                (t) =>
                                                    t.id ==
                                                    slot.substituteTeacherId,
                                              )
                                              .firstOrNull
                                              ?.name
                                          : null;
                                      final candidates =
                                          ScholaAiAssistantService
                                              .findClashFreeSubstitutes(
                                        state: ecs,
                                        slot: slot,
                                      );
                                      final top = candidates.take(3).toList();
                                      return Container(
                                        margin:
                                            const EdgeInsets.only(bottom: 10),
                                        padding: const EdgeInsets.all(12),
                                        decoration: BoxDecoration(
                                          color: p.surfaceSubtle,
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          border: Border.all(color: p.border),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Wrap(
                                              spacing: 8,
                                              runSpacing: 4,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                Text(
                                                  '${slot.day} P${slot.period} (${slot.timeRange}) · $clsName',
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w700,
                                                    color: p.textPrimary,
                                                  ),
                                                ),
                                                Text(
                                                  subjName,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: p.textSecondary,
                                                  ),
                                                ),
                                                if (currentCover != null)
                                                  ScholaBadge(
                                                    label:
                                                        'Covered: $currentCover',
                                                    foreground: p.warning,
                                                    background: p.warningSoftBg,
                                                    borderColor:
                                                        p.warningBorder,
                                                  ),
                                              ],
                                            ),
                                            const SizedBox(height: 8),
                                            if (top.isEmpty)
                                              Text(
                                                'No clash-free substitute available during this period.',
                                                style: TextStyle(
                                                  fontSize: 11.8,
                                                  color: p.danger,
                                                ),
                                              )
                                            else
                                              Wrap(
                                                spacing: 8,
                                                runSpacing: 6,
                                                children: top.map((c) {
                                                  final isCurrent =
                                                      slot.substituteTeacherId ==
                                                          c.teacher.id;
                                                  final busy =
                                                      applyingSlotId == slot.id;
                                                  return OutlinedButton(
                                                    onPressed: isCurrent || busy
                                                        ? null
                                                        : () async {
                                                            setModalState(
                                                              () =>
                                                                  applyingSlotId =
                                                                      slot.id,
                                                            );
                                                            final err =
                                                                await notifier
                                                                    .upsertTimetableSlot(
                                                              slot.copyWith(
                                                                substituteTeacherId:
                                                                    c.teacher.id,
                                                                substituteNote:
                                                                    'Assigned via Quick Cover Finder',
                                                              ),
                                                              ignoreSlotId:
                                                                  slot.id,
                                                            );
                                                            if (ctx.mounted) {
                                                              setModalState(
                                                                () =>
                                                                    applyingSlotId =
                                                                        null,
                                                              );
                                                            }
                                                            if (context
                                                                .mounted) {
                                                              showActionSnackBar(
                                                                context,
                                                                kind: err == null
                                                                    ? ActionFeedbackKind
                                                                        .success
                                                                    : ActionFeedbackKind
                                                                        .error,
                                                                message: err ??
                                                                    'Assigned ${c.teacher.name} to cover ${slot.day} P${slot.period} ($clsName).',
                                                              );
                                                            }
                                                          },
                                                    child: Text(
                                                      '${c.teacher.name}${c.teachesSameSubject ? ' (Same subject)' : ''} · ${c.dailyTeachingLoad} today',
                                                      style: const TextStyle(
                                                        fontSize: 11.5,
                                                      ),
                                                    ),
                                                  );
                                                }).toList(),
                                              ),
                                          ],
                                        ),
                                      );
                                    }),
                                ],
                              ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                FilledButton(
                  onPressed: () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Close'),
                ),
              ],
            );
          },
        );
      },
    ),
  );
}

class _DraftSourceBadge extends StatelessWidget {
  const _DraftSourceBadge({
    required this.p,
    required this.fromAiApi,
    this.fallbackReason,
  });

  final ScholaPalette p;
  final bool fromAiApi;
  final String? fallbackReason;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        ScholaBadge(
          label: fromAiApi ? 'Gemini AI Draft' : 'Local Draft Template',
          foreground: fromAiApi ? p.primary : p.textSecondary,
          background: fromAiApi ? p.primarySoftBg : p.surfaceMuted,
          borderColor: fromAiApi ? p.primarySoftBorder : p.border,
        ),
        if (!fromAiApi &&
            fallbackReason != null &&
            fallbackReason!.trim().isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            fallbackReason!,
            style: TextStyle(fontSize: 11, color: p.textMuted),
          ),
        ],
      ],
    );
  }
}

class _PreviewBlock extends StatelessWidget {
  const _PreviewBlock({
    required this.p,
    required this.label,
    required this.text,
  });

  final ScholaPalette p;
  final String label;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: p.surfaceSubtle,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: p.textMuted,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            text,
            style: TextStyle(
              fontSize: 12.5,
              color: p.textPrimary,
              height: 1.38,
            ),
          ),
        ],
      ),
    );
  }
}
