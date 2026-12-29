import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../app/app_theme.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/teacher_scope.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/bulk_selection_bar.dart';
import '../../../core/widgets/lottie_loading_widgets.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../../learners/domain/learner.dart';
import '../data/book_tracking_repository.dart';
import '../domain/book_tracking_models.dart';
import 'book_dialogs.dart';

enum _BooksLoadMode { learner, classroom, all }

class StationeryPage extends ConsumerStatefulWidget {
  const StationeryPage({super.key});

  @override
  ConsumerState<StationeryPage> createState() => _StationeryPageState();
}

class _StationeryPageState extends ConsumerState<StationeryPage> {
  _BooksLoadMode _loadMode = _BooksLoadMode.classroom;
  String? _selectedClassroomId;
  String? _selectedLearnerId;
  BookAssignmentStatus? _statusFilter;
  String? _lastParentChildLoaded;
  bool _loadingClassLearners = false;
  bool _bulkUpdating = false;
  final Set<String> _selectedAssignmentIds = {};

  final _searchCtrl = TextEditingController();
  final _titleSearchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _bootstrapInitialState();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _titleSearchCtrl.dispose();
    super.dispose();
  }

  void _bootstrapInitialState() {
    final user = ref.read(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final ecs = ref.read(schoolEcsProvider);

    if (role == PortalRole.parent) {
      final childId = _resolveActiveParentChildId(ecs, user);
      if (childId != null) {
        _lastParentChildLoaded = childId;
        ref
            .read(bookTrackingProvider.notifier)
            .loadAssignmentsForLearner(childId);
      }
      return;
    }

    final scope = TeacherScope.resolve(ecs, role: role, user: user);
    final classes = scope.visibleTeachingClassrooms(ecs);
    if (_selectedClassroomId == null && classes.isNotEmpty) {
      setState(() => _selectedClassroomId = classes.first.id);
    }
    ref.read(bookTrackingProvider.notifier).loadBookTitles();
  }

  String? _resolveActiveParentChildId(SchoolEcsState ecs, dynamic user) {
    final selected = ref.read(selectedParentLearnerIdProvider);
    final linked = (user?.linkedLearnerIds as List<String>?) ?? const [];
    if (linked.isNotEmpty) {
      if (selected != null && linked.contains(selected)) return selected;
      return linked.first;
    }
    if (selected != null && ecs.activeLearners.any((l) => l.id == selected)) {
      return selected;
    }
    return ecs.activeLearners.firstOrNull?.id;
  }

  Future<void> _loadLearnersForSelectedClass(String classroomId) async {
    setState(() => _loadingClassLearners = true);
    try {
      await ref
          .read(schoolEcsProvider.notifier)
          .ensureLearnersLoaded(classroomId: classroomId);
    } finally {
      if (mounted) setState(() => _loadingClassLearners = false);
    }
  }

  Future<void> _loadAssignments() async {
    final user = ref.read(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final ecs = ref.read(schoolEcsProvider);
    final notifier = ref.read(bookTrackingProvider.notifier);

    if (role == PortalRole.parent) {
      final childId = _resolveActiveParentChildId(ecs, user);
      if (childId == null) return;
      _lastParentChildLoaded = childId;
      await notifier.loadAssignmentsForLearner(childId);
      return;
    }

    switch (_loadMode) {
      case _BooksLoadMode.learner:
        final lrn = _selectedLearnerId;
        if (lrn == null || lrn.isEmpty) {
          showActionSnackBar(
            context,
            kind: ActionFeedbackKind.warning,
            message: 'Select a learner first.',
          );
          return;
        }
        await notifier.loadAssignmentsForLearner(lrn);
        break;
      case _BooksLoadMode.classroom:
        final cls = _selectedClassroomId;
        if (cls == null || cls.isEmpty) {
          showActionSnackBar(
            context,
            kind: ActionFeedbackKind.warning,
            message: 'Select a class first.',
          );
          return;
        }
        await notifier.loadAssignmentsForClassroom(cls);
        break;
      case _BooksLoadMode.all:
        await notifier.loadAssignmentsByStatus(_statusFilter);
        break;
    }
    if (mounted) {
      setState(() => _selectedAssignmentIds.clear());
    }
  }

  Future<void> _openBulkBookStatusDialog({
    required List<BookAssignmentEntity> selectedItems,
    required BookAssignmentStatus targetStatus,
  }) async {
    if (selectedItems.isEmpty) return;

    final noteCtrl = TextEditingController();
    var selectedCondition = BookReturnCondition.good;
    final includedIds = selectedItems.map((a) => a.id).toSet();
    var showList = selectedItems.length <= 10;
    var submitting = false;
    String? error;

    final (title, verb, hint) = switch (targetStatus) {
      BookAssignmentStatus.returned => (
        'Mark Books Returned',
        'Mark Returned',
        'e.g. End of Term 3 collection',
      ),
      BookAssignmentStatus.lost => (
        'Mark Books Lost',
        'Mark Lost',
        'e.g. Reported missing during class audit',
      ),
      BookAssignmentStatus.given => (
        'Restore Books to Given',
        'Restore',
        'e.g. Found and returned to learner',
      ),
    };

    BulkBookUpdateResult? outcome;

    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
          final p = modalCtx.schola;
          final includedItems =
              selectedItems.where((a) => includedIds.contains(a.id)).toList();
          return AlertDialog(
            title: Text('$title (${includedItems.length} selected)'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (targetStatus == BookAssignmentStatus.returned) ...[
                      DropdownButtonFormField<BookReturnCondition>(
                        key: ValueKey(('bulk_book_cond', selectedCondition)),
                        initialValue: selectedCondition,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Return Condition *',
                        ),
                        items: BookReturnCondition.values
                            .map(
                              (c) => DropdownMenuItem(
                                value: c,
                                child: Text(c.label),
                              ),
                            )
                            .toList(),
                        onChanged: submitting
                            ? null
                            : (v) {
                                if (v != null) {
                                  setModalState(() => selectedCondition = v);
                                }
                              },
                      ),
                      const SizedBox(height: 12),
                    ],
                    TextField(
                      controller: noteCtrl,
                      enabled: !submitting,
                      maxLength: 400,
                      maxLines: 2,
                      decoration: InputDecoration(
                        labelText: targetStatus == BookAssignmentStatus.lost
                            ? 'Reason / Note *'
                            : 'Shared Note (optional)',
                        hintText: hint,
                        counterText: '',
                      ),
                    ),
                    const SizedBox(height: 10),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => setModalState(() => showList = !showList),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        decoration: BoxDecoration(
                          color: p.surfaceSubtle,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          children: [
                            Icon(
                              showList ? Icons.expand_less : Icons.expand_more,
                              size: 18,
                              color: p.textSecondary,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                'Review copies (${includedItems.length} of ${selectedItems.length}) — uncheck exceptions',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (showList) ...[
                      const SizedBox(height: 6),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxHeight: 180),
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: p.border),
                          ),
                          child: ListView.separated(
                            shrinkWrap: true,
                            itemCount: selectedItems.length,
                            separatorBuilder: (_, __) =>
                                Divider(height: 1, color: p.divider),
                            itemBuilder: (_, idx) {
                              final item = selectedItems[idx];
                              final checked = includedIds.contains(item.id);
                              return CheckboxListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                value: checked,
                                onChanged: submitting
                                    ? null
                                    : (val) => setModalState(() {
                                        if (val ?? false) {
                                          includedIds.add(item.id);
                                        } else {
                                          includedIds.remove(item.id);
                                        }
                                        error = null;
                                      }),
                                title: Text(
                                  '${item.title} (${item.sku})',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary,
                                  ),
                                ),
                                subtitle: Text(
                                  '${item.learnerName} · ${item.status.label}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: p.textMuted,
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    ],
                    if (error != null) ...[
                      const SizedBox(height: 10),
                      Text(
                        error!,
                        style: TextStyle(
                          fontSize: 12,
                          color: p.danger,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: submitting
                    ? null
                    : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: (submitting || includedItems.isEmpty)
                    ? null
                    : () async {
                        final cleanNote = noteCtrl.text.trim();
                        if (targetStatus == BookAssignmentStatus.lost &&
                            cleanNote.isEmpty) {
                          setModalState(
                            () => error = 'Enter a short reason for marking lost.',
                          );
                          return;
                        }
                        setModalState(() {
                          submitting = true;
                          error = null;
                        });
                        if (mounted) setState(() => _bulkUpdating = true);
                        try {
                          outcome = await ref
                              .read(bookTrackingProvider.notifier)
                              .bulkUpdateAssignmentStatus(
                                assignments: includedItems,
                                nextStatus: targetStatus,
                                condition:
                                    targetStatus == BookAssignmentStatus.returned
                                        ? selectedCondition
                                        : null,
                                notes: cleanNote,
                              );
                          if (dialogCtx.mounted) {
                            Navigator.of(dialogCtx).pop();
                          }
                        } catch (e) {
                          if (dialogCtx.mounted) {
                            setModalState(() {
                              submitting = false;
                              error = e.toString();
                            });
                          }
                        } finally {
                          if (mounted) setState(() => _bulkUpdating = false);
                        }
                      },
                child: Text(
                  submitting ? 'Updating...' : '$verb (${includedItems.length})',
                ),
              ),
            ],
          );
        },
      ),
    );
    noteCtrl.dispose();

    if (outcome == null || !mounted) return;
    final res = outcome!;
    setState(() {
      _selectedAssignmentIds.clear();
      for (final f in res.failures) {
        _selectedAssignmentIds.add(f.id);
      }
    });
    showActionSnackBar(
      context,
      kind: res.failures.isNotEmpty
          ? (res.updatedCount > 0
              ? ActionFeedbackKind.warning
              : ActionFeedbackKind.error)
          : (res.updatedCount > 0
              ? ActionFeedbackKind.success
              : ActionFeedbackKind.info),
      duration: const Duration(seconds: 6),
      message: res.summaryMessage,
    );
  }

  Future<void> _confirmDeleteAssignment(BookAssignmentEntity item) async {
    final p = context.schola;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: p.border),
        ),
        title: const Text('Delete Book Record'),
        content: Text(
          'Delete "${item.title}" (SKU: ${item.sku}) for ${item.learnerName}? If it is currently active, the SKU lock will also be released.',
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
    if (ok != true || !mounted) return;
    try {
      await ref.read(bookTrackingProvider.notifier).deleteAssignment(item);
      if (!mounted) return;
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.success,
        message: 'Removed book record for SKU ${item.sku}.',
      );
    } catch (e) {
      if (!mounted) return;
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.error,
        message: e.toString(),
      );
    }
  }

  Future<void> _confirmDeleteTitle(BookTitleEntity title) async {
    final p = context.schola;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        backgroundColor: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: p.border),
        ),
        title: const Text('Delete Book Title'),
        content: Text(
          'Delete "${title.title}" from the catalog? Titles that already have assignment records cannot be deleted.',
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
    if (ok != true || !mounted) return;
    try {
      await ref.read(bookTrackingProvider.notifier).deleteBookTitle(title.id);
      if (!mounted) return;
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.success,
        message: 'Deleted "${title.title}".',
      );
    } catch (e) {
      if (!mounted) return;
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.error,
        message: e.toString(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final user = ref.watch(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final isAdmin = role == PortalRole.admin;
    final isParent = role == PortalRole.parent;
    final ecs = ref.watch(schoolEcsProvider);
    final bookState = ref.watch(bookTrackingProvider);
    final scope = TeacherScope.resolve(ecs, role: role, user: user);

    // Reload automatically when a parent switches active child in the sidebar.
    if (isParent) {
      final activeChildId = _resolveActiveParentChildId(ecs, user);
      if (activeChildId != null && activeChildId != _lastParentChildLoaded) {
        _lastParentChildLoaded = activeChildId;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) {
            ref
                .read(bookTrackingProvider.notifier)
                .loadAssignmentsForLearner(activeChildId);
          }
        });
      }
    }

    final classrooms = scope.visibleTeachingClassrooms(ecs);
    final effectiveClassId =
        (_selectedClassroomId != null &&
            classrooms.any((c) => c.id == _selectedClassroomId))
        ? _selectedClassroomId
        : classrooms.firstOrNull?.id;

    final classLearners = effectiveClassId == null
        ? <LearnerEntity>[]
        : (ecs.activeLearners
              .where((l) => l.classroomId == effectiveClassId)
              .toList()
            ..sort(
              (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
            ));

    final effectiveLearnerId =
        (_selectedLearnerId != null &&
            classLearners.any((l) => l.id == _selectedLearnerId))
        ? _selectedLearnerId
        : null;

    final search = _searchCtrl.text.trim().toLowerCase();
    final filteredAssignments = bookState.assignments.where((a) {
      if (_statusFilter != null && a.status != _statusFilter) return false;
      if (!isParent &&
          role == PortalRole.teacher &&
          !scope.teachingClassroomIds.contains(a.classroomId)) {
        return false;
      }
      if (search.isEmpty) return true;
      return a.title.toLowerCase().contains(search) ||
          a.sku.toLowerCase().contains(search) ||
          a.learningArea.toLowerCase().contains(search) ||
          a.gradeLevel.toLowerCase().contains(search) ||
          a.learnerName.toLowerCase().contains(search) ||
          a.admissionNo.toLowerCase().contains(search);
    }).toList();

    final givenCount = filteredAssignments
        .where((a) => a.status == BookAssignmentStatus.given)
        .length;
    final returnedCount = filteredAssignments
        .where((a) => a.status == BookAssignmentStatus.returned)
        .length;
    final lostCount = filteredAssignments
        .where((a) => a.status == BookAssignmentStatus.lost)
        .length;

    final titleQuery = _titleSearchCtrl.text.trim().toLowerCase();
    final filteredTitles = bookState.titles.where((t) {
      if (titleQuery.isEmpty) return true;
      return t.normalizedTitle.contains(titleQuery) ||
          t.gradeLevel.toLowerCase().contains(titleQuery) ||
          t.learningArea.toLowerCase().contains(titleQuery);
    }).toList();

    return DefaultTabController(
      length: 1,
      child: ScholaPageContainer(
        children: [
          ScholaSectionHeader(
            title: 'Stationery',
            subtitle: isParent
                ? 'Track books assigned to your child, including learning area, grade, SKU, date received, and current state.'
                : 'Register book titles, assign copies to learners by SKU, and track given, returned, or lost books.',
            actions: [
              OutlinedButton.icon(
                onPressed: bookState.assignmentsLoading
                    ? null
                    : _loadAssignments,
                icon: const Icon(Icons.refresh, size: 16),
                label: Text(
                  bookState.assignmentsLoaded ? 'Refresh' : 'Load Books',
                ),
              ),
              if (!isParent && isAdmin)
                OutlinedButton.icon(
                  onPressed: () => showRegisterBookTitleDialog(context, ref),
                  icon: const Icon(Icons.add_box_outlined, size: 16),
                  label: const Text('Register Title'),
                ),
              if (!isParent)
                FilledButton.icon(
                  onPressed: () => showAssignBookToLearnerDialog(
                    context,
                    ref,
                    teacherScope: scope,
                    initialClassroomId: effectiveClassId,
                    initialLearnerId: effectiveLearnerId,
                  ),
                  icon: const Icon(Icons.assignment_add, size: 16),
                  label: const Text('Assign Book'),
                ),
            ],
          ),
          const SizedBox(height: 16),
          // Single-tab header structured so more Stationery tabs can be added later.
          Align(
            alignment: Alignment.centerLeft,
            child: Container(
              decoration: BoxDecoration(
                color: p.surfaceMuted,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.border),
              ),
              padding: const EdgeInsets.all(4),
              child: TabBar(
                isScrollable: true,
                tabAlignment: TabAlignment.start,
                dividerColor: Colors.transparent,
                indicatorSize: TabBarIndicatorSize.tab,
                indicator: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: p.border),
                ),
                labelColor: p.primary,
                unselectedLabelColor: p.textSecondary,
                labelStyle: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
                tabs: const [
                  Tab(
                    height: 34,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.menu_book_outlined, size: 16),
                          SizedBox(width: 6),
                          Text('Books'),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (!isParent) ...[
            _buildStaffControlsCard(
              p: p,
              isAdmin: isAdmin,
              classrooms: classrooms,
              effectiveClassId: effectiveClassId,
              classLearners: classLearners,
              effectiveLearnerId: effectiveLearnerId,
              bookState: bookState,
            ),
            const SizedBox(height: 14),
          ] else ...[
            _buildSearchAndStatusCard(p: p, isParent: true),
            const SizedBox(height: 14),
          ],
          if (bookState.error != null) ...[
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.dangerSoftBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.dangerBorder),
              ),
              child: Text(
                bookState.error!,
                style: TextStyle(fontSize: 12.5, color: p.danger),
              ),
            ),
            const SizedBox(height: 14),
          ],
          if (bookState.assignmentsLoaded) ...[
            LayoutBuilder(
              builder: (_, constraints) {
                final cols = constraints.maxWidth >= 700
                    ? 4
                    : (constraints.maxWidth >= 420 ? 2 : 1);
                const gap = 10.0;
                final cardWidth =
                    (constraints.maxWidth - (cols - 1) * gap) / cols;
                return Wrap(
                  spacing: gap,
                  runSpacing: gap,
                  children: [
                    SizedBox(
                      width: cardWidth,
                      child: ScholaKpiCard(
                        label: 'Total Records',
                        value: '${filteredAssignments.length}',
                        icon: Icons.menu_book_outlined,
                      ),
                    ),
                    SizedBox(
                      width: cardWidth,
                      child: ScholaKpiCard(
                        label: 'Given',
                        value: '$givenCount',
                        icon: Icons.outbound_outlined,
                        accentColor: p.primary,
                      ),
                    ),
                    SizedBox(
                      width: cardWidth,
                      child: ScholaKpiCard(
                        label: 'Returned',
                        value: '$returnedCount',
                        icon: Icons.assignment_returned_outlined,
                        accentColor: p.success,
                      ),
                    ),
                    SizedBox(
                      width: cardWidth,
                      child: ScholaKpiCard(
                        label: 'Lost',
                        value: '$lostCount',
                        icon: Icons.report_problem_outlined,
                        accentColor: p.danger,
                      ),
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
          ],
          if (bookState.assignmentsLoading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: ScholaLottiePlaceholder(
                title: 'Loading book records...',
                subtitle: 'Fetching latest assignments and statuses.',
              ),
            )
          else if (!bookState.assignmentsLoaded)
            ScholaEmptyState(
              icon: Icons.menu_book_outlined,
              title: 'Ready to load books',
              message: isParent
                  ? 'Select Refresh above to load books assigned to your child.'
                  : 'Pick a learner, class, or status scope above, then click Load Books.',
              action: FilledButton.icon(
                onPressed: _loadAssignments,
                icon: const Icon(Icons.download_outlined, size: 16),
                label: const Text('Load Books'),
              ),
            )
          else if (filteredAssignments.isEmpty)
            ScholaEmptyState(
              icon: Icons.inventory_2_outlined,
              title: 'No matching book records',
              message: search.isNotEmpty || _statusFilter != null
                  ? 'No book records match your current search or status filter.'
                  : (isParent
                        ? 'No books are assigned to this learner yet.'
                        : 'No books have been assigned for this selection yet.'),
            )
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!isParent) ...[
                  Builder(
                    builder: (_) {
                      final visibleIds =
                          filteredAssignments.map((a) => a.id).toSet();
                      final selectedItems = filteredAssignments
                          .where((a) => _selectedAssignmentIds.contains(a.id))
                          .toList();
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: BulkSelectionBar(
                          isBusy: _bulkUpdating,
                          visibleCount: filteredAssignments.length,
                          selectedCount: selectedItems.length,
                          itemLabelPlural: filteredAssignments.length == 1
                              ? 'copy'
                              : 'copies',
                          onToggleSelectAllVisible: () => setState(() {
                            if (selectedItems.length >= visibleIds.length) {
                              _selectedAssignmentIds.removeAll(visibleIds);
                            } else {
                              _selectedAssignmentIds.addAll(visibleIds);
                            }
                          }),
                          onClearSelection: () =>
                              setState(() => _selectedAssignmentIds.clear()),
                          actions: [
                            FilledButton.icon(
                              onPressed: _bulkUpdating
                                  ? null
                                  : () => _openBulkBookStatusDialog(
                                        selectedItems: selectedItems,
                                        targetStatus:
                                            BookAssignmentStatus.returned,
                                      ),
                              icon: const Icon(
                                Icons.assignment_returned_outlined,
                                size: 15,
                              ),
                              label: const Text('Mark Returned'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _bulkUpdating
                                  ? null
                                  : () => _openBulkBookStatusDialog(
                                        selectedItems: selectedItems,
                                        targetStatus: BookAssignmentStatus.lost,
                                      ),
                              icon: const Icon(
                                Icons.report_problem_outlined,
                                size: 15,
                              ),
                              label: const Text('Mark Lost'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _bulkUpdating
                                  ? null
                                  : () => _openBulkBookStatusDialog(
                                        selectedItems: selectedItems,
                                        targetStatus:
                                            BookAssignmentStatus.given,
                                      ),
                              icon: const Icon(Icons.undo, size: 15),
                              label: const Text('Restore Given'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
                for (final item in filteredAssignments) ...[
                  _buildAssignmentCard(
                    p: p,
                    item: item,
                    ecs: ecs,
                    isParent: isParent,
                    isAdmin: isAdmin,
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          if (!isParent) ...[
            const SizedBox(height: 18),
            ScholaCollapsibleSection(
              title: 'Registered Book Titles',
              subtitle:
                  'Admin-maintained catalog used when searching and assigning books.',
              icon: Icons.library_books_outlined,
              badgeText: bookState.titlesLoaded
                  ? '${bookState.titles.length} ${bookState.titles.length == 1 ? 'Title' : 'Titles'}'
                  : null,
              initiallyExpanded: isAdmin && !bookState.assignmentsLoaded,
              trailing: TextButton.icon(
                onPressed: bookState.titlesLoading
                    ? null
                    : () => ref
                          .read(bookTrackingProvider.notifier)
                          .loadBookTitles(force: true),
                icon: const Icon(Icons.refresh, size: 15),
                label: Text(bookState.titlesLoaded ? 'Refresh' : 'Load'),
              ),
              child: _buildTitlesCatalogBody(
                p: p,
                isAdmin: isAdmin,
                bookState: bookState,
                filteredTitles: filteredTitles,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildStaffControlsCard({
    required ScholaPalette p,
    required bool isAdmin,
    required List<ClassroomEntity> classrooms,
    required String? effectiveClassId,
    required List<LearnerEntity> classLearners,
    required String? effectiveLearnerId,
    required BookTrackingState bookState,
  }) {
    return ScholaCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              ScholaSegmentedSwitch<_BooksLoadMode>(
                selected: _loadMode,
                onChanged: (next) => setState(() {
                  _loadMode = next;
                  _selectedAssignmentIds.clear();
                }),
                options: [
                  const ScholaSegmentOption(
                    value: _BooksLoadMode.classroom,
                    label: 'By Class',
                    icon: Icons.class_outlined,
                  ),
                  const ScholaSegmentOption(
                    value: _BooksLoadMode.learner,
                    label: 'By Learner',
                    icon: Icons.person_outline,
                  ),
                  if (isAdmin)
                    const ScholaSegmentOption(
                      value: _BooksLoadMode.all,
                      label: 'All / Status',
                      icon: Icons.list_alt_outlined,
                    ),
                ],
              ),
              FilledButton.tonalIcon(
                onPressed: bookState.assignmentsLoading
                    ? null
                    : _loadAssignments,
                icon: const Icon(Icons.refresh, size: 16),
                label: Text(
                  bookState.assignmentsLoaded ? 'Refresh Selection' : 'Load',
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              if (_loadMode != _BooksLoadMode.all)
                SizedBox(
                  width: 240,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('filter_cls_$effectiveClassId'),
                    initialValue: effectiveClassId,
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
                    onChanged: (v) {
                      if (v == null) return;
                      setState(() {
                        _selectedClassroomId = v;
                        _selectedLearnerId = null;
                        _selectedAssignmentIds.clear();
                      });
                      if (_loadMode == _BooksLoadMode.learner) {
                        _loadLearnersForSelectedClass(v);
                      }
                    },
                  ),
                ),
              if (_loadMode == _BooksLoadMode.learner)
                SizedBox(
                  width: 260,
                  child: ScholaLottieDropdownField(
                    isLoading: _loadingClassLearners,
                    loadingMessage: 'Loading learners...',
                    labelText: 'Learner',
                    isDense: true,
                    needsFetch:
                        effectiveClassId != null &&
                        classLearners.isEmpty &&
                        !_loadingClassLearners,
                    onBeforeOpenFetch: effectiveClassId == null
                        ? null
                        : () => _loadLearnersForSelectedClass(effectiveClassId),
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(
                        'filter_lrn_${effectiveClassId}_${effectiveLearnerId}_${classLearners.length}',
                      ),
                      initialValue: effectiveLearnerId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Learner',
                        isDense: true,
                      ),
                      items: [
                        for (final l in classLearners)
                          DropdownMenuItem(
                            value: l.id,
                            child: Text(
                              '${l.name} (${l.admissionNo})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(() {
                        _selectedLearnerId = v;
                        _selectedAssignmentIds.clear();
                      }),
                    ),
                  ),
                ),
              SizedBox(
                width: 260,
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {
                    _selectedAssignmentIds.clear();
                  }),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search, size: 18),
                    hintText: 'Search title, SKU, or learner...',
                    isDense: true,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildStatusFilterRow(p),
        ],
      ),
    );
  }

  Widget _buildSearchAndStatusCard({
    required ScholaPalette p,
    required bool isParent,
  }) {
    return ScholaCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search, size: 18),
              hintText: 'Search by title, learning area, grade, or SKU...',
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          _buildStatusFilterRow(p),
        ],
      ),
    );
  }

  Widget _buildStatusFilterRow(ScholaPalette p) {
    final choices = <(BookAssignmentStatus?, String)>[
      (null, 'All'),
      (BookAssignmentStatus.given, 'Given'),
      (BookAssignmentStatus.returned, 'Returned'),
      (BookAssignmentStatus.lost, 'Lost'),
    ];
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final (value, label) in choices)
          ChoiceChip(
            label: Text(label),
            selected: _statusFilter == value,
            onSelected: (_) => setState(() {
              _statusFilter = value;
              _selectedAssignmentIds.clear();
            }),
          ),
      ],
    );
  }

  Widget _buildAssignmentCard({
    required ScholaPalette p,
    required BookAssignmentEntity item,
    required SchoolEcsState ecs,
    required bool isParent,
    required bool isAdmin,
  }) {
    final (fg, bg, bd, icon) = switch (item.status) {
      BookAssignmentStatus.given => (
        p.primary,
        p.primarySoftBg,
        p.primarySoftBorder,
        Icons.outbound_outlined,
      ),
      BookAssignmentStatus.returned => (
        p.success,
        p.successSoftBg,
        p.successBorder,
        Icons.assignment_returned_outlined,
      ),
      BookAssignmentStatus.lost => (
        p.danger,
        p.dangerSoftBg,
        p.dangerBorder,
        Icons.report_problem_outlined,
      ),
    };

    final classroom = ecs.classrooms
        .where((c) => c.id == item.classroomId)
        .firstOrNull;
    final classLabel = classroom != null
        ? '${classroom.gradeLevel} — ${classroom.name}'
        : item.gradeLevel;

    final isSelected = !isParent && _selectedAssignmentIds.contains(item.id);
    return ScholaCard(
      padding: const EdgeInsets.all(16),
      borderColor: isSelected ? p.primary : p.border,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.start,
            spacing: 10,
            runSpacing: 8,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!isParent)
                      Padding(
                        padding: const EdgeInsets.only(right: 6, top: 1),
                        child: SizedBox(
                          width: 24,
                          height: 24,
                          child: Checkbox(
                            value: isSelected,
                            onChanged: _bulkUpdating
                                ? null
                                : (checked) => setState(() {
                                    if (checked ?? false) {
                                      _selectedAssignmentIds.add(item.id);
                                    } else {
                                      _selectedAssignmentIds.remove(item.id);
                                    }
                                  }),
                          ),
                        ),
                      ),
                    Flexible(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                    Text(
                      item.title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${item.learningArea} · ${item.gradeLevel} · SKU: ${item.sku}',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: p.textSecondary,
                      ),
                    ),
                      ],
                    ),
                    ),
                  ],
                ),
              ),
              ScholaBadge(
                label: item.status.label,
                foreground: fg,
                background: bg,
                borderColor: bd,
                icon: icon,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            children: [
              if (!isParent)
                Text(
                  'Learner: ${item.learnerName}${item.admissionNo.isNotEmpty ? ' (${item.admissionNo})' : ''} · $classLabel',
                  style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                ),
              Text(
                'Received: ${formatBookDate(item.receivedDate)}',
                style: TextStyle(fontSize: 12.5, color: p.textSecondary),
              ),
              if (item.returnedDate != null)
                Text(
                  'Returned: ${formatBookDate(item.returnedDate)}',
                  style: TextStyle(fontSize: 12.5, color: p.success),
                ),
              if (item.condition != null)
                Text(
                  'Condition: ${item.condition!.label}',
                  style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                ),
            ],
          ),
          if (item.notes.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Note: ${item.notes}',
              style: TextStyle(fontSize: 12, color: p.textMuted),
            ),
          ],
          if (!isParent) ...[
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                if (item.status != BookAssignmentStatus.returned)
                  OutlinedButton.icon(
                    onPressed: () => showUpdateBookStatusDialog(
                      context,
                      ref,
                      assignment: item,
                      targetStatus: BookAssignmentStatus.returned,
                    ),
                    icon: const Icon(Icons.assignment_returned_outlined, size: 15),
                    label: const Text('Mark Returned'),
                  ),
                if (item.status != BookAssignmentStatus.lost)
                  OutlinedButton.icon(
                    onPressed: () => showUpdateBookStatusDialog(
                      context,
                      ref,
                      assignment: item,
                      targetStatus: BookAssignmentStatus.lost,
                    ),
                    icon: const Icon(Icons.report_problem_outlined, size: 15),
                    label: const Text('Mark Lost'),
                  ),
                if (item.status != BookAssignmentStatus.given)
                  OutlinedButton.icon(
                    onPressed: () => showUpdateBookStatusDialog(
                      context,
                      ref,
                      assignment: item,
                      targetStatus: BookAssignmentStatus.given,
                    ),
                    icon: const Icon(Icons.undo, size: 15),
                    label: const Text('Restore to Given'),
                  ),
                if (isAdmin)
                  TextButton.icon(
                    onPressed: () => _confirmDeleteAssignment(item),
                    style: TextButton.styleFrom(foregroundColor: p.danger),
                    icon: const Icon(Icons.delete_outline, size: 15),
                    label: const Text('Delete'),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildTitlesCatalogBody({
    required ScholaPalette p,
    required bool isAdmin,
    required BookTrackingState bookState,
    required List<BookTitleEntity> filteredTitles,
  }) {
    if (bookState.titlesLoading) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: ScholaLottiePlaceholder(
          title: 'Loading registered titles...',
          subtitle: null,
          compact: true,
          loaderSize: 40,
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 300,
              child: TextField(
                controller: _titleSearchCtrl,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search, size: 18),
                  hintText: 'Search catalog by title, grade, or subject...',
                  isDense: true,
                ),
              ),
            ),
            if (isAdmin)
              FilledButton.icon(
                onPressed: () => showRegisterBookTitleDialog(context, ref),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Register Book Title'),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (!bookState.titlesLoaded)
          Text(
            'Click Load above to fetch registered book titles.',
            style: TextStyle(fontSize: 12.5, color: p.textSecondary),
          )
        else if (filteredTitles.isEmpty)
          Text(
            bookState.titles.isEmpty
                ? 'No book titles registered yet.'
                : 'No titles match your search.',
            style: TextStyle(fontSize: 12.5, color: p.textSecondary),
          )
        else
          Column(
            children: [
              for (var i = 0; i < filteredTitles.length; i++) ...[
                if (i > 0) Divider(height: 1, color: p.border),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  title: Text(
                    filteredTitles[i].title,
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                  subtitle: Text(
                    '${filteredTitles[i].gradeLevel} · ${filteredTitles[i].learningArea}',
                    style: TextStyle(fontSize: 12, color: p.textSecondary),
                  ),
                  trailing: isAdmin
                      ? Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Edit grade or learning area',
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              onPressed: () => showRegisterBookTitleDialog(
                                context,
                                ref,
                                existing: filteredTitles[i],
                              ),
                            ),
                            IconButton(
                              tooltip: 'Delete title',
                              icon: Icon(
                                Icons.delete_outline,
                                size: 18,
                                color: p.danger,
                              ),
                              onPressed: () =>
                                  _confirmDeleteTitle(filteredTitles[i]),
                            ),
                          ],
                        )
                      : null,
                ),
              ],
            ],
          ),
      ],
    );
  }
}
