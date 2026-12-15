import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/uniqueness_engine.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/collision_confirm_dialogs.dart';
import '../../../core/widgets/unique_conflict_banner.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../../auth/domain/auth_user.dart';
import '../../lesson_plans/domain/lesson_plan.dart';
import '../domain/timetable_slot.dart';

enum _TimetableViewMode { classView, allClassesMatrix, teacherMatrix }

class TimetablePage extends ConsumerStatefulWidget {
  const TimetablePage({super.key});

  @override
  ConsumerState<TimetablePage> createState() => _TimetablePageState();
}

class _TimetablePageState extends ConsumerState<TimetablePage> {
  String _classroomId = 'cls_5a';
  _TimetableViewMode _viewMode = _TimetableViewMode.classView;
  bool _initializedDefaultMode = false;
  String? _selectedTeacherId;
  String _matrixSubjectFilter = 'ALL';
  bool _matrixShowAllClasses = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadTimetableData();
    });
  }

  Future<void> _loadTimetableData({
    String? classroomId,
    bool forceRefresh = false,
  }) async {
    final notifier = ref.read(schoolEcsProvider.notifier);
    await Future.wait([
      notifier.ensureTimetableLoaded(
        classroomId: classroomId,
        forceRefresh: forceRefresh,
      ),
      notifier.ensureLessonPlansLoaded(
        classroomId: classroomId,
        forceRefresh: forceRefresh,
      ),
      notifier.ensureSchemesLoaded(
        classroomId: classroomId,
        forceRefresh: forceRefresh,
      ),
    ]);
  }

  Future<void> _openSlotDialog(TimetableSlotEntity slot, PortalRole role) async {
    final isAdmin = role == PortalRole.admin;
    final canEditStatus = isAdmin || role == PortalRole.teacher;

    var bindDropdownRev = 0;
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
          final plan = ecs.activeYearLessonPlans
              .where(
                (lp) =>
                    lp.id == liveSlot.lessonPlanId ||
                    lp.timetableSlotId == liveSlot.id,
              )
              .firstOrNull;
          final sub = plan == null
              ? null
              : ecs.activeYearSubstrands
                  .where((s) => s.id == plan.substrandId)
                  .firstOrNull;
          final candidatePlans = ecs.activeYearLessonPlans
              .where(
                (lp) =>
                    lp.timetableSlotId == null ||
                    lp.timetableSlotId!.isEmpty ||
                    lp.timetableSlotId == liveSlot.id,
              )
              .toList();

          return AlertDialog(
            title: Text(
              '${liveSlot.day} Period ${liveSlot.period} · ${subj?.name ?? ''}',
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${classroom?.name ?? liveSlot.classroomId} · ${liveSlot.timeRange} · Room ${liveSlot.room}',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: dp.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Teacher: ${teacher?.name ?? ''}',
                      style: TextStyle(fontSize: 12, color: dp.textSecondary),
                    ),
                    const Divider(height: 22),
                    if (plan == null)
                      Text(
                        'No registered Lesson Plan bound to this period yet.',
                        style: TextStyle(color: dp.textMuted),
                      )
                    else ...[
                      Text(
                        'Substrand: ${sub?.code ?? ''} ${sub?.title ?? ''}',
                        style: TextStyle(fontSize: 12, color: dp.textMuted),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        plan.title,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: dp.textPrimary,
                        ),
                      ),
                      if (plan.reflectionNote.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          plan.reflectionNote,
                          style: TextStyle(fontSize: 12, color: dp.textSecondary),
                        ),
                      ],
                      const SizedBox(height: 10),
                      Text(
                        'Status: ${plan.status.label} (${plan.lessonsDelivered}/${sub?.targetLessons ?? 1})',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: dp.textPrimary,
                        ),
                      ),
                      if (canEditStatus) ...[
                        const SizedBox(height: 10),
                        ScholaSegmentedSwitch<LessonStatus>(
                          compact: true,
                          selected: plan.status,
                          onChanged: (st) async {
                            final delivered = st == LessonStatus.taught
                                ? (plan.lessonsDelivered < 2
                                    ? 2
                                    : plan.lessonsDelivered)
                                : st == LessonStatus.inProgress
                                    ? (plan.lessonsDelivered < 1
                                        ? 1
                                        : plan.lessonsDelivered)
                                    : 0;
                            await modalRef
                                .read(schoolEcsProvider.notifier)
                                .updateLessonPlanStatus(plan.id, st, delivered);
                            if (mounted) {
                              showActionSnackBar(
                                context,
                                kind: ActionFeedbackKind.success,
                                message: 'Marked "${plan.title}" as ${st.label}.',
                              );
                            }
                          },
                          options: LessonStatus.values
                              .map(
                                (st) => ScholaSegmentOption(
                                  value: st,
                                  label: st.label,
                                ),
                              )
                              .toList(),
                        ),
                      ],
                    ],
                    if (isAdmin) ...[
                      const Divider(height: 24),
                      StatefulBuilder(
                        builder: (ddCtx, setDdState) =>
                            DropdownButtonFormField<String>(
                          key: ValueKey(
                            ('dd_56', bindDropdownRev, plan?.id ?? ''),
                          ),
                          initialValue: plan?.id ?? '',
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Bind / Swap Registered Lesson',
                          ),
                          items: [
                            const DropdownMenuItem(
                              value: '',
                              child: Text(
                                'Unbound (Keep Slot Open)',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            ...candidatePlans.map((lp) {
                              final lpSubj = ecs.subjects
                                  .where((s) => s.id == lp.subjectId)
                                  .firstOrNull;
                              return DropdownMenuItem(
                                value: lp.id,
                                child: Text(
                                  '${lp.title} (${lpSubj?.code ?? ''})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              );
                            }),
                          ],
                          onChanged: (nextPlanId) async {
                            if (nextPlanId == null) {
                              return;
                            }
                            final notifier =
                                modalRef.read(schoolEcsProvider.notifier);
                            if (nextPlanId.isEmpty) {
                              if (plan != null) {
                                await notifier.assignLessonToTimetableSlot(
                                  lessonPlanId: plan.id,
                                  timetableSlotId: null,
                                );
                                if (mounted) {
                                  showActionSnackBar(
                                    context,
                                    kind: ActionFeedbackKind.info,
                                    message: 'Unbound "${plan.title}" from slot.',
                                  );
                                }
                              }
                            } else {
                              final pickedPlan = ecs.lessonPlans
                                  .where((lp) => lp.id == nextPlanId)
                                  .firstOrNull;
                              var resolveConflicts = false;
                              if (pickedPlan != null) {
                                final yearSlots = ecs.timetableSlotsForYear(
                                  liveSlot.effectiveAcademicYear,
                                );
                                final conflicts =
                                    TimetableConflictValidator.detectConflicts(
                                  existingSlots: yearSlots,
                                  candidate: liveSlot.copyWith(
                                    subjectId: pickedPlan.subjectId,
                                    teacherId: pickedPlan.teacherId,
                                  ),
                                  ignoreSlotId: liveSlot.id,
                                  classrooms: ecs.classrooms,
                                  teachers: ecs.teachers,
                                  subjects: ecs.subjects,
                                );
                                if (conflicts.isNotEmpty) {
                                  final confirmed =
                                      await showTimetableCollisionConfirmDialog(
                                    context: dialogCtx,
                                    conflicts: conflicts,
                                    actionSummary:
                                        'Bind "${pickedPlan.title}" to ${liveSlot.day} Period ${liveSlot.period}',
                                  );
                                  if (!confirmed) {
                                    if (ddCtx.mounted) {
                                      setDdState(() => bindDropdownRev++);
                                    }
                                    return;
                                  }
                                  resolveConflicts = true;
                                }
                              }
                              final err =
                                  await notifier.assignLessonToTimetableSlot(
                                lessonPlanId: nextPlanId,
                                timetableSlotId: liveSlot.id,
                                syncSlotSubjectAndTeacher: true,
                                resolveConflicts: resolveConflicts,
                              );
                              if (!mounted) {
                                return;
                              }
                              if (err != null) {
                                showActionSnackBar(
                                  context,
                                  kind: ActionFeedbackKind.error,
                                  message: err,
                                );
                              } else {
                                showActionSnackBar(
                                  context,
                                  kind: ActionFeedbackKind.success,
                                  message:
                                      'Bound lesson plan to ${liveSlot.day} P${liveSlot.period}.',
                                );
                              }
                            }
                          },
                        ),
                      ),
                    ],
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
                    if (mounted) {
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
                OutlinedButton(
                  onPressed: () {
                    Navigator.of(dialogCtx).pop();
                    _openSlotEditorDialog(existing: liveSlot);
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

  Future<void> _openSlotEditorDialog({
    TimetableSlotEntity? existing,
    String? presetClassroomId,
    String? presetDay,
    LessonPlanEntity? presetLesson,
  }) async {
    final ecs = ref.read(schoolEcsProvider);
    final notifier = ref.read(schoolEcsProvider.notifier);
    if (ecs.subjects.isEmpty || ecs.teachers.isEmpty || ecs.classrooms.isEmpty) {
      return;
    }

    var classroomId = existing?.classroomId ??
        presetLesson?.classroomId ??
        presetClassroomId ??
        _classroomId;
    if (!ecs.classrooms.any((c) => c.id == classroomId)) {
      classroomId = ecs.classrooms.first.id;
    }

    final mappedDays = notifier.scheduleDaysForClassroom(classroomId);
    final allDays = mappedDays.isNotEmpty ? mappedDays : ecs.scheduleDays;
    var day = existing?.day ??
        presetDay ??
        (allDays.isNotEmpty ? allDays.first.code : 'Mon');

    var selectedLessonId = existing?.lessonPlanId ??
        ecs.activeYearLessonPlans
            .where((lp) => lp.timetableSlotId == existing?.id)
            .firstOrNull
            ?.id ??
        presetLesson?.id ??
        '';

    var subjectId = existing?.subjectId ??
        presetLesson?.subjectId ??
        ecs.subjects.first.id;
    var teacherId = existing?.teacherId ??
        presetLesson?.teacherId ??
        ecs.teachers.first.id;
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
            lessonPlanId:
                selectedLessonId.isEmpty ? null : selectedLessonId,
            academicYear: targetYear,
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
                    DropdownButtonFormField<String>(
                      key: ValueKey(('dd_58', selectedLessonId)),
                      initialValue: selectedLessonId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Assign Registered Lesson (optional)',
                      ),
                      items: [
                        const DropdownMenuItem(
                          value: '',
                          child: Text(
                            'None (Custom Subject / Teacher Only)',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        ...ecs.activeYearLessonPlans.map((lp) {
                          final subj = ecs.subjects
                              .where((s) => s.id == lp.subjectId)
                              .firstOrNull;
                          final tag =
                              (lp.timetableSlotId?.trim().isNotEmpty ?? false)
                                  ? 'Assigned'
                                  : 'Unassigned';
                          return DropdownMenuItem(
                            value: lp.id,
                            child: Text(
                              '[$tag] ${lp.title} · ${subj?.code ?? ''}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                        }),
                      ],
                      onChanged: (v) {
                        if (v == null) {
                          return;
                        }
                        setModalState(() {
                          selectedLessonId = v;
                          if (v.isNotEmpty) {
                            final picked = ecs.activeYearLessonPlans
                                .where((lp) => lp.id == v)
                                .firstOrNull;
                            if (picked != null) {
                              subjectId = picked.subjectId;
                              teacherId = picked.teacherId;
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
                          });
                        }
                      },
                    ),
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
                          if (mounted) {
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
                          lessonPlanId:
                              selectedLessonId.isEmpty ? null : selectedLessonId,
                          academicYear:
                              existing?.effectiveAcademicYear ?? currentEcs.activeAcademicYear,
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
                          syncLessonBinding: true,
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
                        if (mounted) {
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

  Future<void> _openManageDaysDialog() async {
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
                                      if (mounted) {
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
                                      if (mounted) {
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
                                    if (mounted) {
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

  Future<void> _openCreateClassDialog() async {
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
                                setState(
                                  () => _classroomId =
                                      streamConflict.conflictingEntityId,
                                );
                                Navigator.of(dialogCtx).pop();
                                if (mounted) {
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
                        if (mounted) {
                          setState(() => _classroomId = newClass.id);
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

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final user = ref.watch(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final isAdmin = role == PortalRole.admin;
    if (!_initializedDefaultMode && user != null) {
      _initializedDefaultMode = true;
      if (role == PortalRole.teacher) {
        _viewMode = _TimetableViewMode.teacherMatrix;
      }
    }
    final ecs = ref.watch(schoolEcsProvider);
    final notifier = ref.read(schoolEcsProvider.notifier);

    if (!ecs.classrooms.any((c) => c.id == _classroomId) &&
        ecs.classrooms.isNotEmpty) {
      _classroomId = ecs.classrooms.first.id;
    }

    final mappedDays = notifier.scheduleDaysForClassroom(_classroomId);
    final slots = ecs.activeYearTimetableSlots
        .where((s) => s.classroomId == _classroomId)
        .toList();
    final unassignedLessons = ecs.activeYearLessonPlans
        .where((lp) => lp.timetableSlotId == null || lp.timetableSlotId!.isEmpty)
        .toList();

    final viewOptions = role == PortalRole.teacher
        ? const [
            ScholaSegmentOption(
              value: _TimetableViewMode.teacherMatrix,
              label: 'My Teaching Matrix',
              icon: Icons.table_chart_outlined,
            ),
            ScholaSegmentOption(
              value: _TimetableViewMode.classView,
              label: 'Single Class Schedule',
              icon: Icons.calendar_view_week_outlined,
            ),
            ScholaSegmentOption(
              value: _TimetableViewMode.allClassesMatrix,
              label: 'School-Wide Day Matrix',
              icon: Icons.grid_view_outlined,
            ),
          ]
        : const [
            ScholaSegmentOption(
              value: _TimetableViewMode.classView,
              label: 'Single Class Schedule',
              icon: Icons.calendar_view_week_outlined,
            ),
            ScholaSegmentOption(
              value: _TimetableViewMode.allClassesMatrix,
              label: 'School-Wide Day Matrix',
              icon: Icons.grid_view_outlined,
            ),
            ScholaSegmentOption(
              value: _TimetableViewMode.teacherMatrix,
              label: 'Teacher Coverage Matrix',
              icon: Icons.table_chart_outlined,
            ),
          ];

    return ScholaPageContainer(
      children: [
        if (ecs.hasAnyLoadingScope) ...[
          const LinearProgressIndicator(minHeight: 3),
          const SizedBox(height: 10),
        ],
        ScholaSectionHeader(
          title: 'Weekly Timetable & Day Mapping',
          subtitle: role == PortalRole.teacher
              ? 'View your marked teaching days across assigned classes and streams, scheduled times, and covered learning areas.'
              : 'Configure active school days per class stream, assign periods, and bind registered lesson plans.',
          actions: [
            if (isAdmin) ...[
              OutlinedButton.icon(
                onPressed: _openManageDaysDialog,
                icon: const Icon(Icons.date_range_outlined, size: 16),
                label: const Text('Day Mapping'),
              ),
              OutlinedButton.icon(
                onPressed: _openCreateClassDialog,
                icon: const Icon(Icons.meeting_room_outlined, size: 16),
                label: const Text('New Class Stream'),
              ),
              FilledButton.icon(
                onPressed: () => _openSlotEditorDialog(),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Period Slot'),
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        ScholaCard(
          padding: const EdgeInsets.all(14),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ScholaSegmentedSwitch<_TimetableViewMode>(
                    selected: _viewMode,
                    onChanged: (v) {
                      setState(() => _viewMode = v);
                      if (v == _TimetableViewMode.allClassesMatrix ||
                          v == _TimetableViewMode.teacherMatrix) {
                        _loadTimetableData();
                      }
                    },
                    options: viewOptions,
                  ),
                  if (_viewMode == _TimetableViewMode.classView)
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 230),
                      child: DropdownButtonFormField<String>(
                        key: ValueKey(('dd_64', _classroomId)),
                        initialValue: _classroomId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Active Classroom',
                        ),
                        items: ecs.classrooms
                            .map(
                              (c) => DropdownMenuItem(
                                value: c.id,
                                child: Text(
                                  c.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setState(() {
                              _classroomId = v;
                            });
                            _loadTimetableData(classroomId: v);
                          }
                        },
                      ),
                    ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ScholaBadge(
                    label: '${mappedDays.length} Active Days',
                    foreground: p.primary,
                    background: p.primarySoftBg,
                    borderColor: p.primarySoftBorder,
                  ),
                  ScholaBadge(
                    label: '${slots.length} Periods',
                    foreground: p.success,
                    background: p.successSoftBg,
                    borderColor: p.successBorder,
                  ),
                  ScholaBadge(
                    label: '${unassignedLessons.length} Unassigned Plans',
                    foreground: unassignedLessons.isEmpty ? p.textSecondary : p.warning,
                    background: unassignedLessons.isEmpty ? p.surfaceMuted : p.warningSoftBg,
                    borderColor: unassignedLessons.isEmpty ? p.border : p.warningBorder,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (_viewMode == _TimetableViewMode.teacherMatrix)
          _buildTeacherCoverageTable(p, ecs, user, role)
        else if (_viewMode == _TimetableViewMode.allClassesMatrix)
          _buildAllClassesMatrix(p, ecs, isAdmin)
        else ...[
          if (mappedDays.isEmpty)
            ScholaEmptyState(
              icon: Icons.date_range_outlined,
              title: 'No schedule days mapped',
              message:
                  'This classroom has no active school days yet. Map days to begin placing timetable slots.',
              action: isAdmin
                  ? FilledButton.icon(
                      onPressed: _openManageDaysDialog,
                      icon: const Icon(Icons.date_range_outlined, size: 16),
                      label: const Text('Configure Day Mapping'),
                    )
                  : null,
            )
          else
            ...mappedDays.map((day) {
              final daySlots = slots
                  .where((s) => s.day.toLowerCase() == day.code.toLowerCase())
                  .toList()
                ..sort((a, b) => a.period.compareTo(b.period));

              return ScholaCard(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 10,
                      runSpacing: 8,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ScholaBadge(
                              label: day.code.toUpperCase(),
                              foreground: p.primary,
                              background: p.primarySoftBg,
                              borderColor: p.primarySoftBorder,
                            ),
                            const SizedBox(width: 10),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  day.label,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                                Text(
                                  'Default ${day.defaultTimeRange} · ${daySlots.length} ${daySlots.length == 1 ? 'period' : 'periods'}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: p.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        if (isAdmin)
                          OutlinedButton.icon(
                            onPressed: () => _openSlotEditorDialog(
                              presetClassroomId: _classroomId,
                              presetDay: day.code,
                            ),
                            icon: const Icon(Icons.add, size: 15),
                            label: Text('Add ${day.code} Period'),
                          ),
                      ],
                    ),
                    const Divider(height: 18),
                    if (daySlots.isEmpty)
                      Text(
                        'No periods scheduled on ${day.label} yet.',
                        style: TextStyle(fontSize: 12, color: p.textMuted),
                      )
                    else
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: daySlots.map((slot) {
                          final subj = ecs.subjects
                              .where((s) => s.id == slot.subjectId)
                              .firstOrNull;
                          final tch = ecs.teachers
                              .where((t) => t.id == slot.teacherId)
                              .firstOrNull;
                          final plan = ecs.activeYearLessonPlans
                              .where(
                                (lp) =>
                                    lp.id == slot.lessonPlanId ||
                                    lp.timetableSlotId == slot.id,
                              )
                              .firstOrNull;
                          return InkWell(
                            onTap: () => _openSlotDialog(slot, role),
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              width: 255,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: p.surfaceSubtle,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: plan != null
                                      ? p.primarySoftBorder
                                      : p.border,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'P${slot.period} · ${slot.timeRange}',
                                        style: TextStyle(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: p.textMuted,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                      ScholaBadge(
                                        label: plan != null ? 'Linked' : 'Open',
                                        foreground: plan != null
                                            ? p.primary
                                            : p.textSecondary,
                                        background: plan != null
                                            ? p.primarySoftBg
                                            : p.surfaceMuted,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    subj?.name ?? '',
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${tch?.name ?? ''} · Room ${slot.room}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                  if (plan != null) ...[
                                    const Divider(height: 14),
                                    Text(
                                      '${plan.title} (${plan.status.label})',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: p.primary,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                  ],
                ),
              );
            }),
          const SizedBox(height: 8),
          ScholaCollapsibleSection(
            key: ValueKey(('tt_unassigned', unassignedLessons.length)),
            icon: Icons.schedule_outlined,
            title: 'Unassigned Lesson Plans',
            subtitle:
                'Plans created in Lesson Plans waiting to be mapped to a timetable period.',
            badgeText: '${unassignedLessons.length}',
            initiallyExpanded: unassignedLessons.isNotEmpty,
            child: unassignedLessons.isEmpty
                ? const ScholaEmptyState(
                    icon: Icons.event_available_outlined,
                    title: 'All lessons scheduled',
                    message:
                        'Every registered lesson plan is currently linked to a timetable period.',
                  )
                : Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: unassignedLessons.map((plan) {
                      final cls = ecs.classrooms
                          .where((c) => c.id == plan.classroomId)
                          .firstOrNull;
                      final subj = ecs.subjects
                          .where((s) => s.id == plan.subjectId)
                          .firstOrNull;
                      final tch = ecs.teachers
                          .where((t) => t.id == plan.teacherId)
                          .firstOrNull;
                      return ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 250, maxWidth: 320),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: p.warningSoftBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: p.warningBorder),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${cls?.name ?? plan.classroomId} · ${subj?.code ?? ''}',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: p.warning,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                plan.title,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                              Text(
                                'Teacher: ${tch?.name ?? ''}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textSecondary,
                                ),
                              ),
                              if (isAdmin) ...[
                                const SizedBox(height: 8),
                                OutlinedButton.icon(
                                  onPressed: () =>
                                      _openSlotEditorDialog(presetLesson: plan),
                                  icon: const Icon(Icons.schedule, size: 15),
                                  label: const Text('Assign to Period'),
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    }).toList(),
                  ),
          ),
        ],
      ],
    );
  }

  Widget _buildAllClassesMatrix(
    ScholaPalette p,
    SchoolEcsState ecs,
    bool isAdmin,
  ) {
    final notifier = ref.read(schoolEcsProvider.notifier);
    final days = [...ecs.scheduleDays]
      ..sort((a, b) => a.order.compareTo(b.order));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: days.map((day) {
        final activeClassCount = ecs.classrooms
            .where((c) => day.classroomIds.contains(c.id))
            .length;
        return ScholaCard(
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 10,
                runSpacing: 6,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ScholaBadge(
                        label: day.code.toUpperCase(),
                        foreground: p.primary,
                        background: p.primarySoftBg,
                        borderColor: p.primarySoftBorder,
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            day.label,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            'Default period window: ${day.defaultTimeRange}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  ScholaBadge(
                    label: '$activeClassCount / ${ecs.classrooms.length} Classes Active',
                    foreground: p.textSecondary,
                    background: p.surfaceMuted,
                    borderColor: p.border,
                  ),
                ],
              ),
              const Divider(height: 18),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: ecs.classrooms.map((cls) {
                  final classIsOn = day.classroomIds.contains(cls.id);
                  final dayClassSlots = ecs.activeYearTimetableSlots
                      .where(
                        (s) =>
                            s.classroomId == cls.id &&
                            s.day.toLowerCase() == day.code.toLowerCase(),
                      )
                      .toList()
                    ..sort((a, b) => a.period.compareTo(b.period));

                  return ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 265, maxWidth: 340),
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: classIsOn ? p.surfaceSubtle : p.surfaceMuted,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: classIsOn ? p.successBorder : p.border,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  cls.name,
                                  style: TextStyle(
                                    fontWeight: FontWeight.w700,
                                    fontSize: 13.5,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                              ScholaBadge(
                                label: classIsOn ? 'Active' : 'Off Day',
                                foreground: classIsOn ? p.success : p.textSecondary,
                                background:
                                    classIsOn ? p.successSoftBg : p.surface,
                                borderColor:
                                    classIsOn ? p.successBorder : p.border,
                              ),
                              if (isAdmin) ...[
                                const SizedBox(width: 4),
                                IconButton(
                                  tooltip: classIsOn
                                      ? 'Mark ${cls.name} Off on ${day.code}'
                                      : 'Turn ${cls.name} On for ${day.code}',
                                  visualDensity: VisualDensity.compact,
                                  constraints: const BoxConstraints(),
                                  padding: const EdgeInsets.all(4),
                                  icon: Icon(
                                    classIsOn
                                        ? Icons.toggle_on
                                        : Icons.toggle_off_outlined,
                                    size: 22,
                                    color: classIsOn ? p.success : p.textMuted,
                                  ),
                                  onPressed: () async {
                                    await notifier.toggleDayClassroomMapping(
                                      day.id,
                                      cls.id,
                                    );
                                    if (mounted) {
                                      showActionSnackBar(
                                        context,
                                        kind: classIsOn
                                            ? ActionFeedbackKind.info
                                            : ActionFeedbackKind.success,
                                        message: classIsOn
                                            ? 'Marked ${cls.name} off on ${day.label}.'
                                            : 'Enabled ${cls.name} on ${day.label}.',
                                      );
                                    }
                                  },
                                ),
                              ],
                            ],
                          ),
                          const SizedBox(height: 8),
                          if (!classIsOn)
                            Text(
                              isAdmin
                                  ? 'Off day — toggle switch above to map this class.'
                                  : 'Not scheduled on this day.',
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textMuted,
                              ),
                            )
                          else if (dayClassSlots.isEmpty) ...[
                            Text(
                              'Mapped active — no periods placed yet.',
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textMuted,
                              ),
                            ),
                            if (isAdmin) ...[
                              const SizedBox(height: 6),
                              TextButton.icon(
                                onPressed: () => _openSlotEditorDialog(
                                  presetClassroomId: cls.id,
                                  presetDay: day.code,
                                ),
                                icon: const Icon(Icons.add, size: 15),
                                label: const Text('Add Period'),
                              ),
                            ],
                          ] else ...[
                            ...dayClassSlots.map((sl) {
                              final subj = ecs.subjects
                                  .where((s) => s.id == sl.subjectId)
                                  .firstOrNull;
                              final tch = ecs.teachers
                                  .where((t) => t.id == sl.teacherId)
                                  .firstOrNull;
                              return InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () => _openSlotDialog(
                                  sl,
                                  isAdmin ? PortalRole.admin : PortalRole.teacher,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 3),
                                  child: Text(
                                    'P${sl.period} (${sl.timeRange}) · ${subj?.code ?? ''} · ${tch?.name ?? ''} · ${sl.room}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ),
                              );
                            }),
                            if (isAdmin)
                              TextButton.icon(
                                onPressed: () => _openSlotEditorDialog(
                                  presetClassroomId: cls.id,
                                  presetDay: day.code,
                                ),
                                icon: const Icon(Icons.add, size: 15),
                                label: const Text('Add Period'),
                              ),
                          ],
                        ],
                      ),
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  TeacherEntity? _resolveMatrixTeacher(
    SchoolEcsState ecs,
    AuthUser? user,
    PortalRole role,
  ) {
    if (ecs.teachers.isEmpty) return null;
    if (role == PortalRole.admin && _selectedTeacherId != null) {
      final picked =
          ecs.teachers.where((t) => t.id == _selectedTeacherId).firstOrNull;
      if (picked != null) return picked;
    }
    if (user?.teacherId != null && user!.teacherId!.trim().isNotEmpty) {
      final byId = ecs.teachers.where((t) => t.id == user.teacherId).firstOrNull;
      if (byId != null) return byId;
    }
    final userEmail = (user?.email ?? '').trim().toLowerCase();
    if (userEmail.isNotEmpty) {
      final byEmail = ecs.teachers
          .where((t) => t.email.trim().toLowerCase() == userEmail)
          .firstOrNull;
      if (byEmail != null) return byEmail;
    }
    final userName = (user?.displayName ?? '').trim().toLowerCase();
    if (userName.isNotEmpty) {
      final byName = ecs.teachers
          .where((t) => t.name.trim().toLowerCase() == userName)
          .firstOrNull;
      if (byName != null) return byName;
    }
    return ecs.teachers.first;
  }

  Widget _buildTeacherCoverageTable(
    ScholaPalette p,
    SchoolEcsState ecs,
    AuthUser? user,
    PortalRole role,
  ) {
    final isAdmin = role == PortalRole.admin;
    final teacher = _resolveMatrixTeacher(ecs, user, role);
    final teacherIds = <String>{
      if (teacher != null) teacher.id,
      if (role == PortalRole.teacher &&
          user?.teacherId != null &&
          user!.teacherId!.trim().isNotEmpty)
        user.teacherId!.trim(),
    };

    final days = [...ecs.scheduleDays]
      ..sort((a, b) => a.order.compareTo(b.order));
    final allClassrooms = sortClassroomsByGrade(ecs.classrooms);
    final subjectById = {for (final s in ecs.subjects) s.id: s};

    final allTeacherSlots = ecs.activeYearTimetableSlots
        .where((s) => teacherIds.contains(s.teacherId))
        .toList();

    final coveredSubjectIds = <String>{
      if (teacher != null) ...teacher.subjectIds,
      for (final s in allTeacherSlots) s.subjectId,
    };
    final teacherSubjects = ecs.subjects
        .where((s) => coveredSubjectIds.contains(s.id))
        .toList()
      ..sort((a, b) => a.code.compareTo(b.code));

    final effectiveSubjectFilter = (_matrixSubjectFilter != 'ALL' &&
            teacherSubjects.any((s) => s.id == _matrixSubjectFilter))
        ? _matrixSubjectFilter
        : 'ALL';

    final filteredSlots = effectiveSubjectFilter == 'ALL'
        ? allTeacherSlots
        : allTeacherSlots
            .where((s) => s.subjectId == effectiveSubjectFilter)
            .toList();

    final assignedClassroomIds = <String>{
      for (final s in allTeacherSlots) s.classroomId,
      for (final c in allClassrooms)
        if (c.classTeacherId != null && teacherIds.contains(c.classTeacherId))
          c.id,
      for (final lp in ecs.activeYearLessonPlans)
        if (teacherIds.contains(lp.effectiveTeacherId)) lp.classroomId,
    };

    final visibleClassrooms = (_matrixShowAllClasses ||
            assignedClassroomIds.isEmpty)
        ? allClassrooms
        : allClassrooms
            .where((c) => assignedClassroomIds.contains(c.id))
            .toList();

    final homeroomNames = allClassrooms
        .where(
          (c) =>
              c.classTeacherId != null && teacherIds.contains(c.classTeacherId),
        )
        .map((c) => c.name)
        .toList();

    final markedDayCodes = <String>{
      for (final s in filteredSlots) s.day.toLowerCase(),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScholaCard(
          padding: const EdgeInsets.all(18),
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
                        '${teacher?.name ?? user?.displayName ?? 'Teacher'} — Days, Classes & Learning Areas',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        homeroomNames.isEmpty
                            ? 'Green cells highlight your mapped days, time slots, and learning areas across classes and streams.'
                            : 'Homeroom Class Teacher: ${homeroomNames.join(', ')} · Green cells mark your scheduled teaching periods and learning areas.',
                        style: TextStyle(fontSize: 12, color: p.textSecondary),
                      ),
                    ],
                  ),
                  if (isAdmin && ecs.teachers.isNotEmpty)
                    SizedBox(
                      width: 240,
                      child: DropdownButtonFormField<String>(
                        key: ValueKey(('tt_matrix_tch', teacher?.id ?? '')),
                        initialValue: teacher?.id,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Inspect Teacher',
                        ),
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
                        onChanged: (nextId) {
                          if (nextId != null) {
                            setState(() {
                              _selectedTeacherId = nextId;
                              _matrixSubjectFilter = 'ALL';
                            });
                          }
                        },
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ScholaBadge(
                    icon: Icons.event_available_outlined,
                    label:
                        '${markedDayCodes.length} Marked ${markedDayCodes.length == 1 ? 'Day' : 'Days'}',
                    foreground: p.success,
                    background: p.successSoftBg,
                    borderColor: p.successBorder,
                  ),
                  ScholaBadge(
                    icon: Icons.class_outlined,
                    label:
                        '${assignedClassroomIds.length} ${assignedClassroomIds.length == 1 ? 'Class / Stream' : 'Classes / Streams'}',
                    foreground: p.primary,
                    background: p.primarySoftBg,
                    borderColor: p.primarySoftBorder,
                  ),
                  ScholaBadge(
                    icon: Icons.menu_book_outlined,
                    label:
                        '${teacherSubjects.length} Learning ${teacherSubjects.length == 1 ? 'Area' : 'Areas'}',
                    foreground: p.success,
                    background: p.successSoftBg,
                    borderColor: p.successBorder,
                  ),
                  ScholaBadge(
                    icon: Icons.schedule_outlined,
                    label: '${filteredSlots.length} Weekly Periods',
                    foreground: p.textPrimary,
                    background: p.surfaceMuted,
                    borderColor: p.border,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Divider(height: 1, color: p.divider),
              const SizedBox(height: 12),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 10,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Learning Area:',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                          color: p.textSecondary,
                        ),
                      ),
                      ChoiceChip(
                        label: Text('All (${allTeacherSlots.length})'),
                        selected: effectiveSubjectFilter == 'ALL',
                        onSelected: (_) =>
                            setState(() => _matrixSubjectFilter = 'ALL'),
                      ),
                      for (final subj in teacherSubjects)
                        ChoiceChip(
                          label: Text('${subj.code} · ${subj.name}'),
                          selected: effectiveSubjectFilter == subj.id,
                          selectedColor: p.successSoftBg,
                          onSelected: (_) =>
                              setState(() => _matrixSubjectFilter = subj.id),
                        ),
                    ],
                  ),
                  if (assignedClassroomIds.isNotEmpty &&
                      assignedClassroomIds.length < allClassrooms.length)
                    ScholaSegmentedSwitch<bool>(
                      compact: true,
                      selected: _matrixShowAllClasses,
                      onChanged: (showAll) =>
                          setState(() => _matrixShowAllClasses = showAll),
                      options: [
                        ScholaSegmentOption(
                          value: false,
                          label:
                              'My Classes (${assignedClassroomIds.length})',
                        ),
                        ScholaSegmentOption(
                          value: true,
                          label: 'All Streams (${allClassrooms.length})',
                        ),
                      ],
                    ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 9,
                ),
                decoration: BoxDecoration(
                  color: p.surfaceSubtle,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: p.border),
                ),
                child: Wrap(
                  spacing: 14,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _matrixLegendItem(
                      color: p.success,
                      bg: p.successSoftBg,
                      border: p.successBorder,
                      label: 'Marked Teaching Slot (Learning Area & Time)',
                      textColor: p.textPrimary,
                    ),
                    _matrixLegendItem(
                      color: p.warning,
                      bg: p.warningSoftBg,
                      border: p.warningBorder,
                      label: 'Homeroom / Active Day (No Period Yet)',
                      textColor: p.textPrimary,
                    ),
                    _matrixLegendItem(
                      color: p.textMuted,
                      bg: p.surfaceMuted,
                      border: p.border,
                      label: 'Class Off Day / Unscheduled',
                      textColor: p.textSecondary,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (days.isEmpty || visibleClassrooms.isEmpty)
          const ScholaEmptyState(
            icon: Icons.table_chart_outlined,
            title: 'No classes or schedule days available',
            message:
                'Once classrooms and schedule days are mapped, your classes, teaching days, and learning areas will appear in this table.',
          )
        else
          ScholaCard(
            padding: EdgeInsets.zero,
            child: LayoutBuilder(
              builder: (ctx, box) {
                final minTableWidth = 220.0 + (days.length * 195.0);
                final tableWidth =
                    box.maxWidth > minTableWidth ? box.maxWidth : minTableWidth;
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: tableWidth,
                    child: Table(
                      defaultVerticalAlignment:
                          TableCellVerticalAlignment.middle,
                      columnWidths: {
                        0: const FixedColumnWidth(220),
                        for (var i = 0; i < days.length; i++)
                          i + 1: const FlexColumnWidth(1),
                      },
                      border: TableBorder(
                        horizontalInside: BorderSide(color: p.border),
                        verticalInside: BorderSide(color: p.border),
                      ),
                      children: [
                        // Header row: Class/Stream + Days
                        TableRow(
                          decoration: BoxDecoration(color: p.surfaceSubtle),
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 12,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'CLASS / STREAM',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: 0.7,
                                      color: p.textMuted,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${visibleClassrooms.length} ${visibleClassrooms.length == 1 ? 'stream' : 'streams'}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w600,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            for (final day in days)
                              _buildMatrixDayHeader(
                                p: p,
                                day: day,
                                dayPeriodCount: filteredSlots
                                    .where(
                                      (s) =>
                                          s.day.toLowerCase() ==
                                          day.code.toLowerCase(),
                                    )
                                    .length,
                              ),
                          ],
                        ),

                        // Classroom / Stream rows
                        for (final cls in visibleClassrooms)
                          TableRow(
                            children: [
                              _buildMatrixClassHeaderCell(
                                p: p,
                                cls: cls,
                                isHomeroom: teacherIds.contains(cls.classTeacherId),
                                classSlotCount: filteredSlots
                                    .where((s) => s.classroomId == cls.id)
                                    .length,
                              ),
                              for (final day in days)
                                _buildMatrixGridCell(
                                  p: p,
                                  ecs: ecs,
                                  role: role,
                                  cls: cls,
                                  day: day,
                                  isHomeroom:
                                      teacherIds.contains(cls.classTeacherId),
                                  daySlots: filteredSlots
                                      .where(
                                        (s) =>
                                            s.classroomId == cls.id &&
                                            s.day.toLowerCase() ==
                                                day.code.toLowerCase(),
                                      )
                                      .toList()
                                    ..sort((a, b) => a.period.compareTo(b.period)),
                                  subjectById: subjectById,
                                  hasUnscheduledPlan: ecs.activeYearLessonPlans.any(
                                    (lp) =>
                                        lp.classroomId == cls.id &&
                                        teacherIds.contains(
                                          lp.effectiveTeacherId,
                                        ) &&
                                        (lp.timetableSlotId == null ||
                                            lp.timetableSlotId!.isEmpty),
                                  ),
                                ),
                            ],
                          ),

                        // Summary footer row: Periods per day
                        TableRow(
                          decoration: BoxDecoration(color: p.surfaceSubtle),
                          children: [
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 11,
                              ),
                              child: Text(
                                'DAILY TOTAL',
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 0.7,
                                  color: p.textMuted,
                                ),
                              ),
                            ),
                            for (final day in days)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 9,
                                ),
                                child: Builder(
                                  builder: (_) {
                                    final daySlots = filteredSlots
                                        .where(
                                          (s) =>
                                              s.day.toLowerCase() ==
                                              day.code.toLowerCase(),
                                        )
                                        .toList();
                                    final subjCodes = daySlots
                                        .map(
                                          (s) =>
                                              subjectById[s.subjectId]?.code ??
                                              s.subjectId,
                                        )
                                        .toSet()
                                        .join(', ');
                                    return daySlots.isEmpty
                                        ? Text(
                                            '0 periods',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: p.textMuted,
                                            ),
                                          )
                                        : Wrap(
                                            spacing: 6,
                                            runSpacing: 4,
                                            crossAxisAlignment:
                                                WrapCrossAlignment.center,
                                            children: [
                                              ScholaBadge(
                                                label:
                                                    '${daySlots.length} ${daySlots.length == 1 ? 'period' : 'periods'}',
                                                foreground: p.success,
                                                background: p.successSoftBg,
                                                borderColor: p.successBorder,
                                              ),
                                              Text(
                                                subjCodes,
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w700,
                                                  color: p.success,
                                                ),
                                              ),
                                            ],
                                          );
                                  },
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _matrixLegendItem({
    required Color color,
    required Color bg,
    required Color border,
    required String label,
    required Color textColor,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 14,
          height: 14,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(4),
            border: Border.all(color: border, width: 1.4),
          ),
          child: Center(
            child: Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
        const SizedBox(width: 7),
        Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            color: textColor,
          ),
        ),
      ],
    );
  }

  Widget _buildMatrixDayHeader({
    required ScholaPalette p,
    required ScheduleDayEntity day,
    required int dayPeriodCount,
  }) {
    final hasPeriods = dayPeriodCount > 0;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      color: hasPeriods ? p.successSoftBg.withValues(alpha: 0.45) : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                day.code.toUpperCase(),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: hasPeriods ? p.success : p.textPrimary,
                ),
              ),
              if (hasPeriods)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: p.success,
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    '$dayPeriodCount',
                    style: const TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            day.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11,
              color: p.textMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMatrixClassHeaderCell({
    required ScholaPalette p,
    required ClassroomEntity cls,
    required bool isHomeroom,
    required int classSlotCount,
  }) {
    final stream = extractStreamName(cls);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            cls.name,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            '${cls.gradeLevel}${stream.isNotEmpty ? ' · Stream $stream' : ''} · Room ${cls.roomCode}',
            style: TextStyle(
              fontSize: 11,
              color: p.textMuted,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 5,
            runSpacing: 4,
            children: [
              if (classSlotCount > 0)
                ScholaBadge(
                  label: '$classSlotCount ${classSlotCount == 1 ? 'period' : 'periods'}',
                  foreground: p.success,
                  background: p.successSoftBg,
                  borderColor: p.successBorder,
                ),
              if (isHomeroom)
                ScholaBadge(
                  label: 'Homeroom',
                  foreground: p.primary,
                  background: p.primarySoftBg,
                  borderColor: p.primarySoftBorder,
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildMatrixGridCell({
    required ScholaPalette p,
    required SchoolEcsState ecs,
    required PortalRole role,
    required ClassroomEntity cls,
    required ScheduleDayEntity day,
    required bool isHomeroom,
    required List<TimetableSlotEntity> daySlots,
    required Map<String, SubjectEntity> subjectById,
    required bool hasUnscheduledPlan,
  }) {
    final classIsOn = day.classroomIds.contains(cls.id);

    if (daySlots.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.all(8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < daySlots.length; i++) ...[
              if (i > 0) const SizedBox(height: 6),
              _buildGreenSlotTile(
                p: p,
                ecs: ecs,
                role: role,
                slot: daySlots[i],
                subject: subjectById[daySlots[i].subjectId],
              ),
            ],
          ],
        ),
      );
    }

    if (!classIsOn) {
      return Container(
        margin: const EdgeInsets.all(8),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        decoration: BoxDecoration(
          color: p.surfaceMuted,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: p.border),
        ),
        child: Text(
          'Off Day',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: p.textMuted,
          ),
        ),
      );
    }

    if (isHomeroom || hasUnscheduledPlan) {
      return Container(
        margin: const EdgeInsets.all(8),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: p.warningSoftBg,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: p.warningBorder),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isHomeroom ? 'Homeroom Active' : 'Plan Unassigned',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: p.warning,
              ),
            ),
            Text(
              isHomeroom
                  ? 'Class day mapped · no period'
                  : 'Lesson awaiting slot',
              style: TextStyle(
                fontSize: 10.5,
                color: p.textSecondary,
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
      child: Text(
        '—',
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: 13,
          color: p.textMuted,
        ),
      ),
    );
  }

  Widget _buildGreenSlotTile({
    required ScholaPalette p,
    required SchoolEcsState ecs,
    required PortalRole role,
    required TimetableSlotEntity slot,
    required SubjectEntity? subject,
  }) {
    final plan = ecs.activeYearLessonPlans
        .where(
          (lp) => lp.id == slot.lessonPlanId || lp.timetableSlotId == slot.id,
        )
        .firstOrNull;
    final isTaught = plan?.status == LessonStatus.taught;
    final subjCode = subject?.code ?? slot.subjectId;
    final subjName = subject?.name ?? 'Learning Area';

    return Material(
      color: p.successSoftBg,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: () => _openSlotDialog(slot, role),
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.successBorder, width: 1.2),
          ),
          clipBehavior: Clip.antiAlias,
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  width: 4,
                  color: p.success,
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 8,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: p.success,
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(
                                  subjCode,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 10,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.4,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              'P${slot.period}',
                              style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: p.success,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        Text(
                          subjName,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${slot.timeRange} · Rm ${slot.room}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            color: p.textSecondary,
                            fontFeatures: const [
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                        if (plan != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            '${isTaught ? 'Taught' : plan.status.label}: ${plan.title}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: isTaught ? p.success : p.primary,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
