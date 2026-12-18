import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../../../app/router.dart';
import '../../../../core/ecs/ecs_providers.dart';
import '../../../../core/ecs/school_entity.dart';
import '../../../../core/ecs/teacher_scope.dart';
import '../../../../core/widgets/action_feedback.dart';
import '../../../learners/domain/learner.dart';
import '../../../learners/domain/learner_longitudinal_system.dart';
import '../../../lesson_plans/domain/lesson_plan.dart';

class HomeTeacherWorkspaceSection extends ConsumerWidget {
  const HomeTeacherWorkspaceSection({
    super.key,
    required this.ecsState,
    required this.scope,
    required this.isWide,
    required this.p,
    required this.teacherDayFilter,
    required this.onDayFilterChanged,
    required this.isBusy,
    required this.onRunLocked,
  });

  final SchoolEcsState ecsState;
  final TeacherScope scope;
  final bool isWide;
  final ScholaPalette p;
  final String teacherDayFilter;
  final ValueChanged<String> onDayFilterChanged;
  final bool isBusy;
  final Future<void> Function(Future<void> Function() task) onRunLocked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!scope.hasTeacherProfile) {
      return ScholaCard(
        padding: const EdgeInsets.all(20),
        child: const ScholaEmptyState(
          icon: Icons.person_off_outlined,
          title: 'No Teacher Profile Linked',
          message:
              'Ask your school administrator to link your account to a teacher profile to unlock your timetable, homeroom register, and lesson plans.',
        ),
      );
    }
    final teacher = scope.teacher;
    final teacherId = scope.resolvedTeacherId ?? '';
    final daySlots =
        scope.timetableSlots
            .where(
              (s) => s.day.toLowerCase() == teacherDayFilter.toLowerCase(),
            )
            .toList()
          ..sort((a, b) => a.period.compareTo(b.period));
    final pendingPlans = ecsState.activeYearLessonPlans
        .where(
          (lp) =>
              scope.canViewLessonPlan(lp) && lp.status != LessonStatus.taught,
        )
        .toList();

    final periodsCard = ScholaCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Scheduled Periods ($teacherDayFilter) · ${teacher?.name ?? 'Teacher'}',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Your weekly timetable assignments. Jump to a homeroom register where you are class teacher.',
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => PortalNavigator.go(context, '/timetable'),
                    icon: const Icon(Icons.table_chart_outlined, size: 15),
                    label: const Text('My Teaching Matrix'),
                  ),
                  ScholaSegmentedSwitch<String>(
                    compact: true,
                    selected: teacherDayFilter,
                    onChanged: onDayFilterChanged,
                    options: const [
                      ScholaSegmentOption(value: 'Mon', label: 'Mon'),
                      ScholaSegmentOption(value: 'Tue', label: 'Tue'),
                      ScholaSegmentOption(value: 'Wed', label: 'Wed'),
                      ScholaSegmentOption(value: 'Thu', label: 'Thu'),
                      ScholaSegmentOption(value: 'Fri', label: 'Fri'),
                    ],
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: p.divider),
          const SizedBox(height: 12),
          if (daySlots.isEmpty)
            ScholaEmptyState(
              icon: Icons.schedule_outlined,
              title: 'No Periods on $teacherDayFilter',
              message:
                  'Select another weekday above or check your weekly teaching matrix.',
              action: OutlinedButton(
                onPressed: () => PortalNavigator.go(context, '/timetable'),
                child: const Text('Open Timetable'),
              ),
            )
          else
            ...daySlots.map((slot) {
              final subj = ecsState.subjects
                  .where((s) => s.id == slot.subjectId)
                  .firstOrNull;
              final cls = ecsState.classrooms
                  .where((c) => c.id == slot.classroomId)
                  .firstOrNull;
              final isHomeroom = scope.canViewClassroom(slot.classroomId);
              final isCoveringTeacher = slot.hasSubstituteCover &&
                  scope.teacherIds.contains(slot.substituteTeacherId);
              final isCoveredByOther = slot.hasSubstituteCover &&
                  !isCoveringTeacher;
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: slot.hasSubstituteCover ? p.warningSoftBg : p.surfaceSubtle,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: slot.hasSubstituteCover ? p.warningBorder : p.border,
                  ),
                ),
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'P${slot.period} · ${slot.timeRange} · Room ${slot.room}',
                          style: TextStyle(
                            fontSize: 11,
                            color: p.textMuted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${subj?.name ?? slot.subjectId} — ${cls?.name ?? slot.classroomId}',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    if (isCoveringTeacher)
                      ScholaBadge(
                        label: 'Covering Period',
                        foreground: p.warning,
                        background: p.warningSoftBg,
                        borderColor: p.warningBorder,
                      )
                    else if (isCoveredByOther)
                      ScholaBadge(
                        label: 'Covered',
                        foreground: p.warning,
                        background: p.warningSoftBg,
                        borderColor: p.warningBorder,
                      )
                    else if (isHomeroom)
                      FilledButton(
                        onPressed: () =>
                            PortalNavigator.go(context, '/register'),
                        child: const Text(
                          'Take Register',
                          style: TextStyle(fontSize: 12),
                        ),
                      )
                    else
                      ScholaBadge(
                        label: 'Subject Period',
                        foreground: p.textSecondary,
                        background: p.surface,
                        borderColor: p.border,
                      ),
                  ],
                ),
              );
            }),
        ],
      ),
    );

    final pendingCard = ScholaCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Plans Not Yet Marked Taught (${pendingPlans.length})',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Finish delivery and mark taught in one click.',
                      style: TextStyle(fontSize: 12, color: p.textMuted),
                    ),
                  ],
                ),
              ),
              Icon(Icons.schedule_outlined, size: 18, color: p.textMuted),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: p.divider),
          const SizedBox(height: 12),
          if (pendingPlans.isEmpty)
            Text(
              'All of your registered lesson plans are marked taught.',
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: p.success,
              ),
            )
          else
            ...pendingPlans.take(4).map((lp) {
              final cls = ecsState.classrooms
                  .where((c) => c.id == lp.classroomId)
                  .firstOrNull;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: p.surfaceSubtle,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            lp.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${cls?.name ?? lp.classroomId} · ${lp.scheduledDate}',
                            style: TextStyle(fontSize: 11, color: p.textMuted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: isBusy || teacherId.isEmpty
                          ? null
                          : () => onRunLocked(() async {
                              await ref
                                  .read(schoolEcsProvider.notifier)
                                  .updateLessonPlanStatus(
                                    lp.id,
                                    LessonStatus.taught,
                                    2,
                                    taughtByTeacherId: teacherId,
                                  );
                              if (!context.mounted) return;
                              showActionSnackBar(
                                context,
                                kind: ActionFeedbackKind.success,
                                message:
                                    'Lesson "${lp.title}" marked as Taught.',
                              );
                            }),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.success,
                        backgroundColor: p.successSoftBg,
                        side: BorderSide(color: p.successBorder),
                      ),
                      child: const Text(
                        'Mark Taught',
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  ],
                ),
              );
            }),
        ],
      ),
    );

    if (isWide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 7, child: periodsCard),
          const SizedBox(width: 16),
          Expanded(flex: 5, child: pendingCard),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [periodsCard, const SizedBox(height: 16), pendingCard],
    );
  }
}

class HomeParentChildrenSection extends ConsumerWidget {
  const HomeParentChildrenSection({
    super.key,
    required this.ecsState,
    required this.linkedChildren,
    required this.isWide,
    required this.p,
    required this.tr,
    required this.isBusy,
    required this.onRunLocked,
  });

  final SchoolEcsState ecsState;
  final List<LearnerEntity> linkedChildren;
  final bool isWide;
  final ScholaPalette p;
  final String Function(String en) tr;
  final bool isBusy;
  final Future<void> Function(Future<void> Function() task) onRunLocked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Needs Your Attention Today',
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'Attendance, recent assessment scores, and one-tap homework sign-off for each child.',
          style: TextStyle(fontSize: 12.5, color: p.textMuted),
        ),
        const SizedBox(height: 12),
        if (linkedChildren.isEmpty)
          const ScholaEmptyState(
            icon: Icons.family_restroom_outlined,
            title: 'No Linked Learners Yet',
            message:
                'No children are linked to your parent account yet. Contact the school office to link your child.',
          )
        else
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCols = constraints.maxWidth >= 780;
              final cardWidth = twoCols
                  ? (constraints.maxWidth - 16) / 2
                  : constraints.maxWidth;
              return Wrap(
                spacing: 16,
                runSpacing: 16,
                children: linkedChildren.map((child) {
                  final cls = ecsState.classrooms
                      .where((c) => c.id == child.classroomId)
                      .firstOrNull;
                  final loc = child.locationId == null
                      ? null
                      : ecsState.locations
                            .where((z) => z.id == child.locationId)
                            .firstOrNull;
                  final report = LearnerLongitudinalSystem.buildReport(
                    ecsState,
                    child.id,
                    PortalRole.parent,
                    const LearnerTimeframe(
                      preset: TimeframePreset.sinceRegistration,
                    ),
                  );
                  final pendingDiary = ecsState.activeYearDiaryEntries
                      .where(
                        (d) => d.learnerId == child.id && !d.parentAcknowledged,
                      )
                      .toList();

                  return SizedBox(
                    width: cardWidth,
                    child: ScholaCard(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${child.admissionNo} · ${cls?.name ?? child.classroomId}${loc != null ? ' · ${loc.name}' : ''}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: p.textMuted,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      child.name,
                                      style: TextStyle(
                                        fontSize: 16,
                                        fontWeight: FontWeight.w700,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              OutlinedButton.icon(
                                onPressed: () {
                                  ref
                                          .read(
                                            selectedParentLearnerIdProvider
                                                .notifier,
                                          )
                                          .state =
                                      child.id;
                                  PortalNavigator.go(
                                    context,
                                    '/learners/${child.id}',
                                  );
                                },
                                icon: const Icon(Icons.arrow_forward, size: 14),
                                label: const Text(
                                  'Child Details',
                                  style: TextStyle(fontSize: 12),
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
                                child: _ChildMetric(
                                  label: 'Attendance',
                                  value: '${report?.attendanceRate ?? '—'}%',
                                ),
                              ),
                              Expanded(
                                child: _ChildMetric(
                                  label: 'Avg Score',
                                  value: '${report?.averageScore ?? '—'}%',
                                ),
                              ),
                              Expanded(
                                child: _ChildMetric(
                                  label: 'Needs Sign-Off',
                                  value: '${pendingDiary.length} pending',
                                  valueColor: pendingDiary.isNotEmpty
                                      ? p.warning
                                      : p.success,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          if (pendingDiary.isEmpty)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: p.successSoftBg,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: p.successBorder),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.check_circle_outline,
                                    size: 16,
                                    color: p.success,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'All diary notes signed for ${child.name}.',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: p.success,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            ...pendingDiary
                                .take(2)
                                .map(
                                  (entry) => Container(
                                    margin: const EdgeInsets.only(bottom: 8),
                                    padding: const EdgeInsets.all(11),
                                    decoration: BoxDecoration(
                                      color: p.warningSoftBg,
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(
                                        color: p.warningBorder,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                entry.date,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: p.warning,
                                                  fontFeatures: const [
                                                    FontFeature.tabularFigures(),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                entry.homeworkSummary,
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w600,
                                                  color: p.textPrimary,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        FilledButton(
                                          onPressed: isBusy
                                              ? null
                                              : () => onRunLocked(() async {
                                                  await ref
                                                      .read(
                                                        schoolEcsProvider
                                                            .notifier,
                                                      )
                                                      .toggleDiaryAcknowledgment(
                                                        entry.id,
                                                      );
                                                  if (!context.mounted) return;
                                                  showActionSnackBar(
                                                    context,
                                                    kind: ActionFeedbackKind
                                                        .success,
                                                    message: tr(
                                                      'Diary signed off.',
                                                    ),
                                                  );
                                                }),
                                          style: FilledButton.styleFrom(
                                            backgroundColor: const Color(
                                              0xFF047857,
                                            ),
                                            foregroundColor: Colors.white,
                                          ),
                                          child: Text(
                                            isBusy
                                                ? tr('Saving...')
                                                : tr('Sign Off'),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                        ],
                      ),
                    ),
                  );
                }).toList(),
              );
            },
          ),
      ],
    );
  }
}

class _ChildMetric extends StatelessWidget {
  const _ChildMetric({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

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
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            color: valueColor ?? p.textPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}
