import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../app/app_theme.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/teacher_scope.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/deferred_route_view.dart';
import '../../auth/domain/auth_user.dart';
import '../domain/school_event.dart';
import 'widgets/day_events_dialog.dart' deferred as day_events_dialog;
import 'widgets/school_event_style.dart';

export 'widgets/school_event_style.dart';

const List<String> _monthNames = [
  'January',
  'February',
  'March',
  'April',
  'May',
  'June',
  'July',
  'August',
  'September',
  'October',
  'November',
  'December',
];

const List<String> _weekdayLabels = [
  'Sun',
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
];



class SchoolCalendarCard extends ConsumerStatefulWidget {
  const SchoolCalendarCard({
    super.key,
    required this.role,
    required this.user,
    required this.selectedDate,
    required this.onDateSelected,
    required this.isBusy,
    required this.onRunLocked,
  });

  final PortalRole role;
  final AuthUser? user;
  final DateTime selectedDate;
  final ValueChanged<DateTime> onDateSelected;
  final bool isBusy;
  final Future<void> Function(Future<void> Function() action) onRunLocked;

  @override
  ConsumerState<SchoolCalendarCard> createState() => _SchoolCalendarCardState();
}

class _SchoolCalendarCardState extends ConsumerState<SchoolCalendarCard> {
  late DateTime _visibleMonth;
  String _kindFilter = 'all';
  String _displayMode = 'calendar'; // calendar | feed
  int _spotlightIndex = 0;
  String? _pinnedSpotlightEventId;
  bool _autoRotate = true;
  Timer? _rotateTimer;

  @override
  void initState() {
    super.initState();
    _visibleMonth =
        DateTime(widget.selectedDate.year, widget.selectedDate.month, 1);
    _rotateTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || !_autoRotate) return;
      setState(() {
        _pinnedSpotlightEventId = null;
        _spotlightIndex++;
      });
    });
  }

  @override
  void didUpdateWidget(covariant SchoolCalendarCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedDate.year != widget.selectedDate.year ||
        oldWidget.selectedDate.month != widget.selectedDate.month) {
      _visibleMonth =
          DateTime(widget.selectedDate.year, widget.selectedDate.month, 1);
    }
  }

  @override
  void dispose() {
    _rotateTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final ecsState = ref.watch(schoolEcsProvider);
    final scope = TeacherScope.resolve(
      ecsState,
      role: widget.role,
      user: widget.user,
    );
    final roleScopedEvents = visibleEventsForPortal(
      events: ecsState.activeYearSchoolEvents,
      role: widget.role,
      learners: [
        ...ecsState.activeLearners,
        if (widget.role == PortalRole.parent)
          for (final id in widget.user?.linkedLearnerIds ?? const <String>[])
            if (ecsState.findExitedLearnerById(id) != null)
              ecsState.findExitedLearnerById(id)!.learner,
      ],
      user: widget.user,
      allowedClassroomIds:
          widget.role == PortalRole.teacher ? scope.homeroomClassroomIds : null,
    );
    final filteredEvents = _kindFilter == 'all'
        ? roleScopedEvents
        : roleScopedEvents
            .where((e) => e.kind.toLowerCase() == _kindFilter)
            .toList();

    final dateStr = formatCalendarDate(widget.selectedDate);
    final selectedDayEvents =
        filteredEvents.where((e) => e.date == dateStr).toList();
    final eventsByDate = <String, List<SchoolEventEntity>>{};
    for (final evt in filteredEvents) {
      eventsByDate.putIfAbsent(evt.date, () => []).add(evt);
    }

    final now = DateTime.now();
    final todayStr = formatCalendarDate(now);
    final upcomingEvents =
        filteredEvents.where((e) => e.date.compareTo(todayStr) >= 0).toList();
    final spotlightPool =
        upcomingEvents.isNotEmpty ? upcomingEvents : filteredEvents;
    final pinnedEvent = _pinnedSpotlightEventId == null
        ? null
        : filteredEvents
            .where((e) => e.id == _pinnedSpotlightEventId)
            .firstOrNull;
    final activeSpotlight = pinnedEvent ??
        (spotlightPool.isEmpty
            ? null
            : spotlightPool[_spotlightIndex % spotlightPool.length]);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Live Event Spotlight Card (Auto-switching carousel preserved)
        _buildSpotlightSwitcher(
          context: context,
          spotlightPool: spotlightPool,
          activeEvent: activeSpotlight,
          classrooms: ecsState.classrooms,
          now: now,
          p: p,
        ),
        const SizedBox(height: 14),

        // 2. Main Calendar Card
        ScholaCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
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
                        'School Calendar & Events',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        widget.role == PortalRole.admin
                            ? 'Select any date to inspect events or manage schedule entries.'
                            : (widget.role == PortalRole.teacher
                                ? 'Select a date to view notices or manage class events.'
                                : 'Select any date to view scheduled school and class events.'),
                        style: TextStyle(fontSize: 12, color: p.textMuted),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      ScholaSegmentedSwitch<String>(
                        compact: true,
                        selected: _displayMode,
                        onChanged: (mode) =>
                            setState(() => _displayMode = mode),
                        options: const [
                          ScholaSegmentOption(
                            value: 'calendar',
                            icon: Icons.calendar_view_month,
                            label: 'Month',
                          ),
                          ScholaSegmentOption(
                            value: 'feed',
                            icon: Icons.view_agenda_outlined,
                            label: 'Upcoming',
                          ),
                        ],
                      ),
                      FilledButton.icon(
                        onPressed: widget.isBusy
                            ? null
                            : () => runDeferredAction(
                                  context,
                                  moduleKey: 'day_events_dialog',
                                  loadLibrary: day_events_dialog.loadLibrary,
                                  loadingMessage: 'Opening event editor...',
                                  action: (ctx) => day_events_dialog
                                      .showDayEventsCrudDialog(
                                        context: ctx,
                                        ref: ref,
                                        date: widget.selectedDate,
                                        role: widget.role,
                                        user: widget.user,
                                        initialTabIndex:
                                            widget.role == PortalRole.parent
                                                ? 0
                                                : 1,
                                      ),
                                ),
                        icon: Icon(
                          widget.role == PortalRole.parent
                              ? Icons.event_note_outlined
                              : Icons.add,
                          size: 16,
                        ),
                        label: Text(
                          widget.role == PortalRole.parent
                              ? 'Agenda ${dateStr.substring(5)}'
                              : (widget.role == PortalRole.teacher
                                  ? 'Class Event'
                                  : 'Add Event'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),

              // Restrained Category Filter Bar
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _FilterTab(
                      label: 'All (${roleScopedEvents.length})',
                      selected: _kindFilter == 'all',
                      color: p.primary,
                      onTap: () => setState(() {
                        _kindFilter = 'all';
                        _pinnedSpotlightEventId = null;
                        _spotlightIndex = 0;
                      }),
                    ),
                    const SizedBox(width: 6),
                    ...schoolEventKinds.map((k) {
                      final count = roleScopedEvents
                          .where((e) => e.kind.toLowerCase() == k.key)
                          .length;
                      return Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: _FilterTab(
                          label: '${k.label} ($count)',
                          selected: _kindFilter == k.key,
                          color: schoolEventKindColor(k.key),
                          onTap: () => setState(() {
                            _kindFilter = k.key;
                            _pinnedSpotlightEventId = null;
                            _spotlightIndex = 0;
                          }),
                        ),
                      );
                    }),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              if (_displayMode == 'feed')
                _buildUpcomingFeed(
                  context: context,
                  events: filteredEvents,
                  classrooms: ecsState.classrooms,
                  scope: scope,
                  now: now,
                  p: p,
                )
              else ...[
                _buildMonthNavigator(now, p),
                const SizedBox(height: 8),
                _buildMonthGrid(
                  context: context,
                  eventsByDate: eventsByDate,
                  spotlightPool: spotlightPool,
                  todayStr: todayStr,
                  selectedStr: dateStr,
                  p: p,
                ),
                const SizedBox(height: 16),
                Divider(height: 1, color: p.divider),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        'Selected Date · $dateStr (${selectedDayEvents.length})',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: widget.isBusy
                          ? null
                          : () => runDeferredAction(
                                context,
                                moduleKey: 'day_events_dialog',
                                loadLibrary: day_events_dialog.loadLibrary,
                                loadingMessage: 'Loading date events...',
                                action: (ctx) => day_events_dialog
                                    .showDayEventsCrudDialog(
                                      context: ctx,
                                      ref: ref,
                                      date: widget.selectedDate,
                                      role: widget.role,
                                      user: widget.user,
                                    ),
                              ),
                      icon: Icon(
                        widget.role == PortalRole.parent
                            ? Icons.visibility_outlined
                            : Icons.edit_calendar_outlined,
                        size: 16,
                      ),
                      label: Text(
                        widget.role == PortalRole.parent
                            ? 'View Date'
                            : 'Manage Date',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                if (selectedDayEvents.isEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    decoration: BoxDecoration(
                      color: p.surfaceSubtle,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.border),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.event_available_outlined,
                          size: 18,
                          color: p.textMuted,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            widget.role == PortalRole.parent
                                ? 'No scheduled events on $dateStr.'
                                : 'No events scheduled on $dateStr.',
                            style: TextStyle(
                              fontSize: 12.5,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                        if (widget.role != PortalRole.parent)
                          OutlinedButton.icon(
                            onPressed: widget.isBusy
                                ? null
                                : () => runDeferredAction(
                                      context,
                                      moduleKey: 'day_events_dialog',
                                      loadLibrary: day_events_dialog.loadLibrary,
                                      loadingMessage: 'Opening event editor...',
                                      action: (ctx) => day_events_dialog
                                          .showDayEventsCrudDialog(
                                            context: ctx,
                                            ref: ref,
                                            date: widget.selectedDate,
                                            role: widget.role,
                                            user: widget.user,
                                            initialTabIndex: 1,
                                          ),
                                    ),
                            icon: const Icon(Icons.add, size: 15),
                            label: const Text('Add Event'),
                          ),
                      ],
                    ),
                  )
                else
                  ...selectedDayEvents.map(
                    (evt) => _buildEventRow(
                      context: context,
                      evt: evt,
                      classrooms: ecsState.classrooms,
                      scope: scope,
                      p: p,
                    ),
                  ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSpotlightSwitcher({
    required BuildContext context,
    required List<SchoolEventEntity> spotlightPool,
    required SchoolEventEntity? activeEvent,
    required List<ClassroomEntity> classrooms,
    required DateTime now,
    required ScholaPalette p,
  }) {
    if (activeEvent == null) {
      return ScholaCard(
        padding: const EdgeInsets.all(14),
        color: p.surfaceSubtle,
        child: Text(
          'No events match the active filter yet.',
          style: TextStyle(fontSize: 12, color: p.textMuted),
        ),
      );
    }

    final color = schoolEventKindColor(activeEvent.kind);
    final cls = activeEvent.classroomId == null
        ? null
        : classrooms.where((c) => c.id == activeEvent.classroomId).firstOrNull;
    final pinnedIdx = spotlightPool.indexWhere((e) => e.id == activeEvent.id);
    final idx =
        pinnedIdx >= 0 ? pinnedIdx : (_spotlightIndex % spotlightPool.length);
    final countdown = relativeEventCountdown(activeEvent.date, now);

    return ScholaCard(
      padding: EdgeInsets.zero,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 3,
              decoration: BoxDecoration(
                color: color,
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(11),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 13, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: color,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 7),
                        Expanded(
                          child: Text(
                            pinnedIdx >= 0
                                ? 'UPCOMING SPOTLIGHT · ${idx + 1}/${spotlightPool.length}'
                                : 'SELECTED DATE EVENT',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.5,
                              color: p.textMuted,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: () {
                            final next = !_autoRotate;
                            setState(() => _autoRotate = next);
                            showActionSnackBar(
                              context,
                              kind: ActionFeedbackKind.info,
                              message: next
                                  ? 'Calendar event spotlight auto-switching resumed (5s).'
                                  : 'Calendar event spotlight paused.',
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: p.surfaceSubtle,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: p.border),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  _autoRotate
                                      ? Icons.pause_circle_outline
                                      : Icons.play_circle_outline,
                                  size: 13,
                                  color: _autoRotate ? p.primary : p.textMuted,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  _autoRotate ? 'Auto · 5s' : 'Paused',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: _autoRotate
                                        ? p.textPrimary
                                        : p.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Previous Event',
                          onPressed: spotlightPool.length <= 1
                              ? null
                              : () => setState(() {
                                    _pinnedSpotlightEventId = null;
                                    _spotlightIndex =
                                        (idx - 1 + spotlightPool.length) %
                                            spotlightPool.length;
                                  }),
                          icon: const Icon(Icons.chevron_left, size: 18),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Next Event',
                          onPressed: spotlightPool.length <= 1
                              ? null
                              : () => setState(() {
                                    _pinnedSpotlightEventId = null;
                                    _spotlightIndex =
                                        (idx + 1) % spotlightPool.length;
                                  }),
                          icon: const Icon(Icons.chevron_right, size: 18),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 300),
                      switchInCurve: Curves.easeOutCubic,
                      switchOutCurve: Curves.easeInCubic,
                      transitionBuilder: (child, animation) => FadeTransition(
                        opacity: animation,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: const Offset(0.02, 0),
                            end: Offset.zero,
                          ).animate(animation),
                          child: child,
                        ),
                      ),
                      child: InkWell(
                        key: ValueKey(activeEvent.id),
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          final dt = parseCalendarDate(activeEvent.date);
                          if (dt != null) {
                            setState(() {
                              _visibleMonth = DateTime(dt.year, dt.month, 1);
                            });
                            widget.onDateSelected(dt);
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Expanded(
                                    child: Text(
                                      activeEvent.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w700,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    countdown,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: color,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${schoolEventKindLabel(activeEvent.kind)} · ${cls?.name ?? 'School-Wide'} · ${activeEvent.date}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textMuted,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              if (activeEvent.description.isNotEmpty) ...[
                                const SizedBox(height: 5),
                                Text(
                                  activeEvent.description,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: p.textSecondary,
                                  ),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (spotlightPool.length > 1) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 5,
                        runSpacing: 5,
                        children: List.generate(spotlightPool.length, (i) {
                          final isCurrent = pinnedIdx >= 0 && i == idx;
                          return InkWell(
                            borderRadius: BorderRadius.circular(4),
                            onTap: () => setState(() {
                              _pinnedSpotlightEventId = null;
                              _spotlightIndex = i;
                            }),
                            child: AnimatedContainer(
                              duration: const Duration(milliseconds: 200),
                              height: 4,
                              width: isCurrent ? 18 : 6,
                              decoration: BoxDecoration(
                                color: isCurrent ? color : p.border,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          );
                        }),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMonthNavigator(DateTime now, ScholaPalette p) {
    final monthLabel =
        '${_monthNames[_visibleMonth.month - 1]} ${_visibleMonth.year}';
    return Row(
      children: [
        IconButton(
          tooltip: 'Previous Month',
          onPressed: () => setState(() {
            _visibleMonth =
                DateTime(_visibleMonth.year, _visibleMonth.month - 1, 1);
          }),
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
          child: Text(
            monthLabel,
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
        ),
        TextButton(
          onPressed: () {
            final today = DateTime(now.year, now.month, now.day);
            setState(() {
              _visibleMonth = DateTime(today.year, today.month, 1);
            });
            widget.onDateSelected(today);
          },
          child: const Text('Today', style: TextStyle(fontSize: 12)),
        ),
        IconButton(
          tooltip: 'Next Month',
          onPressed: () => setState(() {
            _visibleMonth =
                DateTime(_visibleMonth.year, _visibleMonth.month + 1, 1);
          }),
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }

  Widget _buildMonthGrid({
    required BuildContext context,
    required Map<String, List<SchoolEventEntity>> eventsByDate,
    required List<SchoolEventEntity> spotlightPool,
    required String todayStr,
    required String selectedStr,
    required ScholaPalette p,
  }) {
    final firstWeekdayOffset = _visibleMonth.weekday % 7;
    final daysInMonth =
        DateUtils.getDaysInMonth(_visibleMonth.year, _visibleMonth.month);
    final totalCells = ((firstWeekdayOffset + daysInMonth + 6) ~/ 7) * 7;

    return LayoutBuilder(
      builder: (ctx, constraints) {
        final isNarrow = constraints.maxWidth < 460;
        final spacing = isNarrow ? 3.0 : 6.0;

        return Column(
          children: [
            Row(
              children: _weekdayLabels
                  .map(
                    (label) => Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(
                          label,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: isNarrow ? 10 : 11,
                            fontWeight: FontWeight.w600,
                            color: p.textMuted,
                          ),
                        ),
                      ),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 4),
            GridView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: totalCells,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 7,
                mainAxisSpacing: spacing,
                crossAxisSpacing: spacing,
                childAspectRatio: isNarrow ? 0.92 : 1.15,
              ),
              itemBuilder: (ctx, index) {
                final dayNum = index - firstWeekdayOffset + 1;
                if (dayNum < 1 || dayNum > daysInMonth) {
                  return Container(
                    decoration: BoxDecoration(
                      color: p.surfaceSubtle.withValues(alpha: 0.45),
                      borderRadius: BorderRadius.circular(8),
                    ),
                  );
                }
                final cellDate =
                    DateTime(_visibleMonth.year, _visibleMonth.month, dayNum);
                final cellStr = formatCalendarDate(cellDate);
                final dayEvents = eventsByDate[cellStr] ?? const [];
                final isSelected = cellStr == selectedStr;
                final isToday = cellStr == todayStr;

                return InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () {
                    widget.onDateSelected(cellDate);
                    if (dayEvents.isNotEmpty) {
                      final firstEvt = dayEvents.first;
                      final idx = spotlightPool.indexWhere(
                        (e) => e.id == firstEvt.id,
                      );
                      setState(() {
                        if (idx >= 0) {
                          _pinnedSpotlightEventId = null;
                          _spotlightIndex = idx;
                        } else {
                          _pinnedSpotlightEventId = firstEvt.id;
                        }
                      });
                    }
                  },
                  onDoubleTap: () {
                    widget.onDateSelected(cellDate);
                    runDeferredAction(
                      context,
                      moduleKey: 'day_events_dialog',
                      loadLibrary: day_events_dialog.loadLibrary,
                      loadingMessage: 'Loading date events...',
                      action: (ctx) =>
                          day_events_dialog.showDayEventsCrudDialog(
                            context: ctx,
                            ref: ref,
                            date: cellDate,
                            role: widget.role,
                            user: widget.user,
                          ),
                    );
                  },
                  child: Container(
                    padding: EdgeInsets.all(isNarrow ? 4 : 6),
                    decoration: BoxDecoration(
                      color: isSelected ? p.primarySoftBg : p.surface,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isSelected
                            ? p.primary
                            : (isToday ? p.inputBorder : p.border),
                        width: isSelected ? 1.5 : 1.0,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: isToday
                                  ? const EdgeInsets.symmetric(
                                      horizontal: 5,
                                      vertical: 1,
                                    )
                                  : EdgeInsets.zero,
                              decoration: isToday
                                  ? BoxDecoration(
                                      color: p.primary,
                                      borderRadius: BorderRadius.circular(4),
                                    )
                                  : null,
                              child: Text(
                                '$dayNum',
                                overflow: TextOverflow.clip,
                                softWrap: false,
                                style: TextStyle(
                                  fontSize: isNarrow ? 10.5 : 12,
                                  fontWeight: isSelected || isToday
                                      ? FontWeight.w700
                                      : FontWeight.w500,
                                  color: isToday
                                      ? (p.isDark
                                          ? const Color(0xFF09090B)
                                          : Colors.white)
                                      : (isSelected
                                          ? p.primary
                                          : p.textPrimary),
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            if (dayEvents.length > 1 && !isNarrow)
                              Text(
                                '${dayEvents.length}',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: p.textMuted,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                          ],
                        ),
                        if (dayEvents.isNotEmpty)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: dayEvents
                                .take(3)
                                .map(
                                  (evt) => Container(
                                    margin: EdgeInsets.symmetric(
                                      horizontal: isNarrow ? 1.0 : 1.5,
                                    ),
                                    width: isNarrow ? 4.5 : 5.0,
                                    height: isNarrow ? 4.5 : 5.0,
                                    decoration: BoxDecoration(
                                      color: schoolEventKindColor(evt.kind),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                )
                                .toList(),
                          )
                        else
                          SizedBox(height: isNarrow ? 4.5 : 5.0),
                      ],
                    ),
                  ),
                );
              },
            ),
          ],
        );
      },
    );
  }

  Widget _buildUpcomingFeed({
    required BuildContext context,
    required List<SchoolEventEntity> events,
    required List<ClassroomEntity> classrooms,
    required TeacherScope scope,
    required DateTime now,
    required ScholaPalette p,
  }) {
    if (events.isEmpty) {
      return ScholaEmptyState(
        icon: Icons.calendar_today_outlined,
        title: 'No Matching Events',
        message: 'No school events match the active category filter.',
        action: _kindFilter != 'all'
            ? OutlinedButton(
                onPressed: () => setState(() => _kindFilter = 'all'),
                child: const Text('Show All Events'),
              )
            : null,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: events
          .map(
            (evt) => _buildEventRow(
              context: context,
              evt: evt,
              classrooms: classrooms,
              scope: scope,
              showDateAndCountdown: true,
              now: now,
              p: p,
            ),
          )
          .toList(),
    );
  }

  Widget _buildEventRow({
    required BuildContext context,
    required SchoolEventEntity evt,
    required List<ClassroomEntity> classrooms,
    required TeacherScope scope,
    bool showDateAndCountdown = false,
    DateTime? now,
    required ScholaPalette p,
  }) {
    final color = schoolEventKindColor(evt.kind);
    final cls = evt.classroomId == null
        ? null
        : classrooms.where((c) => c.id == evt.classroomId).firstOrNull;
    final countdown = showDateAndCountdown && now != null
        ? relativeEventCountdown(evt.date, now)
        : null;
    final editable = widget.role == PortalRole.admin ||
        (widget.role == PortalRole.teacher &&
            evt.classroomId != null &&
            evt.classroomId!.trim().isNotEmpty &&
            scope.canViewClassroom(evt.classroomId));

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: p.surfaceSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: p.border),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 3,
              decoration: BoxDecoration(
                color: color,
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(9),
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 13,
                  vertical: 11,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.border),
                      ),
                      child: Icon(
                        schoolEventKindIcon(evt.kind),
                        color: color,
                        size: 16,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            evt.title,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            [
                              schoolEventKindLabel(evt.kind),
                              cls?.name ?? 'School-Wide',
                              if (showDateAndCountdown)
                                '${evt.date}${countdown != null ? ' ($countdown)' : ''}',
                            ].join(' · '),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.textMuted,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          if (evt.description.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              evt.description,
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (editable) ...[
                      const SizedBox(width: 6),
                      IconButton(
                        tooltip: 'Edit Event',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          Icons.edit_outlined,
                          size: 16,
                          color: p.textSecondary,
                        ),
                        onPressed: widget.isBusy
                            ? null
                            : () => runDeferredAction(
                                  context,
                                  moduleKey: 'day_events_dialog',
                                  loadLibrary: day_events_dialog.loadLibrary,
                                  loadingMessage: 'Opening event editor...',
                                  action: (ctx) => day_events_dialog
                                      .showDayEventsCrudDialog(
                                        context: ctx,
                                        ref: ref,
                                        date: parseCalendarDate(evt.date) ??
                                            widget.selectedDate,
                                        role: widget.role,
                                        user: widget.user,
                                        initialEditingEvent: evt,
                                      ),
                                ),
                      ),
                      IconButton(
                        tooltip: 'Delete Event',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          Icons.delete_outline,
                          size: 16,
                          color: p.danger,
                        ),
                        onPressed: widget.isBusy
                            ? null
                            : () => widget.onRunLocked(() async {
                                  await ref
                                      .read(schoolEcsProvider.notifier)
                                      .deleteSchoolEvent(evt.id);
                                  if (!context.mounted) return;
                                  showActionSnackBar(
                                    context,
                                    kind: ActionFeedbackKind.info,
                                    message: 'Removed event "${evt.title}".',
                                  );
                                }),
                      ),
                    ] else if (widget.role == PortalRole.teacher) ...[
                      const SizedBox(width: 8),
                      Tooltip(
                        message: 'School-wide event (Admin only)',
                        child: Icon(
                          Icons.lock_outline,
                          size: 15,
                          color: p.textMuted,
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
    );
  }
}

class _FilterTab extends StatelessWidget {
  const _FilterTab({
    required this.label,
    required this.selected,
    required this.color,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    return Material(
      color: selected ? p.primarySoftBg : p.surface,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? p.primarySoftBorder : p.border,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(
                  color: color,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? p.primary : p.textSecondary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
