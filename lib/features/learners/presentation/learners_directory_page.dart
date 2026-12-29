import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../app/router.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/teacher_scope.dart';
import '../../../core/i18n/i18n.dart';
import '../../../core/platform/web_io.dart';
import '../../../core/utils/csv.dart';
import '../../../core/utils/print_report.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/bulk_selection_bar.dart';
import '../../../core/widgets/lottie_loading_widgets.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../domain/learner.dart';
import '../domain/learner_longitudinal_system.dart';
import 'widgets/bulk_learner_action_dialog.dart';

class LearnersDirectoryPage extends ConsumerStatefulWidget {
  const LearnersDirectoryPage({super.key});

  @override
  ConsumerState<LearnersDirectoryPage> createState() =>
      _LearnersDirectoryPageState();
}

class _LearnersDirectoryPageState extends ConsumerState<LearnersDirectoryPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  Timer? _searchDebounce;
  String _search = '';
  String _classroomId = '';
  String _cohort = 'enrolled'; // 'enrolled' | 'graduated' | 'transferred'
  String _exitedYear = 'ALL';
  int _currentPage = 0;
  int _pageSize = 24;
  bool _pageDataLoading = false;
  final Set<String> _loadedEnrolledClassIds = {};
  final Set<String> _loadedExitedScopes = {};
  final Set<String> _selectedLearnerIds = {};

  @override
  void initState() {
    super.initState();
    final requestedClassroom = ref.read(learnersFilterClassroomProvider);
    if (requestedClassroom != null && requestedClassroom.isNotEmpty) {
      _classroomId = requestedClassroom;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final ecs = ref.read(schoolEcsProvider);
      final req = ref.read(learnersFilterClassroomProvider);
      if (req != null) {
        ref.read(learnersFilterClassroomProvider.notifier).state = null;
      }
      if (!ecs.isLiveSynced) {
        return;
      }
      await ref.read(schoolEcsProvider.notifier).ensureCatalogLoaded();
      if (!mounted) return;
      if (req != null && req.isNotEmpty) {
        setState(() {
          _classroomId = req;
          _cohort = 'enrolled';
        });
        await _loadSelectedCohort(forceRefresh: false);
      }
    });
  }

  String _exitedScopeKey(String cohort, String year) => '$cohort:$year';

  bool _isCurrentOrderLoaded(SchoolEcsState ecs, String effectiveClassId) {
    if (!ecs.isLiveSynced) return true;
    if (_cohort == 'enrolled') {
      return _loadedEnrolledClassIds.contains('all') ||
          _loadedEnrolledClassIds.contains(effectiveClassId);
    }
    return _loadedExitedScopes.contains(_exitedScopeKey(_cohort, 'ALL')) ||
        _loadedExitedScopes.contains(_exitedScopeKey(_cohort, _exitedYear));
  }

  Future<void> _loadSelectedCohort({
    String? classroomIdOverride,
    bool forceRefresh = false,
  }) async {
    if (_pageDataLoading) return;
    if (mounted) {
      setState(() => _pageDataLoading = true);
    }
    try {
      final notifier = ref.read(schoolEcsProvider.notifier);
      await notifier.ensureCatalogLoaded();
      if (_cohort == 'enrolled') {
        final targetClass = (classroomIdOverride ?? _classroomId).trim();
        if (targetClass.isEmpty) {
          return;
        }
        await notifier.ensureLearnersLoaded(
          classroomId: targetClass == 'all' ? null : targetClass,
          forceRefresh: forceRefresh,
        );
        if (mounted) {
          setState(() {
            _loadedEnrolledClassIds.add(targetClass);
            _currentPage = 0;
          });
        }
      } else {
        await notifier.ensureExitedLearnersLoaded(
          exitType: _cohort,
          year: _exitedYear == 'ALL' ? null : _exitedYear,
          forceRefresh: forceRefresh,
        );
        if (mounted) {
          setState(() {
            _loadedExitedScopes.add(_exitedScopeKey(_cohort, _exitedYear));
            _currentPage = 0;
          });
        }
      }
    } finally {
      if (mounted) {
        setState(() => _pageDataLoading = false);
      }
    }
  }

  @override
  void dispose() {
    _searchDebounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  String tr(String en) => translate(ref.read(langProvider), en);

  Future<void> _reEnrollExitedLearner(
    BuildContext context,
    ExitedLearnerRecord record,
  ) async {
    final notifier = ref.read(schoolEcsProvider.notifier);
    final conflict = await notifier.restoreExitedLearnerToActive(
      learnerId: record.id,
    );
    if (!context.mounted) return;
    if (conflict != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(conflict.message)),
      );
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          '${record.learner.name} re-enrolled to active learners.',
        ),
      ),
    );
  }

  void _exportLearnersCsv({
    required List<LearnerEntity> learners,
    required List<ExitedLearnerRecord> exitedRecords,
    required Map<String, String> classNameById,
    bool selectedOnly = false,
  }) {
    String className(String id) => classNameById[id] ?? id;
    final date = DateTime.now().toIso8601String().substring(0, 10);
    final suffix = selectedOnly ? '-selected' : '';
    if (_cohort == 'enrolled') {
      final csv = toCsv<LearnerEntity>(learners, [
        CsvColumn('Admission No', (l) => l.admissionNo),
        CsvColumn('Name', (l) => l.name),
        CsvColumn('Class', (l) => className(l.classroomId)),
        CsvColumn('Status', (l) => l.enrollmentStatus),
        CsvColumn('Registered', (l) => l.registeredAt),
        CsvColumn('Parent/Guardian', (l) => l.parentName),
        CsvColumn('Parent Email', (l) => l.parentEmail),
        CsvColumn('Guardian Phone', (l) => l.guardianPhone),
      ]);
      final filename = 'learners-enrolled$suffix-$date.csv';
      downloadTextFile(filename, csv);
      if (mounted) {
        showActionSnackBar(
          context,
          kind: ActionFeedbackKind.success,
          message: 'Exported ${learners.length} learner(s) to $filename.',
        );
      }
    } else {
      final csv = toCsv<ExitedLearnerRecord>(exitedRecords, [
        CsvColumn('Admission No', (r) => r.learner.admissionNo),
        CsvColumn('Name', (r) => r.learner.name),
        CsvColumn('Cohort', (r) => r.exitType),
        CsvColumn('Exit Year', (r) => r.exitYear),
        CsvColumn(
          'Last Class',
          (r) => r.previousClassroomName ?? className(r.learner.classroomId),
        ),
        CsvColumn('Reason', (r) => r.exitReason),
        CsvColumn('Destination School', (r) => r.destinationSchool ?? ''),
        CsvColumn('Parent/Guardian', (r) => r.learner.parentName),
        CsvColumn('Guardian Phone', (r) => r.learner.guardianPhone),
      ]);
      final filename =
          'learners-$_cohort-${_exitedYear.toLowerCase()}$suffix-$date.csv';
      downloadTextFile(filename, csv);
      if (mounted) {
        showActionSnackBar(
          context,
          kind: ActionFeedbackKind.success,
          message: 'Exported ${exitedRecords.length} record(s) to $filename.',
        );
      }
    }
  }

  Future<void> _runBulkLearnerAction(
    BuildContext context,
    SchoolEcsState ecs,
    BulkLearnerActionType action,
    List<LearnerEntity> selectedLearners,
  ) async {
    if (selectedLearners.isEmpty) return;
    final notifier = ref.read(schoolEcsProvider.notifier);
    final result = await showBulkLearnerActionDialog(
      context: context,
      ecs: ecs,
      notifier: notifier,
      action: action,
      learners: selectedLearners,
    );
    if (result == null || !mounted) return;
    setState(() {
      _selectedLearnerIds.clear();
      // Keep only failed rows selected so the admin can retry in one click.
      for (final failure in result.failures) {
        _selectedLearnerIds.add(failure.learnerId);
      }
    });
    if (!context.mounted) return;
    showBulkLearnerResultSnackBar(
      context: context,
      notifier: notifier,
      result: result,
      onAfterUndo: () {
        if (mounted) {
          setState(() => _selectedLearnerIds.clear());
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(langProvider); // rebuild when the language changes
    ref.listen<String?>(learnersFilterClassroomProvider, (_, next) {
      if (next != null && mounted) {
        setState(() {
          _classroomId = next;
          _cohort = 'enrolled';
          _currentPage = 0;
          _selectedLearnerIds.clear();
        });
        ref.read(learnersFilterClassroomProvider.notifier).state = null;
        if (ref.read(schoolEcsProvider).isLiveSynced) {
          _loadSelectedCohort(classroomIdOverride: next);
        }
      }
    });
    final p = context.schola;
    final user = ref.watch(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final ecs = ref.watch(schoolEcsProvider);
    final scope = TeacherScope.resolve(ecs, role: role, user: user);
    final visibleClassrooms = scope.visibleClassrooms(ecs);
    final classNameById = {for (final c in ecs.classrooms) c.id: c.name};
    if (_classroomId.isEmpty && visibleClassrooms.isNotEmpty) {
      _classroomId = visibleClassrooms.first.id;
    }
    final effectiveClassroomId = (_classroomId == 'all' ||
            visibleClassrooms.any((c) => c.id == _classroomId))
        ? _classroomId
        : (visibleClassrooms.firstOrNull?.id ?? 'all');
    final selectedParentLearnerId = ref.watch(selectedParentLearnerIdProvider);
    final isParent = role == PortalRole.parent;
    final isOrderLoaded =
        isParent || _isCurrentOrderLoaded(ecs, effectiveClassroomId);
    final activeYearNum = int.tryParse(ecs.activeAcademicYear) ?? DateTime.now().year;
    final menuExitYears = ({
      ...ecs.exitedYears,
      for (var y = activeYearNum; y >= activeYearNum - 4; y--) '$y',
    }.toList()
      ..sort((a, b) => b.compareTo(a)));

    bool canViewExited(ExitedLearnerRecord r) =>
        !scope.isTeacher ||
        scope.homeroomClassroomIds.contains(r.learner.classroomId) ||
        scope.homeroomClassrooms
            .any((c) => c.name == r.previousClassroomName);

    final activeLearners = scope.visibleLearners(ecs.activeLearners);
    final scopedGraduatedAll = ecs.graduatedLearners.where(canViewExited).toList();
    final scopedTransferredAll =
        ecs.transferredLearners.where(canViewExited).toList();
    final exitedRecords = (_cohort == 'graduated'
            ? ecs.graduatedLearnersForYear(_exitedYear)
            : _cohort == 'transferred'
                ? ecs.transferredLearnersForYear(_exitedYear)
                : const <ExitedLearnerRecord>[])
        .where(canViewExited)
        .toList();

    final q = _search.trim().toLowerCase();

    final parentLearners = <LearnerEntity>[
      if (role == PortalRole.parent)
        for (final id in user?.linkedLearnerIds ?? const <String>[])
          if (ecs.findAnyLearnerById(id) != null) ecs.findAnyLearnerById(id)!,
    ];

    final filteredActive = activeLearners.where((l) {
      final matchClass = effectiveClassroomId == 'all' ||
          l.classroomId == effectiveClassroomId;
      final streamName = classNameById[l.classroomId]?.toLowerCase() ?? '';
      final matchSearch = q.isEmpty ||
          l.name.toLowerCase().contains(q) ||
          l.admissionNo.toLowerCase().contains(q) ||
          streamName.contains(q);
      return matchClass && matchSearch;
    }).toList();

    final filteredExited = exitedRecords.where((rec) {
      final l = rec.learner;
      final prevStream = (rec.previousClassroomName ??
              classNameById[l.classroomId] ??
              '')
          .toLowerCase();
      final matchSearch = q.isEmpty ||
          l.name.toLowerCase().contains(q) ||
          l.admissionNo.toLowerCase().contains(q) ||
          prevStream.contains(q) ||
          (rec.destinationSchool?.toLowerCase().contains(q) ?? false);
      return matchSearch;
    }).toList();

    final displayLearners = role == PortalRole.parent
        ? parentLearners
        : (_cohort == 'enrolled'
            ? filteredActive
            : filteredExited.map((r) => r.learner).toList());
    final exitedById = {
      for (final r in filteredExited) r.id: r,
    };

    final totalCount = displayLearners.length;
    final totalPages = totalCount == 0 ? 1 : (totalCount / _pageSize).ceil();
    final safePage = _currentPage.clamp(0, totalPages - 1);
    final startIndex = totalCount == 0 ? 0 : safePage * _pageSize;
    final endIndex = (startIndex + _pageSize).clamp(0, totalCount);
    final pagedLearners = role == PortalRole.parent
        ? displayLearners
        : displayLearners.sublist(startIndex, endIndex);
    final activeClassroomLabel = effectiveClassroomId == 'all'
        ? (role == PortalRole.teacher ? 'All My Classes' : 'All Classrooms')
        : (classNameById[effectiveClassroomId] ?? effectiveClassroomId);

    final isAdmin = role == PortalRole.admin;
    final visibleIds = displayLearners.map((l) => l.id).toSet();
    final effectiveSelectedLearners = isAdmin
        ? displayLearners
            .where((l) => _selectedLearnerIds.contains(l.id))
            .toList()
        : const <LearnerEntity>[];
    final effectiveSelectedCount = effectiveSelectedLearners.length;
    final effectiveSelectedExited = isAdmin
        ? filteredExited
            .where((r) => _selectedLearnerIds.contains(r.id))
            .toList()
        : const <ExitedLearnerRecord>[];

    final showPageOverlay = _pageDataLoading;

    return ScholaPageContainer(
      children: [
        ScholaLoadingOverlay(
          isLoading: showPageOverlay,
          message: _cohortLoadingMessage(_cohort),
          subtitle: _cohort == 'enrolled'
              ? 'Loading $activeClassroomLabel learners...'
              : 'Loading $_cohort records${_exitedYear == 'ALL' ? '' : ' for $_exitedYear'}...',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScholaSectionHeader(
          title: role == PortalRole.parent
              ? tr('My Children')
              : 'Learners Directory',
          subtitle: role == PortalRole.parent
              ? 'Select a linked child to view full academic progress, attendance, and diary notes.'
              : _cohort == 'enrolled'
                  ? 'Currently enrolled learners remain visible across all academic years. Switch cohorts to browse Graduated or Transferred records by year.'
                  : _cohort == 'graduated'
                      ? 'Graduated cohorts organized by exit year. Historical portfolios remain preserved.'
                      : 'Transferred learners organized by exit year with destination school and reason.',
          actions: [
            if (role != PortalRole.parent) ...[
              OutlinedButton.icon(
                onPressed: displayLearners.isEmpty
                    ? null
                    : () => _exportLearnersCsv(
                        learners: displayLearners,
                        exitedRecords: filteredExited,
                        classNameById: classNameById,
                      ),
                icon: const Icon(Icons.download_outlined, size: 15),
                label: const Text('Export CSV'),
              ),
              OutlinedButton.icon(
                onPressed: displayLearners.isEmpty
                    ? null
                    : () {
                        final html = buildLearnersRosterHtml(
                          ecs,
                          displayLearners,
                          classroomLabel: _cohort == 'enrolled'
                              ? activeClassroomLabel
                              : (_exitedYear == 'ALL'
                                  ? 'All Years'
                                  : 'Year $_exitedYear'),
                          cohort: _cohort,
                          exitedRecords: filteredExited,
                        );
                        printHtml(html);
                      },
                icon: const Icon(Icons.print_outlined, size: 15),
                label: const Text('Print / PDF'),
              ),
              SizedBox(
                width: 220,
                child: TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    hintText: 'Search name, adm no, stream...',
                    prefixIcon: const Icon(Icons.search, size: 16),
                    suffixIcon: ValueListenableBuilder<TextEditingValue>(
                      valueListenable: _searchCtrl,
                      builder: (context, val, _) {
                        if (val.text.isEmpty) {
                          return const SizedBox.shrink();
                        }
                        return IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close, size: 16),
                          onPressed: () {
                            _searchDebounce?.cancel();
                            _searchCtrl.clear();
                            setState(() {
                              _search = '';
                              _currentPage = 0;
                              _selectedLearnerIds.clear();
                            });
                          },
                        );
                      },
                    ),
                  ),
                  onChanged: (v) {
                    _searchDebounce?.cancel();
                    _searchDebounce = Timer(
                      const Duration(milliseconds: 280),
                      () {
                        if (!mounted) return;
                        setState(() {
                          _search = v;
                          _currentPage = 0;
                          _selectedLearnerIds.clear();
                        });
                      },
                    );
                  },
                ),
              ),
              if (_cohort == 'enrolled')
                SizedBox(
                  width: 210,
                  child: ScholaLottieDropdownField(
                    isLoading:
                        ecs.hasAnyLoadingScope && visibleClassrooms.isEmpty,
                    labelText: 'Class / Stream',
                    loadingMessage: 'Loading classrooms...',
                    child: DropdownButtonFormField<String>(
                      key: ValueKey((
                        'dd_25',
                        effectiveClassroomId,
                        visibleClassrooms.length,
                      )),
                      initialValue: effectiveClassroomId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Class / Stream',
                      ),
                      items: [
                        ...visibleClassrooms.map(
                          (c) => DropdownMenuItem(
                            value: c.id,
                            child: Text(c.name, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                        DropdownMenuItem(
                          value: 'all',
                          child: Text(
                            role == PortalRole.teacher
                                ? 'All My Classes'
                                : 'All Classrooms',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) {
                          setState(() {
                            _classroomId = v;
                            _currentPage = 0;
                            _selectedLearnerIds.clear();
                          });
                        }
                      },
                    ),
                  ),
                )
              else
                SizedBox(
                  width: 170,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey(
                      ('dd_exit_yr', _exitedYear, menuExitYears.length),
                    ),
                    initialValue: _exitedYear == 'ALL' ||
                            menuExitYears.contains(_exitedYear)
                        ? _exitedYear
                        : 'ALL',
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Exit Year',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: 'ALL',
                        child: Text('All Years'),
                      ),
                      ...menuExitYears.map(
                        (y) => DropdownMenuItem(
                          value: y,
                          child: Text('Year $y'),
                        ),
                      ),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setState(() {
                          _exitedYear = v;
                          _currentPage = 0;
                          _selectedLearnerIds.clear();
                        });
                      }
                    },
                  ),
                ),
              FilledButton.icon(
                onPressed: _pageDataLoading ||
                        (_cohort == 'enrolled' &&
                            visibleClassrooms.isEmpty &&
                            effectiveClassroomId != 'all')
                    ? null
                    : () => _loadSelectedCohort(
                          classroomIdOverride: effectiveClassroomId,
                          forceRefresh: isOrderLoaded,
                        ),
                icon: Icon(
                  isOrderLoaded ? Icons.refresh : Icons.download_outlined,
                  size: 16,
                ),
                label: Text(
                  _pageDataLoading
                      ? 'Loading...'
                      : (isOrderLoaded
                          ? 'Refresh'
                          : (_cohort == 'enrolled'
                              ? 'Load Learners'
                              : (_cohort == 'graduated'
                                  ? 'Load Graduated'
                                  : 'Load Transferred'))),
                ),
              ),
            ],
          ],
        ),
        if (role != PortalRole.parent) ...[
          const SizedBox(height: 12),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ScholaSegmentedSwitch<String>(
              selected: _cohort,
              onChanged: (next) => setState(() {
                _cohort = next;
                _currentPage = 0;
                _selectedLearnerIds.clear();
              }),
              options: [
                ScholaSegmentOption(
                  value: 'enrolled',
                  label: (!ecs.isLiveSynced ||
                          _loadedEnrolledClassIds.isNotEmpty)
                      ? 'Enrolled (${activeLearners.length})'
                      : 'Enrolled',
                  icon: Icons.school_outlined,
                ),
                ScholaSegmentOption(
                  value: 'graduated',
                  label: (!ecs.isLiveSynced ||
                          _loadedExitedScopes.any((k) => k.startsWith('graduated:')))
                      ? 'Graduated (${scopedGraduatedAll.length})'
                      : 'Graduated',
                  icon: Icons.workspace_premium_outlined,
                ),
                ScholaSegmentOption(
                  value: 'transferred',
                  label: (!ecs.isLiveSynced ||
                          _loadedExitedScopes.any((k) => k.startsWith('transferred:')))
                      ? 'Transferred (${scopedTransferredAll.length})'
                      : 'Transferred',
                  icon: Icons.swap_horiz_outlined,
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        ScholaTabLoadingGate(
          tabKey: 'learners_$_cohort',
          loadingMessage: _cohortLoadingMessage(_cohort),
          isDataLoading: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!isOrderLoaded)
                ScholaEmptyState(
                  icon: _cohort == 'enrolled'
                      ? Icons.school_outlined
                      : (_cohort == 'graduated'
                          ? Icons.workspace_premium_outlined
                          : Icons.swap_horiz_outlined),
                  title: _cohort == 'enrolled'
                      ? 'Ready to load $activeClassroomLabel'
                      : (_cohort == 'graduated'
                          ? 'Ready to load graduated learners'
                          : 'Ready to load transferred learners'),
                  message: _cohort == 'enrolled'
                      ? 'Choose a class stream above and click Load Learners to fetch only the group you need.'
                      : 'Pick an exit year above (or leave All Years) and click Load to view those records.',
                  action: FilledButton.icon(
                    onPressed: _pageDataLoading
                        ? null
                        : () => _loadSelectedCohort(
                              classroomIdOverride: effectiveClassroomId,
                            ),
                    icon: const Icon(Icons.download_outlined, size: 16),
                    label: Text(
                      _cohort == 'enrolled'
                          ? 'Load $activeClassroomLabel'
                          : (_cohort == 'graduated'
                              ? 'Load Graduated'
                              : 'Load Transferred'),
                    ),
                  ),
                )
              else if (displayLearners.isEmpty)
          ScholaEmptyState(
            icon: Icons.groups_outlined,
            title: role == PortalRole.parent
                ? 'No linked children yet'
                : (role == PortalRole.teacher && visibleClassrooms.isEmpty)
                    ? 'No homeroom class assigned'
                    : _cohort == 'enrolled'
                        ? 'No matching enrolled learners'
                        : _cohort == 'graduated'
                            ? 'No graduated learners found'
                            : 'No transferred learners found',
            message: role == PortalRole.parent
                ? 'Ask your school administrator to link your guardian account to a learner profile in School Setup.'
                : (role == PortalRole.teacher && visibleClassrooms.isEmpty)
                    ? 'No stream lists you as class teacher yet.'
                    : _cohort == 'enrolled'
                        ? 'Try another class stream or clear your search.'
                        : _exitedYear == 'ALL'
                            ? 'Graduated and transferred learners appear here once recorded.'
                            : 'No learners recorded in $_cohort for $_exitedYear.',
            action: (effectiveClassroomId != 'all' ||
                        _search.trim().isNotEmpty ||
                        _exitedYear != 'ALL') &&
                    role != PortalRole.parent
                ? OutlinedButton.icon(
                    onPressed: () {
                      _searchDebounce?.cancel();
                      _searchCtrl.clear();
                      setState(() {
                        _search = '';
                        _exitedYear = 'ALL';
                        _currentPage = 0;
                      });
                    },
                    icon: const Icon(Icons.filter_alt_off_outlined, size: 15),
                    label: const Text('Reset Search & Filters'),
                  )
                : null,
          )
        else ...[
          if (isAdmin) ...[
            BulkSelectionBar(
              visibleCount: displayLearners.length,
              selectedCount: effectiveSelectedCount,
              itemLabelPlural: displayLearners.length == 1
                  ? 'learner'
                  : 'learners',
              onToggleSelectAllVisible: () => setState(() {
                if (effectiveSelectedCount >= visibleIds.length) {
                  _selectedLearnerIds.removeAll(visibleIds);
                } else {
                  _selectedLearnerIds.addAll(visibleIds);
                }
              }),
              onClearSelection: () =>
                  setState(() => _selectedLearnerIds.clear()),
              actions: [
                if (_cohort == 'enrolled') ...[
                  OutlinedButton.icon(
                    onPressed: () => _runBulkLearnerAction(
                      context,
                      ecs,
                      BulkLearnerActionType.promote,
                      effectiveSelectedLearners,
                    ),
                    icon: const Icon(Icons.drive_file_move_outlined, size: 15),
                    label: const Text('Promote / Move'),
                  ),
                  FilledButton.icon(
                    onPressed: () => _runBulkLearnerAction(
                      context,
                      ecs,
                      BulkLearnerActionType.graduate,
                      effectiveSelectedLearners,
                    ),
                    icon: const Icon(Icons.workspace_premium_outlined, size: 15),
                    label: const Text('Graduate'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _runBulkLearnerAction(
                      context,
                      ecs,
                      BulkLearnerActionType.transfer,
                      effectiveSelectedLearners,
                    ),
                    icon: const Icon(Icons.swap_horiz_outlined, size: 15),
                    label: const Text('Transfer'),
                  ),
                ] else
                  FilledButton.icon(
                    onPressed: () => _runBulkLearnerAction(
                      context,
                      ecs,
                      BulkLearnerActionType.reenroll,
                      effectiveSelectedLearners,
                    ),
                    icon: const Icon(Icons.restore_outlined, size: 15),
                    label: const Text('Re-enroll'),
                  ),
                OutlinedButton.icon(
                  onPressed: () => _exportLearnersCsv(
                    learners: effectiveSelectedLearners,
                    exitedRecords: effectiveSelectedExited,
                    classNameById: classNameById,
                    selectedOnly: true,
                  ),
                  icon: const Icon(Icons.download_outlined, size: 15),
                  label: const Text('Export Selected'),
                ),
              ],
            ),
            const SizedBox(height: 12),
          ],
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCols = constraints.maxWidth >= 820;
              final cardWidth = twoCols
                  ? (constraints.maxWidth - 16) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: 16,
                runSpacing: 16,
                children: pagedLearners.map((learner) {
                  final exitedRec =
                      exitedById[learner.id] ?? ecs.findExitedLearnerById(learner.id);
                  final classroom = ecs.classrooms
                      .where((c) => c.id == learner.classroomId)
                      .firstOrNull;
                  final location = learner.locationId == null
                      ? null
                      : ecs.locations
                          .where((loc) => loc.id == learner.locationId)
                          .firstOrNull;
                  final classTeacher = classroom?.classTeacherId == null
                      ? null
                      : ecs.teachers
                          .where((t) => t.id == classroom!.classTeacherId)
                          .firstOrNull;
                  final report = LearnerLongitudinalSystem.buildReport(
                    ecs,
                    learner.id,
                    role,
                    const LearnerTimeframe(
                      preset: TimeframePreset.sinceRegistration,
                    ),
                    allowedSubjectIds:
                        role == PortalRole.teacher ? scope.assignedSubjectIds : null,
                  );
                  final isSelectedChild = role == PortalRole.parent &&
                      selectedParentLearnerId == learner.id;
                  final isActive = !learner.isExited &&
                      learner.enrollmentStatus == 'Active';
                  final badgeLabel = exitedRec != null
                      ? (exitedRec.isGraduated
                          ? 'Class of ${exitedRec.exitYear}'
                          : 'Transferred ${exitedRec.exitYear}')
                      : learner.enrollmentStatus;
                  final badgeFg = exitedRec != null
                      ? (exitedRec.isGraduated ? p.primary : p.indigo)
                      : (isActive ? p.success : p.warning);
                  final badgeBg = exitedRec != null
                      ? (exitedRec.isGraduated ? p.primarySoftBg : p.indigoSoftBg)
                      : (isActive ? p.successSoftBg : p.warningSoftBg);
                  final badgeBorder = exitedRec != null
                      ? (exitedRec.isGraduated
                          ? p.primarySoftBorder
                          : p.indigoSoftBorder)
                      : (isActive ? p.successBorder : p.warningBorder);

                  final isCardSelected =
                      isAdmin && _selectedLearnerIds.contains(learner.id);
                  return SizedBox(
                    width: cardWidth,
                    child: ScholaCard(
                      padding: const EdgeInsets.all(18),
                      borderColor: (isSelectedChild || isCardSelected)
                          ? p.primary
                          : p.border,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (isAdmin) ...[
                                Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: Checkbox(
                                      value: isCardSelected,
                                      onChanged: (checked) => setState(() {
                                        if (checked ?? false) {
                                          _selectedLearnerIds.add(learner.id);
                                        } else {
                                          _selectedLearnerIds.remove(learner.id);
                                        }
                                      }),
                                    ),
                                  ),
                                ),
                              ],
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${learner.admissionNo} · ${classroom?.name ?? exitedRec?.previousClassroomName ?? ''}${location != null ? ' · ${location.name}' : ''}',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: p.textMuted,
                                      ),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      learner.name,
                                      style: TextStyle(
                                        fontSize: 16.5,
                                        fontWeight: FontWeight.w700,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      exitedRec != null
                                          ? '${exitedRec.exitReason}${exitedRec.destinationSchool != null ? ' · To: ${exitedRec.destinationSchool}' : ''}'
                                          : 'Class Teacher: ${classTeacher?.name ?? 'Unassigned'} · Reg ${learner.registeredAt}',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: p.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              ScholaBadge(
                                label: badgeLabel,
                                foreground: badgeFg,
                                background: badgeBg,
                                borderColor: badgeBorder,
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          Divider(height: 1, color: p.divider),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: _MetricTile(
                                  label: 'Avg Mastery',
                                  value: report?.averageScore != null
                                      ? '${report!.averageScore}%'
                                      : '—',
                                ),
                              ),
                              Expanded(
                                child: _MetricTile(
                                  label: 'Attendance',
                                  value: report?.attendanceRate != null
                                      ? '${report!.attendanceRate}%'
                                      : '—',
                                ),
                              ),
                              Expanded(
                                child: _MetricTile(
                                  label: 'Diary Logs',
                                  value: '${report?.diary.length ?? 0}',
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Divider(height: 1, color: p.divider),
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'Guardian: ${learner.parentName}${location != null ? ' · Zone: ${location.zone}' : ''}',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: p.textMuted,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              if (role == PortalRole.admin && exitedRec != null) ...[
                                OutlinedButton(
                                  onPressed: () =>
                                      _reEnrollExitedLearner(context, exitedRec),
                                  child: const Text('Re-enroll'),
                                ),
                                const SizedBox(width: 8),
                              ],
                              FilledButton.icon(
                                onPressed: () {
                                  if (role == PortalRole.parent) {
                                    ref
                                        .read(selectedParentLearnerIdProvider
                                            .notifier)
                                        .state = learner.id;
                                  }
                                  PortalNavigator.go(
                                    context,
                                    '/learners/${learner.id}',
                                  );
                                },
                                icon: const Icon(Icons.arrow_forward, size: 15),
                                label: const Text('Open Profile'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
          if (role != PortalRole.parent) ...[
            const SizedBox(height: 16),
            ScholaCard(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 10,
                children: [
                  Text(
                    'Showing ${startIndex + 1}-$endIndex of $totalCount ${totalCount == 1 ? 'learner' : 'learners'}',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: p.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 10,
                    runSpacing: 8,
                    children: [
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'Per page:',
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textMuted,
                            ),
                          ),
                          const SizedBox(width: 6),
                          SizedBox(
                            width: 78,
                            child: DropdownButtonFormField<int>(
                              key: ValueKey(('dd_page_size', _pageSize)),
                              initialValue: _pageSize,
                              isDense: true,
                              decoration: const InputDecoration(
                                contentPadding: EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 6,
                                ),
                              ),
                              items: const [12, 24, 48]
                                  .map(
                                    (s) => DropdownMenuItem(
                                      value: s,
                                      child: Text('$s'),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (next) {
                                if (next != null) {
                                  setState(() {
                                    _pageSize = next;
                                    _currentPage = 0;
                                  });
                                }
                              },
                            ),
                          ),
                        ],
                      ),
                      OutlinedButton.icon(
                        onPressed: safePage > 0
                            ? () => setState(() => _currentPage = safePage - 1)
                            : null,
                        icon: const Icon(Icons.chevron_left, size: 16),
                        label: const Text('Previous'),
                      ),
                      Text(
                        'Page ${safePage + 1} of $totalPages',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      OutlinedButton.icon(
                        onPressed: safePage + 1 < totalPages
                            ? () => setState(() => _currentPage = safePage + 1)
                            : null,
                        icon: const Icon(Icons.chevron_right, size: 16),
                        label: const Text('Next'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
              ],
            ],
          ),
        ),
            ],
          ),
        ),
      ],
    );
  }

  String _cohortLoadingMessage(String cohort) {
    switch (cohort) {
      case 'graduated':
        return 'Loading graduated cohorts...';
      case 'transferred':
        return 'Loading transferred learner records...';
      default:
        return 'Loading enrolled learners...';
    }
  }
}

class _MetricTile extends StatelessWidget {
  const _MetricTile({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11, color: p.textMuted)),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
