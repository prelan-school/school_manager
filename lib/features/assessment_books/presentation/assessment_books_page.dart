import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/router.dart';
import '../../../core/ecs/dynamic_field_factory.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../auth/data/firebase_auth_repository.dart';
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

  String _searchQuery = '';
  String _logClassFilter = 'all';
  String _logSubjectFilter = 'all';
  String _logMasteryFilter = 'all';

  Color _masteryBg(MasteryLevel m) {
    switch (m) {
      case MasteryLevel.exceeding:
        return const Color(0xFFD1FAE5);
      case MasteryLevel.meeting:
        return const Color(0xFFDBEAFE);
      case MasteryLevel.approaching:
        return const Color(0xFFFEF3C7);
      case MasteryLevel.developing:
        return const Color(0xFFFFE4E6);
    }
  }

  Color _masteryFg(MasteryLevel m) {
    switch (m) {
      case MasteryLevel.exceeding:
        return const Color(0xFF065F46);
      case MasteryLevel.meeting:
        return const Color(0xFF1E40AF);
      case MasteryLevel.approaching:
        return const Color(0xFF92400E);
      case MasteryLevel.developing:
        return const Color(0xFF9F1239);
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
    final user = ref.watch(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final isParent = role == PortalRole.parent;
    final ecs = ref.watch(schoolEcsProvider);
    final notifier = ref.read(schoolEcsProvider.notifier);

    if (!_tabInitialized) {
      _tabInitialized = true;
      _activeTab = isParent ? 1 : 0;
    }

    // Resolve matrix defaults safely
    if (_selectedClassroomId.isEmpty ||
        !ecs.classrooms.any((c) => c.id == _selectedClassroomId)) {
      _selectedClassroomId = ecs.classrooms.firstOrNull?.id ?? '';
    }
    if (_selectedSubjectId.isEmpty ||
        !ecs.subjects.any((s) => s.id == _selectedSubjectId)) {
      _selectedSubjectId = ecs.subjects.firstOrNull?.id ?? '';
    }

    final classStrands = ecs.strands
        .where(
          (s) =>
              s.subjectId == _selectedSubjectId &&
              s.classroomId == _selectedClassroomId,
        )
        .toList();
    final availableStrands = classStrands.isNotEmpty
        ? classStrands
        : ecs.strands.where((s) => s.subjectId == _selectedSubjectId).toList();
    if (!availableStrands.any((s) => s.id == _selectedStrandId)) {
      _selectedStrandId = availableStrands.firstOrNull?.id ?? '';
    }

    final availableSubstrands = ecs.substrands
        .where((sub) => sub.strandId == _selectedStrandId)
        .toList();
    if (!availableSubstrands.any((sub) => sub.id == _selectedSubstrandId)) {
      _selectedSubstrandId = availableSubstrands.firstOrNull?.id ?? '';
    }

    final activeSubstrand = availableSubstrands
        .where((sub) => sub.id == _selectedSubstrandId)
        .firstOrNull;
    final teacherIdToUse =
        user?.teacherId ?? ecs.teachers.firstOrNull?.id ?? 'tch_default';

    // Parent-scoped learners
    final parentLearners = isParent
        ? ecs.learners
              .where((l) => user?.linkedLearnerIds.contains(l.id) ?? false)
              .toList()
        : ecs.learners;
    if (_selectedStudentId.isEmpty ||
        !parentLearners.any((l) => l.id == _selectedStudentId)) {
      _selectedStudentId = parentLearners.firstOrNull?.id ?? '';
    }

    final visibleTabs = isParent
        ? const [
            (
              index: 1,
              label: 'Student CBE Book',
              icon: Icons.menu_book_outlined,
            ),
            (index: 3, label: 'Evaluations Log', icon: Icons.search),
          ]
        : const [
            (index: 0, label: 'Class Matrix', icon: Icons.grid_view_outlined),
            (
              index: 1,
              label: 'Student CBE Book',
              icon: Icons.menu_book_outlined,
            ),
            (index: 2, label: 'Scheme Audit', icon: Icons.verified_outlined),
            (index: 3, label: 'Evaluations Log', icon: Icons.search),
          ];

    if (!visibleTabs.any((t) => t.index == _activeTab)) {
      _activeTab = visibleTabs.first.index;
    }

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 12,
          children: [
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'CBE Student Assessment Book',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                SizedBox(height: 2),
                Text(
                  'Competency-based evaluations aligned directly with Scheme Strands & Substrands.',
                  style: TextStyle(fontSize: 13, color: Color(0xFF475569)),
                ),
              ],
            ),
            if (!isParent)
              FilledButton.icon(
                onPressed: isBusy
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
                label: const Text('Custom Entry Modal'),
              ),
          ],
        ),
        const SizedBox(height: 16),
        // Sub-navigation pill row
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: visibleTabs.map((t) {
              final selected = _activeTab == t.index;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  avatar: Icon(
                    t.icon,
                    size: 16,
                    color: selected
                        ? const Color(0xFF1D4ED8)
                        : const Color(0xFF64748B),
                  ),
                  label: Text(t.label),
                  selected: selected,
                  onSelected: (_) {
                    setState(() {
                      _activeTab = t.index;
                    });
                  },
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 16),
        if (_activeTab == 0 && !isParent)
          _buildClassMatrixTab(
            context: context,
            ecs: ecs,
            notifier: notifier,
            role: role,
            teacherId: teacherIdToUse,
            availableStrands: availableStrands,
            availableSubstrands: availableSubstrands,
            activeSubstrand: activeSubstrand,
          ),
        if (_activeTab == 1)
          _buildStudentBookTab(
            context: context,
            ecs: ecs,
            isParent: isParent,
            parentLearners: parentLearners,
          ),
        if (_activeTab == 2 && !isParent)
          _buildSchemeAuditTab(context: context, ecs: ecs),
        if (_activeTab == 3)
          _buildEvaluationsLogTab(
            context: context,
            ecs: ecs,
            role: role,
            isParent: isParent,
            parentLearners: parentLearners,
          ),
      ],
    );
  }

  Widget _buildClassMatrixTab({
    required BuildContext context,
    required SchoolEcsState ecs,
    required dynamic notifier,
    required PortalRole role,
    required String teacherId,
    required List<dynamic> availableStrands,
    required List<dynamic> availableSubstrands,
    required dynamic activeSubstrand,
  }) {
    final matrixLearners = ecs.learners
        .where(
          (l) =>
              l.classroomId == _selectedClassroomId &&
              l.enrollmentStatus != 'Alumni',
        )
        .toList();

    final learnerIds = matrixLearners.map((l) => l.id).toSet();
    final currentAssessments = activeSubstrand == null
        ? <AssessmentEntryEntity>[]
        : ecs.assessments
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
        // Cascading Selectors Card
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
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
                  )),
                  initialValue: _selectedClassroomId.isEmpty
                      ? null
                      : _selectedClassroomId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Classroom',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: ecs.classrooms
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
                  onChanged: (v) {
                    if (v != null) {
                      setState(() {
                        _selectedClassroomId = v;
                      });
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
                  )),
                  initialValue: _selectedSubjectId.isEmpty
                      ? null
                      : _selectedSubjectId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Learning Area / Subject',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: ecs.subjects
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
                  onChanged: (v) {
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
                  decoration: const InputDecoration(
                    labelText: 'Strand',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: availableStrands
                      .map(
                        (st) => DropdownMenuItem<String>(
                          value: st.id as String,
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
                  decoration: const InputDecoration(
                    labelText: 'Substrand',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: availableSubstrands
                      .map(
                        (sub) => DropdownMenuItem<String>(
                          value: sub.id as String,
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
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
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
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFDBEAFE),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                activeSubstrand.code as String,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF1E40AF),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              activeSubstrand.title as String,
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Outcome: ${activeSubstrand.learningOutcome}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF475569),
                          ),
                        ),
                      ],
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SegmentedButton<AssessmentType>(
                          segments: const [
                            ButtonSegment(
                              value: AssessmentType.formative,
                              label: Text(
                                'Formative',
                                style: TextStyle(fontSize: 11),
                              ),
                            ),
                            ButtonSegment(
                              value: AssessmentType.summative,
                              label: Text(
                                'Summative',
                                style: TextStyle(fontSize: 11),
                              ),
                            ),
                          ],
                          selected: {_selectedType},
                          onSelectionChanged: (sel) {
                            setState(() {
                              _selectedType = sel.first;
                            });
                          },
                        ),
                        OutlinedButton.icon(
                          onPressed: isBusy
                              ? null
                              : () => runLockedAction(() async {
                                  final count = await notifier
                                      .batchRateAssessments(
                                        classroomId: _selectedClassroomId,
                                        substrandId:
                                            activeSubstrand.id as String,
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
                          icon: const Icon(
                            Icons.done_all,
                            size: 16,
                            color: Color(0xFF047857),
                          ),
                          label: const Text('Mark All Meeting (ME)'),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Class Mastery: $assessedCount/$totalCount assessed ($proficientRate% Meeting or Exceeding)',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      'Avg: $avgScore%',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF1D4ED8),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    height: 8,
                    color: const Color(0xFFF1F5F9),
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
                      style: const TextStyle(fontSize: 11),
                    ),
                    Text('ME: $meeting', style: const TextStyle(fontSize: 11)),
                    Text(
                      'AE: $approaching',
                      style: const TextStyle(fontSize: 11),
                    ),
                    Text(
                      'BE: $developing',
                      style: const TextStyle(fontSize: 11),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (matrixLearners.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Center(
                  child: Text('No active learners enrolled in this classroom.'),
                ),
              ),
            )
          else
            ...matrixLearners.map((learner) {
              final entry = currentAssessments
                  .where((a) => a.learnerId == learner.id)
                  .firstOrNull;
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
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
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: Color(0xFF0F172A),
                                  ),
                                ),
                              ),
                              Text(
                                '${learner.admissionNo}${entry != null ? ' · ${entry.scorePercent}% (${entry.assessmentType.key})' : ' · Not assessed yet'}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ],
                          ),
                        ),
                        // 1-Tap EE | ME | AE | BE buttons
                        Wrap(
                          spacing: 4,
                          children: MasteryLevel.values.map((m) {
                            final isSelected = entry?.mastery == m;
                            return InkWell(
                              borderRadius: BorderRadius.circular(6),
                              onTap: isBusy
                                  ? null
                                  : () => runLockedAction(() async {
                                      await notifier.quickRateAssessment(
                                        learnerId: learner.id,
                                        substrandId:
                                            activeSubstrand.id as String,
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
                                      : const Color(0xFFF1F5F9),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  m.shortCode,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: isSelected
                                        ? Colors.white
                                        : const Color(0xFF475569),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(width: 6),
                        IconButton(
                          tooltip: 'Edit score & teacher observation',
                          icon: const Icon(Icons.edit_outlined, size: 18),
                          onPressed: isBusy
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
                            icon: const Icon(
                              Icons.delete_outline,
                              size: 18,
                              color: Color(0xFFDC2626),
                            ),
                            onPressed: isBusy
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
                    if (entry != null &&
                        entry.performanceComment.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        entry.performanceComment,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF475569),
                        ),
                      ),
                    ],
                  ],
                ),
              );
            }),
        ] else
          const Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'No substrands registered for this scheme yet. Add Strands & Substrands in Schemes of Work.',
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildStudentBookTab({
    required BuildContext context,
    required SchoolEcsState ecs,
    required bool isParent,
    required List<dynamic> parentLearners,
  }) {
    final report = _selectedStudentId.isEmpty
        ? null
        : buildLearnerCbeReport(ecs, _selectedStudentId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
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
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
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
                          border: OutlineInputBorder(),
                          isDense: true,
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
                OutlinedButton.icon(
                  onPressed: () =>
                      _showOfficialCbeReportDialog(context, report),
                  icon: const Icon(Icons.assignment_outlined, size: 16),
                  label: const Text('Official CBE Report Card'),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (report == null)
          const Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'Select a learner to view their CBE Portfolio Book.',
                ),
              ),
            ),
          )
        else ...[
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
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
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Adm: ${report.admissionNo} · ${report.classroomName}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${report.proficientRate}% Proficient',
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF047857),
                          ),
                        ),
                        Text(
                          'Avg Score: ${report.overallAverageScore}%',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF1D4ED8),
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
                    _kpiChip(
                      'EE (Exceeding)',
                      report.exceedingCount,
                      const Color(0xFF065F46),
                      const Color(0xFFD1FAE5),
                    ),
                    _kpiChip(
                      'ME (Meeting)',
                      report.meetingCount,
                      const Color(0xFF1E40AF),
                      const Color(0xFFDBEAFE),
                    ),
                    _kpiChip(
                      'AE (Approaching)',
                      report.approachingCount,
                      const Color(0xFF92400E),
                      const Color(0xFFFEF3C7),
                    ),
                    _kpiChip(
                      'BE (Developing)',
                      report.developingCount,
                      const Color(0xFF9F1239),
                      const Color(0xFFFFE4E6),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ...report.subjects.map((subj) {
            return Container(
              margin: const EdgeInsets.only(bottom: 14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: const BoxDecoration(
                      color: Color(0xFFF8FAFC),
                      borderRadius: BorderRadius.vertical(
                        top: Radius.circular(12),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${subj.subjectName} (${subj.subjectCode})',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${subj.assessedCount}/${subj.totalSubstrands} assessed${subj.assessedCount > 0 ? ' · Avg ${subj.averageScore}%' : ''}',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF1D4ED8),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: subj.strands.isEmpty
                        ? const Text(
                            'No strands configured in Scheme of Work.',
                            style: TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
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
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: Color(0xFF1E293B),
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
                                          color: const Color(0xFFF8FAFC),
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          border: Border.all(
                                            color: const Color(0xFFE2E8F0),
                                          ),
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
                                                    style: const TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                  Text(
                                                    sub.learningOutcome,
                                                    style: const TextStyle(
                                                      fontSize: 11,
                                                      color: Color(0xFF64748B),
                                                    ),
                                                  ),
                                                  if (asm != null &&
                                                      asm
                                                          .performanceComment
                                                          .isNotEmpty) ...[
                                                    const SizedBox(height: 4),
                                                    Text(
                                                      '"${asm.performanceComment}"',
                                                      style: const TextStyle(
                                                        fontSize: 11,
                                                        fontStyle:
                                                            FontStyle.italic,
                                                        color: Color(
                                                          0xFF334155,
                                                        ),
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
                                                  Container(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 8,
                                                          vertical: 2,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: _masteryBg(
                                                        asm.mastery,
                                                      ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            999,
                                                          ),
                                                    ),
                                                    child: Text(
                                                      '${asm.mastery.label} · ${asm.scorePercent}%',
                                                      style: TextStyle(
                                                        fontSize: 10,
                                                        fontWeight:
                                                            FontWeight.w700,
                                                        color: _masteryFg(
                                                          asm.mastery,
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    '${asm.assessmentType.key.toUpperCase()} · ${asm.date}',
                                                    style: const TextStyle(
                                                      fontSize: 10,
                                                      color: Color(0xFF94A3B8),
                                                    ),
                                                  ),
                                                ],
                                              )
                                            else
                                              const Text(
                                                'Pending',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: Color(0xFF94A3B8),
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

  Widget _kpiChip(String label, int count, Color fg, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '$label: $count',
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }

  Widget _buildSchemeAuditTab({
    required BuildContext context,
    required SchoolEcsState ecs,
  }) {
    final auditItems = buildSchemeAssessmentAudit(
      ecs,
      _selectedClassroomId,
      _selectedSubjectId,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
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
                  )),
                  initialValue: _selectedClassroomId.isEmpty
                      ? null
                      : _selectedClassroomId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Classroom',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: ecs.classrooms
                      .map(
                        (c) => DropdownMenuItem(
                          value: c.id,
                          child: Text(c.name, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) {
                      setState(() {
                        _selectedClassroomId = v;
                      });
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
                  )),
                  initialValue: _selectedSubjectId.isEmpty
                      ? null
                      : _selectedSubjectId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Subject',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: ecs.subjects
                      .map(
                        (s) => DropdownMenuItem(
                          value: s.id,
                          child: Text(s.name, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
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
          const Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(
                child: Text(
                  'No substrands found for this classroom & subject.',
                ),
              ),
            ),
          )
        else
          ...auditItems.map((item) {
            final (String label, Color bg, Color fg) = switch (item.status) {
              SubstrandAuditStatus.fullyAssessed => (
                'Fully Assessed',
                const Color(0xFFD1FAE5),
                const Color(0xFF065F46),
              ),
              SubstrandAuditStatus.partiallyAssessed => (
                'Partially Assessed',
                const Color(0xFFDBEAFE),
                const Color(0xFF1E40AF),
              ),
              SubstrandAuditStatus.needsAssessment => (
                'Needs Assessment',
                const Color(0xFFFEF3C7),
                const Color(0xFF92400E),
              ),
              SubstrandAuditStatus.notTaught => (
                'Upcoming',
                const Color(0xFFF1F5F9),
                const Color(0xFF475569),
              ),
            };
            return Container(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${item.substrandCode} · ${item.substrandTitle}',
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          '${item.strandCode} ${item.strandTitle} · ${item.taughtLessons} lessons taught · ${item.assessedLearnersCount}/${item.totalClassLearners} learners assessed',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: bg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton(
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
            );
          }),
      ],
    );
  }

  Widget _buildEvaluationsLogTab({
    required BuildContext context,
    required SchoolEcsState ecs,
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

    final parentIds = parentLearners.map((l) => l.id).toSet();
    final q = _searchQuery.trim().toLowerCase();

    final entries = ecs.assessments.where((entry) {
      if (isParent && !parentIds.contains(entry.learnerId)) {
        return false;
      }
      final learner = ecs.learners
          .where((l) => l.id == entry.learnerId)
          .firstOrNull;
      if (!isParent &&
          _logClassFilter != 'all' &&
          learner?.classroomId != _logClassFilter) {
        return false;
      }
      if (_logSubjectFilter != 'all' && entry.subjectId != _logSubjectFilter) {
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
      final sub = ecs.substrands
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
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 240,
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search, size: 18),
                    hintText: 'Search learner, substrand...',
                    border: OutlineInputBorder(),
                    isDense: true,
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
                    key: ValueKey(('dd_11', _logClassFilter)),
                    initialValue: _logClassFilter,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Classroom',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: 'all',
                        child: Text('All Classrooms'),
                      ),
                      ...ecs.classrooms.map(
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
                      }
                    },
                  ),
                ),
              SizedBox(
                width: 180,
                child: DropdownButtonFormField<String>(
                  key: ValueKey(('dd_12', _logSubjectFilter)),
                  initialValue: _logSubjectFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Subject',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: 'all',
                      child: Text('All Subjects'),
                    ),
                    ...ecs.subjects.map(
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
                  decoration: const InputDecoration(
                    labelText: 'Mastery',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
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
          const Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: Text('No assessment records found.')),
            ),
          )
        else
          ...entries.map((entry) {
            final learner = ecs.learners
                .where((l) => l.id == entry.learnerId)
                .firstOrNull;
            final subject = ecs.subjects
                .where((s) => s.id == entry.subjectId)
                .firstOrNull;
            final strand = ecs.strands
                .where((st) => st.id == entry.strandId)
                .firstOrNull;
            final substrand = ecs.substrands
                .where((sb) => sb.id == entry.substrandId)
                .firstOrNull;

            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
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
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF64748B),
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
                                style: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF0F172A),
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
                          Text(
                            entry.mastery.label,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: _masteryFg(entry.mastery),
                            ),
                          ),
                          Text(
                            '${entry.scorePercent}%',
                            style: const TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    entry.performanceComment,
                    style: const TextStyle(
                      fontSize: 13,
                      color: Color(0xFF334155),
                    ),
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
    LearnerCbeReport report,
  ) async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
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
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF475569),
                    ),
                  ),
                  Text(
                    'Overall Mastery: ${report.proficientRate}% Proficient · Average: ${report.overallAverageScore}%',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1D4ED8),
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
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          subtitle: Text(
                            asm != null
                                ? '${asm.performanceComment} (${asm.assessmentType.key})'
                                : 'Outcome: ${sub.learningOutcome}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          trailing: Text(
                            asm != null
                                ? '${asm.mastery.shortCode} (${asm.scorePercent}%)'
                                : 'Pending',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: asm != null
                                  ? _masteryFg(asm.mastery)
                                  : const Color(0xFF94A3B8),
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
