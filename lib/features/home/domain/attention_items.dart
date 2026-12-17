import '../../../core/ecs/ecs_seed_data.dart';
import '../../../core/ecs/school_entity.dart';
import '../../class_register/domain/attendance_record.dart';
import '../../lesson_plans/domain/lesson_plan.dart';

enum AttentionLevel { info, warning }

/// One thing a person should look at today, and where to go to deal with it.
class AttentionItem {
  const AttentionItem({
    required this.message,
    required this.route,
    this.level = AttentionLevel.info,
    this.actionLabel = 'Open',
  });

  final String message;
  final String route;
  final AttentionLevel level;
  final String actionLabel;
}

class SetupStep {
  const SetupStep({
    required this.label,
    required this.done,
    required this.route,
  });

  final String label;
  final bool done;
  final String route;
}

const _dayCodes = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

String isoDate(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String _plural(int n, String one, String many) => n == 1 ? one : many;

class AttendanceWatchSummary {
  const AttendanceWatchSummary({
    required this.flaggedClassroomIds,
    required this.flaggedClassroomNames,
    required this.absentMarkCount,
    required this.totalMarkCount,
  });

  final List<String> flaggedClassroomIds;
  final List<String> flaggedClassroomNames;
  final int absentMarkCount;
  final int totalMarkCount;

  bool get hasAlert => flaggedClassroomIds.isNotEmpty;
  int get absencePercent => totalMarkCount == 0
      ? 0
      : ((absentMarkCount / totalMarkCount) * 100).round();
}

/// Identifies classrooms experiencing elevated absenteeism (>= 15% absent rate
/// across at least 3 roll-call records, or >= 2 absent learners on their most recent date).
AttendanceWatchSummary computeAttendanceWatchSummary(
  SchoolEcsState state, {
  Set<String>? restrictClassroomIds,
}) {
  final byClass = <String, List<AttendanceRecordEntity>>{};
  for (final rec in state.activeYearAttendanceRecords) {
    if (restrictClassroomIds != null &&
        !restrictClassroomIds.contains(rec.classroomId)) {
      continue;
    }
    byClass.putIfAbsent(rec.classroomId, () => []).add(rec);
  }
  final flaggedIds = <String>[];
  final flaggedNames = <String>[];
  var absentTotal = 0;
  var markTotal = 0;

  for (final cls in state.classrooms) {
    if (restrictClassroomIds != null &&
        !restrictClassroomIds.contains(cls.id)) {
      continue;
    }
    final recs = byClass[cls.id];
    if (recs == null || recs.isEmpty) continue;
    markTotal += recs.length;
    final classAbsent =
        recs.where((r) => r.status == AttendanceStatus.absent).length;
    absentTotal += classAbsent;

    var latestDate = '';
    for (final r in recs) {
      if (r.date.compareTo(latestDate) > 0) latestDate = r.date;
    }
    final latestAbsent = recs
        .where(
          (r) => r.date == latestDate && r.status == AttendanceStatus.absent,
        )
        .length;

    final rate = (classAbsent / recs.length) * 100.0;
    if ((recs.length >= 3 && rate >= 15.0) || latestAbsent >= 2) {
      flaggedIds.add(cls.id);
      flaggedNames.add(cls.name);
    }
  }

  return AttendanceWatchSummary(
    flaggedClassroomIds: flaggedIds,
    flaggedClassroomNames: flaggedNames,
    absentMarkCount: absentTotal,
    totalMarkCount: markTotal,
  );
}

/// Role-specific "what needs me today" list. Pure function so it can be unit
/// tested without Flutter or Firebase.
List<AttentionItem> computeAttentionItems({
  required SchoolEcsState state,
  required PortalRole role,
  required DateTime today,
  String? teacherId,
  List<String> linkedLearnerIds = const [],
}) {
  final todayStr = isoDate(today);
  final dayCode = _dayCodes[today.weekday - 1];
  final items = <AttentionItem>[];

  switch (role) {
    case PortalRole.teacher:
      if (teacherId != null && teacherId.isNotEmpty) {
        final mySlots = state.activeYearTimetableSlots
            .where((s) => s.day == dayCode && s.involvesTeacher(teacherId))
            .toList();
        if (mySlots.isNotEmpty) {
          items.add(AttentionItem(
            message:
                'You have ${mySlots.length} ${_plural(mySlots.length, 'period', 'periods')} today.',
            route: '/timetable',
            actionLabel: 'View timetable',
          ));
        }
        final due = state.activeYearLessonPlans
            .where((p) =>
                p.effectiveTeacherId == teacherId &&
                p.status != LessonStatus.taught &&
                p.scheduledDate.compareTo(todayStr) <= 0)
            .length;
        if (due > 0) {
          items.add(AttentionItem(
            message:
                '$due ${_plural(due, 'lesson plan is', 'lesson plans are')} due but not marked taught.',
            route: '/lessons',
            level: AttentionLevel.warning,
            actionLabel: 'Review',
          ));
        }
        final myClassrooms = state.classrooms
            .where((c) => c.classTeacherId == teacherId)
            .toList();
        for (final c in myClassrooms) {
          final marked = state.activeYearAttendanceRecords
              .any((r) => r.classroomId == c.id && r.date == todayStr);
          if (!marked) {
            items.add(AttentionItem(
              message: 'Register not taken yet today for ${c.name}.',
              route: '/register',
              level: AttentionLevel.warning,
              actionLabel: 'Take register',
            ));
          }
        }
        final watch = computeAttendanceWatchSummary(
          state,
          restrictClassroomIds: myClassrooms.map((c) => c.id).toSet(),
        );
        if (watch.hasAlert) {
          items.add(AttentionItem(
            message:
                'Elevated absenteeism in ${watch.flaggedClassroomNames.join(', ')}.',
            route: '/register',
            level: AttentionLevel.warning,
            actionLabel: 'Review register',
          ));
        }
      }
      break;

    case PortalRole.parent:
      final mine = linkedLearnerIds.isEmpty
          ? state.activeLearners
          : [
              for (final id in linkedLearnerIds)
                if (state.findAnyLearnerById(id) != null)
                  state.findAnyLearnerById(id)!,
            ];
      final ids = mine.map((l) => l.id).toSet();
      final unsigned = state.activeYearDiaryEntries
          .where((e) => ids.contains(e.learnerId) && !e.parentAcknowledged)
          .length;
      if (unsigned > 0) {
        items.add(AttentionItem(
          message:
              '$unsigned diary ${_plural(unsigned, 'note needs', 'notes need')} your sign-off.',
          route: '/diary',
          level: AttentionLevel.warning,
          actionLabel: 'Review and sign',
        ));
      }
      for (final l in mine) {
        for (final r in state.activeYearAttendanceRecords) {
          if (r.learnerId != l.id || r.date != todayStr) continue;
          if (r.status == AttendanceStatus.absent ||
              r.status == AttendanceStatus.late) {
            items.add(AttentionItem(
              message:
                  '${l.name} was marked ${r.status.label.toLowerCase()} today.',
              route: '/learners/${l.id}',
              level: AttentionLevel.warning,
              actionLabel: 'View profile',
            ));
          }
        }
      }
      break;

    case PortalRole.admin:
      final unsigned = state.activeYearDiaryEntries
          .where((e) => !e.parentAcknowledged)
          .length;
      if (unsigned > 0) {
        items.add(AttentionItem(
          message:
              '$unsigned diary ${_plural(unsigned, 'note is', 'notes are')} still waiting for parent sign-off.',
          route: '/diary',
          actionLabel: 'Review',
        ));
      }
      final noRegister = state.classrooms
          .where((c) => !state.activeYearAttendanceRecords
              .any((r) => r.classroomId == c.id && r.date == todayStr))
          .toList();
      if (noRegister.isNotEmpty) {
        items.add(AttentionItem(
          message:
              '${noRegister.length} ${_plural(noRegister.length, 'class has', 'classes have')} no register today (${noRegister.take(3).map((c) => c.name).join(', ')}${noRegister.length > 3 ? '...' : ''}).',
          route: '/register',
          level: AttentionLevel.warning,
          actionLabel: 'Open register',
        ));
      }
      final watch = computeAttendanceWatchSummary(state);
      if (watch.hasAlert) {
        items.add(AttentionItem(
          message:
              'Absenteeism spike in ${watch.flaggedClassroomNames.take(3).join(', ')}${watch.flaggedClassroomNames.length > 3 ? '...' : ''}.',
          route: '/register',
          level: AttentionLevel.warning,
          actionLabel: 'Check attendance',
        ));
      }
      final overdue = state.activeYearLessonPlans
          .where((p) =>
              p.status != LessonStatus.taught &&
              p.scheduledDate.compareTo(todayStr) < 0)
          .length;
      if (overdue > 0) {
        items.add(AttentionItem(
          message:
              '$overdue ${_plural(overdue, 'lesson plan is', 'lesson plans are')} past its date and not marked taught.',
          route: '/coverage',
          level: AttentionLevel.warning,
          actionLabel: 'See coverage',
        ));
      }
      break;
  }
  return items;
}

/// First-run checklist for admins: what still needs setting up.
List<SetupStep> computeSetupSteps(SchoolEcsState state) => [
      SetupStep(
        label: 'Add your classrooms',
        done: state.classrooms.isNotEmpty,
        route: '/setup',
      ),
      SetupStep(
        label: 'Add teachers',
        done: state.teachers.isNotEmpty,
        route: '/setup',
      ),
      SetupStep(
        label: 'Enrol learners and link their parents',
        done: state.activeLearners.isNotEmpty,
        route: '/setup',
      ),
      SetupStep(
        label: 'Set up Schemes of Work (strands and sub-strands)',
        done: state.activeYearStrands.isNotEmpty,
        route: '/schemes',
      ),
      SetupStep(
        label: 'Build the weekly timetable',
        done: state.activeYearTimetableSlots.isNotEmpty,
        route: '/timetable',
      ),
    ];
