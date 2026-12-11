import 'package:material_ui/material_ui.dart';
import '../../app/app_theme.dart';
import '../../features/timetable/domain/timetable_slot.dart';
import '../ecs/ecs_providers.dart';
import '../ecs/school_entity.dart';

/// Displays live timetable collision assertions inside scheduling dialogs.
class TimetableCollisionBanner extends StatelessWidget {
  const TimetableCollisionBanner({
    super.key,
    required this.conflicts,
    this.allowOverride = true,
  });

  final List<TimetableConflictDetail> conflicts;
  final bool allowOverride;

  @override
  Widget build(BuildContext context) {
    if (conflicts.isEmpty) {
      return const SizedBox.shrink();
    }
    final p = context.schola;
    final fg = allowOverride ? p.warning : p.danger;
    final bg = allowOverride ? p.warningSoftBg : p.dangerSoftBg;
    final border = allowOverride ? p.warningBorder : p.dangerBorder;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                allowOverride
                    ? Icons.warning_amber_outlined
                    : Icons.error_outline,
                size: 16,
                color: fg,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  conflicts.length == 1
                      ? 'Schedule Collision Detected'
                      : 'Schedule Collisions Detected (${conflicts.length})',
                  style: TextStyle(
                    color: fg,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final c in conflicts)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Text(
                '- ${c.message}',
                style: TextStyle(
                  color: fg,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  height: 1.35,
                ),
              ),
            ),
          const SizedBox(height: 2),
          Text(
            allowOverride
                ? 'A teacher, class, or room cannot be double-booked in the same period. Click Confirm Reassign below to replace the colliding slot(s), or change your selection.'
                : 'Adjust the day, period, teacher, or room to clear this collision.',
            style: TextStyle(
              color: p.textSecondary,
              fontSize: 11.5,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}

/// Second-step assertion dialog shown before replacing colliding timetable slots.
Future<bool> showTimetableCollisionConfirmDialog({
  required BuildContext context,
  required List<TimetableConflictDetail> conflicts,
  required String actionSummary,
}) async {
  final result = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) {
      final p = dialogCtx.schola;
      return AlertDialog(
        title: const Text('Confirm Timetable Reassignment'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Teachers, classes, and rooms cannot be double-booked in the same period. Confirming will remove the colliding slot(s) below and apply: $actionSummary',
                  style: TextStyle(
                    fontSize: 12.5,
                    color: p.textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: p.warningSoftBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: p.warningBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Colliding slot(s) to be replaced:',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: p.warning,
                        ),
                      ),
                      const SizedBox(height: 6),
                      for (final c in conflicts)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            '- ${c.message}',
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textPrimary,
                              height: 1.35,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Confirm Reassign'),
          ),
        ],
      );
    },
  );
  return result == true;
}

class HomeroomCollisionDecision {
  const HomeroomCollisionDecision({
    required this.confirmed,
    required this.reassignFromOtherClassrooms,
  });

  final bool confirmed;
  final bool reassignFromOtherClassrooms;
}

/// Checks whether assigning [nextTeacherId] as Class Teacher of [targetClassroomId]
/// replaces an existing homeroom teacher or collides with another classroom led by
/// the same teacher, prompting explicit confirmation when needed.
Future<HomeroomCollisionDecision> confirmHomeroomReassignment({
  required BuildContext context,
  required SchoolEcsState ecs,
  required String targetClassroomId,
  required String? nextTeacherId,
  String? nextTeacherName,
  String? targetClassroomName,
}) async {
  final targetCls =
      ecs.classrooms.where((c) => c.id == targetClassroomId).firstOrNull;
  if (targetCls != null && targetCls.classTeacherId == nextTeacherId) {
    return const HomeroomCollisionDecision(
      confirmed: true,
      reassignFromOtherClassrooms: false,
    );
  }

  final prevTeacher = targetCls?.classTeacherId == null
      ? null
      : ecs.teachers
          .where((t) => t.id == targetCls!.classTeacherId)
          .firstOrNull;
  final nextTeacher = nextTeacherId == null
      ? null
      : ecs.teachers.where((t) => t.id == nextTeacherId).firstOrNull;
  final List<ClassroomEntity> otherClasses = nextTeacherId == null
      ? const <ClassroomEntity>[]
      : ecs.classrooms
          .where(
            (c) =>
                c.id != targetClassroomId && c.classTeacherId == nextTeacherId,
          )
          .toList();

  final replacesExisting =
      prevTeacher != null && prevTeacher.id != nextTeacherId;
  final teacherLeadsOther = otherClasses.isNotEmpty;

  if (!replacesExisting && !teacherLeadsOther) {
    return const HomeroomCollisionDecision(
      confirmed: true,
      reassignFromOtherClassrooms: false,
    );
  }

  final clsLabel =
      targetCls?.name ??
      (targetClassroomName != null && targetClassroomName.trim().isNotEmpty
          ? targetClassroomName.trim()
          : 'this classroom');
  var moveFromOther = teacherLeadsOther;
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final p = ctx.schola;
        final nextName =
            nextTeacher?.name ??
            (nextTeacherName != null && nextTeacherName.trim().isNotEmpty
                ? nextTeacherName.trim()
                : 'Unassigned');
        final otherNames = otherClasses.map((c) => c.name).join(', ');
        return AlertDialog(
          title: const Text('Confirm Class Teacher Update'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (replacesExisting)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      nextTeacherId == null
                          ? '$clsLabel is currently led by ${prevTeacher.name}. Confirm unassigning the Class Teacher?'
                          : '$clsLabel is already assigned to Class Teacher ${prevTeacher.name}. Updating will replace ${prevTeacher.name} with $nextName.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: p.textSecondary,
                        height: 1.4,
                      ),
                    ),
                  ),
                if (teacherLeadsOther) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: p.warningSoftBg,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: p.warningBorder),
                    ),
                    child: Text(
                      '$nextName is already assigned as Class Teacher for $otherNames. Assigning $nextName to $clsLabel will create a second homeroom unless moved.',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: p.warning,
                        height: 1.35,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    title: Text(
                      'Move $nextName off $otherNames (recommended)',
                      style: const TextStyle(fontSize: 12.5),
                    ),
                    value: moveFromOther,
                    onChanged: (v) =>
                        setModalState(() => moveFromOther = v ?? true),
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogCtx).pop(true),
              child: const Text('Confirm Update'),
            ),
          ],
        );
      },
    ),
  );

  return HomeroomCollisionDecision(
    confirmed: confirmed == true,
    reassignFromOtherClassrooms: confirmed == true && moveFromOther,
  );
}
