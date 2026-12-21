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
  String _selectedClassroomId = '';
  String _selectedDate = DateTime.now().toIso8601String().substring(0, 10);
  String _selectedCompetency = 'all';
  String _ackFilter = 'all'; // all | pending | signed
  bool _initialLoading = false;
  bool _pageDataLoading = false;
  bool _hasLoadedSelectedLogs = false;
  String? _loadedClassroomId;
  String? _loadedDate;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final user = ref.read(currentUserProvider).value;
      final role = user?.role ?? PortalRole.admin;
      final ecs = ref.read(schoolEcsProvider);
      if (role != PortalRole.parent && ecs.classrooms.isNotEmpty) {
        final scope = TeacherScope.resolve(ecs, role: role, user: user);
        final firstCls = scope.visibleClassrooms(ecs).firstOrNull;
        if (firstCls != null && mounted) {
          setState(() => _selectedClassroomId = firstCls.id);
        }
      }
      if (!ecs.isLiveSynced) {
        // Seed / local mode already holds sample entries in memory.
        if (mounted) {
          setState(() {
            _hasLoadedSelectedLogs = true;
            _loadedClassroomId = _selectedClassroomId.isEmpty
                ? null
                : _selectedClassroomId;
            _loadedDate = _selectedDate;
          });
        }
      }
    });
  }

  Future<void> _pickDiaryDate() async {
    final current = DateTime.tryParse(_selectedDate) ?? DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(DateTime.now().year + 3, 12, 31),
    );
    if (picked == null || !mounted) return;
    final formatted =
        '${picked.year.toString().padLeft(4, '0')}-${picked.month.toString().padLeft(2, '0')}-${picked.day.toString().padLeft(2, '0')}';
    setState(() {
      _selectedDate = formatted;
      _hasLoadedSelectedLogs =
          _loadedClassroomId == _selectedClassroomId &&
          _loadedDate == formatted;
    });
  }

  Future<void> _loadDiaryLogsForSelection({
    required String classroomId,
    required String date,
    bool forceRefresh = true,
  }) async {
    if (classroomId.isEmpty || date.trim().isEmpty) {
      return;
    }
    if (mounted) {
      setState(() => _pageDataLoading = true);
    }
    try {
      final notifier = ref.read(schoolEcsProvider.notifier);
      await Future.wait([
        notifier.ensureLearnersLoaded(
          classroomId: classroomId,
          forceRefresh: forceRefresh,
        ),
        notifier.ensureSchemesLoaded(
          classroomId: classroomId,
          forceRefresh: forceRefresh,
        ),
        notifier.ensureDiaryLoaded(
          classroomId: classroomId,
          date: date.trim(),
          forceRefresh: forceRefresh,
        ),
      ]);
      if (mounted) {
        setState(() {
          _hasLoadedSelectedLogs = true;
          _loadedClassroomId = classroomId;
          _loadedDate = date.trim();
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

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final user = ref.watch(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final ecs = ref.watch(schoolEcsProvider);
    final scope = TeacherScope.resolve(ecs, role: role, user: user);
    final visibleClassrooms = scope.visibleClassrooms(ecs);
    final isParent = role == PortalRole.parent;
    final effectiveClassroomId = isParent
        ? 'all'
        : (visibleClassrooms.any((c) => c.id == _selectedClassroomId)
            ? _selectedClassroomId
            : (visibleClassrooms.firstOrNull?.id ?? ''));
    final isSelectionLoaded = isParent ||
        !ecs.isLiveSynced ||
        (_hasLoadedSelectedLogs &&
            _loadedClassroomId == effectiveClassroomId &&
            _loadedDate == _selectedDate);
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

    final scopedEntries = isParent
        ? yearDiary
            .where((d) => user?.linkedLearnerIds.contains(d.learnerId) ?? false)
            .toList()
        : (role == PortalRole.teacher
            ? yearDiary.where((d) => scope.canViewDiaryEntry(d, ecs)).toList()
            : yearDiary);

    final filtered = !isSelectionLoaded
        ? <DiaryEntryEntity>[]
        : scopedEntries.where((entry) {
            if (!isParent) {
              if (effectiveClassroomId.isNotEmpty &&
                  entry.classroomId != effectiveClassroomId) {
                return false;
              }
              if (_selectedDate.isNotEmpty && entry.date != _selectedDate) {
                return false;
              }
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
              'Loading homework notes, skills, and parent replies...',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScholaSectionHeader(
          title: 'School Diary (${ecs.activeAcademicYear})',
          subtitle: role == PortalRole.parent
              ? 'Homework, home activities, and parent sign-offs ($pendingCount waiting).'
              : 'Daily homework, home activities, skills, values, and parent sign-offs for ${ecs.activeAcademicYear}.',
          actions: [
            OutlinedButton.icon(
              onPressed: () => _showKicdGuideDialog(context),
              icon: const Icon(Icons.menu_book_outlined, size: 16),
              label: const Text('Diary Guide'),
            ),
            if (role == PortalRole.admin)
              OutlinedButton.icon(
                onPressed: isBusy
                    ? null
                    : () => showAddDiaryFieldDialog(context: context, ref: ref),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Extra Field'),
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
                label: const Text('Send to Class'),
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
                label: const Text('Add Diary Note'),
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
              if (!isParent) ...[
                SizedBox(
                  width: 210,
                  child: ScholaLottieDropdownField(
                    isLoading:
                        ecs.hasAnyLoadingScope && visibleClassrooms.isEmpty,
                    labelText: 'Class / Stream',
                    loadingMessage: 'Loading classes...',
                    child: DropdownButtonFormField<String>(
                      key: ValueKey((
                        'diary_cls_filter',
                        effectiveClassroomId,
                        visibleClassrooms.length,
                      )),
                      initialValue: effectiveClassroomId.isEmpty
                          ? null
                          : effectiveClassroomId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Class / Stream',
                      ),
                      items: visibleClassrooms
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
                        if (v == null) return;
                        setState(() {
                          _selectedClassroomId = v;
                          _hasLoadedSelectedLogs =
                              _loadedClassroomId == v &&
                              _loadedDate == _selectedDate;
                        });
                      },
                    ),
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: _pageDataLoading ? null : _pickDiaryDate,
                  icon: const Icon(Icons.calendar_today_outlined, size: 15),
                  label: Text('Date: $_selectedDate'),
                ),
                FilledButton.icon(
                  onPressed: _pageDataLoading || effectiveClassroomId.isEmpty
                      ? null
                      : () => _loadDiaryLogsForSelection(
                            classroomId: effectiveClassroomId,
                            date: _selectedDate,
                            forceRefresh: true,
                          ),
                  icon: Icon(
                    isSelectionLoaded ? Icons.refresh : Icons.download_outlined,
                    size: 16,
                  ),
                  label: Text(
                    _pageDataLoading
                        ? 'Loading...'
                        : (isSelectionLoaded ? 'Refresh Logs' : 'Load Logs'),
                  ),
                ),
              ],
              SizedBox(
                width: 240,
                child: DropdownButtonFormField<String>(
                  key: ValueKey(('diary_comp_filter', _selectedCompetency)),
                  initialValue: _selectedCompetency,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Key Skill',
                  ),
                  items: [
                    const DropdownMenuItem(value: 'all', child: Text('All Skills')),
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
                      label: 'Not Read Yet',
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
              if (!isSelectionLoaded)
                ScholaEmptyState(
                  icon: Icons.cloud_download_outlined,
                  title: 'Ready to load diary logs',
                  message: effectiveClassroomId.isEmpty
                      ? 'Pick a class / stream and date to load diary notes.'
                      : 'Click Load Logs to get diary notes for this class on $_selectedDate.',
                  action: effectiveClassroomId.isEmpty
                      ? null
                      : FilledButton.icon(
                          onPressed: _pageDataLoading
                              ? null
                              : () => _loadDiaryLogsForSelection(
                                    classroomId: effectiveClassroomId,
                                    date: _selectedDate,
                                    forceRefresh: true,
                                  ),
                          icon: const Icon(Icons.download_outlined, size: 16),
                          label: const Text('Load Logs'),
                        ),
                )
              else if (filtered.isEmpty)
          ScholaEmptyState(
            icon: Icons.book_outlined,
            title: isParent
                ? 'No diary notes yet'
                : (role == PortalRole.teacher && visibleClassrooms.isEmpty
                    ? 'No homeroom class assigned'
                    : 'No diary notes for $_selectedDate'),
            message: isParent
                ? 'Teachers have not added any diary notes for your children yet.'
                : (role == PortalRole.teacher && visibleClassrooms.isEmpty
                    ? 'You are not set as class teacher for any class yet.'
                    : 'No notes found for this class on $_selectedDate. Add a note or pick another date.'),
            action: (_selectedCompetency != 'all' || _ackFilter != 'all')
                ? OutlinedButton.icon(
                    onPressed: () {
                      setState(() {
                        _selectedCompetency = 'all';
                        _ackFilter = 'all';
                      });
                    },
                    icon: const Icon(Icons.filter_alt_off_outlined, size: 15),
                    label: const Text('Clear Filters'),
                  )
                : (canTeacherLog && !isParent && teacherId.isNotEmpty
                    ? FilledButton.icon(
                        onPressed: () => showDiaryEntryDialog(
                          context: context,
                          ref: ref,
                          role: role,
                          teacherId: teacherId,
                        ),
                        icon: const Icon(Icons.edit_note, size: 16),
                        label: const Text('Add Diary Note'),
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
                                    ? 'Read & Signed'
                                    : 'Mark as Read'),
                          ),
                        )
                      else
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ScholaBadge(
                              label: entry.parentAcknowledged
                                  ? 'Parent Read'
                                  : 'Waiting for Parent',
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
                                tooltip: 'Delete Diary Note',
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
                              'Skill: ${formatCurriculumTagName(entry.coreCompetency, ecs.curriculumTags, CurriculumTagKind.competency)}',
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
                              'Topic: ${formatCurriculumTagName(entry.pciFocus, ecs.curriculumTags, CurriculumTagKind.pci)}',
                          background: p.warningSoftBg,
                          foreground: p.warning,
                          borderColor: p.warningBorder,
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Homework / Task: ${entry.homeworkSummary}',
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
                        'Home Activity: ${entry.cslActivity}',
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
                      'Teacher Note: ${entry.teacherNote}',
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
                        'Parent Note${entry.acknowledgedAt != null ? ' (${entry.acknowledgedAt})' : ''}: ${entry.parentComment}',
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
        return 'Loading notes waiting for parents...';
      case 'signed':
        return 'Loading signed diary notes...';
      default:
        return 'Loading all diary notes...';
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
        title: const Text('Delete Diary Note?'),
        content: Text(
          'Remove diary note "${entry.homeworkSummary}" from ${entry.effectiveAcademicYear}?',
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
        message: 'Removed diary note from ${entry.effectiveAcademicYear}.',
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
          message: 'Marked as not read again.',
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
          title: const Text('Parent Sign-Off'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Confirm you have read "${entry.homeworkSummary}"',
                  style: TextStyle(fontSize: 13, color: dp.textSecondary),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: commentCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Parent Note (Optional)',
                    hintText: 'e.g. Read together at home and finished neatly.',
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
              child: const Text('Confirm & Sign'),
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
        message: 'Diary note marked as read and signed.',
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
          title: const Text('Diary Guide'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 580),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Quick reference for skills, values, life topics, and learning areas used in the school diary.',
                    style: TextStyle(fontSize: 12, color: dp.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Key Skills',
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
                    'Life Topics',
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
                    'Home & School Partnership: Teachers share simple homework and home activities; parents read, reply if they wish, and mark as read.',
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
