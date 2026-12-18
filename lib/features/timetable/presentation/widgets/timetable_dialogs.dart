import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/ecs/ecs_providers.dart';
import '../../../../core/ecs/school_entity.dart';
import '../../../../core/ecs/uniqueness_engine.dart';
import '../../../../core/widgets/action_feedback.dart';
import '../../../../core/widgets/collision_confirm_dialogs.dart';
import '../../../../core/widgets/unique_conflict_banner.dart';
import '../../domain/timetable_slot.dart';

Future<void> showTimetableSlotDialog(
  BuildContext context,
  WidgetRef ref,
  TimetableSlotEntity slot,
  PortalRole role, {
  required String defaultClassroomId,
  required ValueChanged<String> onClassroomSelected,
}) async {
  final isAdmin = role == PortalRole.admin;

  await showDialog<void>(
    context: context,
    builder: (dialogCtx) => Consumer(
      builder: (ctx, modalRef, _) {
        final dp = ctx.schola;
        final ecs = modalRef.watch(schoolEcsProvider);
        final liveSlot = ecs.activeYearTimetableSlots
                .where((s) => s.id == slot.id)
                .firstOrNull ??
            slot;
        final classroom =
            ecs.classrooms.where((c) => c.id == liveSlot.classroomId).firstOrNull;
        final subj =
            ecs.subjects.where((s) => s.id == liveSlot.subjectId).firstOrNull;
        final teacher =
            ecs.teachers.where((t) => t.id == liveSlot.teacherId).firstOrNull;
        final subTeacher = liveSlot.hasSubstituteCover
            ? ecs.teachers
                .where((t) => t.id == liveSlot.substituteTeacherId)
                .firstOrNull
            : null;

        return AlertDialog(
          title: Text(
            '${liveSlot.day} Period ${liveSlot.period} · ${subj?.name ?? ''}',
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${classroom?.name ?? liveSlot.classroomId} · ${liveSlot.timeRange} · Room ${liveSlot.room}',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: dp.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Learning Area: ${subj != null ? '${subj.code} — ${subj.name}' : liveSlot.subjectId}',
                    style: TextStyle(fontSize: 12.5, color: dp.textSecondary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Assigned Teacher: ${teacher?.name ?? liveSlot.teacherId}',
                    style: TextStyle(fontSize: 12.5, color: dp.textSecondary),
                  ),
                  if (liveSlot.hasSubstituteCover) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: dp.warningSoftBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: dp.warningBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Cover Teacher: ${subTeacher?.name ?? liveSlot.substituteTeacherId}',
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: dp.warning,
                            ),
                          ),
                          if (liveSlot.substituteNote != null &&
                              liveSlot.substituteNote!.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              'Note: ${liveSlot.substituteNote}',
                              style: TextStyle(
                                fontSize: 12,
                                color: dp.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 4),
                  Text(
                    'Academic Year: ${liveSlot.effectiveAcademicYear}',
                    style: TextStyle(fontSize: 12, color: dp.textMuted),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            if (isAdmin) ...[
              TextButton(
                style: TextButton.styleFrom(foregroundColor: dp.danger),
                onPressed: () async {
                  Navigator.of(dialogCtx).pop();
                  await ref
                      .read(schoolEcsProvider.notifier)
                      .deleteTimetableSlot(liveSlot.id);
                  if (context.mounted) {
                    showActionSnackBar(
                      context,
                      kind: ActionFeedbackKind.info,
                      message:
                          'Deleted ${liveSlot.day} Period ${liveSlot.period} slot.',
                    );
                  }
                },
                child: const Text('Delete Slot'),
              ),
              if (liveSlot.hasSubstituteCover)
                OutlinedButton(
                  onPressed: () async {
                    Navigator.of(dialogCtx).pop();
                    await ref
                        .read(schoolEcsProvider.notifier)
                        .upsertTimetableSlot(
                          liveSlot.copyWith(clearSubstitute: true),
                          ignoreSlotId: liveSlot.id,
                        );
                    if (context.mounted) {
                      showActionSnackBar(
                        context,
                        kind: ActionFeedbackKind.info,
                        message:
                            'Cleared cover assignment on ${liveSlot.day} Period ${liveSlot.period}.',
                      );
                    }
                  },
                  child: const Text('Clear Cover'),
                ),
              OutlinedButton(
                onPressed: () {
                  Navigator.of(dialogCtx).pop();
                  showTimetableSlotEditorDialog(
                      context,
                      ref,
                      defaultClassroomId: defaultClassroomId,
                      onClassroomSelected: onClassroomSelected,
                      existing: liveSlot,
                    );
                },
                child: const Text('Edit Slot'),
              ),
            ],
            FilledButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    ),
  );
}

Future<void> showTimetableSlotEditorDialog(
  BuildContext context,
  WidgetRef ref, {
  required String defaultClassroomId,
  required ValueChanged<String> onClassroomSelected,
  TimetableSlotEntity? existing,
  String? presetClassroomId,
  String? presetDay,
}) async {
  final ecs = ref.read(schoolEcsProvider);
  final notifier = ref.read(schoolEcsProvider.notifier);
  if (ecs.subjects.isEmpty || ecs.teachers.isEmpty || ecs.classrooms.isEmpty) {
    return;
  }

  var classroomId = existing?.classroomId ?? presetClassroomId ?? defaultClassroomId;
  if (!ecs.classrooms.any((c) => c.id == classroomId)) {
    classroomId = ecs.classrooms.first.id;
  }

  final mappedDays = notifier.scheduleDaysForClassroom(classroomId);
  final allDays = mappedDays.isNotEmpty ? mappedDays : ecs.scheduleDays;
  var day = existing?.day ??
      presetDay ??
      (allDays.isNotEmpty ? allDays.first.code : 'Mon');

  var subjectId = existing?.subjectId ?? ecs.subjects.first.id;
  if (!ecs.subjects.any((s) => s.id == subjectId)) {
    subjectId = ecs.subjects.first.id;
  }
  var teacherId = existing?.teacherId ?? ecs.teachers.first.id;
  if (!ecs.teachers.any((t) => t.id == teacherId)) {
    teacherId = ecs.teachers.first.id;
  }
  var period = existing?.period ?? 1;

  final classRoomObj =
      ecs.classrooms.where((c) => c.id == classroomId).firstOrNull;
  final defaultDayObj =
      ecs.scheduleDays.where((d) => d.code == day).firstOrNull;

  final timeCtrl = TextEditingController(
    text: existing?.timeRange ??
        defaultDayObj?.defaultTimeRange ??
        '08:00 - 08:45',
  );
  final roomCtrl = TextEditingController(
    text: existing?.room ?? classRoomObj?.roomCode ?? 'B2-04',
  );
  var substituteTeacherId =
      (existing != null && existing.hasSubstituteCover &&
              ecs.teachers.any((t) => t.id == existing.substituteTeacherId))
          ? existing.substituteTeacherId!
          : '';
  final subNoteCtrl = TextEditingController(
    text: existing?.substituteNote ?? '',
  );
  String? error;
  var isSubmitting = false;

  await showDialog<void>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final dp = ctx.schola;
        final liveEcs = ref.read(schoolEcsProvider);
        final currentMapped = notifier.scheduleDaysForClassroom(classroomId);
        final selectableDays =
            currentMapped.isNotEmpty ? currentMapped : liveEcs.scheduleDays;
        final dayValue = selectableDays.any((d) => d.code == day)
            ? day
            : (selectableDays.isNotEmpty ? selectableDays.first.code : day);
        final targetYear =
            existing?.effectiveAcademicYear ?? liveEcs.activeAcademicYear;
        final candidateSlot = TimetableSlotEntity(
          id: existing?.id ?? 'probe_slot',
          classroomId: classroomId,
          subjectId: subjectId,
          teacherId: teacherId,
          day: dayValue,
          period: period,
          timeRange: timeCtrl.text.trim(),
          room: roomCtrl.text.trim(),
          academicYear: targetYear,
          substituteTeacherId:
              substituteTeacherId.isNotEmpty && substituteTeacherId != teacherId
                  ? substituteTeacherId
                  : null,
          substituteNote: subNoteCtrl.text.trim(),
        );
        final liveConflicts = TimetableConflictValidator.detectConflicts(
          existingSlots: liveEcs.timetableSlotsForYear(targetYear),
          candidate: candidateSlot,
          ignoreSlotId: existing?.id,
          classrooms: liveEcs.classrooms,
          teachers: liveEcs.teachers,
          subjects: liveEcs.subjects,
        );

        return AlertDialog(
          title: Text(
            existing == null ? 'Add Timetable Slot' : 'Edit Timetable Slot',
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    key: ValueKey(('dd_57', classroomId)),
                    initialValue: classroomId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Classroom'),
                    items: ecs.classrooms
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.id,
                            child: Text(
                              '${c.name} (${c.roomCode})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v == null) {
                        return;
                      }
                      setModalState(() {
                        classroomId = v;
                        final nextDays = notifier.scheduleDaysForClassroom(v);
                        if (nextDays.isNotEmpty &&
                            !nextDays.any((d) => d.code == day)) {
                          day = nextDays.first.code;
                          if (existing == null) {
                            timeCtrl.text = nextDays.first.defaultTimeRange;
                          }
                        }
                        if (existing == null) {
                          final cObj = ecs.classrooms
                              .where((c) => c.id == v)
                              .firstOrNull;
                          if (cObj != null) {
                            roomCtrl.text = cObj.roomCode;
                          }
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          key: ValueKey(('dd_59', dayValue)),
                          initialValue: dayValue,
                          isExpanded: true,
                          decoration: InputDecoration(
                            labelText: currentMapped.isNotEmpty
                                ? 'Mapped Day'
                                : 'Day (Unmapped)',
                          ),
                          items: selectableDays
                              .map(
                                (d) => DropdownMenuItem(
                                  value: d.code,
                                  child: Text(
                                    '${d.code} — ${d.label}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setModalState(() {
                                day = v;
                                final matched = selectableDays
                                    .where((d) => d.code == v)
                                    .firstOrNull;
                                if (existing == null && matched != null) {
                                  timeCtrl.text = matched.defaultTimeRange;
                                }
                              });
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          key: ValueKey(('dd_60', period)),
                          initialValue: period,
                          isExpanded: true,
                          decoration: const InputDecoration(labelText: 'Period'),
                          items: const [1, 2, 3, 4, 5, 6, 7, 8]
                              .map(
                                (p) => DropdownMenuItem(
                                  value: p,
                                  child: Text('Period $p'),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) {
                              setModalState(() {
                                period = v;
                              });
                            }
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: ValueKey(('dd_61', subjectId)),
                    initialValue: subjectId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Subject'),
                    items: ecs.subjects
                        .map(
                          (s) => DropdownMenuItem(
                            value: s.id,
                            child: Text(
                              s.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setModalState(() {
                          subjectId = v;
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: ValueKey(('dd_62', teacherId)),
                    initialValue: teacherId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Assigned Teacher'),
                    items: ecs.teachers
                        .map(
                          (t) => DropdownMenuItem(
                            value: t.id,
                            child: Text(
                              t.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setModalState(() {
                          teacherId = v;
                          if (substituteTeacherId == v) {
                            substituteTeacherId = '';
                          }
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: ValueKey(('dd_sub', substituteTeacherId, teacherId)),
                    initialValue: ecs.teachers.any(
                      (t) => t.id == substituteTeacherId && t.id != teacherId,
                    )
                        ? substituteTeacherId
                        : '',
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Cover / Substitute Teacher (Optional)',
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('None (Regular Assigned Teacher)'),
                      ),
                      ...ecs.teachers
                          .where((t) => t.id != teacherId)
                          .map(
                            (t) => DropdownMenuItem(
                              value: t.id,
                              child: Text(
                                t.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                    ],
                    onChanged: (v) {
                      if (v != null) {
                        setModalState(() {
                          substituteTeacherId = v;
                          error = null;
                        });
                      }
                    },
                  ),
                  if (substituteTeacherId.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: subNoteCtrl,
                      onChanged: (_) => setModalState(() => error = null),
                      decoration: const InputDecoration(
                        labelText: 'Cover Note / Reason (Optional)',
                        hintText: 'e.g. Covering staff absence on duty',
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: TextField(
                          controller: timeCtrl,
                          onChanged: (_) => setModalState(() => error = null),
                          decoration: const InputDecoration(
                            labelText: 'Time Range (HH:MM - HH:MM) *',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        flex: 1,
                        child: TextField(
                          controller: roomCtrl,
                          onChanged: (_) => setModalState(() => error = null),
                          decoration: const InputDecoration(labelText: 'Room *'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: const [
                      '08:00 - 08:45',
                      '08:50 - 09:35',
                      '09:45 - 10:30',
                      '11:00 - 11:45',
                    ]
                        .map(
                          (preset) => OutlinedButton(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              minimumSize: Size.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            ),
                            onPressed: () {
                              setModalState(() {
                                timeCtrl.text = preset;
                                error = null;
                              });
                            },
                            child: Text(
                              preset,
                              style: const TextStyle(
                                fontSize: 11,
                                fontFeatures: [FontFeature.tabularFigures()],
                              ),
                            ),
                          ),
                        )
                        .toList(),
                  ),
                  if (liveConflicts.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    TimetableCollisionBanner(
                      conflicts: liveConflicts,
                      allowOverride: true,
                    ),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: dp.dangerSoftBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: dp.dangerBorder),
                      ),
                      child: Text(
                        error!,
                        style: TextStyle(
                          color: dp.danger,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            if (existing != null)
              TextButton(
                style: TextButton.styleFrom(foregroundColor: dp.danger),
                onPressed: isSubmitting
                    ? null
                    : () async {
                        Navigator.of(dialogCtx).pop();
                        await notifier.deleteTimetableSlot(existing.id);
                        if (context.mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.info,
                            message:
                                'Deleted ${existing.day} Period ${existing.period} slot.',
                          );
                        }
                      },
                child: const Text('Delete'),
              ),
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: isSubmitting
                  ? null
                  : () async {
                      final timeRange = timeCtrl.text.trim();
                      final room = roomCtrl.text.trim();
                      if (timeRange.isEmpty || room.isEmpty) {
                        setModalState(() {
                          error = 'Enter both a time range and room code.';
                        });
                        return;
                      }
                      final currentEcs = ref.read(schoolEcsProvider);
                      final slot = TimetableSlotEntity(
                        id: existing?.id ?? 'tt_${DateTime.now().millisecondsSinceEpoch}',
                        classroomId: classroomId,
                        subjectId: subjectId,
                        teacherId: teacherId,
                        day: dayValue,
                        period: period,
                        timeRange: timeRange,
                        room: room,
                        academicYear:
                            existing?.effectiveAcademicYear ?? currentEcs.activeAcademicYear,
                        substituteTeacherId: substituteTeacherId.isNotEmpty &&
                                substituteTeacherId != teacherId
                            ? substituteTeacherId
                            : null,
                        substituteNote: subNoteCtrl.text.trim(),
                      );
                      final conflicts = TimetableConflictValidator.detectConflicts(
                        existingSlots: currentEcs.timetableSlotsForYear(
                          slot.effectiveAcademicYear,
                        ),
                        candidate: slot,
                        ignoreSlotId: existing?.id,
                        classrooms: currentEcs.classrooms,
                        teachers: currentEcs.teachers,
                        subjects: currentEcs.subjects,
                      );
                      var resolveConflicts = false;
                      if (conflicts.isNotEmpty) {
                        final clsName = currentEcs.classrooms
                                .where((c) => c.id == classroomId)
                                .firstOrNull
                                ?.name ??
                            classroomId;
                        final confirmed =
                            await showTimetableCollisionConfirmDialog(
                          context: dialogCtx,
                          conflicts: conflicts,
                          actionSummary:
                              '${existing == null ? "Schedule" : "Update"} $clsName · $dayValue Period $period',
                        );
                        if (!confirmed || !dialogCtx.mounted) {
                          return;
                        }
                        resolveConflicts = true;
                      }
                      setModalState(() {
                        isSubmitting = true;
                        error = null;
                      });
                      final conflictError = await notifier.upsertTimetableSlot(
                        slot,
                        ignoreSlotId: existing?.id,
                        resolveConflicts: resolveConflicts,
                      );
                      if (conflictError != null) {
                        if (dialogCtx.mounted) {
                          setModalState(() {
                            isSubmitting = false;
                            error = conflictError;
                          });
                        }
                        return;
                      }
                      if (dialogCtx.mounted) {
                        Navigator.of(dialogCtx).pop();
                      }
                      if (context.mounted) {
                        showActionSnackBar(
                          context,
                          kind: ActionFeedbackKind.success,
                          message: existing == null
                              ? 'Added ${slot.day} Period ${slot.period} slot.'
                              : 'Updated ${slot.day} Period ${slot.period} slot.',
                        );
                      }
                    },
              child: Text(
                isSubmitting
                    ? 'Saving...'
                    : (liveConflicts.isNotEmpty
                        ? 'Confirm Reassign...'
                        : (existing == null ? 'Save Slot' : 'Update Slot')),
              ),
            ),
          ],
        );
      },
    ),
  );
}

Future<void> showTimetableManageDaysDialog(BuildContext context, WidgetRef ref) async {
  final notifier = ref.read(schoolEcsProvider.notifier);
  String? editingDayId;
  final codeCtrl = TextEditingController();
  final labelCtrl = TextEditingController();
  final orderCtrl = TextEditingController(
    text: '${ref.read(schoolEcsProvider).scheduleDays.length + 1}',
  );
  final defaultTimeCtrl = TextEditingController(text: '09:00 - 09:45');
  var selectedClasses = ref
      .read(schoolEcsProvider)
      .classrooms
      .map((c) => c.id)
      .toList();
  String? error;

  await showDialog<void>(
    context: context,
    builder: (dialogCtx) => Consumer(
      builder: (ctx, modalRef, _) {
        final dp = ctx.schola;
        final ecs = modalRef.watch(schoolEcsProvider);
        final sortedDays = [...ecs.scheduleDays]
          ..sort((a, b) => a.order.compareTo(b.order));

        return StatefulBuilder(
          builder: (innerCtx, setModalState) => AlertDialog(
            title: const Text('Schedule Days & Classroom Mapping'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 620),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Configure school days (e.g. Mon–Fri, Sat Clinic, Block Day) and toggle which class streams attend on each day.',
                      style: TextStyle(fontSize: 12, color: dp.textSecondary),
                    ),
                    const SizedBox(height: 12),
                    ...sortedDays.map((day) {
                      final mappedCount = ecs.classrooms
                          .where((c) => day.classroomIds.contains(c.id))
                          .length;
                      return Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: dp.surfaceSubtle,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: dp.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                ScholaBadge(
                                  label: '#${day.order} · ${day.code}',
                                  foreground: dp.primary,
                                  background: dp.primarySoftBg,
                                  borderColor: dp.primarySoftBorder,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        day.label,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 13.5,
                                          color: dp.textPrimary,
                                        ),
                                      ),
                                      Text(
                                        '${day.defaultTimeRange} · $mappedCount of ${ecs.classrooms.length} classes active',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: dp.textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Edit Day',
                                  icon: Icon(
                                    Icons.edit_outlined,
                                    size: 17,
                                    color: dp.textSecondary,
                                  ),
                                  onPressed: () {
                                    setModalState(() {
                                      editingDayId = day.id;
                                      codeCtrl.text = day.code;
                                      labelCtrl.text = day.label;
                                      orderCtrl.text = '${day.order}';
                                      defaultTimeCtrl.text = day.defaultTimeRange;
                                      selectedClasses = [...day.classroomIds];
                                      error = null;
                                    });
                                  },
                                ),
                                IconButton(
                                  tooltip: 'Delete Day',
                                  icon: Icon(
                                    Icons.delete_outline,
                                    size: 17,
                                    color: dp.danger,
                                  ),
                                  onPressed: () async {
                                    await notifier.deleteScheduleDay(day.id);
                                    if (editingDayId == day.id) {
                                      setModalState(() {
                                        editingDayId = null;
                                        codeCtrl.clear();
                                        labelCtrl.clear();
                                      });
                                    }
                                    if (context.mounted) {
                                      showActionSnackBar(
                                        context,
                                        kind: ActionFeedbackKind.info,
                                        message: 'Removed schedule day "${day.label}".',
                                      );
                                    }
                                  },
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: ecs.classrooms.map((cls) {
                                final isMapped =
                                    day.classroomIds.contains(cls.id);
                                return FilterChip(
                                  label: Text(
                                    cls.name,
                                    style: const TextStyle(fontSize: 11),
                                  ),
                                  selected: isMapped,
                                  onSelected: (_) async {
                                    await notifier.toggleDayClassroomMapping(
                                      day.id,
                                      cls.id,
                                    );
                                    if (context.mounted) {
                                      showActionSnackBar(
                                        context,
                                        kind: ActionFeedbackKind.info,
                                        message: isMapped
                                            ? 'Removed ${cls.name} from ${day.label}.'
                                            : 'Mapped ${cls.name} onto ${day.label}.',
                                      );
                                    }
                                  },
                                );
                              }).toList(),
                            ),
                          ],
                        ),
                      );
                    }),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: dp.surfaceMuted,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: dp.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(
                            editingDayId == null
                                ? 'Add New Schedule Day'
                                : 'Editing Schedule Day',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: dp.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                flex: 1,
                                child: TextField(
                                  controller: codeCtrl,
                                  onChanged: (_) => setModalState(() {
                                    error = null;
                                  }),
                                  decoration: const InputDecoration(
                                    labelText: 'Code (e.g. Sat) *',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: labelCtrl,
                                  decoration: const InputDecoration(
                                    labelText: 'Full Label (e.g. Saturday Clinic) *',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                flex: 1,
                                child: TextField(
                                  controller: orderCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(labelText: 'Order'),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextField(
                            controller: defaultTimeCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Default Period Time (HH:MM - HH:MM)',
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                'Map to Classrooms:',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: dp.textPrimary,
                                ),
                              ),
                              TextButton(
                                onPressed: () {
                                  setModalState(() {
                                    if (selectedClasses.length ==
                                        ecs.classrooms.length) {
                                      selectedClasses = [];
                                    } else {
                                      selectedClasses = ecs.classrooms
                                          .map((c) => c.id)
                                          .toList();
                                    }
                                  });
                                },
                                child: Text(
                                  selectedClasses.length == ecs.classrooms.length
                                      ? 'Clear All'
                                      : 'Select All',
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: ecs.classrooms.map((cls) {
                              final active = selectedClasses.contains(cls.id);
                              return FilterChip(
                                label: Text(cls.name, style: const TextStyle(fontSize: 11)),
                                selected: active,
                                onSelected: (checked) {
                                  setModalState(() {
                                    if (checked) {
                                      if (!selectedClasses.contains(cls.id)) {
                                        selectedClasses.add(cls.id);
                                      }
                                    } else {
                                      selectedClasses.remove(cls.id);
                                    }
                                  });
                                },
                              );
                            }).toList(),
                          ),
                          if (UniquenessRegistry.checkScheduleDay(
                                ecs,
                                codeCtrl.text,
                                ignoreDayId: editingDayId,
                              ) !=
                              null) ...[
                            const SizedBox(height: 8),
                            UniqueConflictBanner(
                              conflict: UniquenessRegistry.checkScheduleDay(
                                ecs,
                                codeCtrl.text,
                                ignoreDayId: editingDayId,
                              )!,
                            ),
                          ],
                          if (error != null) ...[
                            const SizedBox(height: 8),
                            Text(
                              error!,
                              style: TextStyle(
                                color: dp.danger,
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              FilledButton.icon(
                                onPressed: UniquenessRegistry.checkScheduleDay(
                                          ecs,
                                          codeCtrl.text,
                                          ignoreDayId: editingDayId,
                                        ) !=
                                        null
                                    ? null
                                    : () async {
                                  final code = codeCtrl.text.trim();
                                  final label = labelCtrl.text.trim();
                                  if (code.isEmpty || label.isEmpty) {
                                    setModalState(() {
                                      error = 'Enter both a day code and full label.';
                                    });
                                    return;
                                  }
                                  final dayEntity = ScheduleDayEntity(
                                    id: editingDayId ??
                                        'day_${DateTime.now().millisecondsSinceEpoch}',
                                    code: code,
                                    label: label,
                                    order: int.tryParse(orderCtrl.text) ??
                                        (ecs.scheduleDays.length + 1),
                                    classroomIds: [...selectedClasses],
                                    defaultTimeRange: defaultTimeCtrl.text.trim().isEmpty
                                        ? '08:00 - 08:45'
                                        : defaultTimeCtrl.text.trim(),
                                  );
                                  final err = await notifier.upsertScheduleDay(dayEntity);
                                  if (err != null) {
                                    setModalState(() => error = err);
                                    return;
                                  }
                                  if (context.mounted) {
                                    showActionSnackBar(
                                      context,
                                      kind: ActionFeedbackKind.success,
                                      message: 'Saved schedule day "${dayEntity.label}".',
                                    );
                                  }
                                  setModalState(() {
                                    editingDayId = null;
                                    codeCtrl.clear();
                                    labelCtrl.clear();
                                    orderCtrl.text =
                                        '${ref.read(schoolEcsProvider).scheduleDays.length + 1}';
                                    error = null;
                                  });
                                },
                                icon: const Icon(Icons.save_outlined, size: 16),
                                label: Text(
                                  editingDayId == null ? 'Add Schedule Day' : 'Save Day',
                                ),
                              ),
                              if (editingDayId != null)
                                OutlinedButton(
                                  onPressed: () {
                                    setModalState(() {
                                      editingDayId = null;
                                      codeCtrl.clear();
                                      labelCtrl.clear();
                                      error = null;
                                    });
                                  },
                                  child: const Text('Cancel Edit'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.of(dialogCtx).pop(),
                child: const Text('Done'),
              ),
            ],
          ),
        );
      },
    ),
  );
}

Future<void> showTimetableCreateClassDialog(
  BuildContext context,
  WidgetRef ref, {
  required ValueChanged<String> onClassroomSelected,
}) async {
  final ecs = ref.read(schoolEcsProvider);
  final notifier = ref.read(schoolEcsProvider.notifier);
  String selectedGrade = 'Grade 7';
  final streamCtrl = TextEditingController();
  final roomCtrl = TextEditingController(text: 'C1-02');
  String? classTeacherId =
      ecs.teachers.isNotEmpty ? ecs.teachers.first.id : null;
  final selectedDayIds = ecs.scheduleDays.map((d) => d.id).toSet();
  String? error;

  await showDialog<void>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final dp = ctx.schola;
        final liveEcs = ref.read(schoolEcsProvider);
        final streamText = streamCtrl.text.trim();
        final previewLabel = formatClassroomStreamName(
          selectedGrade,
          streamText.isEmpty ? 'Stream' : streamText,
        );
        final streamConflict = streamText.isEmpty
            ? null
            : UniquenessRegistry.checkClassroom(
                liveEcs,
                gradeLevel: selectedGrade,
                streamOrName: streamText,
              );
        return AlertDialog(
          title: const Text('New Class Stream & Day Mapping'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    key: ValueKey(('tt_grade', selectedGrade)),
                    initialValue: selectedGrade,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Static Class / Grade Level *',
                    ),
                    items: staticGradeLevels
                        .map(
                          (g) => DropdownMenuItem<String>(
                            value: g.label,
                            child: Text(
                              '${g.label} (${g.band})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (val) {
                      if (val != null) {
                        setModalState(() {
                          selectedGrade = val;
                          error = null;
                        });
                      }
                    },
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: streamCtrl,
                          onChanged: (_) => setModalState(() => error = null),
                          decoration: const InputDecoration(
                            labelText: 'Stream Label * (e.g. Lions, R)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: roomCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Home Room *',
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Class label preview: $previewLabel',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: dp.textMuted,
                    ),
                  ),
                  if (streamConflict != null) ...[
                    const SizedBox(height: 10),
                    UniqueConflictBanner(
                      conflict: streamConflict,
                      restoreLabel: 'Restore Archived Stream',
                      onRestoreArchived: streamConflict.isArchived
                          ? () async {
                              final restoreConflict =
                                  await notifier.restoreClassroom(
                                streamConflict.conflictingEntityId,
                              );
                              if (!dialogCtx.mounted) return;
                              if (restoreConflict != null) {
                                setModalState(
                                  () => error = restoreConflict.message,
                                );
                                return;
                              }
                              onClassroomSelected(
                                streamConflict.conflictingEntityId,
                              );
                              Navigator.of(dialogCtx).pop();
                              if (context.mounted) {
                                showActionSnackBar(
                                  context,
                                  kind: ActionFeedbackKind.success,
                                  message:
                                      'Restored "${streamConflict.ownerLabel}" from archive.',
                                );
                              }
                            }
                          : null,
                    ),
                  ],
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    key: ValueKey(('dd_63', classTeacherId)),
                    initialValue: classTeacherId,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Class Teacher'),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('Unassigned', overflow: TextOverflow.ellipsis),
                      ),
                      ...ecs.teachers.map(
                        (t) => DropdownMenuItem<String?>(
                          value: t.id,
                          child: Text(t.name, overflow: TextOverflow.ellipsis),
                        ),
                      ),
                    ],
                    onChanged: (val) =>
                        setModalState(() => classTeacherId = val),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Active School Days for this Class:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: dp.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: ecs.scheduleDays.map((d) {
                      final active = selectedDayIds.contains(d.id);
                      return FilterChip(
                        label: Text('${d.code} (${d.label})'),
                        selected: active,
                        onSelected: (checked) {
                          setModalState(() {
                            if (checked) {
                              selectedDayIds.add(d.id);
                            } else {
                              selectedDayIds.remove(d.id);
                            }
                          });
                        },
                      );
                    }).toList(),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      error!,
                      style: TextStyle(
                        color: dp.danger,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: streamConflict != null
                  ? null
                  : () async {
                      final stream = streamCtrl.text.trim();
                      final room = roomCtrl.text.trim();
                      if (stream.isEmpty || room.isEmpty) {
                        setModalState(() {
                          error =
                              'Enter a stream label (e.g. Lions, R) and home room.';
                        });
                        return;
                      }
                      final newClass = ClassroomEntity(
                        id: 'cls_${DateTime.now().millisecondsSinceEpoch}',
                        name: formatClassroomStreamName(selectedGrade, stream),
                        gradeLevel: selectedGrade,
                        streamName: stream,
                        roomCode: room,
                        classTeacherId: classTeacherId,
                      );
                      var reassignFromOther = false;
                      if (classTeacherId != null) {
                        final decision = await confirmHomeroomReassignment(
                          context: dialogCtx,
                          ecs: ref.read(schoolEcsProvider),
                          targetClassroomId: newClass.id,
                          nextTeacherId: classTeacherId,
                          targetClassroomName: newClass.name,
                        );
                        if (!decision.confirmed || !dialogCtx.mounted) {
                          return;
                        }
                        reassignFromOther =
                            decision.reassignFromOtherClassrooms;
                      }
                      final err = await notifier.upsertClassroom(
                        newClass,
                        mapDayIds: selectedDayIds.toList(),
                      );
                      if (err != null) {
                        if (dialogCtx.mounted) {
                          setModalState(() => error = err);
                        }
                        return;
                      }
                      if (classTeacherId != null && reassignFromOther) {
                        await notifier.assignClassTeacher(
                          classroomId: newClass.id,
                          teacherId: classTeacherId,
                          reassignFromOtherClassrooms: true,
                        );
                      }
                      if (context.mounted) {
                        onClassroomSelected(newClass.id);
                        showActionSnackBar(
                          context,
                          kind: ActionFeedbackKind.success,
                          message: 'Created stream "${newClass.name}".',
                        );
                      }
                      if (dialogCtx.mounted) {
                        Navigator.of(dialogCtx).pop();
                      }
                    },
              child: const Text('Create Stream'),
            ),
          ],
        );
      },
    ),
  );
}
