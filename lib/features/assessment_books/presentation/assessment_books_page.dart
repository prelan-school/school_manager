import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../app/router.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/csv_imports.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/teacher_scope.dart';
import '../../../core/widgets/csv_import_dialog.dart';
import '../../../core/widgets/data_entry_templates_dialog.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/lottie_loading_widgets.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../../schemes/domain/scheme_nodes.dart';
import '../domain/assessment_entry.dart';
import 'assessment_entry_dialog.dart';
import 'widgets/assessment_audit_and_log_tabs.dart';
import 'widgets/assessment_mastery_style.dart';
import 'widgets/assessment_student_book_tab.dart';
import 'widgets/assessment_term_reports_tab.dart';

class AssessmentBooksPage extends ConsumerStatefulWidget {
  const AssessmentBooksPage({super.key});

  @override
  ConsumerState<AssessmentBooksPage> createState() =>
      _AssessmentBooksPageState();
}

class _AssessmentBooksPageState extends ConsumerState<AssessmentBooksPage>
    with BusyActionMixin {
  int _activeTab = 0; // 0: Matrix, 1: Student CBE Book, 2: Scheme Audit, 3: Log
  bool _tabInitialized = false;

  String _selectedClassroomId = '';
  String _selectedSubjectId = '';
  String _selectedStrandId = '';
  String _selectedSubstrandId = '';
  AssessmentType _selectedType = AssessmentType.formative;

  String _selectedStudentId = '';

  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  String _logClassFilter = 'all';
  String _logSubjectFilter = 'all';
  String _logMasteryFilter = 'all';
  bool _initialLoading = false;
  bool _pageDataLoading = false;
  bool _hasLoadedMatrix = false;
  String? _loadedMatrixClassId;
  String? _loadedMatrixSubjectId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final ecs = ref.read(schoolEcsProvider);
      if (ecs.isLiveSynced) {
        try {
          await ref.read(schoolEcsProvider.notifier).ensureCatalogLoaded();
        } catch (_) {}
      } else if (mounted) {
        setState(() {
          _hasLoadedMatrix = true;
          _loadedMatrixClassId = _selectedClassroomId;
          _loadedMatrixSubjectId = _selectedSubjectId;
        });
      }
    });
  }

  Future<void> _loadAssessmentBooksData({
    String? classroomId,
    String? subjectId,
    String? substrandId,
    String? learnerId,
    bool allClassrooms = false,
    bool forceRefresh = false,
    bool isTabFetch = false,
  }) async {
    if (!isTabFetch && mounted) {
      setState(() => _pageDataLoading = true);
    }
    try {
      final notifier = ref.read(schoolEcsProvider.notifier);
      await notifier.ensureCatalogLoaded(forceRefresh: forceRefresh);
      final ecs = ref.read(schoolEcsProvider);
      final user = ref.read(currentUserProvider).value;
      final role = user?.role ?? PortalRole.admin;
      final isParent = role == PortalRole.parent;
      if (isParent) {
        return;
      }
      final scope = TeacherScope.resolve(ecs, role: role, user: user);
      final visibleClassrooms = scope.visibleTeachingClassrooms(ecs);
      final fallbackClassId = visibleClassrooms
              .where((c) => c.id == _selectedClassroomId)
              .firstOrNull
              ?.id ??
          visibleClassrooms.firstOrNull?.id;
      final effectiveClassId = allClassrooms
          ? (scope.isTeacher && visibleClassrooms.length == 1
              ? visibleClassrooms.first.id
              : null)
          : (classroomId ?? fallbackClassId);
      final effectiveSubjId = (subjectId ?? _selectedSubjectId).trim();
      final effectiveSubId = (substrandId ?? '').trim();
      final effectiveLearnerId = (learnerId ?? '').trim();

      if (effectiveLearnerId.isNotEmpty) {
        final learner = ecs.findAnyLearnerById(effectiveLearnerId);
        final learnerGrade = learner == null
            ? null
            : ecs.classrooms
                .where((c) => c.id == learner.classroomId)
                .firstOrNull
                ?.gradeLevel;
        await Future.wait([
          notifier.ensureSchemesLoaded(
            gradeLevel: learnerGrade,
            forceRefresh: forceRefresh,
          ),
          notifier.ensureAssessmentsLoaded(
            learnerIds: [effectiveLearnerId],
            forceRefresh: forceRefresh,
          ),
        ]);
        return;
      }

      await Future.wait([
        notifier.ensureLearnersLoaded(
          classroomId: effectiveClassId,
          forceRefresh: forceRefresh,
        ),
        notifier.ensureSchemesLoaded(
          subjectId: effectiveSubjId.isEmpty ? null : effectiveSubjId,
          forceRefresh: forceRefresh,
        ),
        notifier.ensureAssessmentsLoaded(
          classroomId: effectiveClassId,
          substrandId: effectiveSubId.isEmpty ? null : effectiveSubId,
          forceRefresh: forceRefresh,
        ),
      ]);
      if (mounted && effectiveClassId != null) {
        setState(() {
          _hasLoadedMatrix = true;
          _loadedMatrixClassId = effectiveClassId;
          _loadedMatrixSubjectId = effectiveSubjId;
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
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final user = ref.watch(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final isParent = role == PortalRole.parent;
    final ecs = ref.watch(schoolEcsProvider);
    final notifier = ref.read(schoolEcsProvider.notifier);
    final scope = TeacherScope.resolve(ecs, role: role, user: user);
    final visibleClassrooms = scope.visibleTeachingClassrooms(ecs);
    final visibleSubjects = scope.visibleSubjects(ecs);

    if (!_tabInitialized) {
      _tabInitialized = true;
      _activeTab = isParent ? 1 : 0;
    }

    if (_selectedClassroomId.isEmpty ||
        !visibleClassrooms.any((c) => c.id == _selectedClassroomId)) {
      _selectedClassroomId = visibleClassrooms.firstOrNull?.id ?? '';
    }
    if (_selectedSubjectId.isEmpty ||
        !visibleSubjects.any((s) => s.id == _selectedSubjectId)) {
      _selectedSubjectId = visibleSubjects.firstOrNull?.id ?? '';
    }

    final selectedCls = visibleClassrooms
        .where((c) => c.id == _selectedClassroomId)
        .firstOrNull;
    final classStrands = selectedCls == null
        ? const <SchemeStrandEntity>[]
        : ecs.strands
            .where(
              (s) =>
                  scope.canViewSchemeStrand(s) &&
                  s.subjectId == _selectedSubjectId &&
                  s.appliesToClassroom(
                    selectedCls,
                    allClassrooms: ecs.classrooms,
                  ),
            )
            .toList();
    final availableStrands = _selectedSubjectId.isEmpty
        ? const <SchemeStrandEntity>[]
        : (classStrands.isNotEmpty
            ? classStrands
            : ecs.strands
                .where(
                  (s) =>
                      scope.canViewSchemeStrand(s) &&
                      s.subjectId == _selectedSubjectId,
                )
                .toList());
    if (!availableStrands.any((s) => s.id == _selectedStrandId)) {
      _selectedStrandId = availableStrands.firstOrNull?.id ?? '';
    }

    final availableSubstrands = ecs.substrands
        .where(
          (sub) =>
              scope.canViewSchemeSubstrand(sub) &&
              sub.strandId == _selectedStrandId,
        )
        .toList();
    if (!availableSubstrands.any((sub) => sub.id == _selectedSubstrandId)) {
      _selectedSubstrandId = availableSubstrands.firstOrNull?.id ?? '';
    }

    final activeSubstrand = availableSubstrands
        .where((sub) => sub.id == _selectedSubstrandId)
        .firstOrNull;
    final teacherIdToUse = role == PortalRole.teacher
        ? (scope.resolvedTeacherId ?? '')
        : (user?.teacherId ?? ecs.teachers.firstOrNull?.id ?? 'tch_default');
    final canRecord = !isParent &&
        (role != PortalRole.teacher ||
            (scope.hasTeacherProfile &&
                visibleClassrooms.isNotEmpty &&
                visibleSubjects.isNotEmpty));

    final parentLearners = isParent
        ? [
            for (final id in user?.linkedLearnerIds ?? const <String>[])
              if (ecs.findAnyLearnerById(id) != null)
                ecs.findAnyLearnerById(id)!,
          ]
        : scope.visibleTeachingLearners(ecs.activeLearners);
    if (_selectedStudentId.isEmpty ||
        !parentLearners.any((l) => l.id == _selectedStudentId)) {
      _selectedStudentId = parentLearners.firstOrNull?.id ?? '';
    }

    final visibleTabs = isParent
        ? const [
            ScholaSegmentOption<int>(
              value: 1,
              label: 'Learner Report',
              icon: Icons.menu_book_outlined,
            ),
            ScholaSegmentOption<int>(
              value: 3,
              label: 'Scores List',
              icon: Icons.search,
            ),
            ScholaSegmentOption<int>(
              value: 4,
              label: 'Term Reports',
              icon: Icons.assignment_outlined,
            ),
          ]
        : const [
            ScholaSegmentOption<int>(
              value: 0,
              label: 'Class Scores',
              icon: Icons.grid_view_outlined,
            ),
            ScholaSegmentOption<int>(
              value: 1,
              label: 'Learner Report',
              icon: Icons.menu_book_outlined,
            ),
            ScholaSegmentOption<int>(
              value: 2,
              label: 'Topic Check',
              icon: Icons.verified_outlined,
            ),
            ScholaSegmentOption<int>(
              value: 3,
              label: 'Scores List',
              icon: Icons.search,
            ),
            ScholaSegmentOption<int>(
              value: 4,
              label: 'Term Reports',
              icon: Icons.assignment_outlined,
            ),
          ];

    if (!visibleTabs.any((t) => t.value == _activeTab)) {
      _activeTab = visibleTabs.first.value;
    }

    final showPageOverlay = _initialLoading || _pageDataLoading;

    return ScholaPageContainer(
      children: [
        ScholaLoadingOverlay(
          isLoading: showPageOverlay,
          message: 'Loading CBE assessment books...',
          subtitle: 'Syncing class learners, schemes, and rubric evaluations...',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScholaSectionHeader(
          title: 'Assessment Books',
          subtitle:
              'Competency-based evaluations inheriting rubrics, indicators, and outcomes from Scheme Strands & Substrands.',
          actions: [
            if (!isParent)
              OutlinedButton.icon(
                onPressed: (isBusy || ecs.hasAnyLoadingScope || _pageDataLoading)
                    ? null
                    : () => _loadAssessmentBooksData(
                          classroomId: _activeTab == 3
                              ? (_logClassFilter == 'all'
                                  ? null
                                  : _logClassFilter)
                              : _selectedClassroomId,
                          subjectId: _activeTab == 1
                              ? null
                              : _activeTab == 3
                                  ? (_logSubjectFilter == 'all'
                                      ? null
                                      : _logSubjectFilter)
                                  : _selectedSubjectId,
                          substrandId: _activeTab == 0 && _selectedSubstrandId.isNotEmpty
                              ? _selectedSubstrandId
                              : null,
                          learnerId: _activeTab == 1 && _selectedStudentId.isNotEmpty
                              ? _selectedStudentId
                              : null,
                          allClassrooms: _activeTab == 3 &&
                              _logClassFilter == 'all',
                          forceRefresh: true,
                        ),
                icon: const Icon(Icons.refresh, size: 16),
                label: Text(_pageDataLoading ? 'Loading...' : 'Load Selected'),
              ),
            if (!isParent)
              OutlinedButton.icon(
                onPressed: isBusy
                    ? null
                    : () => showDataEntryTemplatesDialog(
                          context: context,
                          ecs: ecs,
                          teacherScope: scope,
                          initialClassroomId: _selectedClassroomId,
                          initialSubjectId: _selectedSubjectId,
                          initialSubstrandId: _selectedSubstrandId,
                        ),
                icon: const Icon(Icons.download_outlined, size: 16),
                label: const Text('Templates'),
              ),
            if (!isParent)
              OutlinedButton.icon(
                onPressed: (isBusy || !canRecord)
                    ? null
                    : () {
                        final scopedState = _scopedAssessmentEcs(ecs, scope);
                        final prefilled = buildAssessmentEntryTemplateCsv(
                          scopedState,
                          classroomId: _selectedClassroomId,
                          substrandId: _selectedSubstrandId,
                        );
                        showSpreadsheetImportDialog(
                          context: context,
                          title: 'Import Assessment Scores (Excel / CSV / Paste)',
                          subtitle:
                              'Upload CSV/TSV or paste scores from Excel. Pre-filled sheet exports active learners for the selected class & substrand.',
                          requiredColumns: const [
                            'admission_no',
                            'substrand_code',
                            'date',
                            'score',
                          ],
                          optionalColumns: const [
                            'mastery',
                            'type',
                            'comment',
                          ],
                          noun: 'assessment',
                          templateCsv: assessmentCsvTemplate,
                          templateFileName: 'assessment-scores-template.csv',
                          prefilledTemplateCsv: prefilled != assessmentCsvTemplate
                              ? prefilled
                              : null,
                          prefilledTemplateFileName:
                              'assessment-class-sheet.csv',
                          referenceState: scopedState,
                          referenceFocusTemplateId: 'assessments',
                          onPreview: (raw) {
                            final latestEcs = ref.read(schoolEcsProvider);
                            final latestScope = TeacherScope.resolve(
                              latestEcs,
                              role: role,
                              user: ref.read(currentUserProvider).value,
                            );
                            final plan = planAssessmentImport(
                              _scopedAssessmentEcs(latestEcs, latestScope),
                              raw,
                              teacherId: teacherIdToUse,
                            );
                            return SpreadsheetPreviewSummary(
                              validCount: plan.entries.length,
                              errors: plan.errors,
                              warnings: plan.warnings,
                              sampleLines: [
                                for (final e in plan.entries.take(4))
                                  '${e.date} · ${e.learnerId} · ${e.mastery.shortCode} (${e.scorePercent}%)',
                              ],
                            );
                          },
                          onImport: (csv) async {
                            final latestEcs = ref.read(schoolEcsProvider);
                            final latestScope = TeacherScope.resolve(
                              latestEcs,
                              role: role,
                              user: ref.read(currentUserProvider).value,
                            );
                            final plan = planAssessmentImport(
                              _scopedAssessmentEcs(latestEcs, latestScope),
                              csv,
                              teacherId: teacherIdToUse,
                            );
                            final allowedEntries = plan.entries
                                .where(
                                  (e) =>
                                      !latestScope.isTeacher ||
                                      latestScope.canViewAssessment(
                                        e,
                                        latestEcs,
                                      ),
                                )
                                .toList();
                            final saved = allowedEntries.isEmpty
                                ? 0
                                : await notifier.importAssessmentEntries(
                                    allowedEntries,
                                  );
                            return CsvImportOutcome(saved, plan.errors);
                          },
                        );
                      },
                icon: const Icon(Icons.upload_file_outlined, size: 16),
                label: const Text('Import Scores CSV'),
              ),
            if (!isParent)
              FilledButton.icon(
                onPressed: (isBusy || !canRecord)
                    ? null
                    : () => showAssessmentEntryDialog(
                        context: context,
                        ref: ref,
                        role: role,
                        teacherId: teacherIdToUse,
                        initialSubjectId: _selectedSubjectId,
                        initialStrandId: _selectedStrandId,
                        initialSubstrandId: _selectedSubstrandId,
                      ),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Record Assessment'),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ScholaSegmentedSwitch<int>(
              options: visibleTabs,
              selected: _activeTab,
              onChanged: (idx) {
                setState(() => _activeTab = idx);
              },
            ),
          ),
        ),
        const SizedBox(height: 16),
        ScholaTabLoadingGate(
          tabKey: 'ab_tab_$_activeTab',
          loadingMessage: _assessmentTabLoadingMessage(_activeTab),
          isDataLoading: !showPageOverlay && ecs.hasAnyLoadingScope,
          child: Builder(
            builder: (context) {
              if (_activeTab == 0 && !isParent) {
                return _buildClassMatrixTab(
                  context: context,
                  p: p,
                  ecs: ecs,
                  scope: scope,
                  visibleClassrooms: visibleClassrooms,
                  visibleSubjects: visibleSubjects,
                  notifier: notifier,
                  role: role,
                  teacherId: teacherIdToUse,
                  canRecord: canRecord,
                  availableStrands: availableStrands,
                  availableSubstrands: availableSubstrands,
                  activeSubstrand: activeSubstrand,
                );
              }
              if (_activeTab == 1) {
                return AssessmentStudentBookTab(
                  p: p,
                  ecs: ecs,
                  scope: scope,
                  isParent: isParent,
                  parentLearners: parentLearners,
                  selectedStudentId: _selectedStudentId,
                  onStudentSelected: (v) =>
                      setState(() => _selectedStudentId = v),
                );
              }
              if (_activeTab == 2 && !isParent) {
                return AssessmentSchemeAuditTab(
                  p: p,
                  ecs: ecs,
                  scope: scope,
                  visibleClassrooms: visibleClassrooms,
                  visibleSubjects: visibleSubjects,
                  selectedClassroomId: _selectedClassroomId,
                  selectedSubjectId: _selectedSubjectId,
                  onClassroomSelected: (v) =>
                      setState(() => _selectedClassroomId = v),
                  onSubjectSelected: (v) =>
                      setState(() => _selectedSubjectId = v),
                  onJumpToAssessSubstrand: (strandId, substrandId) =>
                      setState(() {
                        _selectedStrandId = strandId;
                        _selectedSubstrandId = substrandId;
                        _activeTab = 0;
                      }),
                  onReloadData: (cid) =>
                      _loadAssessmentBooksData(classroomId: cid),
                );
              }
              if (_activeTab == 4) {
                return AssessmentTermReportsTab(
                  p: p,
                  ecs: ecs,
                  scope: scope,
                  visibleClassrooms: visibleClassrooms,
                  isParent: isParent,
                  parentLearners: parentLearners,
                  selectedClassroomId: _selectedClassroomId,
                  onClassroomSelected: (v) =>
                      setState(() => _selectedClassroomId = v),
                );
              }
              return AssessmentEvaluationsLogTab(
                p: p,
                ecs: ecs,
                scope: scope,
                visibleClassrooms: visibleClassrooms,
                visibleSubjects: visibleSubjects,
                role: role,
                isParent: isParent,
                parentLearners: parentLearners,
                searchCtrl: _searchCtrl,
                searchQuery: _searchQuery,
                logClassFilter: _logClassFilter,
                logSubjectFilter: _logSubjectFilter,
                logMasteryFilter: _logMasteryFilter,
                onSearchQueryChanged: (v) => setState(() => _searchQuery = v),
                onLogClassFilterChanged: (v) =>
                    setState(() => _logClassFilter = v),
                onLogSubjectFilterChanged: (v) =>
                    setState(() => _logSubjectFilter = v),
                onLogMasteryFilterChanged: (v) =>
                    setState(() => _logMasteryFilter = v),
                onResetLogFilters: () => setState(() {
                  _searchQuery = '';
                  _logClassFilter = 'all';
                  _logSubjectFilter = 'all';
                  _logMasteryFilter = 'all';
                }),
                onReloadAllClassrooms: () => _loadAssessmentBooksData(
                  allClassrooms: true,
                  isTabFetch: true,
                ),
                onReloadClassroom: (cid) => _loadAssessmentBooksData(
                  classroomId: cid,
                  isTabFetch: true,
                ),
              );
            },
          ),
        ),
            ],
          ),
        ),
      ],
    );
  }

  String _assessmentTabLoadingMessage(int tabIndex) {
    switch (tabIndex) {
      case 0:
        return 'Loading class assessment matrix...';
      case 1:
        return 'Loading student CBE portfolio book...';
      case 2:
        return 'Loading scheme assessment audit...';
      case 3:
        return 'Loading evaluations search log...';
      case 4:
        return 'Loading end-of-term report cards...';
      default:
        return 'Loading assessments view...';
    }
  }

  SchoolEcsState _scopedAssessmentEcs(SchoolEcsState ecs, TeacherScope scope) {
    if (!scope.isTeacher) return ecs;
    return ecs.copyWith(
      classrooms: scope.visibleTeachingClassrooms(ecs),
      subjects: scope.visibleSubjects(ecs),
      learners: scope.visibleTeachingLearners(ecs.learners),
      graduatedLearners: const [],
      transferredLearners: const [],
      strands: ecs.strands.where(scope.canViewSchemeStrand).toList(),
      substrands: ecs.substrands.where(scope.canViewSchemeSubstrand).toList(),
      assessments: ecs.assessments
          .where((a) => scope.canViewAssessment(a, ecs))
          .toList(),
    );
  }

  Widget _buildClassMatrixTab({
    required BuildContext context,
    required ScholaPalette p,
    required SchoolEcsState ecs,
    required TeacherScope scope,
    required List<ClassroomEntity> visibleClassrooms,
    required List<SubjectEntity> visibleSubjects,
    required dynamic notifier,
    required PortalRole role,
    required String teacherId,
    required bool canRecord,
    required List<SchemeStrandEntity> availableStrands,
    required List<SchemeSubstrandEntity> availableSubstrands,
    required SchemeSubstrandEntity? activeSubstrand,
  }) {
    final matrixLearners = _selectedClassroomId.isEmpty
        ? const <dynamic>[]
        : scope
            .visibleTeachingLearners(ecs.activeLearners)
            .where((l) => l.classroomId == _selectedClassroomId)
            .toList();

    final learnerIds = matrixLearners.map((l) => l.id).toSet();
    final currentAssessments = activeSubstrand == null
        ? <AssessmentEntryEntity>[]
        : ecs.activeYearAssessments
            .where(
              (a) =>
                  a.substrandId == activeSubstrand.id &&
                  learnerIds.contains(a.learnerId),
            )
            .toList();

    var exceeding = 0;
    var meeting = 0;
    var approaching = 0;
    var developing = 0;
    var scoreSum = 0;
    for (final a in currentAssessments) {
      scoreSum += a.scorePercent;
      switch (a.mastery) {
        case MasteryLevel.exceeding:
          exceeding += 1;
        case MasteryLevel.meeting:
          meeting += 1;
        case MasteryLevel.approaching:
          approaching += 1;
        case MasteryLevel.developing:
          developing += 1;
      }
    }
    final assessedCount = currentAssessments.length;
    final totalCount = matrixLearners.length;
    final avgScore = assessedCount > 0 ? (scoreSum / assessedCount).round() : 0;
    final proficientRate = assessedCount > 0
        ? (((exceeding + meeting) / assessedCount) * 100).round()
        : 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScholaCard(
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 220,
                child: ScholaLottieDropdownField(
                  isLoading:
                      ecs.hasAnyLoadingScope && visibleClassrooms.isEmpty,
                  labelText: 'Classroom',
                  loadingMessage: 'Loading classrooms...',
                  child: DropdownButtonFormField<String>(
                    key: ValueKey((
                      'dd_4',
                      _selectedClassroomId.isEmpty ? null : _selectedClassroomId,
                      visibleClassrooms.length,
                    )),
                    initialValue: _selectedClassroomId.isEmpty
                        ? null
                        : _selectedClassroomId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: 'Classroom',
                      hintText: visibleClassrooms.isEmpty
                          ? 'No assigned stream'
                          : null,
                    ),
                    items: visibleClassrooms
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.id,
                            child: Text(
                              '${c.name} (${c.gradeLevel})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: visibleClassrooms.isEmpty
                        ? null
                        : (v) {
                            if (v != null) {
                              setState(() {
                                _selectedClassroomId = v;
                                _selectedStrandId = '';
                                _selectedSubstrandId = '';
                                _hasLoadedMatrix =
                                    !ecs.isLiveSynced ||
                                    (_loadedMatrixClassId == v &&
                                        _loadedMatrixSubjectId ==
                                            _selectedSubjectId);
                              });
                            }
                          },
                  ),
                ),
              ),
              SizedBox(
                width: 220,
                child: ScholaLottieDropdownField(
                  isLoading: ecs.hasAnyLoadingScope && visibleSubjects.isEmpty,
                  labelText: 'Learning Area / Subject',
                  loadingMessage: 'Loading subjects...',
                  child: DropdownButtonFormField<String>(
                    key: ValueKey((
                      'dd_5',
                      _selectedSubjectId.isEmpty ? null : _selectedSubjectId,
                      visibleSubjects.length,
                    )),
                    initialValue: _selectedSubjectId.isEmpty
                        ? null
                        : _selectedSubjectId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: 'Learning Area / Subject',
                      hintText: visibleSubjects.isEmpty
                          ? 'No subjects assigned'
                          : null,
                    ),
                    items: visibleSubjects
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
                    onChanged: visibleSubjects.isEmpty
                        ? null
                        : (v) {
                            if (v != null) {
                              setState(() {
                                _selectedSubjectId = v;
                                _selectedStrandId = '';
                                _selectedSubstrandId = '';
                                _hasLoadedMatrix =
                                    !ecs.isLiveSynced ||
                                    (_loadedMatrixClassId ==
                                            _selectedClassroomId &&
                                        _loadedMatrixSubjectId == v);
                              });
                            }
                          },
                  ),
                ),
              ),
              SizedBox(
                width: 240,
                child: ScholaLottieDropdownField(
                  isLoading: ecs.hasAnyLoadingScope && availableStrands.isEmpty,
                  labelText: 'Strand',
                  loadingMessage: 'Loading strands...',
                  child: DropdownButtonFormField<String>(
                    key: ValueKey((
                      'dd_6',
                      _selectedStrandId.isEmpty ? null : _selectedStrandId,
                    )),
                    initialValue: _selectedStrandId.isEmpty
                        ? null
                        : _selectedStrandId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Strand'),
                    items: availableStrands
                        .map(
                          (st) => DropdownMenuItem<String>(
                            value: st.id,
                            child: Text(
                              '${st.code} · ${st.title}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setState(() {
                          _selectedStrandId = v;
                          _selectedSubstrandId = '';
                        });
                      }
                    },
                  ),
                ),
              ),
              SizedBox(
                width: 260,
                child: ScholaLottieDropdownField(
                  isLoading:
                      ecs.hasAnyLoadingScope && availableSubstrands.isEmpty,
                  labelText: 'Substrand',
                  loadingMessage: 'Loading substrands...',
                  child: DropdownButtonFormField<String>(
                    key: ValueKey((
                      'dd_7',
                      _selectedSubstrandId.isEmpty ? null : _selectedSubstrandId,
                    )),
                    initialValue: _selectedSubstrandId.isEmpty
                        ? null
                        : _selectedSubstrandId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Substrand'),
                    items: availableSubstrands
                        .map(
                          (sub) => DropdownMenuItem<String>(
                            value: sub.id,
                            child: Text(
                              '${sub.code} · ${sub.title}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                      onChanged: (v) {
                      if (v != null) {
                        setState(() {
                          _selectedSubstrandId = v;
                        });
                      }
                    },
                  ),
                ),
              ),
              FilledButton.icon(
                onPressed: (_pageDataLoading ||
                        _selectedClassroomId.isEmpty ||
                        _selectedSubjectId.isEmpty)
                    ? null
                    : () => _loadAssessmentBooksData(
                          classroomId: _selectedClassroomId,
                          subjectId: _selectedSubjectId,
                          substrandId: _selectedSubstrandId.isEmpty
                              ? null
                              : _selectedSubstrandId,
                          forceRefresh: true,
                        ),
                icon: Icon(
                  (_hasLoadedMatrix &&
                          _loadedMatrixClassId == _selectedClassroomId &&
                          _loadedMatrixSubjectId == _selectedSubjectId)
                      ? Icons.refresh
                      : Icons.download_outlined,
                  size: 16,
                ),
                label: Text(
                  _pageDataLoading
                      ? 'Loading...'
                      : ((_hasLoadedMatrix &&
                              _loadedMatrixClassId == _selectedClassroomId &&
                              _loadedMatrixSubjectId == _selectedSubjectId)
                          ? 'Refresh Scores'
                          : 'Load Scores'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (ecs.isLiveSynced &&
            !(_hasLoadedMatrix &&
                _loadedMatrixClassId == _selectedClassroomId &&
                _loadedMatrixSubjectId == _selectedSubjectId))
          ScholaEmptyState(
            icon: Icons.cloud_download_outlined,
            title: 'Ready to load class scores',
            message: (_selectedClassroomId.isEmpty || _selectedSubjectId.isEmpty)
                ? 'Choose a class and subject above to load scores.'
                : 'Click Load Scores to get learners, topics, and scores for the selected class and subject.',
            action: (_selectedClassroomId.isEmpty || _selectedSubjectId.isEmpty)
                ? null
                : FilledButton.icon(
                    onPressed: _pageDataLoading
                        ? null
                        : () => _loadAssessmentBooksData(
                              classroomId: _selectedClassroomId,
                              subjectId: _selectedSubjectId,
                              substrandId: _selectedSubstrandId.isEmpty
                                  ? null
                                  : _selectedSubstrandId,
                              forceRefresh: true,
                            ),
                    icon: const Icon(Icons.download_outlined, size: 16),
                    label: const Text('Load Scores'),
                  ),
          )
        else if (activeSubstrand != null) ...[
          ScholaCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ScholaBadge(
                              label: activeSubstrand.code,
                              foreground: p.primary,
                              background: p.primarySoftBg,
                              borderColor: p.primarySoftBorder,
                            ),
                            if (activeSubstrand.weekLabel.isNotEmpty)
                              ScholaBadge(
                                label: activeSubstrand.weekLabel,
                                foreground: p.indigo,
                                background: p.indigoSoftBg,
                                borderColor: p.indigoSoftBorder,
                              ),
                            Text(
                              activeSubstrand.title,
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Outcome: ${activeSubstrand.learningOutcome}',
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textSecondary,
                          ),
                        ),
                        if (activeSubstrand.indicators.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Indicators: ${activeSubstrand.indicators.join(' · ')}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.textMuted,
                            ),
                          ),
                        ],
                        if (activeSubstrand.assessmentMethods.isNotEmpty ||
                            activeSubstrand.suggestedEvidence.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            [
                              if (activeSubstrand.assessmentMethods.isNotEmpty)
                                'Tools: ${activeSubstrand.assessmentMethods.map((m) => formatAssessmentMethodName(m, ecs.assessmentMethods)).join(', ')}',
                              if (activeSubstrand.suggestedEvidence.isNotEmpty)
                                'Evidence: ${activeSubstrand.suggestedEvidence}',
                            ].join(' · '),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.textMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        ScholaSegmentedSwitch<AssessmentType>(
                          compact: true,
                          selected: _selectedType,
                          onChanged: (v) => setState(() => _selectedType = v),
                          options: const [
                            ScholaSegmentOption(
                              value: AssessmentType.formative,
                              label: 'Formative',
                            ),
                            ScholaSegmentOption(
                              value: AssessmentType.summative,
                              label: 'Summative',
                            ),
                          ],
                        ),
                        OutlinedButton.icon(
                          onPressed: (isBusy || !canRecord || teacherId.isEmpty)
                              ? null
                              : () => runLockedAction(() async {
                                  final count = await notifier
                                      .batchRateAssessments(
                                        classroomId: _selectedClassroomId,
                                        substrandId: activeSubstrand.id,
                                        teacherId: teacherId,
                                        mastery: MasteryLevel.meeting,
                                        assessmentType: _selectedType,
                                      );
                                  if (!context.mounted) {
                                    return;
                                  }
                                  showActionSnackBar(
                                    context,
                                    kind: ActionFeedbackKind.success,
                                    message:
                                        'Baselined all $count learners as Meeting (ME).',
                                  );
                                }),
                          icon: Icon(
                            Icons.done_all,
                            size: 16,
                            color: p.success,
                          ),
                          label: const Text('Mark All Meeting (ME)'),
                        ),
                      ],
                    ),
                  ],
                ),
                if (activeSubstrand.rubrics.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final level in MasteryLevel.values)
                        if (activeSubstrand.resolvedRubricFor(
                              level.shortCode,
                              ecs.rubricDescriptors,
                            ) !=
                            null)
                          Container(
                            constraints: const BoxConstraints(
                              minWidth: 180,
                              maxWidth: 280,
                            ),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: assessmentMasteryBg(p, level),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: assessmentMasteryBorder(p, level),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${level.shortCode} · ${level.label}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: assessmentMasteryFg(p, level),
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  activeSubstrand.resolvedRubricFor(
                                    level.shortCode,
                                    ecs.rubricDescriptors,
                                  )!,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                    ],
                  ),
                ],
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Class Mastery: $assessedCount/$totalCount assessed ($proficientRate% Meeting or Exceeding)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: p.textPrimary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      'Avg: $avgScore%',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: p.primary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: Container(
                    height: 8,
                    color: p.surfaceMuted,
                    child: totalCount == 0
                        ? const SizedBox.shrink()
                        : Row(
                            children: [
                              if (exceeding > 0)
                                Expanded(
                                  flex: exceeding,
                                  child: Container(
                                    color: const Color(0xFF10B981),
                                  ),
                                ),
                              if (meeting > 0)
                                Expanded(
                                  flex: meeting,
                                  child: Container(
                                    color: const Color(0xFF3B82F6),
                                  ),
                                ),
                              if (approaching > 0)
                                Expanded(
                                  flex: approaching,
                                  child: Container(
                                    color: const Color(0xFFF59E0B),
                                  ),
                                ),
                              if (developing > 0)
                                Expanded(
                                  flex: developing,
                                  child: Container(
                                    color: const Color(0xFFF43F5E),
                                  ),
                                ),
                              if (totalCount - assessedCount > 0)
                                Expanded(
                                  flex: totalCount - assessedCount,
                                  child: const SizedBox.shrink(),
                                ),
                            ],
                          ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 14,
                  runSpacing: 4,
                  children: [
                    Text(
                      'EE: $exceeding',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: p.success,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      'ME: $meeting',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: p.primary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      'AE: $approaching',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: p.warning,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      'BE: $developing',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: p.danger,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (matrixLearners.isEmpty)
            const ScholaEmptyState(
              icon: Icons.groups_outlined,
              title: 'No active learners in this classroom',
              message:
                  'Enroll learners into this classroom in School Setup to begin recording assessments.',
            )
          else
            ...matrixLearners.map((learner) {
              final entry = currentAssessments
                  .where((a) => a.learnerId == learner.id)
                  .firstOrNull;
              return ScholaCard(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        ConstrainedBox(
                          constraints: const BoxConstraints(minWidth: 180),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              InkWell(
                                onTap: () {
                                  setState(() {
                                    _selectedStudentId = learner.id;
                                    _activeTab = 1;
                                  });
                                },
                                child: Text(
                                  learner.name,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                              Text(
                                '${learner.admissionNo}${entry != null ? ' · ${entry.scorePercent}% (${entry.assessmentType.key})' : ' · Not assessed yet'}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: p.textMuted,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Wrap(
                              spacing: 4,
                              children: MasteryLevel.values.map((m) {
                                final isSelected = entry?.mastery == m;
                                return InkWell(
                                  borderRadius: BorderRadius.circular(6),
                                  onTap: (isBusy || !canRecord || teacherId.isEmpty)
                                      ? null
                                      : () => runLockedAction(() async {
                                          await notifier.quickRateAssessment(
                                            learnerId: learner.id,
                                            substrandId: activeSubstrand.id,
                                            teacherId: teacherId,
                                            mastery: m,
                                            assessmentType: _selectedType,
                                          );
                                          if (!context.mounted) {
                                            return;
                                          }
                                          showActionSnackBar(
                                            context,
                                            kind: ActionFeedbackKind.success,
                                            message:
                                                '${learner.name} rated ${m.label} (${m.defaultScore}%).',
                                          );
                                        }),
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 6,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isSelected
                                          ? assessmentMasterySolid(m)
                                          : p.surfaceMuted,
                                      borderRadius: BorderRadius.circular(6),
                                      border: isSelected
                                          ? null
                                          : Border.all(color: p.border),
                                    ),
                                    child: Text(
                                      m.shortCode,
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: isSelected
                                            ? Colors.white
                                            : p.textSecondary,
                                      ),
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                            const SizedBox(width: 6),
                            IconButton(
                              tooltip: 'Edit score & teacher observation',
                              icon: Icon(
                                Icons.edit_outlined,
                                size: 18,
                                color: p.textSecondary,
                              ),
                                onPressed: (isBusy || !canRecord || teacherId.isEmpty)
                                    ? null
                                    : () => showAssessmentEntryDialog(
                                        context: context,
                                        ref: ref,
                                        role: role,
                                        teacherId: teacherId,
                                        initialLearnerId: learner.id,
                                        initialSubjectId: _selectedSubjectId,
                                        initialStrandId: _selectedStrandId,
                                        initialSubstrandId: _selectedSubstrandId,
                                        existingEntry: entry,
                                      ),
                              ),
                              if (entry != null)
                                IconButton(
                                  tooltip: 'Delete assessment record',
                                  icon: Icon(
                                    Icons.delete_outline,
                                    size: 18,
                                    color: p.danger,
                                  ),
                                  onPressed: (isBusy || !canRecord)
                                      ? null
                                      : () => runLockedAction(() async {
                                          await notifier.deleteAssessmentEntry(
                                            entry.id,
                                          );
                                          if (!context.mounted) {
                                            return;
                                          }
                                          showActionSnackBar(
                                            context,
                                            kind: ActionFeedbackKind.info,
                                            message: 'Assessment record removed.',
                                          );
                                        }),
                                ),
                            ],
                          ),
                        ],
                      ),
                      if (entry != null &&
                          entry.performanceComment.isNotEmpty) ...[
                        const SizedBox(height: 6),
                        Text(
                          entry.performanceComment,
                          style: TextStyle(fontSize: 12, color: p.textSecondary),
                        ),
                      ],
                    ],
                  ),
                );
              }),
        ] else if (scope.isTeacher &&
            (visibleClassrooms.isEmpty || visibleSubjects.isEmpty))
          ScholaEmptyState(
            icon: Icons.school_outlined,
            title: visibleClassrooms.isEmpty
                ? 'No assigned stream'
                : 'No learning areas assigned',
            message: visibleClassrooms.isEmpty
                ? 'Your teacher profile must be assigned a homeroom or timetabled stream to record assessments here.'
                : 'No learning areas are assigned to your teacher profile yet.',
          )
        else
          ScholaEmptyState(
            icon: Icons.account_tree_outlined,
            title: 'No substrands registered for this scheme',
            message:
                'Add Strands and Substrands for this learning area in Schemes of Work first.',
            action: OutlinedButton.icon(
              onPressed: () => PortalNavigator.go(context, '/schemes'),
              icon: const Icon(Icons.menu_book_outlined, size: 15),
              label: const Text('Open Schemes of Work'),
            ),
          ),
      ],
    );
  }

}
