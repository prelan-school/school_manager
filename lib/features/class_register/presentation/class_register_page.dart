import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../app/router.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/teacher_scope.dart';
import '../../../core/platform/web_io.dart';
import '../../../core/utils/csv.dart';
import '../../../core/utils/print_report.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/lottie_loading_widgets.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../../learners/domain/learner.dart';
import '../domain/attendance_record.dart';
import 'widgets/absence_streaks_dialog.dart';

class ClassRegisterPage extends ConsumerStatefulWidget {
  const ClassRegisterPage({super.key});

  @override
  ConsumerState<ClassRegisterPage> createState() => _ClassRegisterPageState();
}

class _ClassRegisterPageState extends ConsumerState<ClassRegisterPage>
    with BusyActionMixin {
  String _monthDay = '11-25';
  String _classroomId = 'cls_5a';
  AttendanceStatus? _statusFilter;
  bool _initialLoading = true;
  bool _pageDataLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadClassRegisterData();
    });
  }

  Future<void> _loadClassRegisterData({
    String? classroomId,
    bool forceRefresh = false,
  }) async {
    if (!_initialLoading && mounted) {
      setState(() => _pageDataLoading = true);
    }
    try {
      final notifier = ref.read(schoolEcsProvider.notifier);
      await Future.wait([
        notifier.ensureLearnersLoaded(
          classroomId: classroomId,
          forceRefresh: forceRefresh,
        ),
        notifier.ensureAttendanceLoaded(
          classroomId: classroomId,
          forceRefresh: forceRefresh,
        ),
      ]);
    } finally {
      if (mounted) {
        setState(() {
          _initialLoading = false;
          _pageDataLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final user = ref.watch(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final ecs = ref.watch(schoolEcsProvider);
    final scope = TeacherScope.resolve(ecs, role: role, user: user);
    final visibleClassrooms = scope.visibleClassrooms(ecs);
    final activeDate = '${ecs.activeAcademicYear}-$_monthDay';
    final yearAttendance = ecs.activeYearAttendanceRecords;
    final teacherId = role == PortalRole.teacher
        ? (scope.resolvedTeacherId ?? '')
        : (user?.teacherId ?? ecs.teachers.firstOrNull?.id ?? 'tch_default');
    final effectiveClassroomId =
        visibleClassrooms.any((c) => c.id == _classroomId)
            ? _classroomId
            : (visibleClassrooms.firstOrNull?.id ?? '');
    final canEdit = role == PortalRole.admin ||
        (role == PortalRole.teacher &&
            scope.hasTeacherProfile &&
            effectiveClassroomId.isNotEmpty);

    final showUniform = ecs.dynamicFields.any(
      (f) =>
          f.targetEntityType == EntityType.attendanceRecord &&
          f.key == 'uniform_compliant' &&
          f.isVisibleTo(role),
    );

    final learners = role == PortalRole.parent
        ? [
            for (final id in user?.linkedLearnerIds ?? const <String>[])
              if (ecs.findAnyLearnerById(id) != null)
                ecs.findAnyLearnerById(id)!,
          ]
        : scope
            .visibleLearners(ecs.activeLearners)
            .where((l) => l.classroomId == effectiveClassroomId)
            .toList();

    var presentCount = 0;
    var lateCount = 0;
    var absentCount = 0;
    var excusedCount = 0;
    for (final l in learners) {
      final rec = yearAttendance
          .where((r) => r.learnerId == l.id && r.date == activeDate)
          .firstOrNull;
      final st = rec?.status ?? AttendanceStatus.present;
      switch (st) {
        case AttendanceStatus.present:
          presentCount++;
        case AttendanceStatus.late:
          lateCount++;
        case AttendanceStatus.absent:
          absentCount++;
        case AttendanceStatus.excused:
          excusedCount++;
      }
    }

    final activeClassroom = visibleClassrooms
        .where((c) => c.id == effectiveClassroomId)
        .firstOrNull;
    final today = DateTime.now();
    final todayMonthDay =
        '${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';

    final filteredLearners = _statusFilter == null
        ? learners
        : learners.where((l) {
            final rec = yearAttendance
                .where((r) => r.learnerId == l.id && r.date == activeDate)
                .firstOrNull;
            return (rec?.status ?? AttendanceStatus.present) == _statusFilter;
          }).toList();

    final showPageOverlay =
        _initialLoading || _pageDataLoading || ecs.hasAnyLoadingScope;

    return ScholaPageContainer(
      children: [
        ScholaLoadingOverlay(
          isLoading: showPageOverlay,
          message: 'Loading class register...',
          subtitle: 'Syncing learners and daily roll call records...',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScholaSectionHeader(
          title: 'Class Register',
          subtitle: role == PortalRole.parent
              ? 'Child attendance history for ${ecs.activeAcademicYear} (staff uniform checks hidden).'
              : 'Roll call for $activeDate (${ecs.activeAcademicYear}). Tap a learner name to open their longitudinal profile.',
          actions: [
            if (role != PortalRole.parent) ...[
              OutlinedButton.icon(
                onPressed: isBusy
                    ? null
                    : () => showAbsenceStreaksDialog(
                          context,
                          ref,
                          role: role,
                          user: user,
                          initialClassroomId: effectiveClassroomId.isEmpty
                              ? null
                              : effectiveClassroomId,
                        ),
                icon: Icon(
                  Icons.event_busy_outlined,
                  size: 15,
                  color: p.warning,
                ),
                label: const Text('Absence Streaks (3+)'),
              ),
              OutlinedButton.icon(
                onPressed: isBusy
                    ? null
                    : () async {
                        final yearInt =
                            int.tryParse(ecs.activeAcademicYear) ??
                            DateTime.now().year;
                        final initial = DateTime.tryParse(activeDate) ??
                            DateTime(yearInt, 11, 25);
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: initial,
                          firstDate: DateTime(yearInt, 1, 1),
                          lastDate: DateTime(yearInt, 12, 31),
                        );
                        if (picked != null && mounted) {
                          final mm = picked.month.toString().padLeft(2, '0');
                          final dd = picked.day.toString().padLeft(2, '0');
                          setState(() => _monthDay = '$mm-$dd');
                          _loadClassRegisterData(
                            classroomId: effectiveClassroomId.isEmpty
                                ? null
                                : effectiveClassroomId,
                          );
                        }
                      },
                icon: const Icon(Icons.calendar_today_outlined, size: 15),
                label: Text(activeDate),
              ),
              if (_monthDay != todayMonthDay)
                OutlinedButton(
                  onPressed: isBusy
                      ? null
                      : () {
                          setState(() => _monthDay = todayMonthDay);
                          _loadClassRegisterData(
                            classroomId: effectiveClassroomId.isEmpty
                                ? null
                                : effectiveClassroomId,
                          );
                        },
                  child: const Text('Today'),
                ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 210),
                child: ScholaLottieDropdownField(
                  isLoading:
                      ecs.hasAnyLoadingScope && visibleClassrooms.isEmpty,
                  loadingMessage: 'Loading classrooms...',
                  child: DropdownButtonFormField<String>(
                    key: ValueKey((
                      'dd_22',
                      effectiveClassroomId.isEmpty
                          ? null
                          : effectiveClassroomId,
                      visibleClassrooms.length,
                    )),
                    initialValue: effectiveClassroomId.isEmpty
                        ? null
                        : effectiveClassroomId,
                    isExpanded: true,
                    decoration: InputDecoration(
                      hintText: visibleClassrooms.isEmpty
                          ? 'No homeroom assigned'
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
                    onChanged: (isBusy || visibleClassrooms.isEmpty)
                        ? null
                        : (v) {
                            if (v != null) {
                              setState(() {
                                _classroomId = v;
                              });
                              _loadClassRegisterData(classroomId: v);
                            }
                          },
                  ),
                ),
              ),
              if (canEdit) ...[
                OutlinedButton.icon(
                  onPressed: (isBusy || learners.isEmpty)
                      ? null
                      : () => runLockedAction(() async {
                            final res = await ref
                                .read(schoolEcsProvider.notifier)
                                .copyClassroomAttendanceFromDate(
                                  classroomId: effectiveClassroomId,
                                  teacherId: teacherId,
                                  toDate: activeDate,
                                  academicYear: ecs.activeAcademicYear,
                                );
                            if (!context.mounted) {
                              return;
                            }
                            if (res.error != null) {
                              showActionSnackBar(
                                context,
                                kind: ActionFeedbackKind.warning,
                                message: res.error!,
                              );
                            } else {
                              showActionSnackBar(
                                context,
                                kind: ActionFeedbackKind.success,
                                message:
                                    'Copied ${res.count} attendance marks from ${res.sourceDate}.',
                              );
                            }
                          }),
                  icon: const Icon(Icons.history, size: 16),
                  label: Text(isBusy ? 'Working...' : 'Same as Yesterday'),
                ),
                FilledButton.icon(
                  onPressed: (isBusy || learners.isEmpty)
                      ? null
                      : () => runLockedAction(() async {
                            final count = await ref
                                .read(schoolEcsProvider.notifier)
                                .markClassroomAllPresent(
                                  classroomId: effectiveClassroomId,
                                  teacherId: teacherId,
                                  date: activeDate,
                                  academicYear: ecs.activeAcademicYear,
                                );
                            if (!context.mounted) {
                              return;
                            }
                            showActionSnackBar(
                              context,
                              kind: ActionFeedbackKind.success,
                              message:
                                  'Marked $count learners Present for $activeDate.',
                            );
                          }),
                  icon: const Icon(Icons.done_all, size: 16),
                  label: Text(isBusy ? 'Saving...' : 'Mark All Present'),
                ),
              ],
              OutlinedButton.icon(
                onPressed: learners.isEmpty
                    ? null
                    : () {
                        final csv = toCsv<LearnerEntity>(learners, [
                          CsvColumn('Admission No', (l) => l.admissionNo),
                          CsvColumn('Learner Name', (l) => l.name),
                          CsvColumn(
                            'Classroom',
                            (_) => activeClassroom?.name ?? effectiveClassroomId,
                          ),
                          CsvColumn('Date', (_) => activeDate),
                          CsvColumn('Status', (l) {
                            final rec = yearAttendance
                                .where(
                                  (r) =>
                                      r.learnerId == l.id &&
                                      r.date == activeDate,
                                )
                                .firstOrNull;
                            return (rec?.status ?? AttendanceStatus.present)
                                .label;
                          }),
                          if (showUniform)
                            CsvColumn('Uniform Compliant', (l) {
                              final rec = yearAttendance
                                  .where(
                                    (r) =>
                                        r.learnerId == l.id &&
                                        r.date == activeDate,
                                  )
                                  .firstOrNull;
                              final ok =
                                  (rec?.customFields['uniform_compliant']
                                      as bool?) ??
                                  true;
                              return ok ? 'Yes' : 'No';
                            }),
                          CsvColumn('Remark', (l) {
                            final rec = yearAttendance
                                .where(
                                  (r) =>
                                      r.learnerId == l.id &&
                                      r.date == activeDate,
                                )
                                .firstOrNull;
                            return rec?.remark ?? '';
                          }),
                        ]);
                        final filename =
                            'class-register-$effectiveClassroomId-$activeDate.csv';
                        downloadTextFile(filename, csv);
                        showActionSnackBar(
                          context,
                          kind: ActionFeedbackKind.success,
                          message:
                              'Exported ${learners.length} row(s) to $filename.',
                        );
                      },
                icon: const Icon(Icons.download_outlined, size: 15),
                label: const Text('Export CSV'),
              ),
              OutlinedButton.icon(
                onPressed: learners.isEmpty
                    ? null
                    : () {
                        final html = buildClassRegisterReportHtml(
                          ecs,
                          activeClassroom,
                          activeDate,
                          learners,
                          yearAttendance,
                          showUniform: showUniform,
                        );
                        printHtml(html);
                      },
                icon: const Icon(Icons.print_outlined, size: 15),
                label: const Text('Print / PDF'),
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        ScholaCard(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Text(
                    'Roll Call Summary · $activeDate (${learners.length} ${learners.length == 1 ? 'learner' : 'learners'})',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      ScholaBadge(
                        label: 'Present: $presentCount',
                        foreground: p.success,
                        background: p.successSoftBg,
                        borderColor: p.successBorder,
                      ),
                      ScholaBadge(
                        label: 'Late: $lateCount',
                        foreground: p.warning,
                        background: p.warningSoftBg,
                        borderColor: p.warningBorder,
                      ),
                      ScholaBadge(
                        label: 'Absent: $absentCount',
                        foreground: p.danger,
                        background: p.dangerSoftBg,
                        borderColor: p.dangerBorder,
                      ),
                      if (excusedCount > 0)
                        ScholaBadge(
                          label: 'Excused: $excusedCount',
                          foreground: p.primary,
                          background: p.primarySoftBg,
                          borderColor: p.primarySoftBorder,
                        ),
                    ],
                  ),
                ],
              ),
              if (learners.isNotEmpty) ...[
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ChoiceChip(
                      label: Text('All (${learners.length})'),
                      selected: _statusFilter == null,
                      onSelected: (_) => setState(() => _statusFilter = null),
                    ),
                    ChoiceChip(
                      label: Text('Present ($presentCount)'),
                      selected: _statusFilter == AttendanceStatus.present,
                      onSelected: (_) => setState(
                        () => _statusFilter = AttendanceStatus.present,
                      ),
                    ),
                    ChoiceChip(
                      label: Text('Late ($lateCount)'),
                      selected: _statusFilter == AttendanceStatus.late,
                      onSelected: (_) => setState(
                        () => _statusFilter = AttendanceStatus.late,
                      ),
                    ),
                    ChoiceChip(
                      label: Text('Absent ($absentCount)'),
                      selected: _statusFilter == AttendanceStatus.absent,
                      onSelected: (_) => setState(
                        () => _statusFilter = AttendanceStatus.absent,
                      ),
                    ),
                    if (excusedCount > 0)
                      ChoiceChip(
                        label: Text('Excused ($excusedCount)'),
                        selected: _statusFilter == AttendanceStatus.excused,
                        onSelected: (_) => setState(
                          () => _statusFilter = AttendanceStatus.excused,
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (learners.isEmpty)
          ScholaEmptyState(
            icon: Icons.fact_check_outlined,
            title: (role == PortalRole.teacher && visibleClassrooms.isEmpty)
                ? 'No homeroom class assigned'
                : 'No learners in this register',
            message: role == PortalRole.parent
                ? 'No children are linked to this guardian account yet.'
                : (role == PortalRole.teacher && visibleClassrooms.isEmpty)
                    ? 'Your teacher profile is not assigned as class teacher for any stream yet.'
                    : 'Select another classroom or enroll learners in School Setup.',
            action: role == PortalRole.admin
                ? OutlinedButton.icon(
                    onPressed: () => PortalNavigator.go(context, '/setup'),
                    icon: const Icon(Icons.settings_outlined, size: 15),
                    label: const Text('Open School Setup'),
                  )
                : null,
          )
        else if (filteredLearners.isEmpty)
          ScholaEmptyState(
            icon: Icons.filter_list_off_outlined,
            title: 'No ${_statusFilter?.label.toLowerCase() ?? ''} learners on $activeDate',
            message: 'Switch back to All to inspect or update every learner in this stream.',
            action: OutlinedButton(
              onPressed: () => setState(() => _statusFilter = null),
              child: const Text('Show All Learners'),
            ),
          )
        else
          ...filteredLearners.map((learner) {
            final rec = yearAttendance
                .where((r) => r.learnerId == learner.id && r.date == activeDate)
                .firstOrNull;
            final status = rec?.status ?? AttendanceStatus.present;
            final uniformOk =
                (rec?.customFields['uniform_compliant'] as bool?) ?? true;
            final location = learner.locationId == null
                ? null
                : ecs.locations
                    .where((loc) => loc.id == learner.locationId)
                    .firstOrNull;

            final statusBadgeColors = switch (status) {
              AttendanceStatus.present => (p.success, p.successSoftBg, p.successBorder),
              AttendanceStatus.late => (p.warning, p.warningSoftBg, p.warningBorder),
              AttendanceStatus.absent => (p.danger, p.dangerSoftBg, p.dangerBorder),
              AttendanceStatus.excused => (p.primary, p.primarySoftBg, p.primarySoftBorder),
            };

            return ScholaCard(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              child: Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 10,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 200),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${learner.admissionNo}${location != null ? ' · ${location.name}' : ''}',
                          style: TextStyle(fontSize: 11, color: p.textMuted),
                        ),
                        const SizedBox(height: 2),
                        InkWell(
                          onTap: () => PortalNavigator.go(
                            context,
                            '/learners/${learner.id}',
                          ),
                          child: Text(
                            learner.name,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: p.primary,
                            ),
                          ),
                        ),
                        if (showUniform) ...[
                          const SizedBox(height: 2),
                          Text(
                            'Uniform (Staff Only): ${uniformOk ? 'Compliant' : 'Needs Follow-up'}',
                            style: TextStyle(
                              fontSize: 12,
                              color: uniformOk ? p.textSecondary : p.warning,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (canEdit)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ScholaSegmentedSwitch<AttendanceStatus>(
                        compact: true,
                        selected: status,
                        onChanged: isBusy
                            ? (_) {}
                            : (st) => runLockedAction(() async {
                                  await ref
                                      .read(schoolEcsProvider.notifier)
                                      .upsertAttendance(
                                        AttendanceRecordEntity(
                                          id: rec?.id ??
                                              'att_${learner.id}_$activeDate',
                                          learnerId: learner.id,
                                          classroomId: learner.classroomId,
                                          teacherId: teacherId,
                                          date: activeDate,
                                          academicYear: ecs.activeAcademicYear,
                                          status: st,
                                          remark: rec?.remark ??
                                              'Updated via Class Register.',
                                          customFields: rec?.customFields ??
                                              const {'uniform_compliant': true},
                                        ),
                                      );
                                  if (!context.mounted) {
                                    return;
                                  }
                                  showActionSnackBar(
                                    context,
                                    kind: ActionFeedbackKind.success,
                                    message:
                                        '${learner.name} marked ${st.label} for $activeDate.',
                                  );
                                }),
                        options: AttendanceStatus.values
                            .map(
                              (st) => ScholaSegmentOption(
                                value: st,
                                label: st.label,
                              ),
                            )
                            .toList(),
                      ),
                    )
                  else
                    ScholaBadge(
                      label: status.label,
                      foreground: statusBadgeColors.$1,
                      background: statusBadgeColors.$2,
                      borderColor: statusBadgeColors.$3,
                    ),
                ],
              ),
            );
          }),
            ],
          ),
        ),
      ],
    );
  }
}
