import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../../../app/router.dart';
import '../../../../core/ecs/ecs_providers.dart';
import '../../../../core/ecs/school_entity.dart';
import '../../../../core/ecs/teacher_scope.dart';
import '../../../auth/domain/auth_user.dart';
import '../../../class_register/domain/attendance_record.dart';
import '../../../learners/domain/learner.dart';
import '../../../lesson_plans/domain/lesson_plan.dart';
import '../../domain/attention_items.dart';
import '../../domain/school_event.dart';

class HomeAdminAttentionCard extends StatelessWidget {
  const HomeAdminAttentionCard({
    super.key,
    required this.ecsState,
    required this.checklistExpanded,
    required this.onToggleChecklist,
    required this.p,
  });

  final SchoolEcsState ecsState;
  final bool checklistExpanded;
  final VoidCallback onToggleChecklist;
  final ScholaPalette p;

  @override
    Widget build(BuildContext context) {
    final todayIso = isoDate(DateTime.now());
    final missingRegisterClasses = ecsState.classrooms
        .where(
          (c) => !ecsState.activeYearAttendanceRecords.any(
            (r) => r.classroomId == c.id && r.date == todayIso,
          ),
        )
        .toList();
    final attendanceWatch = computeAttendanceWatchSummary(ecsState);
    final unsignedCount = ecsState.activeYearDiaryEntries
        .where((d) => !d.parentAcknowledged)
        .length;
    final pendingPlans = ecsState.activeYearLessonPlans
        .where((l) => l.status != LessonStatus.taught)
        .length;

    final checklistItems = [
      (
        label: 'Academic Subjects',
        desc: '${ecsState.subjects.length} learning areas configured',
        done: ecsState.subjects.isNotEmpty,
        route: '/setup',
      ),
      (
        label: 'Classrooms & Streams',
        desc: '${ecsState.classrooms.length} streams active',
        done: ecsState.classrooms.isNotEmpty,
        route: '/classrooms',
      ),
      (
        label: 'Teaching Staff',
        desc: '${ecsState.teachers.length} educators linked',
        done: ecsState.teachers.isNotEmpty,
        route: '/setup',
      ),
      (
        label: 'Enrolled Learners',
        desc: '${ecsState.displayActiveLearnersCount} learners registered',
        done: ecsState.displayActiveLearnersCount > 0,
        route: '/learners',
      ),
    ];
    final completedCount = checklistItems.where((c) => c.done).length;

    return ScholaCard(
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
                    'What Needs Attention Today',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Live exception alerts across daily registers, absenteeism spikes, homework sign-offs, and syllabus pacing.',
                    style: TextStyle(fontSize: 12.5, color: p.textMuted),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: onToggleChecklist,
                    icon: Icon(
                      checklistExpanded
                          ? Icons.expand_less
                          : Icons.checklist_outlined,
                      size: 16,
                    ),
                    label: Text(
                      'Setup Checklist ($completedCount/${checklistItems.length})',
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: () => PortalNavigator.go(context, '/setup'),
                    icon: const Icon(Icons.handyman_outlined, size: 16),
                    label: const Text('Open School Setup'),
                  ),
                ],
              ),
            ],
          ),
          if (checklistExpanded) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.surfaceSubtle,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.border),
              ),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final cols = constraints.maxWidth >= 780
                      ? 4
                      : (constraints.maxWidth >= 480 ? 2 : 1);
                  final itemWidth =
                      (constraints.maxWidth - (cols - 1) * 10) / cols;
                  return Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: checklistItems.map((item) {
                      return SizedBox(
                        width: itemWidth,
                        child: ScholaCard(
                          padding: const EdgeInsets.all(12),
                          radius: 8,
                          onTap: () => PortalNavigator.go(context, item.route),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                item.done
                                    ? Icons.check_circle_outline
                                    : Icons.radio_button_unchecked,
                                size: 16,
                                color: item.done ? p.success : p.textMuted,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.label,
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      item.desc,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: p.textMuted,
                                      ),
                                    ),
                                  ],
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
            ),
          ],
          const SizedBox(height: 14),
          Divider(height: 1, color: p.divider),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final cols = constraints.maxWidth >= 680 ? 2 : 1;
              final tileWidth =
                  (constraints.maxWidth - (cols - 1) * 12) / cols;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  SizedBox(
                    width: tileWidth,
                    child: _AttentionTile(
                      title:
                          'Missing Today\'s Register (${missingRegisterClasses.length})',
                      detail: missingRegisterClasses.isNotEmpty
                          ? '${missingRegisterClasses.take(3).map((c) => c.name).join(', ')}${missingRegisterClasses.length > 3 ? '...' : ''} need morning roll call.'
                          : 'All active classrooms submitted attendance today.',
                      actionLabel: 'Open Register',
                      isWarning: missingRegisterClasses.isNotEmpty,
                      onTap: () => PortalNavigator.go(context, '/register'),
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: _AttentionTile(
                      title: attendanceWatch.hasAlert
                          ? 'Absenteeism Spike (${attendanceWatch.flaggedClassroomIds.length} ${attendanceWatch.flaggedClassroomIds.length == 1 ? 'Stream' : 'Streams'})'
                          : 'Attendance Health (${100 - attendanceWatch.absencePercent}%)',
                      detail: attendanceWatch.hasAlert
                          ? 'Elevated absences in ${attendanceWatch.flaggedClassroomNames.take(3).join(', ')}${attendanceWatch.flaggedClassroomNames.length > 3 ? '...' : ''}.'
                          : 'No elevated classroom absenteeism detected.',
                      actionLabel: 'Check Register',
                      isWarning: attendanceWatch.hasAlert,
                      onTap: () => PortalNavigator.go(context, '/register'),
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: _AttentionTile(
                      title: 'Unsigned Diary Notes ($unsignedCount)',
                      detail: unsignedCount > 0
                          ? '$unsignedCount homework ${unsignedCount == 1 ? 'note' : 'notes'} awaiting parent signature.'
                          : 'All homework notes signed off by guardians.',
                      actionLabel: 'Review Diary',
                      isWarning: unsignedCount > 0,
                      onTap: () => PortalNavigator.go(context, '/diary'),
                    ),
                  ),
                  SizedBox(
                    width: tileWidth,
                    child: _AttentionTile(
                      title: 'Lesson Plans Pending Delivery ($pendingPlans)',
                      detail: pendingPlans > 0
                          ? '$pendingPlans planned ${pendingPlans == 1 ? 'lesson' : 'lessons'} not yet marked taught.'
                          : 'All scheduled lessons delivered.',
                      actionLabel: 'View Plans',
                      isWarning: pendingPlans > 0,
                      onTap: () => PortalNavigator.go(context, '/lessons'),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class HomeToolsDirectoryCard extends StatelessWidget {
  const HomeToolsDirectoryCard({
    super.key,
    required this.role,
    required this.width,
    required this.isAdmin,
    required this.p,
  });

  final PortalRole role;
  final double width;
  final bool isAdmin;
  final ScholaPalette p;

  @override
    Widget build(BuildContext context) {
    return ScholaCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 6,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'School Tools Directory',
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Organized shortcuts for daily operations, planning, and administration.',
                    style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                  ),
                ],
              ),
              Text(
                isAdmin ? '11 Tools · 3 Groups' : '7 Tools · 2 Groups',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: p.textMuted,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Divider(height: 1, color: p.divider),
          const SizedBox(height: 16),
          _buildQuickModulesGrid(context, role, width, p),
        ],
      ),
    );
  }

    Widget _buildQuickModulesGrid(
      BuildContext context,
      PortalRole role,
      double width,
      ScholaPalette p,
    ) {
      final groups = [
        (
          heading: 'Daily Operations',
          items: [
            (
              title: 'Learners Directory',
              subtitle: 'Enrollment profiles & catchment zones',
              icon: Icons.people_outline,
              accent: p.primary,
              bg: p.primarySoftBg,
              route: '/learners',
            ),
            (
              title: 'Class Register',
              subtitle: 'Daily roll call & uniform checks',
              icon: Icons.fact_check_outlined,
              accent: p.primary,
              bg: p.primarySoftBg,
              route: '/register',
            ),
            (
              title: 'School Diary',
              subtitle: 'Daily homework & parent sign-offs',
              icon: Icons.menu_book_outlined,
              accent: p.success,
              bg: p.successSoftBg,
              route: '/diary',
            ),
            (
              title: 'Timetable',
              subtitle: 'Class, teacher & room schedules',
              icon: Icons.schedule_outlined,
              accent: const Color(0xFF0891B2),
              bg: p.isDark ? p.surfaceMuted : const Color(0xFFECFEFF),
              route: '/timetable',
            ),
          ],
        ),
        (
          heading: 'Curriculum & Assessment',
          items: [
            (
              title: 'Schemes of Work',
              subtitle: 'Strands, substrands & lesson targets',
              icon: Icons.account_tree_outlined,
              accent: p.indigo,
              bg: p.indigoSoftBg,
              route: '/schemes',
            ),
            (
              title: 'Lesson Plans',
              subtitle: 'Scheduled lesson notes & delivery',
              icon: Icons.edit_calendar_outlined,
              accent: const Color(0xFFDB2777),
              bg: p.isDark ? p.surfaceMuted : const Color(0xFFFDF2F8),
              route: '/lessons',
            ),
            (
              title: 'Assessments',
              subtitle: 'Topic mastery & learner scores',
              icon: Icons.grading_outlined,
              accent: p.warning,
              bg: p.warningSoftBg,
              route: '/assessments',
            ),
            (
              title: 'Stationery',
              subtitle: 'Books assigned, returned & lost',
              icon: Icons.menu_book_outlined,
              accent: p.primary,
              bg: p.primarySoftBg,
              route: '/stationery',
            ),
          ],
        ),
        if (role == PortalRole.admin)
          (
            heading: 'School Administration',
            items: [
              (
                title: 'Coverage & Audit',
                subtitle: 'Teacher-class matrix, charts & audit log',
                icon: Icons.analytics_outlined,
                accent: p.indigo,
                bg: p.indigoSoftBg,
                route: '/coverage',
              ),
              (
                title: 'Parents & Zones',
                subtitle: 'Guardian households, zones & engagement',
                icon: Icons.family_restroom_outlined,
                accent: const Color(0xFF0284C7),
                bg: p.isDark ? p.surfaceMuted : const Color(0xFFF0F9FF),
                route: '/parents',
              ),
              (
                title: 'Classrooms',
                subtitle: 'Homeroom teachers, streams & analytics',
                icon: Icons.class_outlined,
                accent: const Color(0xFF0D9488),
                bg: p.isDark ? p.surfaceMuted : const Color(0xFFF0FDFA),
                route: '/classrooms',
              ),
              (
                title: 'Custom Fields & Layout',
                subtitle: 'Custom fields, learner layout & setup',
                icon: Icons.tune_outlined,
                accent: p.textSecondary,
                bg: p.surfaceMuted,
                route: '/schema',
              ),
            ],
          ),
      ];

      return LayoutBuilder(
        builder: (context, constraints) {
          final cols = constraints.maxWidth >= 960
              ? 3
              : (constraints.maxWidth >= 600 ? 2 : 1);
          final cardWidth = (constraints.maxWidth - (cols - 1) * 12) / cols;

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var gIdx = 0; gIdx < groups.length; gIdx++) ...[
                if (gIdx > 0) const SizedBox(height: 18),
                Text(
                  groups[gIdx].heading.toUpperCase(),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                    color: p.textMuted,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: groups[gIdx].items.map((m) {
                    return SizedBox(
                      width: cardWidth,
                      child: ScholaCard(
                        padding: const EdgeInsets.all(14),
                        color: p.surfaceSubtle,
                        onTap: () => PortalNavigator.go(context, m.route),
                        child: Row(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: m.bg,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(m.icon, size: 19, color: m.accent),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    m.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    m.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: p.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.chevron_right,
                              size: 18,
                              color: p.textMuted,
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ],
          );
        },
      );
    }
}

class HomeKpiStrip extends ConsumerWidget {
  const HomeKpiStrip({
    super.key,
    required this.role,
    required this.user,
    required this.isParent,
    required this.isTeacher,
    required this.scope,
    required this.visibleClassrooms,
    required this.visibleSubjects,
    required this.visibleEvents,
    required this.ecsState,
    required this.linkedChildren,
    required this.totalLearners,
    required this.totalClassrooms,
    required this.totalTeachers,
    required this.totalEvents,
    required this.missingRegisterCount,
    required this.attendanceWatch,
    required this.p,
    required this.onShowUpcomingEvents,
    required this.onShowFacultyDirectory,
  });

  final PortalRole role;
  final AuthUser? user;
  final bool isParent;
  final bool isTeacher;
  final TeacherScope scope;
  final List<ClassroomEntity> visibleClassrooms;
  final List<SubjectEntity> visibleSubjects;
  final List<SchoolEventEntity> visibleEvents;
  final SchoolEcsState ecsState;
  final List<LearnerEntity> linkedChildren;
  final int totalLearners;
  final int totalClassrooms;
  final int totalTeachers;
  final int totalEvents;
  final int missingRegisterCount;
  final AttendanceWatchSummary attendanceWatch;
  final ScholaPalette p;
  final VoidCallback onShowUpcomingEvents;
  final VoidCallback onShowFacultyDirectory;

    @override
    Widget build(BuildContext context, WidgetRef ref) {
    final childIds = linkedChildren.map((c) => c.id).toSet();
    final pendingSignOffs = ecsState.activeYearDiaryEntries
        .where((d) => childIds.contains(d.learnerId) && !d.parentAcknowledged)
        .length;
    final childAttendanceRecs = ecsState.activeYearAttendanceRecords
        .where((a) => childIds.contains(a.learnerId))
        .toList();
    final childPresent = childAttendanceRecs
        .where(
          (a) =>
              a.status == AttendanceStatus.present ||
              a.status == AttendanceStatus.late,
        )
        .length;
    final childAttRate = childAttendanceRecs.isEmpty
        ? 100
        : ((childPresent / childAttendanceRecs.length) * 100).round();

    final hasStreamAlert = missingRegisterCount > 0 || attendanceWatch.hasAlert;
    final streamAlertSubtitle = missingRegisterCount > 0
        ? '$missingRegisterCount ${missingRegisterCount == 1 ? 'stream' : 'streams'} unmarked today'
        : (attendanceWatch.hasAlert
              ? 'High absence in ${attendanceWatch.flaggedClassroomNames.first}'
              : 'Homerooms & grade levels');

    final cards = isParent
        ? [
            ScholaKpiCard(
              label: 'Enrolled Children',
              value:
                  '${linkedChildren.length} ${linkedChildren.length == 1 ? 'Child' : 'Children'}',
              subtitle: linkedChildren.isEmpty
                  ? 'No linked learners'
                  : linkedChildren.map((c) => c.name).join(', '),
              icon: Icons.people_outline,
              accentColor: p.primary,
              softBgColor: p.primarySoftBg,
              onTap: () => PortalNavigator.go(context, '/learners'),
            ),
            ScholaKpiCard(
              label: 'School Events',
              value: '$totalEvents ${totalEvents == 1 ? 'Event' : 'Events'}',
              subtitle: 'Open calendar drawer',
              icon: Icons.calendar_month_outlined,
              accentColor: p.indigo,
              softBgColor: p.indigoSoftBg,
              onTap: onShowUpcomingEvents,
            ),
            ScholaKpiCard(
              label: 'Homework Diary',
              value: pendingSignOffs > 0
                  ? '$pendingSignOffs Awaiting'
                  : 'Up to Date',
              subtitle: pendingSignOffs > 0
                  ? 'Tap to review & sign'
                  : 'All homework signed',
              icon: Icons.menu_book_outlined,
              accentColor: pendingSignOffs > 0 ? p.warning : p.success,
              softBgColor: pendingSignOffs > 0
                  ? p.warningSoftBg
                  : p.successSoftBg,
              cardColor: pendingSignOffs > 0 ? p.warningSoftBg : null,
              textColor: pendingSignOffs > 0 ? p.textPrimary : null,
              onTap: () => PortalNavigator.go(context, '/diary'),
            ),
            ScholaKpiCard(
              label: 'Child Attendance',
              value: '$childAttRate% Present',
              subtitle:
                  '$childPresent of ${childAttendanceRecs.length} roll calls',
              icon: Icons.fact_check_outlined,
              accentColor: childAttRate < 85 ? p.danger : p.success,
              softBgColor: childAttRate < 85 ? p.dangerSoftBg : p.successSoftBg,
              onTap: linkedChildren.isNotEmpty
                  ? () => PortalNavigator.go(
                      context,
                      '/learners/${linkedChildren.first.id}',
                    )
                  : null,
            ),
          ]
        : (isTeacher
              ? [
                  ScholaKpiCard(
                    label: 'My Class Learners',
                    value: '$totalLearners Enrolled',
                    subtitle: visibleClassrooms.isEmpty
                        ? 'No homeroom assigned'
                        : 'Open filtered learners',
                    icon: Icons.people_outline,
                    accentColor: p.primary,
                    softBgColor: p.primarySoftBg,
                    onTap: () {
                      ref.read(learnersFilterClassroomProvider.notifier).state =
                          visibleClassrooms.firstOrNull?.id;
                      PortalNavigator.go(context, '/learners');
                    },
                  ),
                  ScholaKpiCard(
                    label: 'My Homerooms',
                    value:
                        '$totalClassrooms ${totalClassrooms == 1 ? 'Stream' : 'Streams'}',
                    subtitle: missingRegisterCount > 0
                        ? '$missingRegisterCount register unmarked today'
                        : (visibleClassrooms.isEmpty
                              ? 'Unassigned'
                              : visibleClassrooms.map((c) => c.name).join(', ')),
                    icon: Icons.class_outlined,
                    accentColor: hasStreamAlert ? p.warning : p.indigo,
                    softBgColor: hasStreamAlert ? p.warningSoftBg : p.indigoSoftBg,
                    cardColor: missingRegisterCount > 0 ? p.warningSoftBg : null,
                    textColor: missingRegisterCount > 0 ? p.textPrimary : null,
                    onTap: () => PortalNavigator.go(context, '/register'),
                  ),
                  ScholaKpiCard(
                    label: 'Assigned Subjects',
                    value:
                        '${visibleSubjects.length} ${visibleSubjects.length == 1 ? 'Area' : 'Areas'}',
                    subtitle: visibleSubjects.isEmpty
                        ? 'No learning areas assigned'
                        : 'Schemes & assessments',
                    icon: Icons.menu_book_outlined,
                    accentColor: p.success,
                    softBgColor: p.successSoftBg,
                    onTap: () => PortalNavigator.go(context, '/schemes'),
                  ),
                  ScholaKpiCard(
                    label: 'My Timetable',
                    value:
                        '${scope.timetableSlots.length} ${scope.timetableSlots.length == 1 ? 'Period' : 'Periods'}',
                    subtitle:
                        '$totalEvents ${totalEvents == 1 ? 'Event' : 'Events'} · View calendar',
                    icon: Icons.schedule_outlined,
                    accentColor: p.primary,
                    softBgColor: p.primarySoftBg,
                    onTap: onShowUpcomingEvents,
                  ),
                ]
              : [
                  ScholaKpiCard(
                    label: 'Total Learners',
                    value: '$totalLearners Enrolled',
                    subtitle: 'Open learners directory',
                    icon: Icons.people_outline,
                    accentColor: p.primary,
                    softBgColor: p.primarySoftBg,
                    onTap: () {
                      ref.read(learnersFilterClassroomProvider.notifier).state =
                          null;
                      PortalNavigator.go(context, '/learners');
                    },
                  ),
                  ScholaKpiCard(
                    label: 'Active Classrooms',
                    value:
                        '$totalClassrooms ${totalClassrooms == 1 ? 'Stream' : 'Streams'}',
                    subtitle: streamAlertSubtitle,
                    icon: Icons.class_outlined,
                    accentColor: hasStreamAlert ? p.warning : p.indigo,
                    softBgColor: hasStreamAlert ? p.warningSoftBg : p.indigoSoftBg,
                    cardColor: attendanceWatch.hasAlert ? p.warningSoftBg : null,
                    textColor: attendanceWatch.hasAlert ? p.textPrimary : null,
                    onTap: () => PortalNavigator.go(context, '/classrooms'),
                  ),
                  ScholaKpiCard(
                    label: 'Faculty Staff',
                    value:
                        '$totalTeachers ${totalTeachers == 1 ? 'Teacher' : 'Teachers'}',
                    subtitle: 'View staff & assignments',
                    icon: Icons.school_outlined,
                    accentColor: p.success,
                    softBgColor: p.successSoftBg,
                    onTap: onShowFacultyDirectory,
                  ),
                  ScholaKpiCard(
                    label: 'Calendar Dates',
                    value:
                        '$totalEvents ${totalEvents == 1 ? 'Event' : 'Events'}',
                    subtitle: 'Open calendar drawer',
                    icon: Icons.event_note_outlined,
                    accentColor: p.primary,
                    softBgColor: p.primarySoftBg,
                    onTap: onShowUpcomingEvents,
                  ),
                ]);

    return LayoutBuilder(
      builder: (context, constraints) {
        final cols = constraints.maxWidth >= 980
            ? 4
            : (constraints.maxWidth >= 340 ? 2 : 1);
        final cardWidth = (constraints.maxWidth - (cols - 1) * 12) / cols;
        return Wrap(
          spacing: 12,
          runSpacing: 12,
          children: cards
              .map((card) => SizedBox(width: cardWidth, child: card))
              .toList(),
        );
      },
    );
  }
}

class _AttentionTile extends StatelessWidget {
  const _AttentionTile({
    required this.title,
    required this.detail,
    required this.actionLabel,
    required this.isWarning,
    required this.onTap,
  });

  final String title;
  final String detail;
  final String actionLabel;
  final bool isWarning;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: p.surfaceSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.border),
      ),
      child: Row(
        children: [
          Icon(
            isWarning ? Icons.error_outline : Icons.check_circle_outline,
            size: 18,
            color: isWarning ? p.warning : p.success,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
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
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 11.5, color: p.textSecondary),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          OutlinedButton(
            onPressed: onTap,
            style: OutlinedButton.styleFrom(
              foregroundColor: p.primary,
              side: BorderSide(color: p.primarySoftBorder),
              backgroundColor: p.surface,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            ),
            child: Text(actionLabel, style: const TextStyle(fontSize: 12)),
          ),
        ],
      ),
    );
  }
}
