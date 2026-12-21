import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../../../app/router.dart';
import '../../../../core/ecs/dynamic_field_factory.dart';
import '../../../../core/ecs/ecs_providers.dart';
import '../../../../core/ecs/school_entity.dart';
import '../../../../core/ecs/teacher_scope.dart';
import '../../../../core/widgets/lottie_loading_widgets.dart';
import '../../domain/assessment_entry.dart';
import '../../domain/cbe_assessment_book_system.dart';
import 'assessment_mastery_style.dart';

class AssessmentSchemeAuditTab extends StatelessWidget {
  const AssessmentSchemeAuditTab({
    super.key,
    required this.p,
    required this.ecs,
    required this.scope,
    required this.visibleClassrooms,
    required this.visibleSubjects,
    required this.selectedClassroomId,
    required this.selectedSubjectId,
    required this.onClassroomSelected,
    required this.onSubjectSelected,
    required this.onJumpToAssessSubstrand,
    required this.onReloadData,
  });

  final ScholaPalette p;
  final SchoolEcsState ecs;
  final TeacherScope scope;
  final List<ClassroomEntity> visibleClassrooms;
  final List<SubjectEntity> visibleSubjects;
  final String selectedClassroomId;
  final String selectedSubjectId;
  final ValueChanged<String> onClassroomSelected;
  final ValueChanged<String> onSubjectSelected;
  final void Function(String strandId, String substrandId) onJumpToAssessSubstrand;
  final Future<void> Function(String classroomId) onReloadData;

  @override
  Widget build(BuildContext context) {
    final auditItems = (selectedClassroomId.isEmpty ||
            selectedSubjectId.isEmpty)
        ? const <SchemeSubstrandAuditItem>[]
        : buildSchemeAssessmentAudit(
            ecs,
            selectedClassroomId,
            selectedSubjectId,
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
                child: ScholaLottieDropdownField(
                  isLoading:
                      ecs.hasAnyLoadingScope && visibleClassrooms.isEmpty,
                  loadingMessage: 'Loading classrooms...',
                  labelText: 'Classroom',
                  child: DropdownButtonFormField<String>(
                    key: ValueKey((
                      'dd_9',
                      selectedClassroomId.isEmpty ? null : selectedClassroomId,
                      visibleClassrooms.length,
                    )),
                    initialValue: selectedClassroomId.isEmpty
                        ? null
                        : selectedClassroomId,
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
                              onClassroomSelected(v);
                              onReloadData(v);
                            }
                          },
                  ),
                ),
              ),
              SizedBox(
                width: 220,
                child: ScholaLottieDropdownField(
                  isLoading: ecs.hasAnyLoadingScope && visibleSubjects.isEmpty,
                  loadingMessage: 'Loading subjects...',
                  labelText: 'Subject',
                  child: DropdownButtonFormField<String>(
                    key: ValueKey((
                      'dd_10',
                      selectedSubjectId.isEmpty ? null : selectedSubjectId,
                      visibleSubjects.length,
                    )),
                    initialValue: selectedSubjectId.isEmpty
                        ? null
                        : selectedSubjectId,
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
                              onSubjectSelected(v);
                            }
                          },
                  ),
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
                          onJumpToAssessSubstrand(
                            item.strandId,
                            item.substrandId,
                          );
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
}

class AssessmentEvaluationsLogTab extends StatelessWidget {
  const AssessmentEvaluationsLogTab({
    super.key,
    required this.p,
    required this.ecs,
    required this.scope,
    required this.visibleClassrooms,
    required this.visibleSubjects,
    required this.role,
    required this.isParent,
    required this.parentLearners,
    required this.searchCtrl,
    required this.searchQuery,
    required this.logClassFilter,
    required this.logSubjectFilter,
    required this.logMasteryFilter,
    required this.onSearchQueryChanged,
    required this.onLogClassFilterChanged,
    required this.onLogSubjectFilterChanged,
    required this.onLogMasteryFilterChanged,
    required this.onResetLogFilters,
    required this.onReloadAllClassrooms,
    required this.onReloadClassroom,
  });

  final ScholaPalette p;
  final SchoolEcsState ecs;
  final TeacherScope scope;
  final List<ClassroomEntity> visibleClassrooms;
  final List<SubjectEntity> visibleSubjects;
  final PortalRole role;
  final bool isParent;
  final List<dynamic> parentLearners;
  final TextEditingController searchCtrl;
  final String searchQuery;
  final String logClassFilter;
  final String logSubjectFilter;
  final String logMasteryFilter;
  final ValueChanged<String> onSearchQueryChanged;
  final ValueChanged<String> onLogClassFilterChanged;
  final ValueChanged<String> onLogSubjectFilterChanged;
  final ValueChanged<String> onLogMasteryFilterChanged;
  final VoidCallback onResetLogFilters;
  final Future<void> Function() onReloadAllClassrooms;
  final Future<void> Function(String classroomId) onReloadClassroom;

  @override
  Widget build(BuildContext context) {
    final fields = ecs.dynamicFields
        .where(
          (f) =>
              f.targetEntityType == EntityType.assessmentEntry &&
              f.isVisibleTo(role),
        )
        .toList();

    final effectiveLogClassFilter = (logClassFilter == 'all' ||
            visibleClassrooms.any((c) => c.id == logClassFilter))
        ? logClassFilter
        : 'all';
    final effectiveLogSubjectFilter = (logSubjectFilter == 'all' ||
            visibleSubjects.any((s) => s.id == logSubjectFilter))
        ? logSubjectFilter
        : 'all';
    final parentIds = parentLearners.map((l) => l.id).toSet();
    final q = searchQuery.trim().toLowerCase();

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
      if (logMasteryFilter != 'all' &&
          entry.mastery.label != logMasteryFilter) {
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
        ScholaCard(
          padding: const EdgeInsets.all(14),
          child: Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 240,
                child: TextField(
                  controller: searchCtrl,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search, size: 18),
                    hintText: 'Search learner, substrand...',
                    suffixIcon: searchQuery.isNotEmpty
                        ? IconButton(
                            tooltip: 'Clear search',
                            icon: const Icon(Icons.close, size: 16),
                            onPressed: () {
                              searchCtrl.clear();
                              onSearchQueryChanged('');
                            },
                          )
                        : null,
                  ),
                  onChanged: onSearchQueryChanged,
                ),
              ),
              if (!isParent)
                SizedBox(
                  width: 180,
                  child: ScholaLottieDropdownField(
                    isLoading:
                        ecs.hasAnyLoadingScope && visibleClassrooms.isEmpty,
                    loadingMessage: 'Loading classrooms...',
                    labelText: 'Classroom',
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
                          onLogClassFilterChanged(v);
                          if (v == 'all') {
                            onReloadAllClassrooms();
                          } else {
                            onReloadClassroom(v);
                          }
                        }
                      },
                    ),
                  ),
                ),
              SizedBox(
                width: 180,
                child: ScholaLottieDropdownField(
                  isLoading: ecs.hasAnyLoadingScope && visibleSubjects.isEmpty,
                  loadingMessage: 'Loading subjects...',
                  labelText: 'Subject',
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
                        onLogSubjectFilterChanged(v);
                      }
                    },
                  ),
                ),
              ),
              SizedBox(
                width: 180,
                child: DropdownButtonFormField<String>(
                  key: ValueKey(('dd_13', logMasteryFilter)),
                  initialValue: logMasteryFilter,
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
                      onLogMasteryFilterChanged(v);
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
                (searchQuery.trim().isNotEmpty ||
                    effectiveLogClassFilter != 'all' ||
                    effectiveLogSubjectFilter != 'all' ||
                    logMasteryFilter != 'all')
                ? OutlinedButton.icon(
                    onPressed: () {
                      searchCtrl.clear();
                      onResetLogFilters();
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
            final strand = ecs.strands
                .where((st) => st.id == entry.strandId)
                .firstOrNull;
            final substrand = ecs.substrands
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
                            foreground: assessmentMasteryFg(p, entry.mastery),
                            background: assessmentMasteryBg(p, entry.mastery),
                            borderColor: assessmentMasteryBorder(p, entry.mastery),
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
}
