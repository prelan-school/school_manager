import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../app/router.dart';
import '../../../core/ecs/dynamic_field_factory.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/csv_imports.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/teacher_scope.dart';
import '../../../core/platform/web_io.dart';
import '../../../core/utils/print_report.dart';
import '../../../core/widgets/csv_import_dialog.dart';
import '../../../core/widgets/data_entry_templates_dialog.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../../schemes/domain/scheme_nodes.dart';
import '../domain/assessment_entry.dart';
import '../domain/cbe_assessment_book_system.dart';
import 'assessment_entry_dialog.dart';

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

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadAssessmentBooksData();
    });
  }

  Future<void> _loadAssessmentBooksData({
    String? classroomId,
    bool allClassrooms = false,
    bool forceRefresh = false,
  }) async {
    final notifier = ref.read(schoolEcsProvider.notifier);
    await notifier.ensureCatalogLoaded(forceRefresh: forceRefresh);
    final ecs = ref.read(schoolEcsProvider);
    final user = ref.read(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final isParent = role == PortalRole.parent;
    final scope = TeacherScope.resolve(ecs, role: role, user: user);
    final visibleClassrooms = scope.visibleTeachingClassrooms(ecs);
    final parentLearner = isParent
        ? [
            for (final id in user?.linkedLearnerIds ?? const <String>[])
              if (ecs.findAnyLearnerById(id) != null)
                ecs.findAnyLearnerById(id)!,
          ].firstOrNull
        : null;
    final fallbackClassId = visibleClassrooms
            .where((c) => c.id == _selectedClassroomId)
            .firstOrNull
            ?.id ??
        visibleClassrooms.firstOrNull?.id;
    final effectiveClassId = allClassrooms
        ? (scope.isTeacher && visibleClassrooms.length == 1
            ? visibleClassrooms.first.id
            : null)
        : (classroomId ??
            (isParent ? parentLearner?.classroomId : fallbackClassId));
    await Future.wait([
      notifier.ensureLearnersLoaded(
        classroomId: effectiveClassId,
        forceRefresh: forceRefresh,
      ),
      notifier.ensureExitedLearnersLoaded(forceRefresh: forceRefresh),
      notifier.ensureSchemesLoaded(
        classroomId: effectiveClassId,
        forceRefresh: forceRefresh,
      ),
      notifier.ensureAssessmentsLoaded(
        classroomId: effectiveClassId,
        forceRefresh: forceRefresh,
      ),
      notifier.ensureLessonPlansLoaded(
        classroomId: effectiveClassId,
        forceRefresh: forceRefresh,
      ),
    ]);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Color _masteryBg(ScholaPalette p, MasteryLevel m) {
    switch (m) {
      case MasteryLevel.exceeding:
        return p.successSoftBg;
      case MasteryLevel.meeting:
        return p.primarySoftBg;
      case MasteryLevel.approaching:
        return p.warningSoftBg;
      case MasteryLevel.developing:
        return p.dangerSoftBg;
    }
  }

  Color _masteryFg(ScholaPalette p, MasteryLevel m) {
    switch (m) {
      case MasteryLevel.exceeding:
        return p.success;
      case MasteryLevel.meeting:
        return p.primary;
      case MasteryLevel.approaching:
        return p.warning;
      case MasteryLevel.developing:
        return p.danger;
    }
  }

  Color _masteryBorder(ScholaPalette p, MasteryLevel m) {
    switch (m) {
      case MasteryLevel.exceeding:
        return p.successBorder;
      case MasteryLevel.meeting:
        return p.primarySoftBorder;
      case MasteryLevel.approaching:
        return p.warningBorder;
      case MasteryLevel.developing:
        return p.dangerBorder;
    }
  }

  Color _masterySolid(MasteryLevel m) {
    switch (m) {
      case MasteryLevel.exceeding:
        return const Color(0xFF059669);
      case MasteryLevel.meeting:
        return const Color(0xFF2563EB);
      case MasteryLevel.approaching:
        return const Color(0xFFD97706);
      case MasteryLevel.developing:
        return const Color(0xFFE11D48);
    }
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
        : ecs.activeYearStrands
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
            : ecs.activeYearStrands
                .where(
                  (s) =>
                      scope.canViewSchemeStrand(s) &&
                      s.subjectId == _selectedSubjectId,
                )
                .toList());
    if (!availableStrands.any((s) => s.id == _selectedStrandId)) {
      _selectedStrandId = availableStrands.firstOrNull?.id ?? '';
    }

    final availableSubstrands = ecs.activeYearSubstrands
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
              label: 'Student CBE Book',
              icon: Icons.menu_book_outlined,
            ),
            ScholaSegmentOption<int>(
              value: 3,
              label: 'Evaluations Log',
              icon: Icons.search,
            ),
          ]
        : const [
            ScholaSegmentOption<int>(
              value: 0,
              label: 'Class Matrix',
              icon: Icons.grid_view_outlined,
            ),
            ScholaSegmentOption<int>(
              value: 1,
              label: 'Student CBE Book',
              icon: Icons.menu_book_outlined,
            ),
            ScholaSegmentOption<int>(
              value: 2,
              label: 'Scheme Audit',
              icon: Icons.verified_outlined,
            ),
            ScholaSegmentOption<int>(
              value: 3,
              label: 'Evaluations Log',
              icon: Icons.search,
            ),
          ];

    if (!visibleTabs.any((t) => t.value == _activeTab)) {
      _activeTab = visibleTabs.first.value;
    }

    return ScholaPageContainer(
      children: [
        if (ecs.hasAnyLoadingScope) ...[
          const LinearProgressIndicator(minHeight: 3),
          const SizedBox(height: 12),
        ],
        ScholaSectionHeader(
          title: 'CBE Student Assessment Book',
          subtitle:
              'Competency-based evaluations inheriting rubrics, indicators, and outcomes from Scheme Strands & Substrands.',
          actions: [
            OutlinedButton.icon(
              onPressed: (isBusy || ecs.hasAnyLoadingScope)
                  ? null
                  : () => _loadAssessmentBooksData(
                        allClassrooms:
                            _activeTab == 3 && !isParent && _logClassFilter == 'all',
                        forceRefresh: true,
                      ),
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Sync'),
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
                if (!isParent && (idx == 1 || (idx == 3 && _logClassFilter == 'all'))) {
                  _loadAssessmentBooksData(allClassrooms: true);
                }
              },
            ),
          ),
        ),
        const SizedBox(height: 16),
        if (_activeTab == 0 && !isParent)
          _buildClassMatrixTab(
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
          ),
        if (_activeTab == 1)
          _buildStudentBookTab(
            context: context,
            p: p,
            ecs: ecs,
            scope: scope,
            isParent: isParent,
            parentLearners: parentLearners,
          ),
        if (_activeTab == 2 && !isParent)
          _buildSchemeAuditTab(
            context: context,
            p: p,
            ecs: ecs,
            scope: scope,
            visibleClassrooms: visibleClassrooms,
            visibleSubjects: visibleSubjects,
          ),
        if (_activeTab == 3)
          _buildEvaluationsLogTab(
            context: context,
            p: p,
            ecs: ecs,
            scope: scope,
            visibleClassrooms: visibleClassrooms,
            visibleSubjects: visibleSubjects,
            role: role,
            isParent: isParent,
            parentLearners: parentLearners,
          ),
      ],
    );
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
                            });
                            _loadAssessmentBooksData(classroomId: v);
                          }
                        },
                ),
              ),
              SizedBox(
                width: 220,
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
                            });
                          }
                        },
                ),
              ),
              SizedBox(
                width: 240,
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
                      });
                    }
                  },
                ),
              ),
              SizedBox(
                width: 260,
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
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (activeSubstrand != null) ...[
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
                              color: _masteryBg(p, level),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: _masteryBorder(p, level),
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
                                    color: _masteryFg(p, level),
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
                                          ? _masterySolid(m)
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

  Widget _buildStudentBookTab({
    required BuildContext context,
    required ScholaPalette p,
    required SchoolEcsState ecs,
    required TeacherScope scope,
    required bool isParent,
    required List<dynamic> parentLearners,
  }) {
    final report = _selectedStudentId.isEmpty
        ? null
        : buildLearnerCbeReport(
            ecs,
            _selectedStudentId,
            allowedSubjectIds: scope.isTeacher ? scope.assignedSubjectIds : null,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScholaCard(
          padding: const EdgeInsets.all(14),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 300,
                child: isParent && parentLearners.length <= 1
                    ? Text(
                        parentLearners.firstOrNull?.name ?? 'No linked learner',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      )
                    : DropdownButtonFormField<String>(
                        key: ValueKey((
                          'dd_8',
                          _selectedStudentId.isEmpty
                              ? null
                              : _selectedStudentId,
                        )),
                        initialValue: _selectedStudentId.isEmpty
                            ? null
                            : _selectedStudentId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Learner Portfolio',
                        ),
                        items: parentLearners.map((l) {
                          final cls = ecs.classrooms
                              .where((c) => c.id == l.classroomId)
                              .firstOrNull;
                          return DropdownMenuItem<String>(
                            value: l.id as String,
                            child: Text(
                              '${l.name} (${cls?.name ?? 'Class'})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }).toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setState(() {
                              _selectedStudentId = v;
                            });
                          }
                        },
                      ),
              ),
              if (report != null)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => _showOfficialCbeReportDialog(
                        context,
                        ecs,
                        report,
                        allowedSubjectIds:
                            scope.isTeacher ? scope.assignedSubjectIds : null,
                      ),
                      icon: const Icon(Icons.assignment_outlined, size: 16),
                      label: const Text('Official CBE Report Card'),
                    ),
                    FilledButton.icon(
                      onPressed: () => printHtml(
                        buildCbeTermReportHtml(
                          ecs,
                          report,
                          allowedSubjectIds: scope.isTeacher
                              ? scope.assignedSubjectIds
                              : null,
                        ),
                      ),
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                      label: const Text('Print / Save PDF'),
                    ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (report == null)
          ScholaEmptyState(
            icon: Icons.menu_book_outlined,
            title: 'No learner selected',
            message: isParent
                ? 'No children are linked to this guardian account yet.'
                : (scope.isTeacher && parentLearners.isEmpty)
                    ? 'No homeroom learners assigned to your teacher profile yet.'
                    : 'Select a learner above to view their CBE Portfolio Book.',
          )
        else ...[
          ScholaCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          report.learnerName,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        Text(
                          'Adm: ${report.admissionNo} · ${report.classroomName}',
                          style: TextStyle(fontSize: 12, color: p.textMuted),
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${report.proficientRate}% Proficient',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: p.success,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          'Avg Score: ${report.overallAverageScore}%',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: p.primary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ScholaBadge(
                      label: 'EE (Exceeding): ${report.exceedingCount}',
                      foreground: p.success,
                      background: p.successSoftBg,
                      borderColor: p.successBorder,
                    ),
                    ScholaBadge(
                      label: 'ME (Meeting): ${report.meetingCount}',
                      foreground: p.primary,
                      background: p.primarySoftBg,
                      borderColor: p.primarySoftBorder,
                    ),
                    ScholaBadge(
                      label: 'AE (Approaching): ${report.approachingCount}',
                      foreground: p.warning,
                      background: p.warningSoftBg,
                      borderColor: p.warningBorder,
                    ),
                    ScholaBadge(
                      label: 'BE (Developing): ${report.developingCount}',
                      foreground: p.danger,
                      background: p.dangerSoftBg,
                      borderColor: p.dangerBorder,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ...report.subjects.map((subj) {
            return ScholaCard(
              margin: const EdgeInsets.only(bottom: 14),
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: p.surfaceSubtle,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(12),
                      ),
                      border: Border(bottom: BorderSide(color: p.border)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${subj.subjectName} (${subj.subjectCode})',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        Text(
                          '${subj.assessedCount}/${subj.totalSubstrands} assessed${subj.assessedCount > 0 ? ' · Avg ${subj.averageScore}%' : ''}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: p.primary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: subj.strands.isEmpty
                        ? Text(
                            'No strands configured in Scheme of Work.',
                            style: TextStyle(fontSize: 12, color: p.textMuted),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: subj.strands.map((st) {
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${st.strandCode}: ${st.strandTitle} (${st.term})',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    ...st.substrands.map((sub) {
                                      final asm = sub.assessment;
                                      return Container(
                                        margin: const EdgeInsets.only(
                                          bottom: 6,
                                        ),
                                        padding: const EdgeInsets.all(10),
                                        decoration: BoxDecoration(
                                          color: p.surfaceSubtle,
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          border: Border.all(color: p.border),
                                        ),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    '${sub.substrandCode} ${sub.substrandTitle}',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: p.textPrimary,
                                                    ),
                                                  ),
                                                  Text(
                                                    sub.learningOutcome,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: p.textMuted,
                                                    ),
                                                  ),
                                                  if (sub.assessmentMethods
                                                          .isNotEmpty ||
                                                      sub.indicators
                                                          .isNotEmpty) ...[
                                                    const SizedBox(height: 3),
                                                    Text(
                                                      [
                                                        if (sub.assessmentMethods
                                                            .isNotEmpty)
                                                          'Tools: ${sub.assessmentMethods.map((m) => formatAssessmentMethodName(m, ecs.assessmentMethods)).join(', ')}',
                                                        if (sub.indicators
                                                            .isNotEmpty)
                                                          'Indicators: ${sub.indicators.take(2).join(' · ')}',
                                                      ].join(' · '),
                                                      style: TextStyle(
                                                        fontSize: 10.5,
                                                        color: p.textMuted,
                                                      ),
                                                    ),
                                                  ],
                                                  if (asm != null &&
                                                      (sub.resolvedRubricFor(
                                                            asm.mastery
                                                                .shortCode,
                                                            ecs.rubricDescriptors,
                                                          ) !=
                                                          null)) ...[
                                                    const SizedBox(height: 3),
                                                    Text(
                                                      '${asm.mastery.shortCode} Rubric: ${sub.resolvedRubricFor(asm.mastery.shortCode, ecs.rubricDescriptors)!}',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        color: p.textSecondary,
                                                      ),
                                                    ),
                                                  ],
                                                  if (asm != null &&
                                                      asm
                                                          .performanceComment
                                                          .isNotEmpty) ...[
                                                    const SizedBox(height: 4),
                                                    Text(
                                                      '"${asm.performanceComment}"',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontStyle:
                                                            FontStyle.italic,
                                                        color: p.textSecondary,
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            if (asm != null)
                                              Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.end,
                                                children: [
                                                  ScholaBadge(
                                                    label:
                                                        '${asm.mastery.label} · ${asm.scorePercent}%',
                                                    foreground: _masteryFg(
                                                      p,
                                                      asm.mastery,
                                                    ),
                                                    background: _masteryBg(
                                                      p,
                                                      asm.mastery,
                                                    ),
                                                    borderColor: _masteryBorder(
                                                      p,
                                                      asm.mastery,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 3),
                                                  Text(
                                                    '${asm.assessmentType.key.toUpperCase()} · ${asm.date}',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      color: p.textMuted,
                                                    ),
                                                  ),
                                                ],
                                              )
                                            else
                                              Text(
                                                'Pending',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: p.textMuted,
                                                  fontStyle: FontStyle.italic,
                                                ),
                                              ),
                                          ],
                                        ),
                                      );
                                    }),
                                  ],
                                ),
                              );
                            }).toList(),
                          ),
                  ),
                ],
              ),
            );
          }),
        ],
      ],
    );
  }

  Widget _buildSchemeAuditTab({
    required BuildContext context,
    required ScholaPalette p,
    required SchoolEcsState ecs,
    required TeacherScope scope,
    required List<ClassroomEntity> visibleClassrooms,
    required List<SubjectEntity> visibleSubjects,
  }) {
    final auditItems = (_selectedClassroomId.isEmpty ||
            _selectedSubjectId.isEmpty)
        ? const <SchemeSubstrandAuditItem>[]
        : buildSchemeAssessmentAudit(
            ecs,
            _selectedClassroomId,
            _selectedSubjectId,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScholaCard(
          padding: const EdgeInsets.all(14),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<String>(
                  key: ValueKey((
                    'dd_9',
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
                          child: Text(c.name, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: visibleClassrooms.isEmpty
                      ? null
                      : (v) {
                          if (v != null) {
                            setState(() {
                              _selectedClassroomId = v;
                            });
                            _loadAssessmentBooksData(classroomId: v);
                          }
                        },
                ),
              ),
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<String>(
                  key: ValueKey((
                    'dd_10',
                    _selectedSubjectId.isEmpty ? null : _selectedSubjectId,
                    visibleSubjects.length,
                  )),
                  initialValue: _selectedSubjectId.isEmpty
                      ? null
                      : _selectedSubjectId,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: 'Subject',
                    hintText: visibleSubjects.isEmpty
                        ? 'No subjects assigned'
                        : null,
                  ),
                  items: visibleSubjects
                      .map(
                        (s) => DropdownMenuItem(
                          value: s.id,
                          child: Text(s.name, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: visibleSubjects.isEmpty
                      ? null
                      : (v) {
                          if (v != null) {
                            setState(() {
                              _selectedSubjectId = v;
                            });
                          }
                        },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (auditItems.isEmpty)
          ScholaEmptyState(
            icon: Icons.verified_outlined,
            title: scope.isTeacher &&
                    (visibleClassrooms.isEmpty || visibleSubjects.isEmpty)
                ? 'No assigned stream or learning area to audit'
                : 'No substrands found for this audit',
            message: scope.isTeacher &&
                    (visibleClassrooms.isEmpty || visibleSubjects.isEmpty)
                ? 'Ensure your teacher profile has a homeroom or timetabled stream and assigned learning areas.'
                : 'No scheme substrands match this classroom and subject yet.',
            action: OutlinedButton.icon(
              onPressed: () => PortalNavigator.go(context, '/schemes'),
              icon: const Icon(Icons.menu_book_outlined, size: 15),
              label: const Text('Open Schemes of Work'),
            ),
          )
        else
          ...auditItems.map((item) {
            final (
              String label,
              Color bg,
              Color fg,
              Color bd,
            ) = switch (item.status) {
              SubstrandAuditStatus.fullyAssessed => (
                'Fully Assessed',
                p.successSoftBg,
                p.success,
                p.successBorder,
              ),
              SubstrandAuditStatus.partiallyAssessed => (
                'Partially Assessed',
                p.primarySoftBg,
                p.primary,
                p.primarySoftBorder,
              ),
              SubstrandAuditStatus.needsAssessment => (
                'Needs Assessment',
                p.warningSoftBg,
                p.warning,
                p.warningBorder,
              ),
              SubstrandAuditStatus.notTaught => (
                'Upcoming',
                p.surfaceMuted,
                p.textSecondary,
                p.border,
              ),
            };
            return ScholaCard(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 220,
                      maxWidth: 680,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${item.substrandCode} · ${item.substrandTitle}',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        Text(
                          '${item.strandCode} ${item.strandTitle} · ${item.taughtLessons} lessons taught · ${item.assessedLearnersCount}/${item.totalClassLearners} learners assessed',
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textMuted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ScholaBadge(
                        label: label,
                        foreground: fg,
                        background: bg,
                        borderColor: bd,
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: () {
                          setState(() {
                            _selectedStrandId = item.strandId;
                            _selectedSubstrandId = item.substrandId;
                            _activeTab = 0;
                          });
                        },
                        child: const Text('Assess Now'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _buildEvaluationsLogTab({
    required BuildContext context,
    required ScholaPalette p,
    required SchoolEcsState ecs,
    required TeacherScope scope,
    required List<ClassroomEntity> visibleClassrooms,
    required List<SubjectEntity> visibleSubjects,
    required PortalRole role,
    required bool isParent,
    required List<dynamic> parentLearners,
  }) {
    final fields = ecs.dynamicFields
        .where(
          (f) =>
              f.targetEntityType == EntityType.assessmentEntry &&
              f.isVisibleTo(role),
        )
        .toList();

    final effectiveLogClassFilter = (_logClassFilter == 'all' ||
            visibleClassrooms.any((c) => c.id == _logClassFilter))
        ? _logClassFilter
        : 'all';
    final effectiveLogSubjectFilter = (_logSubjectFilter == 'all' ||
            visibleSubjects.any((s) => s.id == _logSubjectFilter))
        ? _logSubjectFilter
        : 'all';
    final parentIds = parentLearners.map((l) => l.id).toSet();
    final q = _searchQuery.trim().toLowerCase();

    final entries = ecs.activeYearAssessments.where((entry) {
      if (isParent && !parentIds.contains(entry.learnerId)) {
        return false;
      }
      if (scope.isTeacher && !scope.canViewAssessment(entry, ecs)) {
        return false;
      }
      final learner = ecs.findAnyLearnerById(entry.learnerId);
      if (!isParent &&
          effectiveLogClassFilter != 'all' &&
          learner?.classroomId != effectiveLogClassFilter) {
        return false;
      }
      if (effectiveLogSubjectFilter != 'all' &&
          entry.subjectId != effectiveLogSubjectFilter) {
        return false;
      }
      if (_logMasteryFilter != 'all' &&
          entry.mastery.label != _logMasteryFilter) {
        return false;
      }
      if (q.isEmpty) {
        return true;
      }
      final subj = ecs.subjects
          .where((s) => s.id == entry.subjectId)
          .firstOrNull;
      final sub = ecs.activeYearSubstrands
          .where((sb) => sb.id == entry.substrandId)
          .firstOrNull;
      return (learner?.name.toLowerCase().contains(q) ?? false) ||
          (subj?.name.toLowerCase().contains(q) ?? false) ||
          (sub?.title.toLowerCase().contains(q) ?? false) ||
          entry.performanceComment.toLowerCase().contains(q);
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScholaCard(
          padding: const EdgeInsets.all(14),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 240,
                child: TextField(
                  controller: _searchCtrl,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search, size: 18),
                    hintText: 'Search learner, substrand...',
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.close, size: 16),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                  ),
                  onChanged: (v) {
                    setState(() {
                      _searchQuery = v;
                    });
                  },
                ),
              ),
              if (!isParent)
                SizedBox(
                  width: 180,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey((
                      'dd_11',
                      effectiveLogClassFilter,
                      visibleClassrooms.length,
                    )),
                    initialValue: effectiveLogClassFilter,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Classroom'),
                    items: [
                      DropdownMenuItem(
                        value: 'all',
                        child: Text(
                          scope.isTeacher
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
                      if (v != null) {
                        setState(() {
                          _logClassFilter = v;
                        });
                        if (v == 'all') {
                          _loadAssessmentBooksData(allClassrooms: true);
                        } else {
                          _loadAssessmentBooksData(classroomId: v);
                        }
                      }
                    },
                  ),
                ),
              SizedBox(
                width: 180,
                child: DropdownButtonFormField<String>(
                  key: ValueKey((
                    'dd_12',
                    effectiveLogSubjectFilter,
                    visibleSubjects.length,
                  )),
                  initialValue: effectiveLogSubjectFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Subject'),
                  items: [
                    DropdownMenuItem(
                      value: 'all',
                      child: Text(
                        scope.isTeacher
                            ? 'All Assigned Subjects'
                            : 'All Subjects',
                      ),
                    ),
                    ...visibleSubjects.map(
                      (s) => DropdownMenuItem(
                        value: s.id,
                        child: Text(s.name, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setState(() {
                        _logSubjectFilter = v;
                      });
                    }
                  },
                ),
              ),
              SizedBox(
                width: 180,
                child: DropdownButtonFormField<String>(
                  key: ValueKey(('dd_13', _logMasteryFilter)),
                  initialValue: _logMasteryFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Mastery'),
                  items: [
                    const DropdownMenuItem(
                      value: 'all',
                      child: Text('All Mastery Levels'),
                    ),
                    ...MasteryLevel.values.map(
                      (m) => DropdownMenuItem(
                        value: m.label,
                        child: Text(m.label),
                      ),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setState(() {
                        _logMasteryFilter = v;
                      });
                    }
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (entries.isEmpty)
          ScholaEmptyState(
            icon: Icons.fact_check_outlined,
            title: ecs.activeYearAssessments.isEmpty
                ? 'No assessments recorded yet'
                : 'No assessment records match filters',
            message: ecs.activeYearAssessments.isEmpty
                ? 'Record evaluations from Class Matrix or click Record Assessment above.'
                : 'Adjust your search query or filter selections to view recorded evaluations.',
            action:
                (_searchQuery.trim().isNotEmpty ||
                    effectiveLogClassFilter != 'all' ||
                    effectiveLogSubjectFilter != 'all' ||
                    _logMasteryFilter != 'all')
                ? OutlinedButton.icon(
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() {
                        _searchQuery = '';
                        _logClassFilter = 'all';
                        _logSubjectFilter = 'all';
                        _logMasteryFilter = 'all';
                      });
                    },
                    icon: const Icon(Icons.filter_alt_off_outlined, size: 15),
                    label: const Text('Clear Filters'),
                  )
                : null,
          )
        else
          ...entries.map((entry) {
            final learner = ecs.findAnyLearnerById(entry.learnerId);
            final subject = ecs.subjects
                .where((s) => s.id == entry.subjectId)
                .firstOrNull;
            final strand = ecs.activeYearStrands
                .where((st) => st.id == entry.strandId)
                .firstOrNull;
            final substrand = ecs.activeYearSubstrands
                .where((sb) => sb.id == entry.substrandId)
                .firstOrNull;

            return ScholaCard(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${entry.date} · ${subject?.name ?? ''} · ${strand?.code ?? ''} ${strand?.title ?? ''} · ${entry.assessmentType.key.toUpperCase()}',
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
                                '${learner?.name ?? entry.learnerId} — ${substrand?.code ?? ''} ${substrand?.title ?? ''}',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: p.primary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          ScholaBadge(
                            label: entry.mastery.label,
                            foreground: _masteryFg(p, entry.mastery),
                            background: _masteryBg(p, entry.mastery),
                            borderColor: _masteryBorder(p, entry.mastery),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${entry.scorePercent}%',
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: p.textPrimary,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    entry.performanceComment,
                    style: TextStyle(fontSize: 13, color: p.textSecondary),
                  ),
                  DynamicFieldReadout(
                    fields: fields,
                    values: entry.customFields,
                    role: role,
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Future<void> _showOfficialCbeReportDialog(
    BuildContext context,
    SchoolEcsState ecs,
    LearnerCbeReport report, {
    Set<String>? allowedSubjectIds,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        final dp = dialogCtx.schola;
        return AlertDialog(
          title: Text('CBE Progress Report Card · ${report.learnerName}'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640, maxHeight: 540),
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Admission No: ${report.admissionNo} · Class: ${report.classroomName}',
                    style: TextStyle(fontSize: 12, color: dp.textSecondary),
                  ),
                  Text(
                    'Overall Mastery: ${report.proficientRate}% Proficient · Average: ${report.overallAverageScore}%',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: dp.primary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const Divider(height: 20),
                  ...report.subjects.expand(
                    (subj) => subj.strands.expand(
                      (st) => st.substrands.map((sub) {
                        final asm = sub.assessment;
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            '${subj.subjectName} — ${sub.substrandCode} ${sub.substrandTitle}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: dp.textPrimary,
                            ),
                          ),
                          subtitle: Text(
                            asm != null
                                ? '${asm.performanceComment} (${asm.assessmentType.key})'
                                : 'Outcome: ${sub.learningOutcome}',
                            style: TextStyle(
                              fontSize: 11,
                              color: dp.textSecondary,
                            ),
                          ),
                          trailing: asm != null
                              ? ScholaBadge(
                                  label:
                                      '${asm.mastery.shortCode} (${asm.scorePercent}%)',
                                  foreground: _masteryFg(dp, asm.mastery),
                                  background: _masteryBg(dp, asm.mastery),
                                  borderColor: _masteryBorder(dp, asm.mastery),
                                )
                              : Text(
                                  'Pending',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: dp.textMuted,
                                  ),
                                ),
                        );
                      }),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            OutlinedButton.icon(
              onPressed: () => printHtml(
                buildCbeTermReportHtml(
                  ecs,
                  report,
                  allowedSubjectIds: allowedSubjectIds,
                ),
              ),
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
              label: const Text('Print / Save PDF'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }
}
