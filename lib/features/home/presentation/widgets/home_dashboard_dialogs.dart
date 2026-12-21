import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../../../app/router.dart';
import '../../../../core/ecs/ecs_providers.dart';
import '../../../../core/ecs/school_entity.dart';
import '../../../../core/ecs/teacher_scope.dart';
import '../../../../core/widgets/action_feedback.dart';
import '../../../../core/widgets/deferred_route_view.dart';
import '../../../../core/widgets/lottie_loading_widgets.dart';
import '../../../auth/domain/auth_user.dart';
import '../../../class_register/domain/attendance_record.dart';
import '../../domain/attention_items.dart';
import '../../domain/school_event.dart';
import 'day_events_dialog.dart' deferred as day_events_dialog;
import 'school_event_style.dart';

void showFacultyDirectoryModal(
  BuildContext context,
  WidgetRef ref,
  SchoolEcsState ecsState,
) {
  final p = context.schola;
  final subjById = {for (final s in ecsState.subjects) s.id: s.name};
  showDialog<void>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      title: Row(
        children: [
          Icon(Icons.school_outlined, size: 20, color: p.primary),
          const SizedBox(width: 8),
          Text(
            'Faculty Directory (${ecsState.teachers.length})',
            style: const TextStyle(fontSize: 16),
          ),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: ecsState.teachers.isEmpty
            ? const Text('No teachers registered yet.')
            : ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 380),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: ecsState.teachers.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 12, color: p.divider),
                  itemBuilder: (_, idx) {
                    final t = ecsState.teachers[idx];
                    final homerooms = ecsState.classrooms
                        .where((c) => c.classTeacherId == t.id)
                        .map((c) => c.name)
                        .toList();
                    final areas = t.subjectIds
                        .map((id) => subjById[id] ?? id)
                        .toList();
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          t.name,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          [
                            if (t.email.isNotEmpty) t.email,
                            if (homerooms.isNotEmpty)
                              'Class Teacher: ${homerooms.join(', ')}',
                            if (areas.isNotEmpty)
                              'Areas: ${areas.join(', ')}',
                          ].join(' · '),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogCtx),
          child: const Text('Close'),
        ),
        FilledButton.icon(
          onPressed: () {
            Navigator.pop(dialogCtx);
            ref.read(schoolSetupRequestedTabProvider.notifier).state = 3;
            PortalNavigator.go(context, '/setup');
          },
          icon: const Icon(Icons.manage_accounts_outlined, size: 16),
          label: const Text('Manage Teachers'),
        ),
      ],
    ),
  );
}

void showUpcomingEventsDrawer(
  BuildContext context,
  WidgetRef ref,
  SchoolEcsState ecsState,
  List<SchoolEventEntity> events,
  PortalRole role,
  AuthUser? user,
  List<ClassroomEntity> visibleClassrooms,
  DateTime selectedCalendarDate,
) {
  final p = context.schola;
  final classById = {for (final c in ecsState.classrooms) c.id: c.name};
  final now = DateTime.now();
  final canManage =
      role == PortalRole.admin ||
      (role == PortalRole.teacher && visibleClassrooms.isNotEmpty);

  showDialog<void>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      title: Row(
        children: [
          Icon(Icons.event_note_outlined, size: 20, color: p.primary),
          const SizedBox(width: 8),
          Text(
            'Term Calendar (${events.length} ${events.length == 1 ? 'Event' : 'Events'})',
            style: const TextStyle(fontSize: 16),
          ),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: events.isEmpty
            ? const Text(
                'No calendar events scheduled for this academic year yet.',
              )
            : ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 380),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: events.length,
                  separatorBuilder: (_, __) =>
                      Divider(height: 12, color: p.divider),
                  itemBuilder: (_, idx) {
                    final evt = events[idx];
                    final countdown = relativeEventCountdown(evt.date, now);
                    final scopeLabel = evt.classroomId == null ||
                            evt.classroomId!.trim().isEmpty
                        ? 'School-wide'
                        : (classById[evt.classroomId] ?? evt.classroomId!);
                    return InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () {
                        final parsed = parseCalendarDate(evt.date) ?? now;
                        Navigator.pop(dialogCtx);
                        runDeferredAction(
                          context,
                          moduleKey: 'day_events_dialog',
                          loadLibrary: day_events_dialog.loadLibrary,
                          loadingMessage: 'Opening event editor...',
                          action: (ctx) =>
                              day_events_dialog.showDayEventsCrudDialog(
                                context: ctx,
                                ref: ref,
                                date: parsed,
                                role: role,
                                user: user,
                                initialEditingEvent: canManage ? evt : null,
                              ),
                        );
                      },
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: p.primarySoftBg,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Icon(
                                schoolEventKindIcon(evt.kind),
                                size: 16,
                                color: p.primary,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    evt.title,
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${evt.date} · $countdown · $scopeLabel',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                  if (evt.description.trim().isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      evt.description,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: p.textMuted,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogCtx),
          child: const Text('Close'),
        ),
        if (canManage)
          FilledButton.icon(
            onPressed: () {
              Navigator.pop(dialogCtx);
              runDeferredAction(
                context,
                moduleKey: 'day_events_dialog',
                loadLibrary: day_events_dialog.loadLibrary,
                loadingMessage: 'Opening event editor...',
                action: (ctx) => day_events_dialog.showDayEventsCrudDialog(
                  context: ctx,
                  ref: ref,
                  date: selectedCalendarDate,
                  role: role,
                  user: user,
                  initialTabIndex: 1,
                ),
              );
            },
            icon: const Icon(Icons.add, size: 16),
            label: const Text('Add Event'),
          ),
      ],
    ),
  );
}

Future<void> showQuickLogAbsenceDialog(
  BuildContext context,
  WidgetRef ref,
  SchoolEcsState ecsState,
  TeacherScope scope,
  PortalRole role,
  AuthUser? user,
) async {
  final notifier = ref.read(schoolEcsProvider.notifier);
  final availableClassrooms = role == PortalRole.teacher
      ? scope.visibleClassrooms(ecsState)
      : ecsState.classrooms;
  if (availableClassrooms.isEmpty) {
    showActionSnackBar(
      context,
      kind: ActionFeedbackKind.warning,
      message: 'No classrooms available for logging absences.',
    );
    return;
  }

  var selectedClassId = availableClassrooms.first.id;
  await notifier.ensureLearnersLoaded(classroomId: selectedClassId);
  if (!context.mounted) return;

  var selectedStatus = AttendanceStatus.absent;
  var selectedDate = isoDate(DateTime.now());
  if (!selectedDate.startsWith(ecsState.activeAcademicYear)) {
    selectedDate = '${ecsState.activeAcademicYear}-11-25';
  }
  String? selectedLearnerId;
  final remarkCtrl = TextEditingController();
  var saving = false;
  var fetchingLearners = false;

  await showDialog<void>(
    context: context,
    builder: (dialogCtx) => Consumer(
      builder: (consumerCtx, modalRef, _) {
        final live = modalRef.watch(schoolEcsProvider);
        final classLearners = live.activeLearners
            .where((l) => l.classroomId == selectedClassId)
            .toList();
        if (selectedLearnerId == null ||
            !classLearners.any((l) => l.id == selectedLearnerId)) {
          selectedLearnerId = classLearners.firstOrNull?.id;
        }

        return StatefulBuilder(
          builder: (ctx, setModalState) => AlertDialog(
            title: const Text('Quick Log Absence'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      key: ValueKey(('ql_cls', selectedClassId)),
                      initialValue: selectedClassId,
                      decoration: const InputDecoration(
                        labelText: 'Classroom / Stream',
                      ),
                      items: availableClassrooms
                          .map(
                            (c) => DropdownMenuItem(
                              value: c.id,
                              child: Text(c.name),
                            ),
                          )
                          .toList(),
                      onChanged: saving
                          ? null
                          : (v) async {
                              if (v == null) return;
                              setModalState(() {
                                selectedClassId = v;
                                selectedLearnerId = null;
                                fetchingLearners = true;
                              });
                              try {
                                await notifier.ensureLearnersLoaded(
                                  classroomId: v,
                                );
                              } finally {
                                if (ctx.mounted) {
                                  setModalState(() => fetchingLearners = false);
                                }
                              }
                            },
                    ),
                    const SizedBox(height: 12),
                    ScholaLottieDropdownField(
                      isLoading:
                          fetchingLearners ||
                          live.isScopeLoading('learners:$selectedClassId'),
                      labelText: 'Learner',
                      loadingMessage: 'Loading class learners...',
                      child: DropdownButtonFormField<String>(
                        key: ValueKey(
                          ('ql_lrn', selectedClassId, selectedLearnerId),
                        ),
                        initialValue: selectedLearnerId,
                        decoration: InputDecoration(
                          labelText: 'Learner',
                          hintText: classLearners.isEmpty
                              ? 'No enrolled learners in stream'
                              : null,
                        ),
                        items: classLearners
                            .map(
                              (l) => DropdownMenuItem(
                                value: l.id,
                                child: Text('${l.name} (${l.admissionNo})'),
                              ),
                            )
                            .toList(),
                        onChanged: saving || classLearners.isEmpty
                            ? null
                            : (v) =>
                                setModalState(() => selectedLearnerId = v),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<AttendanceStatus>(
                            key: ValueKey(('ql_st', selectedStatus)),
                            initialValue: selectedStatus,
                            decoration: const InputDecoration(
                              labelText: 'Status',
                            ),
                            items: const [
                              AttendanceStatus.absent,
                              AttendanceStatus.late,
                              AttendanceStatus.excused,
                            ]
                                .map(
                                  (s) => DropdownMenuItem(
                                    value: s,
                                    child: Text(s.label),
                                  ),
                                )
                                .toList(),
                            onChanged: saving
                                ? null
                                : (v) {
                                    if (v != null) {
                                      setModalState(() => selectedStatus = v);
                                    }
                                  },
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextFormField(
                            key: ValueKey(('ql_date', selectedDate)),
                            initialValue: selectedDate,
                            enabled: !saving,
                            decoration: const InputDecoration(
                              labelText: 'Date (YYYY-MM-DD)',
                            ),
                            onChanged: (v) => selectedDate = v.trim(),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: remarkCtrl,
                      enabled: !saving,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Reason / Note (Optional)',
                        hintText: 'e.g. Reported unwell by guardian',
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: saving ? null : () => Navigator.pop(dialogCtx),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: saving || selectedLearnerId == null
                    ? null
                    : () async {
                        final lrn = classLearners
                            .where((l) => l.id == selectedLearnerId)
                            .firstOrNull;
                        if (lrn == null) return;
                        setModalState(() => saving = true);
                        final teacherId = role == PortalRole.teacher
                            ? (scope.resolvedTeacherId ?? '')
                            : (user?.teacherId ??
                                  live.teachers.firstOrNull?.id ??
                                  'tch_default');
                        await notifier.upsertAttendance(
                          AttendanceRecordEntity(
                            id: 'att_${lrn.id}_$selectedDate',
                            learnerId: lrn.id,
                            classroomId: lrn.classroomId,
                            teacherId: teacherId,
                            date: selectedDate,
                            academicYear: live.activeAcademicYear,
                            status: selectedStatus,
                            remark: remarkCtrl.text.trim().isEmpty
                                ? 'Logged via Quick Actions.'
                                : remarkCtrl.text.trim(),
                            customFields: const {'uniform_compliant': true},
                          ),
                        );
                        if (dialogCtx.mounted) {
                          Navigator.pop(dialogCtx);
                        }
                        if (context.mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.success,
                            message:
                                '${lrn.name} marked ${selectedStatus.label} for $selectedDate.',
                          );
                        }
                      },
                child: Text(saving ? 'Saving...' : 'Save Record'),
              ),
            ],
          ),
        );
      },
    ),
  ).whenComplete(remarkCtrl.dispose);
}
