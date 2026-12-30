import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../app/app_theme.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/teacher_scope.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/lottie_loading_widgets.dart';
import '../../learners/domain/learner.dart';
import '../data/book_tracking_repository.dart';
import '../domain/book_tracking_models.dart';

const String _kCustomLearningArea = '__custom_area__';

Future<void> showRegisterBookTitleDialog(
  BuildContext context,
  WidgetRef ref, {
  BookTitleEntity? existing,
}) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _RegisterBookTitleDialog(existing: existing),
  );
}

class _RegisterBookTitleDialog extends ConsumerStatefulWidget {
  const _RegisterBookTitleDialog({this.existing});
  final BookTitleEntity? existing;

  @override
  ConsumerState<_RegisterBookTitleDialog> createState() =>
      _RegisterBookTitleDialogState();
}

class _RegisterBookTitleDialogState
    extends ConsumerState<_RegisterBookTitleDialog> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _customAreaCtrl;
  late String _gradeLevel;
  late String _selectedSubjectKey;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final ecs = ref.read(schoolEcsProvider);
    final existing = widget.existing;
    _titleCtrl = TextEditingController(text: existing?.title ?? '');
    _gradeLevel = (existing?.gradeLevel.isNotEmpty == true)
        ? existing!.gradeLevel
        : staticGradeLevels.first.label;

    final existingSubject = existing?.subjectId;
    final hasMatchingSubjectById =
        existingSubject != null &&
        ecs.subjects.any((s) => s.id == existingSubject);
    final matchingByName = existing != null
        ? ecs.subjects
              .where(
                (s) =>
                    s.name.trim().toLowerCase() ==
                    existing.learningArea.trim().toLowerCase(),
              )
              .firstOrNull
        : null;

    if (hasMatchingSubjectById) {
      _selectedSubjectKey = existingSubject;
      _customAreaCtrl = TextEditingController();
    } else if (matchingByName != null) {
      _selectedSubjectKey = matchingByName.id;
      _customAreaCtrl = TextEditingController();
    } else if (existing != null && existing.learningArea.isNotEmpty) {
      _selectedSubjectKey = _kCustomLearningArea;
      _customAreaCtrl = TextEditingController(text: existing.learningArea);
    } else if (ecs.subjects.isNotEmpty) {
      _selectedSubjectKey = ecs.subjects.first.id;
      _customAreaCtrl = TextEditingController();
    } else {
      _selectedSubjectKey = _kCustomLearningArea;
      _customAreaCtrl = TextEditingController();
    }
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _customAreaCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final ecs = ref.read(schoolEcsProvider);
    final title = _titleCtrl.text.trim();
    if (widget.existing == null && buildBookTitleKey(title).isEmpty) {
      setState(() => _error = 'Enter a book title.');
      return;
    }

    final String learningArea;
    String? subjectId;
    if (_selectedSubjectKey == _kCustomLearningArea) {
      learningArea = _customAreaCtrl.text.trim();
      subjectId = null;
    } else {
      final subj = ecs.subjects
          .where((s) => s.id == _selectedSubjectKey)
          .firstOrNull;
      learningArea = subj?.name.trim() ?? '';
      subjectId = subj?.id;
    }

    if (learningArea.isEmpty) {
      setState(() => _error = 'Select or enter a learning area.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final notifier = ref.read(bookTrackingProvider.notifier);
      if (widget.existing == null) {
        final created = await notifier.registerBookTitle(
          rawTitle: title,
          gradeLevel: _gradeLevel,
          learningArea: learningArea,
          subjectId: subjectId,
        );
        if (!mounted) return;
        Navigator.of(context).pop();
        showActionSnackBar(
          context,
          kind: ActionFeedbackKind.success,
          message: 'Registered "${created.title}" (${created.gradeLevel}).',
        );
      } else {
        await notifier.updateBookTitleMetadata(
          existing: widget.existing!,
          gradeLevel: _gradeLevel,
          learningArea: learningArea,
          subjectId: subjectId,
        );
        if (!mounted) return;
        Navigator.of(context).pop();
        showActionSnackBar(
          context,
          kind: ActionFeedbackKind.success,
          message: 'Updated "${widget.existing!.title}".',
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final ecs = ref.watch(schoolEcsProvider);
    final isEdit = widget.existing != null;
    final subjects = [...ecs.subjects]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    final gradeItems = staticGradeLevels.map((g) => g.label).toList();
    if (!gradeItems.contains(_gradeLevel)) {
      gradeItems.add(_gradeLevel);
    }

    return AlertDialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: p.border),
      ),
      title: Text(
        isEdit ? 'Edit Book Title Details' : 'Register Book Title',
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: p.textPrimary,
        ),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                isEdit
                    ? 'The book title stays locked so duplicate titles cannot be created. Update its target grade or learning area below.'
                    : 'Each title can only be registered once (case and extra spaces are ignored).',
                style: TextStyle(fontSize: 12.5, color: p.textSecondary),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _titleCtrl,
                enabled: !isEdit && !_saving,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Book Title',
                  hintText: 'e.g. Oxford Primary Mathematics',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('grade_$_gradeLevel'),
                initialValue: _gradeLevel,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Target Grade'),
                items: [
                  for (final g in gradeItems)
                    DropdownMenuItem(value: g, child: Text(g)),
                ],
                onChanged: _saving
                    ? null
                    : (v) {
                        if (v != null) setState(() => _gradeLevel = v);
                      },
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                key: ValueKey('subj_$_selectedSubjectKey'),
                initialValue: _selectedSubjectKey,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Learning Area'),
                items: [
                  for (final s in subjects)
                    DropdownMenuItem(
                      value: s.id,
                      child: Text(s.name, overflow: TextOverflow.ellipsis),
                    ),
                  const DropdownMenuItem(
                    value: _kCustomLearningArea,
                    child: Text('Other / Custom Learning Area'),
                  ),
                ],
                onChanged: _saving
                    ? null
                    : (v) {
                        if (v != null) {
                          setState(() => _selectedSubjectKey = v);
                        }
                      },
              ),
              if (_selectedSubjectKey == _kCustomLearningArea) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _customAreaCtrl,
                  enabled: !_saving,
                  textCapitalization: TextCapitalization.words,
                  decoration: const InputDecoration(
                    labelText: 'Custom Learning Area',
                    hintText: 'e.g. General Reading',
                  ),
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.dangerSoftBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: p.dangerBorder),
                  ),
                  child: Text(
                    _error!,
                    style: TextStyle(fontSize: 12, color: p.danger),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: Text(
            _saving
                ? 'Saving...'
                : (isEdit ? 'Save Changes' : 'Register Title'),
          ),
        ),
      ],
    );
  }
}

Future<void> showAssignBookToLearnerDialog(
  BuildContext context,
  WidgetRef ref, {
  required TeacherScope teacherScope,
  String? initialClassroomId,
  String? initialLearnerId,
}) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _AssignBookToLearnerDialog(
      teacherScope: teacherScope,
      initialClassroomId: initialClassroomId,
      initialLearnerId: initialLearnerId,
    ),
  );
}

class _AssignBookToLearnerDialog extends ConsumerStatefulWidget {
  const _AssignBookToLearnerDialog({
    required this.teacherScope,
    this.initialClassroomId,
    this.initialLearnerId,
  });

  final TeacherScope teacherScope;
  final String? initialClassroomId;
  final String? initialLearnerId;

  @override
  ConsumerState<_AssignBookToLearnerDialog> createState() =>
      _AssignBookToLearnerDialogState();
}

class _AssignBookToLearnerDialogState
    extends ConsumerState<_AssignBookToLearnerDialog> {
  final _titleSearchCtrl = TextEditingController();
  final _learnerSearchCtrl = TextEditingController();
  final _skuCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  BookTitleEntity? _selectedTitle;
  String? _classroomId;
  String? _learnerId;
  bool _loadingLearners = false;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final ecs = ref.read(schoolEcsProvider);
    final classrooms = widget.teacherScope.visibleTeachingClassrooms(ecs);
    if (widget.initialClassroomId != null &&
        classrooms.any((c) => c.id == widget.initialClassroomId)) {
      _classroomId = widget.initialClassroomId;
    } else if (classrooms.isNotEmpty) {
      _classroomId = classrooms.first.id;
    }
    _learnerId = widget.initialLearnerId;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(bookTrackingProvider.notifier).loadBookTitles();
      if (_classroomId != null) {
        _loadLearnersForClass(_classroomId!);
      }
    });
  }

  @override
  void dispose() {
    _titleSearchCtrl.dispose();
    _learnerSearchCtrl.dispose();
    _skuCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadLearnersForClass(String classroomId) async {
    setState(() => _loadingLearners = true);
    try {
      await ref
          .read(schoolEcsProvider.notifier)
          .ensureLearnersLoaded(classroomId: classroomId);
    } finally {
      if (mounted) setState(() => _loadingLearners = false);
    }
  }

  Future<void> _submit(List<LearnerEntity> classLearners) async {
    if (_saving) return;
    final title = _selectedTitle;
    final learner = classLearners.where((l) => l.id == _learnerId).firstOrNull;
    final sku = _skuCtrl.text.trim();

    if (title == null) {
      setState(() => _error = 'Search and select a registered book title.');
      return;
    }
    if (learner == null) {
      setState(() => _error = 'Select a learner to receive this book.');
      return;
    }
    if (normalizeBookSkuKey(sku).isEmpty) {
      setState(() => _error = 'Enter the book SKU.');
      return;
    }

    setState(() {
      _saving = true;
      _error = null;
    });

    try {
      final created = await ref
          .read(bookTrackingProvider.notifier)
          .assignBookToLearner(
            bookTitle: title,
            learner: learner,
            rawSku: sku,
            notes: _notesCtrl.text.trim(),
          );
      if (!mounted) return;
      Navigator.of(context).pop();
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.success,
        message:
            'Assigned "${created.title}" (SKU: ${created.sku}) to ${created.learnerName}.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final ecs = ref.watch(schoolEcsProvider);
    final bookState = ref.watch(bookTrackingProvider);
    final classrooms = widget.teacherScope.visibleTeachingClassrooms(ecs);

    final titleQuery = _titleSearchCtrl.text.trim().toLowerCase();
    final matchedTitles = bookState.titles.where((t) {
      if (titleQuery.isEmpty) return true;
      return t.normalizedTitle.contains(titleQuery) ||
          t.gradeLevel.toLowerCase().contains(titleQuery) ||
          t.learningArea.toLowerCase().contains(titleQuery);
    }).toList();

    final classLearners = _classroomId == null
        ? <LearnerEntity>[]
        : (ecs.activeLearners
              .where((l) => l.classroomId == _classroomId)
              .toList()
            ..sort(
              (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
            ));

    final learnerQuery = _learnerSearchCtrl.text.trim().toLowerCase();
    final filteredLearners = classLearners.where((l) {
      if (learnerQuery.isEmpty) return true;
      return l.name.toLowerCase().contains(learnerQuery) ||
          l.admissionNo.toLowerCase().contains(learnerQuery);
    }).toList();

    final effectiveLearnerId =
        filteredLearners.any((l) => l.id == _learnerId)
            ? _learnerId
            : (classLearners.any((l) => l.id == _learnerId)
                  ? _learnerId
                  : null);

    return AlertDialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: p.border),
      ),
      title: Text(
        'Assign Book to Learner',
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: p.textPrimary,
        ),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520, maxHeight: 580),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '1. Search Registered Book Title',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  TextButton.icon(
                    onPressed: bookState.titlesLoading
                        ? null
                        : () => ref
                              .read(bookTrackingProvider.notifier)
                              .loadBookTitles(force: true),
                    icon: const Icon(Icons.refresh, size: 15),
                    label: const Text('Refresh'),
                  ),
                ],
              ),
              TextField(
                controller: _titleSearchCtrl,
                enabled: !_saving,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search, size: 18),
                  hintText: 'Search by title, grade, or learning area...',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              if (bookState.titlesLoading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 14),
                  child: ScholaLottiePlaceholder(
                    title: 'Loading book titles...',
                    subtitle: null,
                    compact: true,
                    loaderSize: 38,
                  ),
                )
              else if (matchedTitles.isEmpty)
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.surfaceSubtle,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.border),
                  ),
                  child: Text(
                    bookState.titles.isEmpty
                        ? 'No book titles are registered yet. Ask an admin to register a title first.'
                        : 'No registered titles match your search.',
                    style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                  ),
                )
              else
                Container(
                  constraints: const BoxConstraints(maxHeight: 160),
                  decoration: BoxDecoration(
                    color: p.surfaceSubtle,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.border),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(9),
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var idx = 0; idx < matchedTitles.length; idx++) ...[
                            if (idx > 0) Divider(height: 1, color: p.border),
                            Builder(
                              builder: (_) {
                                final t = matchedTitles[idx];
                                final isSelected = _selectedTitle?.id == t.id;
                                return Material(
                                  color: isSelected
                                      ? p.primarySoftBg
                                      : Colors.transparent,
                                  child: InkWell(
                                    onTap: _saving
                                        ? null
                                        : () => setState(
                                            () => _selectedTitle = t,
                                          ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 9,
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  t.title,
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: isSelected
                                                        ? FontWeight.w700
                                                        : FontWeight.w600,
                                                    color: p.textPrimary,
                                                  ),
                                                ),
                                                const SizedBox(height: 2),
                                                Text(
                                                  '${t.gradeLevel} · ${t.learningArea}',
                                                  style: TextStyle(
                                                    fontSize: 11.5,
                                                    color: p.textSecondary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          if (isSelected) ...[
                                            const SizedBox(width: 8),
                                            Icon(
                                              Icons.check_circle,
                                              size: 18,
                                              color: p.primary,
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 14),
              Text(
                '2. Select Learner',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              DropdownButtonFormField<String>(
                key: ValueKey('assign_cls_$_classroomId'),
                initialValue: _classroomId,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Class / Stream',
                  isDense: true,
                ),
                items: [
                  for (final c in classrooms)
                    DropdownMenuItem(
                      value: c.id,
                      child: Text(
                        '${c.gradeLevel} — ${c.name}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: _saving
                    ? null
                    : (v) {
                        if (v == null) return;
                        setState(() {
                          _classroomId = v;
                          _learnerId = null;
                        });
                        _loadLearnersForClass(v);
                      },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _learnerSearchCtrl,
                enabled: !_saving,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.person_search_outlined, size: 18),
                  hintText: 'Filter learners by name or admission no...',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              ScholaLottieDropdownField(
                isLoading: _loadingLearners,
                loadingMessage: 'Loading class learners...',
                labelText: 'Learner',
                isDense: true,
                child: DropdownButtonFormField<String>(
                  key: ValueKey(
                    'assign_lrn_${_classroomId}_${effectiveLearnerId}_${filteredLearners.length}',
                  ),
                  initialValue: effectiveLearnerId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Learner',
                    isDense: true,
                  ),
                  items: [
                    for (final l in filteredLearners)
                      DropdownMenuItem(
                        value: l.id,
                        child: Text(
                          '${l.name} (${l.admissionNo})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _saving
                      ? null
                      : (v) => setState(() => _learnerId = v),
                ),
              ),
              const SizedBox(height: 14),
              Text(
                '3. Book Copy Details',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _skuCtrl,
                enabled: !_saving,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Book SKU / Copy Code',
                  hintText: 'e.g. MATH-G4-0012',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _notesCtrl,
                enabled: !_saving,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Notes (optional)',
                  hintText: 'Condition at handover or extra details',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Date received is recorded automatically using the Firebase server clock.',
                style: TextStyle(fontSize: 11.5, color: p.textMuted),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.dangerSoftBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: p.dangerBorder),
                  ),
                  child: Text(
                    _error!,
                    style: TextStyle(fontSize: 12, color: p.danger),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : () => _submit(classLearners),
          child: Text(_saving ? 'Assigning...' : 'Assign Book'),
        ),
      ],
    );
  }
}

Future<void> showUpdateBookStatusDialog(
  BuildContext context,
  WidgetRef ref, {
  required BookAssignmentEntity assignment,
  required BookAssignmentStatus targetStatus,
}) async {
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _UpdateBookStatusDialog(
      assignment: assignment,
      targetStatus: targetStatus,
    ),
  );
}

class _UpdateBookStatusDialog extends ConsumerStatefulWidget {
  const _UpdateBookStatusDialog({
    required this.assignment,
    required this.targetStatus,
  });

  final BookAssignmentEntity assignment;
  final BookAssignmentStatus targetStatus;

  @override
  ConsumerState<_UpdateBookStatusDialog> createState() =>
      _UpdateBookStatusDialogState();
}

class _UpdateBookStatusDialogState
    extends ConsumerState<_UpdateBookStatusDialog> {
  late BookReturnCondition _condition;
  late final TextEditingController _notesCtrl;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _condition = widget.assignment.condition ?? BookReturnCondition.good;
    _notesCtrl = TextEditingController(text: widget.assignment.notes);
  }

  @override
  void dispose() {
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref
          .read(bookTrackingProvider.notifier)
          .updateAssignmentStatus(
            assignment: widget.assignment,
            nextStatus: widget.targetStatus,
            condition: widget.targetStatus == BookAssignmentStatus.returned
                ? _condition
                : null,
            notes: _notesCtrl.text.trim(),
          );
      if (!mounted) return;
      Navigator.of(context).pop();
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.success,
        message:
            'Updated "${widget.assignment.title}" (${widget.assignment.sku}) to ${widget.targetStatus.label}.',
      );
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final target = widget.targetStatus;
    final heading = switch (target) {
      BookAssignmentStatus.returned => 'Mark Book Returned',
      BookAssignmentStatus.lost => 'Mark Book Lost',
      BookAssignmentStatus.given => 'Restore Book to Given',
    };
    final desc = switch (target) {
      BookAssignmentStatus.returned =>
        'Return date is recorded using the server clock and SKU "${widget.assignment.sku}" becomes available to assign again.',
      BookAssignmentStatus.lost =>
        'SKU "${widget.assignment.sku}" stays locked so it is not reassigned by mistake.',
      BookAssignmentStatus.given =>
        'Re-locks SKU "${widget.assignment.sku}" to ${widget.assignment.learnerName} and keeps the original received date.',
    };

    return AlertDialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: p.border),
      ),
      title: Text(
        heading,
        style: TextStyle(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: p.textPrimary,
        ),
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${widget.assignment.title} · ${widget.assignment.sku}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(desc, style: TextStyle(fontSize: 12.5, color: p.textSecondary)),
            if (target == BookAssignmentStatus.returned) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<BookReturnCondition>(
                key: ValueKey('cond_${_condition.key}'),
                initialValue: _condition,
                decoration: const InputDecoration(
                  labelText: 'Return Condition',
                  isDense: true,
                ),
                items: [
                  for (final c in BookReturnCondition.values)
                    DropdownMenuItem(value: c, child: Text(c.label)),
                ],
                onChanged: _saving
                    ? null
                    : (v) {
                        if (v != null) setState(() => _condition = v);
                      },
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _notesCtrl,
              enabled: !_saving,
              maxLines: 2,
              decoration: InputDecoration(
                labelText: target == BookAssignmentStatus.lost
                    ? 'Notes (what happened, optional)'
                    : 'Notes (optional)',
                isDense: true,
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.dangerSoftBg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: p.dangerBorder),
                ),
                child: Text(
                  _error!,
                  style: TextStyle(fontSize: 12, color: p.danger),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: Text(_saving ? 'Saving...' : 'Confirm'),
        ),
      ],
    );
  }
}
