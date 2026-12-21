import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../app/router.dart';
import '../../../core/ecs/dynamic_field_factory.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/teacher_scope.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/lottie_loading_widgets.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../domain/cbe_curriculum_reference.dart';
import '../domain/diary_entry.dart';
import 'diary_dialogs.dart';

class SchoolDiaryPage extends ConsumerStatefulWidget {
  const SchoolDiaryPage({super.key});

  @override
  ConsumerState<SchoolDiaryPage> createState() => _SchoolDiaryPageState();
}

class _SchoolDiaryPageState extends ConsumerState<SchoolDiaryPage>
    with BusyActionMixin {
  String _selectedClassroomId = 'all';
  String _selectedCompetency = 'all';
  String _ackFilter = 'all'; // all | pending | signed
  bool _initialLoading = true;
  bool _pageDataLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadDiaryData();
    });
  }

  Future<void> _loadDiaryData({
    String? classroomId,
    bool forceRefresh = false,
  }) async {
    if (!_initialLoading && mounted) {
      setState(() => _pageDataLoading = true);
    }
    try {
      final cleanClass =
          (classroomId == null || classroomId == 'all') ? null : classroomId;
      final notifier = ref.read(schoolEcsProvider.notifier);
      await Future.wait([
        notifier.ensureLearnersLoaded(
          classroomId: cleanClass,
          forceRefresh: forceRefresh,
        ),
        notifier.ensureExitedLearnersLoaded(forceRefresh: forceRefresh),
        notifier.ensureSchemesLoaded(
          classroomId: cleanClass,
          forceRefresh: forceRefresh,
        ),
        notifier.ensureDiaryLoaded(
          classroomId: cleanClass,
          forceRefresh: forceRefresh,
        ),
      ]);
    } finally {
      if (mounted) {
        setState(() {
          _initialLoading = false;
          _pageDataLoading = false;
        });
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
    final visibleClassrooms = scope.visibleClassrooms(ecs);
    final effectiveClassroomId = (_selectedClassroomId == 'all' ||
            visibleClassrooms.any((c) => c.id == _selectedClassroomId))
        ? _selectedClassroomId
        : 'all';
    final teacherId = role == PortalRole.teacher
        ? (scope.resolvedTeacherId ?? '')
        : (user?.teacherId ?? ecs.teachers.firstOrNull?.id ?? '');
    final canTeacherLog = role == PortalRole.admin ||
        (role == PortalRole.teacher &&
            scope.hasTeacherProfile &&
            visibleClassrooms.isNotEmpty);

    final diaryFields = ecs.dynamicFields
        .where(
          (f) => f.targetEntityType == EntityType.diaryEntry && f.isVisibleTo(role),
        )
        .toList();

    final yearDiary = ecs.activeYearDiaryEntries;
    final yearStrands = ecs.strands;
    final yearSubstrands = ecs.substrands;

    final scopedEntries = role == PortalRole.parent
        ? yearDiary
            .where((d) => user?.linkedLearnerIds.contains(d.learnerId) ?? false)
            .toList()
        : (role == PortalRole.teacher
            ? yearDiary.where((d) => scope.canViewDiaryEntry(d, ecs)).toList()
            : yearDiary);

    final filtered = scopedEntries.where((entry) {
      if (effectiveClassroomId != 'all' &&
          entry.classroomId != effectiveClassroomId) {
        return false;
      }
      if (_selectedCompetency != 'all' &&
          curriculumTagCodeFor(
                ecs.curriculumTags,
                CurriculumTagKind.competency,
                entry.coreCompetency,
              ) !=
              _selectedCompetency) {
        return false;
      }
      if (_ackFilter == 'pending' && entry.parentAcknowledged) {
        return false;
      }
      if (_ackFilter == 'signed' && !entry.parentAcknowledged) {
        return false;
      }
      return true;
    }).toList();

    final pendingCount =
        scopedEntries.where((e) => !e.parentAcknowledged).length;

    final showPageOverlay =
        _initialLoading || _pageDataLoading || ecs.hasAnyLoadingScope;

    return ScholaPageContainer(
      children: [
        ScholaLoadingOverlay(
          isLoading: showPageOverlay,
          message: 'Loading school diary...',
          subtitle:
              'Syncing homework tasks, CBE competencies, and parent sign-offs...',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScholaSectionHeader(
          title: 'CBE School Diary & Home-Link Log (${ecs.activeAcademicYear})',
          subtitle: role == PortalRole.parent
              ? 'KICD CBE-aligned homework, Community Service Learning (CSL), and PE&E guardian sign-off ($pendingCount pending).'
              : 'Aligned to KICD BECF competencies, core values, PCIs, CSL home tasks, and guardian sign-off for ${ecs.activeAcademicYear}.',
          actions: [
            OutlinedButton.icon(
              onPressed: () => _showKicdGuideDialog(context),
              icon: const Icon(Icons.menu_book_outlined, size: 16),
              label: const Text('KICD CBE Guide'),
            ),
            if (role == PortalRole.admin)
              OutlinedButton.icon(
                onPressed: isBusy
                    ? null
                    : () => showAddDiaryFieldDialog(context: context, ref: ref),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Custom Field'),
              ),
            if (role != PortalRole.parent) ...[
              OutlinedButton.icon(
                onPressed: isBusy || !canTeacherLog || teacherId.isEmpty
                    ? null
                    : () => showBroadcastDiaryDialog(
                          context: context,
                          ref: ref,
                          role: role,
                          teacherId: teacherId,
                        ),
                icon: const Icon(Icons.campaign_outlined, size: 16),
                label: const Text('Broadcast to Class'),
              ),
              FilledButton.icon(
                onPressed: isBusy || !canTeacherLog || teacherId.isEmpty
                    ? null
                    : () => showDiaryEntryDialog(
                          context: context,
                          ref: ref,
                          role: role,
                          teacherId: teacherId,
                        ),
                icon: const Icon(Icons.edit_note, size: 16),
                label: const Text('Log CBE Entry'),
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
              SizedBox(
                width: 210,
                child: ScholaLottieDropdownField(
                  isLoading:
                      ecs.hasAnyLoadingScope && visibleClassrooms.isEmpty,
                  labelText: 'Classroom',
                  loadingMessage: 'Loading classrooms...',
                  child: DropdownButtonFormField<String>(
                    key: ValueKey((
                      'diary_cls_filter',
                      effectiveClassroomId,
                      visibleClassrooms.length,
                    )),
                    initialValue: effectiveClassroomId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Classroom'),
                    items: [
                      DropdownMenuItem(
                        value: 'all',
                        child: Text(
                          role == PortalRole.teacher
                              ? 'All My Classes'
                              : 'All Classrooms',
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
                      final next = v ?? 'all';
                      setState(() => _selectedClassroomId = next);
                      _loadDiaryData(classroomId: next);
                    },
                  ),
                ),
              ),
              SizedBox(
                width: 240,
                child: DropdownButtonFormField<String>(
                  key: ValueKey(('diary_comp_filter', _selectedCompetency)),
                  initialValue: _selectedCompetency,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'KICD Core Competency',
                  ),
                  items: [
                    const DropdownMenuItem(value: 'all', child: Text('All Competencies')),
                    ...effectiveCurriculumTags(
                      ecs.curriculumTags,
                      CurriculumTagKind.competency,
                    ).map(
                      (c) => DropdownMenuItem(
                        value: c.code,
                        child: Text(c.name, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  onChanged: (v) =>
                      setState(() => _selectedCompetency = v ?? 'all'),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ScholaSegmentedSwitch<String>(
                  selected: _ackFilter,
                  onChanged: (v) => setState(() => _ackFilter = v),
                  options: const [
                    ScholaSegmentOption(value: 'all', label: 'All'),
                    ScholaSegmentOption(
                      value: 'pending',
                      label: 'Pending Sign-off',
                    ),
                    ScholaSegmentOption(value: 'signed', label: 'Signed'),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ScholaTabLoadingGate(
          tabKey: 'diary_$_ackFilter',
          loadingMessage: _ackFilterLoadingMessage(_ackFilter),
          isDataLoading: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (filtered.isEmpty)
          ScholaEmptyState(
            icon: Icons.book_outlined,
            title: scopedEntries.isEmpty
                ? (role == PortalRole.teacher && visibleClassrooms.isEmpty
                    ? 'No homeroom class assigned'
                    : 'No diary entries yet')
                : 'No matching diary entries',
            message: scopedEntries.isEmpty
                ? (role == PortalRole.parent
                    ? 'Teachers have not logged any CBE diary entries for your linked children yet.'
                    : (role == PortalRole.teacher && visibleClassrooms.isEmpty
                        ? 'Your teacher profile is not assigned as class teacher for any stream yet.'
                        : 'Log a CBE homework task or home-link activity to share with families.'))
                : 'Try adjusting your classroom, competency, or sign-off filter.',
            action: (effectiveClassroomId != 'all' ||
                    _selectedCompetency != 'all' ||
                    _ackFilter != 'all')
                ? OutlinedButton.icon(
                    onPressed: () {
                      setState(() {
                        _selectedClassroomId = 'all';
                        _selectedCompetency = 'all';
                        _ackFilter = 'all';
                      });
                    },
                    icon: const Icon(Icons.filter_alt_off_outlined, size: 15),
                    label: const Text('Clear Filters'),
                  )
                : (canTeacherLog &&
                        role != PortalRole.parent &&
                        teacherId.isNotEmpty
                    ? FilledButton.icon(
                        onPressed: () => showDiaryEntryDialog(
                          context: context,
                          ref: ref,
                          role: role,
                          teacherId: teacherId,
                        ),
                        icon: const Icon(Icons.edit_note, size: 16),
                        label: const Text('Log CBE Entry'),
                      )
                    : null),
          )
        else
          ...filtered.map((entry) {
            final learner = ecs.findAnyLearnerById(entry.learnerId);
            final teacher =
                ecs.teachers.where((t) => t.id == entry.teacherId).firstOrNull;
            final classroom =
                ecs.classrooms.where((c) => c.id == entry.classroomId).firstOrNull;
            final subject =
                ecs.subjects.where((s) => s.id == entry.subjectId).firstOrNull;
            final strand =
                yearStrands.where((s) => s.id == entry.strandId).firstOrNull;
            final substrand =
                yearSubstrands.where((s) => s.id == entry.substrandId).firstOrNull;

            return ScholaCard(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${entry.date} · ${classroom?.name ?? entry.classroomId} · ${teacher?.name ?? entry.teacherId}',
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textMuted,
                              ),
                            ),
                            const SizedBox(height: 2),
                            InkWell(
                              onTap: learner == null
                                  ? null
                                  : () => PortalNavigator.go(
                                        context,
                                        '/learners/${learner.id}',
                                      ),
                              child: Text(
                                learner?.name ?? entry.learnerId,
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: p.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (role == PortalRole.parent)
                        FilledButton(
                          style: entry.parentAcknowledged
                              ? FilledButton.styleFrom(
                                  backgroundColor: p.successSoftBg,
                                  foregroundColor: p.success,
                                  side: BorderSide(color: p.successBorder),
                                )
                              : null,
                          onPressed: isBusy
                              ? null
                              : () => _handleParentSignOff(context, entry),
                          child: Text(
                            isBusy
                                ? 'Saving...'
                                : (entry.parentAcknowledged
                                    ? 'Acknowledged'
                                    : 'Sign Off (PE&E)'),
                          ),
                        )
                      else
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ScholaBadge(
                              label: entry.parentAcknowledged
                                  ? 'Parent Signed'
                                  : 'Awaiting Sign-off',
                              foreground:
                                  entry.parentAcknowledged ? p.success : p.warning,
                              background: entry.parentAcknowledged
                                  ? p.successSoftBg
                                  : p.warningSoftBg,
                              borderColor: entry.parentAcknowledged
                                  ? p.successBorder
                                  : p.warningBorder,
                            ),
                            if (role == PortalRole.admin ||
                                scope.canViewDiaryEntry(entry, ecs)) ...[
                              const SizedBox(width: 4),
                              IconButton(
                                tooltip: 'Delete Diary Entry',
                                visualDensity: VisualDensity.compact,
                                icon: Icon(
                                  Icons.delete_outline,
                                  size: 17,
                                  color: p.danger,
                                ),
                                onPressed: isBusy
                                    ? null
                                    : () => _confirmDeleteDiaryEntry(
                                          context,
                                          entry,
                                        ),
                              ),
                            ],
                          ],
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (subject != null)
                        ScholaBadge(
                          label: subject.name +
                              (strand != null ? ' · ${strand.code}' : '') +
                              (substrand != null ? ' (${substrand.title})' : ''),
                          background: p.primarySoftBg,
                          foreground: p.primary,
                          borderColor: p.primarySoftBorder,
                        ),
                      if (entry.coreCompetency != null &&
                          entry.coreCompetency!.isNotEmpty)
                        ScholaBadge(
                          label:
                              'Competency: ${formatCurriculumTagName(entry.coreCompetency, ecs.curriculumTags, CurriculumTagKind.competency)}',
                          background: p.indigoSoftBg,
                          foreground: p.indigo,
                          borderColor: p.indigoSoftBorder,
                        ),
                      if (entry.coreValue != null &&
                          entry.coreValue!.isNotEmpty)
                        ScholaBadge(
                          label:
                              'Value: ${formatCurriculumTagName(entry.coreValue, ecs.curriculumTags, CurriculumTagKind.coreValue)}',
                          background: p.successSoftBg,
                          foreground: p.success,
                          borderColor: p.successBorder,
                        ),
                      if (entry.pciFocus != null && entry.pciFocus!.isNotEmpty)
                        ScholaBadge(
                          label:
                              'PCI: ${formatCurriculumTagName(entry.pciFocus, ecs.curriculumTags, CurriculumTagKind.pci)}',
                          background: p.warningSoftBg,
                          foreground: p.warning,
                          borderColor: p.warningBorder,
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Learning Task: ${entry.homeworkSummary}',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                  if (entry.cslActivity != null &&
                      entry.cslActivity!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.surfaceSubtle,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.border),
                      ),
                      child: Text(
                        'CSL / Home Practical Activity: ${entry.cslActivity}',
                        style: TextStyle(
                          fontSize: 12,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                  ],
                  if (entry.teacherNote.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(
                      'Teacher Observation: ${entry.teacherNote}',
                      style: TextStyle(
                        fontSize: 12,
                        color: p.textSecondary,
                      ),
                    ),
                  ],
                  if (entry.parentComment != null &&
                      entry.parentComment!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: p.successSoftBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.successBorder),
                      ),
                      child: Text(
                        'Guardian PE&E Note${entry.acknowledgedAt != null ? ' (${entry.acknowledgedAt})' : ''}: ${entry.parentComment}',
                        style: TextStyle(
                          fontSize: 12,
                          color: p.success,
                        ),
                      ),
                    ),
                  ],
                  DynamicFieldReadout(
                    fields: diaryFields,
                    values: entry.customFields,
                    role: role,
                  ),
                ],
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

  String _ackFilterLoadingMessage(String filter) {
    switch (filter) {
      case 'pending':
        return 'Loading pending guardian sign-offs...';
      case 'signed':
        return 'Loading acknowledged diary entries...';
      default:
        return 'Loading all school diary entries...';
    }
  }

  Future<void> _confirmDeleteDiaryEntry(
    BuildContext context,
    DiaryEntryEntity entry,
  ) async {
    final p = context.schola;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Delete Diary Entry?'),
        content: Text(
          'Remove diary entry "${entry.homeworkSummary}" from ${entry.effectiveAcademicYear}?',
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
    if (confirmed != true || !context.mounted) return;
    await runLockedAction(() async {
      await ref.read(schoolEcsProvider.notifier).deleteDiaryEntry(
            entry.id,
            academicYear: entry.effectiveAcademicYear,
          );
      if (!context.mounted) return;
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.info,
        message: 'Removed diary entry from ${entry.effectiveAcademicYear}.',
      );
    });
  }

  Future<void> _handleParentSignOff(
    BuildContext context,
    DiaryEntryEntity entry,
  ) async {
    if (entry.parentAcknowledged) {
      await runLockedAction(() async {
        await ref
            .read(schoolEcsProvider.notifier)
            .toggleDiaryAcknowledgment(entry.id);
        if (!context.mounted) {
          return;
        }
        showActionSnackBar(
          context,
          kind: ActionFeedbackKind.info,
          message: 'Diary sign-off reopened.',
        );
      });
      return;
    }

    final commentCtrl = TextEditingController(text: entry.parentComment ?? '');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        final dp = dialogCtx.schola;
        return AlertDialog(
          title: const Text('Guardian PE&E Diary Sign-Off'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Confirm review of "${entry.homeworkSummary}"',
                  style: TextStyle(fontSize: 13, color: dp.textSecondary),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: commentCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Home Observation / PE&E Feedback (Optional)',
                    hintText: 'e.g. Completed reading aloud & kitchen measuring cleanly.',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: const Text('Sign Off Diary'),
            ),
          ],
        );
      },
    );

    if (confirmed != true || !context.mounted) {
      return;
    }

    await runLockedAction(() async {
      await ref.read(schoolEcsProvider.notifier).toggleDiaryAcknowledgment(
            entry.id,
            parentComment: commentCtrl.text,
          );
      if (!context.mounted) {
        return;
      }
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.success,
        message: 'CBE diary signed off with guardian acknowledgment.',
      );
    });
  }

  void _showKicdGuideDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) {
        final dp = ctx.schola;
        final tags = ref.read(schoolEcsProvider).curriculumTags;
        String tagNames(CurriculumTagKind kind) => effectiveCurriculumTags(
              tags,
              kind,
            ).map((t) => t.name).join(' · ');
        return AlertDialog(
          title: const Text('KICD BECF Competency-Based Education Guide'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Source Framework: Kenya Institute of Curriculum Development (kicd.ac.ke) Basic Education Curriculum Framework (BECF).',
                    style: TextStyle(fontSize: 12, color: dp.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Core Competencies',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: dp.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tagNames(CurriculumTagKind.competency),
                    style: TextStyle(fontSize: 12, color: dp.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Core Values',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: dp.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tagNames(CurriculumTagKind.coreValue),
                    style: TextStyle(fontSize: 12, color: dp.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Pertinent & Contemporary Issues (PCIs)',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: dp.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tagNames(CurriculumTagKind.pci),
                    style: TextStyle(fontSize: 12, color: dp.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Learning Areas by Education Tier',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: dp.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...CbeCurriculumReference.learningAreasByTier.entries.map(
                    (e) => Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.key,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: dp.primary,
                            ),
                          ),
                          Text(
                            e.value.join(', '),
                            style: TextStyle(
                              fontSize: 12,
                              color: dp.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Parental Empowerment & Engagement (PE&E) & CSL: Teachers log practical home activities connecting school strands to real family life; guardians observe and sign off.',
                    style: TextStyle(fontSize: 12, color: dp.success),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Close Guide'),
            ),
          ],
        );
      },
    );
  }
}
