import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schola_ecs/features/timetable/domain/timetable_slot.dart';
import '../../../app/app_theme.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/teacher_scope.dart';
import '../../../core/platform/web_io.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/lottie_loading_widgets.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../domain/timetable_print_formatter.dart';
import 'widgets/timetable_dialogs.dart';
import 'widgets/timetable_matrix_views.dart';

enum _TimetableViewMode { classView, allClassesMatrix, teacherMatrix }

class TimetablePage extends ConsumerStatefulWidget {
  const TimetablePage({super.key});

  @override
  ConsumerState<TimetablePage> createState() => _TimetablePageState();
}

class _TimetablePageState extends ConsumerState<TimetablePage> {
  String _classroomId = '';
  _TimetableViewMode _viewMode = _TimetableViewMode.classView;
  bool _initializedDefaultMode = false;
  String? _selectedTeacherId;
  String _matrixSubjectFilter = 'ALL';
  bool _matrixShowAllClasses = false;
  bool _initialLoading = true;
  bool _pageDataLoading = false;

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
    bool isTabFetch = false,
  }) async {
    if (!isTabFetch && !_initialLoading && mounted) {
      setState(() => _pageDataLoading = true);
    }
    try {
      final notifier = ref.read(schoolEcsProvider.notifier);
      await Future.wait([
        notifier.ensureCatalogLoaded(forceRefresh: forceRefresh),
        notifier.ensureTimetableLoaded(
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
    final isAdmin = role == PortalRole.admin;
    final isTeacher = role == PortalRole.teacher;
    if (!_initializedDefaultMode && user != null) {
      _initializedDefaultMode = true;
      if (isTeacher) {
        _viewMode = _TimetableViewMode.teacherMatrix;
      }
    }
    final ecs = ref.watch(schoolEcsProvider);
    final notifier = ref.read(schoolEcsProvider.notifier);
    final scope = TeacherScope.resolve(ecs, role: role, user: user);

    if (!ecs.classrooms.any((c) => c.id == _classroomId)) {
      _classroomId = ecs.classrooms.isNotEmpty ? ecs.classrooms.first.id : '';
    }
    final hasActiveClassroom = ecs.classrooms.any((c) => c.id == _classroomId);

    final mappedDays = hasActiveClassroom
        ? notifier.scheduleDaysForClassroom(_classroomId)
        : const <ScheduleDayEntity>[];
    final slots = hasActiveClassroom
        ? ecs.activeYearTimetableSlots
            .where((s) => s.classroomId == _classroomId)
            .toList()
        : const <TimetableSlotEntity>[];
    final effectiveViewMode = isTeacher
        ? _TimetableViewMode.teacherMatrix
        : _viewMode;

    const viewOptions = [
      ScholaSegmentOption(
        value: _TimetableViewMode.classView,
        label: 'Single Class Schedule',
        icon: Icons.calendar_view_week_outlined,
      ),
      ScholaSegmentOption(
        value: _TimetableViewMode.allClassesMatrix,
        label: 'School Day View',
        icon: Icons.grid_view_outlined,
      ),
      ScholaSegmentOption(
        value: _TimetableViewMode.teacherMatrix,
        label: 'Teacher Schedule',
        icon: Icons.table_chart_outlined,
      ),
    ];

    final showPageOverlay = _initialLoading || _pageDataLoading;

    return ScholaPageContainer(
      children: [
        ScholaLoadingOverlay(
          isLoading: showPageOverlay,
          message: 'Loading school timetable...',
          subtitle: 'Syncing active schedule days, rooms, and period slots...',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScholaSectionHeader(
                title: isTeacher
                    ? 'My Teaching Timetable'
                    : 'Weekly Timetable & Day Mapping',
                subtitle: isTeacher
                    ? 'Your assigned classes and streams, mapped days, time slots, and covered learning areas.'
                    : 'Map active school days, place lessons and shared break or assembly blocks, and print class or teacher schedules.',
                actions: [
                  OutlinedButton.icon(
                    onPressed: () => _loadTimetableData(
                      classroomId:
                          (isTeacher || !hasActiveClassroom) ? null : _classroomId,
                      forceRefresh: true,
                    ),
                    icon: const Icon(Icons.refresh, size: 16),
                    label: const Text('Refresh'),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Print or Save as PDF',
                    onSelected: (choice) async {
                      final liveEcs = ref.read(schoolEcsProvider);
                      if (choice == 'class') {
                        final cls = liveEcs.classrooms
                            .where((c) => c.id == _classroomId)
                            .firstOrNull;
                        if (cls == null) {
                          if (context.mounted) {
                            showActionSnackBar(
                              context,
                              kind: ActionFeedbackKind.info,
                              message:
                                  'Create or select a class stream first before printing a class timetable.',
                            );
                          }
                          return;
                        }
                        await notifier.ensureTimetableLoaded(
                          classroomId: cls.id,
                        );
                        final after = ref.read(schoolEcsProvider);
                        printHtml(
                          buildClassTimetableHtml(
                            ecs: after,
                            classroom: cls,
                            days: notifier.scheduleDaysForClassroom(cls.id),
                            slots: after.activeYearTimetableSlots
                                .where((s) => s.classroomId == cls.id)
                                .toList(),
                          ),
                        );
                      } else if (choice == 'teacher') {
                        final targetTch = isTeacher
                            ? scope.teacher
                            : (liveEcs.teachers
                                      .where((t) => t.id == _selectedTeacherId)
                                      .firstOrNull ??
                                  liveEcs.teachers.firstOrNull);
                        if (targetTch == null) {
                          if (context.mounted) {
                            showActionSnackBar(
                              context,
                              kind: ActionFeedbackKind.info,
                              message:
                                  'No teacher profile available to print yet.',
                            );
                          }
                          return;
                        }
                        await notifier.ensureTimetableLoaded();
                        final after = ref.read(schoolEcsProvider);
                        printHtml(
                          buildTeacherTimetableHtml(
                            ecs: after,
                            teacher: targetTch,
                            days: after.scheduleDays,
                            slots: after.activeYearTimetableSlots,
                          ),
                        );
                      } else if (choice == 'master') {
                        await notifier.ensureTimetableLoaded();
                        final after = ref.read(schoolEcsProvider);
                        printHtml(
                          buildMasterSchoolGridHtml(
                            ecs: after,
                            days: after.scheduleDays,
                            slots: after.activeYearTimetableSlots,
                          ),
                        );
                      }
                    },
                    itemBuilder: (_) => [
                      if (!isTeacher && ecs.classrooms.isNotEmpty)
                        const PopupMenuItem(
                          value: 'class',
                          child: Text('Print Class Timetable'),
                        ),
                      const PopupMenuItem(
                        value: 'teacher',
                        child: Text('Print Teacher Timetable'),
                      ),
                      if (isAdmin)
                        const PopupMenuItem(
                          value: 'master',
                          child: Text('Print Master School Grid'),
                        ),
                    ],
                    child: AbsorbPointer(
                      child: OutlinedButton.icon(
                        onPressed: () {},
                        icon: const Icon(Icons.print_outlined, size: 16),
                        label: const Text('Print / PDF'),
                      ),
                    ),
                  ),
                  if (isAdmin) ...[
                    OutlinedButton.icon(
                      onPressed: () =>
                          showTimetableManageDaysDialog(context, ref),
                      icon: const Icon(Icons.date_range_outlined, size: 16),
                      label: const Text('Day Mapping'),
                    ),
                    if (ecs.classrooms.isEmpty)
                      OutlinedButton.icon(
                        onPressed: () => showTimetableCreateClassDialog(
                          context,
                          ref,
                          onClassroomSelected: (id) =>
                              setState(() => _classroomId = id),
                        ),
                        icon: const Icon(Icons.meeting_room_outlined, size: 16),
                        label: const Text('New Class Stream'),
                      ),
                    Tooltip(
                      message: ecs.classrooms.isEmpty
                          ? 'Create a class stream first before adding periods'
                          : (effectiveViewMode == _TimetableViewMode.classView &&
                                mappedDays.isEmpty)
                          ? 'Map active school days for this class first'
                          : 'Add a lesson, assembly, break, or activity slot',
                      child: FilledButton.icon(
                        onPressed:
                            (ecs.classrooms.isEmpty ||
                                (effectiveViewMode ==
                                        _TimetableViewMode.classView &&
                                    mappedDays.isEmpty))
                            ? null
                            : () => showTimetableSlotEditorDialog(
                                context,
                                ref,
                                defaultClassroomId: _classroomId,
                                onClassroomSelected: (id) =>
                                    setState(() => _classroomId = id),
                              ),
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Add Period Slot'),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 16),
              if (!isTeacher) ...[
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
                            selected: effectiveViewMode,
                            onChanged: (v) {
                              setState(() => _viewMode = v);
                              if (v == _TimetableViewMode.allClassesMatrix ||
                                  v == _TimetableViewMode.teacherMatrix) {
                                _loadTimetableData(isTabFetch: true);
                              }
                            },
                            options: viewOptions,
                          ),
                          if (effectiveViewMode == _TimetableViewMode.classView)
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 230),
                              child: ScholaLottieDropdownField(
                                isLoading:
                                    ecs.hasAnyLoadingScope &&
                                    ecs.classrooms.isEmpty,
                                labelText: 'Active Classroom',
                                loadingMessage: 'Loading classrooms...',
                                child: DropdownButtonFormField<String>(
                                  key: ValueKey(('dd_64', _classroomId)),
                                  initialValue:
                                      hasActiveClassroom ? _classroomId : null,
                                  isExpanded: true,
                                  decoration: InputDecoration(
                                    labelText: 'Active Classroom',
                                    hintText: ecs.classrooms.isEmpty
                                        ? 'No classrooms yet'
                                        : null,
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
                            ),
                          if (effectiveViewMode ==
                                  _TimetableViewMode.classView &&
                              isAdmin &&
                              ecs.classrooms.length > 1)
                            OutlinedButton.icon(
                              onPressed: () => showCopyTimetableDialog(
                                context,
                                ref,
                                targetClassroomId: _classroomId,
                              ),
                              icon: const Icon(
                                Icons.copy_all_outlined,
                                size: 16,
                              ),
                              label: const Text('Copy From...'),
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
                          if (effectiveViewMode == _TimetableViewMode.classView)
                            ScholaBadge(
                              label:
                                  '${slots.length} ${slots.length == 1 ? 'Period' : 'Periods'}',
                              foreground: p.success,
                              background: p.successSoftBg,
                              borderColor: p.successBorder,
                            )
                          else if (effectiveViewMode ==
                              _TimetableViewMode.allClassesMatrix)
                            ScholaBadge(
                              label:
                                  '${ecs.activeYearTimetableSlots.length} Total ${ecs.activeYearTimetableSlots.length == 1 ? 'Slot' : 'Slots'}',
                              foreground: p.success,
                              background: p.successSoftBg,
                              borderColor: p.successBorder,
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
              ],
              ScholaTabLoadingGate(
                tabKey: 'tt_${effectiveViewMode.name}',
                loadingMessage: _timetableModeLoadingMessage(effectiveViewMode),
                isDataLoading: !showPageOverlay && ecs.hasAnyLoadingScope,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (effectiveViewMode == _TimetableViewMode.teacherMatrix)
                      TimetableTeacherCoverageTable(
                        p: p,
                        ecs: ecs,
                        user: user,
                        role: role,
                        scope: scope,
                        selectedTeacherId: _selectedTeacherId,
                        onTeacherSelected: (nextId) => setState(() {
                          _selectedTeacherId = nextId;
                          _matrixSubjectFilter = 'ALL';
                        }),
                        matrixSubjectFilter: _matrixSubjectFilter,
                        onMatrixSubjectFilterChanged: (s) =>
                            setState(() => _matrixSubjectFilter = s),
                        matrixShowAllClasses: _matrixShowAllClasses,
                        onMatrixShowAllClassesChanged: (v) =>
                            setState(() => _matrixShowAllClasses = v),
                        defaultClassroomId: _classroomId,
                        onClassroomSelected: (id) =>
                            setState(() => _classroomId = id),
                      )
                    else if (effectiveViewMode ==
                        _TimetableViewMode.allClassesMatrix)
                      TimetableAllClassesMatrix(
                        p: p,
                        ecs: ecs,
                        isAdmin: isAdmin,
                        defaultClassroomId: _classroomId,
                        onClassroomSelected: (id) =>
                            setState(() => _classroomId = id),
                      )
                    else ...[
                      if (ecs.classrooms.isEmpty)
                        ScholaEmptyState(
                          icon: Icons.meeting_room_outlined,
                          title: 'No class streams yet',
                          message:
                              'Create at least one class stream before adding periods or mapping active school days.',
                          action: isAdmin
                              ? Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  alignment: WrapAlignment.center,
                                  children: [
                                    FilledButton.icon(
                                      onPressed: () =>
                                          showTimetableCreateClassDialog(
                                            context,
                                            ref,
                                            onClassroomSelected: (id) =>
                                                setState(
                                                  () => _classroomId = id,
                                                ),
                                          ),
                                      icon: const Icon(
                                        Icons.meeting_room_outlined,
                                        size: 16,
                                      ),
                                      label: const Text('New Class Stream'),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: () =>
                                          showTimetableManageDaysDialog(
                                            context,
                                            ref,
                                          ),
                                      icon: const Icon(
                                        Icons.date_range_outlined,
                                        size: 16,
                                      ),
                                      label: const Text('Day Mapping'),
                                    ),
                                  ],
                                )
                              : null,
                        )
                      else if (mappedDays.isEmpty)
                        ScholaEmptyState(
                          icon: Icons.date_range_outlined,
                          title: 'No schedule days mapped',
                          message:
                              'This class has no active school days yet. Apply standard Monday–Friday days right away or choose custom days.',
                          action: isAdmin
                              ? Wrap(
                                  spacing: 10,
                                  runSpacing: 8,
                                  alignment: WrapAlignment.center,
                                  children: [
                                    FilledButton.icon(
                                      onPressed: () async {
                                        final res = await notifier
                                            .applyStandardMonFriPreset(
                                              onlyClassroomId: _classroomId,
                                            );
                                        if (context.mounted) {
                                          showActionSnackBar(
                                            context,
                                            kind: ActionFeedbackKind.success,
                                            message:
                                                'Activated Monday–Friday for this class (${res.createdDays} day(s) created).',
                                          );
                                        }
                                      },
                                      icon: const Icon(
                                        Icons.flash_on_outlined,
                                        size: 16,
                                      ),
                                      label: const Text('Use Standard Mon–Fri'),
                                    ),
                                    OutlinedButton.icon(
                                      onPressed: () =>
                                          showTimetableManageDaysDialog(
                                            context,
                                            ref,
                                          ),
                                      icon: const Icon(
                                        Icons.date_range_outlined,
                                        size: 16,
                                      ),
                                      label: const Text('Choose Days'),
                                    ),
                                  ],
                                )
                              : null,
                        )
                      else
                        ...mappedDays.map((day) {
                          final daySlots =
                              slots
                                  .where(
                                    (s) =>
                                        s.day.toLowerCase() ==
                                        day.code.toLowerCase(),
                                  )
                                  .toList()
                                ..sort(
                                  TimetableSlotEntity.compareByTimeThenPeriod,
                                );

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
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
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
                                        onPressed: () =>
                                            showTimetableSlotEditorDialog(
                                              context,
                                              ref,
                                              defaultClassroomId: _classroomId,
                                              onClassroomSelected: (id) =>
                                                  setState(
                                                    () => _classroomId = id,
                                                  ),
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
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: p.textMuted,
                                    ),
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
                                      final subTch = slot.hasSubstituteCover
                                          ? ecs.teachers
                                                .where(
                                                  (t) =>
                                                      t.id ==
                                                      slot.substituteTeacherId,
                                                )
                                                .firstOrNull
                                          : null;
                                      return InkWell(
                                        onTap: () => showTimetableSlotDialog(
                                          context,
                                          ref,
                                          slot,
                                          role,
                                          defaultClassroomId: _classroomId,
                                          onClassroomSelected: (id) =>
                                              setState(() => _classroomId = id),
                                        ),
                                        borderRadius: BorderRadius.circular(10),
                                        child: Container(
                                          width: 255,
                                          padding: const EdgeInsets.all(12),
                                          decoration: BoxDecoration(
                                            color:
                                                !slot.isTeachingBlock ||
                                                    slot.hasSubstituteCover
                                                ? p.warningSoftBg
                                                : p.surfaceSubtle,
                                            borderRadius: BorderRadius.circular(
                                              10,
                                            ),
                                            border: Border.all(
                                              color:
                                                  !slot.isTeachingBlock ||
                                                      slot.hasSubstituteCover
                                                  ? p.warningBorder
                                                  : p.border,
                                            ),
                                          ),
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                mainAxisAlignment:
                                                    MainAxisAlignment
                                                        .spaceBetween,
                                                children: [
                                                  Text(
                                                    slot.isTeachingBlock
                                                        ? 'P${slot.period} · ${slot.timeRange}'
                                                        : slot.timeRange,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: p.textMuted,
                                                      fontFeatures: const [
                                                        FontFeature.tabularFigures(),
                                                      ],
                                                    ),
                                                  ),
                                                  if (!slot.isTeachingBlock)
                                                    ScholaBadge(
                                                      label:
                                                          slot.blockTypeLabel,
                                                      foreground: p.warning,
                                                      background: p.surface,
                                                      borderColor:
                                                          p.warningBorder,
                                                    )
                                                  else
                                                    ScholaBadge(
                                                      label:
                                                          'Room ${slot.room}',
                                                      foreground:
                                                          p.textSecondary,
                                                      background:
                                                          p.surfaceMuted,
                                                    ),
                                                ],
                                              ),
                                              const SizedBox(height: 6),
                                              Text(
                                                slot.isTeachingBlock
                                                    ? (subj?.name ??
                                                          slot.subjectId)
                                                    : slot.displayTitle,
                                                style: TextStyle(
                                                  fontSize: 14,
                                                  fontWeight: FontWeight.w700,
                                                  color: p.textPrimary,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                !slot.isTeachingBlock
                                                    ? (slot.room
                                                              .trim()
                                                              .isNotEmpty
                                                          ? slot.room.trim()
                                                          : 'Shared non-teaching block')
                                                    : (slot.hasSubstituteCover
                                                          ? 'Cover: ${subTch?.name ?? slot.substituteTeacherId} (for ${tch?.name ?? slot.teacherId})'
                                                          : (tch?.name ??
                                                                slot.teacherId)),
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  fontWeight:
                                                      slot.hasSubstituteCover
                                                      ? FontWeight.w600
                                                      : FontWeight.w400,
                                                  color: slot.hasSubstituteCover
                                                      ? p.warning
                                                      : p.textSecondary,
                                                ),
                                              ),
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
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  String _timetableModeLoadingMessage(_TimetableViewMode mode) {
    switch (mode) {
      case _TimetableViewMode.allClassesMatrix:
        return 'Loading school-wide day matrix...';
      case _TimetableViewMode.teacherMatrix:
        return 'Loading teacher coverage matrix...';
      case _TimetableViewMode.classView:
        return 'Loading classroom weekly schedule...';
    }
  }
}
