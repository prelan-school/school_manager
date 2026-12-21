import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/teacher_scope.dart';
import '../../../core/widgets/lottie_loading_widgets.dart';
import '../../auth/data/firebase_auth_repository.dart';
import 'widgets/timetable_dialogs.dart';
import 'widgets/timetable_matrix_views.dart';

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

    if (!ecs.classrooms.any((c) => c.id == _classroomId) &&
        ecs.classrooms.isNotEmpty) {
      _classroomId = ecs.classrooms.first.id;
    }

    final mappedDays = notifier.scheduleDaysForClassroom(_classroomId);
    final slots = ecs.activeYearTimetableSlots
        .where((s) => s.classroomId == _classroomId)
        .toList();
    final effectiveViewMode =
        isTeacher ? _TimetableViewMode.teacherMatrix : _viewMode;

    const viewOptions = [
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
              : 'Configure active school days per class stream, assign teachers and learning areas to weekly periods, and check room schedules.',
          actions: [
            OutlinedButton.icon(
              onPressed: () => _loadTimetableData(
                classroomId: isTeacher ? null : _classroomId,
                forceRefresh: true,
              ),
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Refresh'),
            ),
            if (isAdmin) ...[
              OutlinedButton.icon(
                onPressed: () => showTimetableManageDaysDialog(context, ref),
                icon: const Icon(Icons.date_range_outlined, size: 16),
                label: const Text('Day Mapping'),
              ),
              OutlinedButton.icon(
                onPressed: () => showTimetableCreateClassDialog(context, ref, onClassroomSelected: (id) => setState(() => _classroomId = id)),
                icon: const Icon(Icons.meeting_room_outlined, size: 16),
                label: const Text('New Class Stream'),
              ),
              FilledButton.icon(
                onPressed: () => showTimetableSlotEditorDialog(context, ref, defaultClassroomId: _classroomId, onClassroomSelected: (id) => setState(() => _classroomId = id)),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Period Slot'),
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
                              ecs.hasAnyLoadingScope && ecs.classrooms.isEmpty,
                          labelText: 'Active Classroom',
                          loadingMessage: 'Loading classrooms...',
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
              else if (effectiveViewMode == _TimetableViewMode.allClassesMatrix)
                TimetableAllClassesMatrix(
                  p: p,
                  ecs: ecs,
                  isAdmin: isAdmin,
                  defaultClassroomId: _classroomId,
                  onClassroomSelected: (id) =>
                      setState(() => _classroomId = id),
                )
              else ...[
                if (mappedDays.isEmpty)
            ScholaEmptyState(
              icon: Icons.date_range_outlined,
              title: 'No schedule days mapped',
              message:
                  'This classroom has no active school days yet. Map days to begin placing timetable slots.',
              action: isAdmin
                  ? FilledButton.icon(
                      onPressed: () => showTimetableManageDaysDialog(context, ref),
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
                            onPressed: () => showTimetableSlotEditorDialog(
                              context,
                              ref,
                              defaultClassroomId: _classroomId,
                              onClassroomSelected: (id) =>
                                  setState(() => _classroomId = id),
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
                          final subTch = slot.hasSubstituteCover
                              ? ecs.teachers
                                  .where((t) => t.id == slot.substituteTeacherId)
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
                                color: slot.hasSubstituteCover
                                    ? p.warningSoftBg
                                    : p.surfaceSubtle,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: slot.hasSubstituteCover
                                      ? p.warningBorder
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
                                        label: 'Room ${slot.room}',
                                        foreground: p.textSecondary,
                                        background: p.surfaceMuted,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    subj?.name ?? slot.subjectId,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    slot.hasSubstituteCover
                                        ? 'Cover: ${subTch?.name ?? slot.substituteTeacherId} (for ${tch?.name ?? slot.teacherId})'
                                        : (tch?.name ?? slot.teacherId),
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: slot.hasSubstituteCover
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
