import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../auth/domain/auth_user.dart';
import '../domain/school_event.dart';

const List<({String key, String label})> schoolEventKinds = [
  (key: 'event', label: 'School Event'),
  (key: 'holiday', label: 'Holiday'),
  (key: 'exam', label: 'Exam'),
  (key: 'meeting', label: 'Meeting'),
  (key: 'sports', label: 'Sports'),
];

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

Color schoolEventKindColor(String kind) {
  switch (kind.toLowerCase()) {
    case 'holiday':
      return const Color(0xFF8B5CF6);
    case 'exam':
      return const Color(0xFFEF4444);
    case 'meeting':
      return const Color(0xFFF59E0B);
    case 'sports':
      return const Color(0xFF10B981);
    default:
      return const Color(0xFF2563EB);
  }
}

IconData schoolEventKindIcon(String kind) {
  switch (kind.toLowerCase()) {
    case 'holiday':
      return Icons.celebration_outlined;
    case 'exam':
      return Icons.assignment_outlined;
    case 'meeting':
      return Icons.groups_outlined;
    case 'sports':
      return Icons.sports_soccer_outlined;
    default:
      return Icons.event_outlined;
  }
}

/// Opens a fast role-scoped Day modal when clicking any calendar date
/// (Admin: full CRUD, Teacher: class-scoped CRUD, Parent: read-only agenda).
Future<void> showDayEventsCrudDialog({
  required BuildContext context,
  required WidgetRef ref,
  required DateTime date,
  required PortalRole role,
  AuthUser? user,
  SchoolEventEntity? initialEditingEvent,
}) async {
  final isAdmin = role == PortalRole.admin;
  final isTeacher = role == PortalRole.teacher;
  final isParent = role == PortalRole.parent;

  bool canEditEvent(SchoolEventEntity evt) {
    if (isAdmin) {
      return true;
    }
    if (isTeacher) {
      return evt.classroomId != null && evt.classroomId!.trim().isNotEmpty;
    }
    return false;
  }

  final initialEcs = ref.read(schoolEcsProvider);
  final defaultTeacherClassId = initialEcs.classrooms.firstOrNull?.id;
  var editingEvent =
      initialEditingEvent != null && canEditEvent(initialEditingEvent)
      ? initialEditingEvent
      : null;
  final titleCtrl = TextEditingController(text: editingEvent?.title ?? '');
  final descCtrl = TextEditingController(text: editingEvent?.description ?? '');
  final dateCtrl = TextEditingController(
    text: editingEvent?.date ?? formatCalendarDate(date),
  );
  var selectedKind = editingEvent?.kind ?? 'event';
  String? selectedClassroomId =
      editingEvent?.classroomId ?? (isTeacher ? defaultTeacherClassId : null);
  var isSubmitting = false;
  String? error;

  void loadForEdit(SchoolEventEntity evt) {
    if (!canEditEvent(evt)) {
      return;
    }
    editingEvent = evt;
    titleCtrl.text = evt.title;
    descCtrl.text = evt.description;
    dateCtrl.text = evt.date;
    selectedKind = evt.kind;
    selectedClassroomId = evt.classroomId;
    error = null;
  }

  void resetToCreate(String defaultDate, List<ClassroomEntity> classrooms) {
    editingEvent = null;
    titleCtrl.clear();
    descCtrl.clear();
    dateCtrl.text = defaultDate;
    selectedKind = 'event';
    selectedClassroomId = isTeacher ? classrooms.firstOrNull?.id : null;
    error = null;
  }

  await showDialog<void>(
    context: context,
    builder: (dialogCtx) => Consumer(
      builder: (consumerCtx, dialogRef, _) {
        final ecs = dialogRef.watch(schoolEcsProvider);
        final activeDateStr = dateCtrl.text.trim().isNotEmpty
            ? dateCtrl.text.trim()
            : formatCalendarDate(date);
        final scopedAllEvents = visibleEventsForPortal(
          events: ecs.schoolEvents,
          role: role,
          learners: ecs.learners,
          user: user,
        );
        final dayEvents = scopedAllEvents
            .where((e) => e.date == activeDateStr)
            .toList();

        if (isTeacher &&
            (selectedClassroomId == null ||
                !ecs.classrooms.any((c) => c.id == selectedClassroomId))) {
          selectedClassroomId = ecs.classrooms.firstOrNull?.id;
        }

        return StatefulBuilder(
          builder: (modalCtx, setModalState) {
            return AlertDialog(
              title: Row(
                children: [
                  const Icon(
                    Icons.calendar_month_outlined,
                    color: Color(0xFF2563EB),
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          isParent
                              ? 'Agenda · $activeDateStr'
                              : (editingEvent == null
                                    ? 'Events on $activeDateStr'
                                    : 'Edit Event · $activeDateStr'),
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (!isAdmin)
                          Text(
                            isTeacher
                                ? 'Teachers can manage class events; school-wide events are read-only.'
                                : 'Read-only day agenda for school & linked class events.',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.normal,
                              color: Color(0xFF64748B),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              content: SizedBox(
                width: (MediaQuery.sizeOf(modalCtx).width - 64).clamp(
                  280.0,
                  520.0,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (dayEvents.isNotEmpty) ...[
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Scheduled on $activeDateStr (${dayEvents.length})',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF334155),
                              ),
                            ),
                            if (!isParent && editingEvent != null)
                              TextButton.icon(
                                onPressed: isSubmitting
                                    ? null
                                    : () => setModalState(
                                        () => resetToCreate(
                                          activeDateStr,
                                          ecs.classrooms,
                                        ),
                                      ),
                                icon: const Icon(Icons.add, size: 15),
                                label: const Text(
                                  'New Event Instead',
                                  style: TextStyle(fontSize: 12),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        ...dayEvents.map((evt) {
                          final color = schoolEventKindColor(evt.kind);
                          final isEditingThis = editingEvent?.id == evt.id;
                          final editable = canEditEvent(evt);
                          final clsName = evt.classroomId == null
                              ? 'School-Wide'
                              : ecs.classrooms
                                        .where((c) => c.id == evt.classroomId)
                                        .firstOrNull
                                        ?.name ??
                                    evt.classroomId!;
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: isEditingThis
                                  ? color.withValues(alpha: 0.14)
                                  : const Color(0xFFF8FAFC),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isEditingThis
                                    ? color
                                    : const Color(0xFFE2E8F0),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  schoolEventKindIcon(evt.kind),
                                  color: color,
                                  size: 18,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 2,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          Text(
                                            evt.title,
                                            style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 1,
                                            ),
                                            decoration: BoxDecoration(
                                              color: const Color(0xFFE2E8F0),
                                              borderRadius:
                                                  BorderRadius.circular(5),
                                            ),
                                            child: Text(
                                              clsName,
                                              style: const TextStyle(
                                                fontSize: 10,
                                                fontWeight: FontWeight.w600,
                                                color: Color(0xFF334155),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (evt.description.isNotEmpty)
                                        Text(
                                          evt.description,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: Color(0xFF64748B),
                                          ),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                    ],
                                  ),
                                ),
                                if (editable) ...[
                                  IconButton(
                                    tooltip: 'Edit Event',
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 17,
                                    ),
                                    onPressed: isSubmitting
                                        ? null
                                        : () => setModalState(
                                            () => loadForEdit(evt),
                                          ),
                                  ),
                                  IconButton(
                                    tooltip: 'Delete Event',
                                    icon: const Icon(
                                      Icons.delete_outline,
                                      size: 17,
                                      color: Color(0xFFDC2626),
                                    ),
                                    onPressed: isSubmitting
                                        ? null
                                        : () async {
                                            setModalState(() {
                                              error = null;
                                              isSubmitting = true;
                                            });
                                            try {
                                              await ref
                                                  .read(
                                                    schoolEcsProvider.notifier,
                                                  )
                                                  .deleteSchoolEvent(evt.id);
                                              if (modalCtx.mounted) {
                                                setModalState(() {
                                                  isSubmitting = false;
                                                  if (editingEvent?.id ==
                                                      evt.id) {
                                                    resetToCreate(
                                                      activeDateStr,
                                                      ecs.classrooms,
                                                    );
                                                  }
                                                });
                                              }
                                              if (context.mounted) {
                                                showActionSnackBar(
                                                  context,
                                                  kind: ActionFeedbackKind.info,
                                                  message:
                                                      'Deleted "${evt.title}".',
                                                );
                                              }
                                            } catch (e) {
                                              if (modalCtx.mounted) {
                                                setModalState(() {
                                                  isSubmitting = false;
                                                  error =
                                                      'Could not delete event: $e';
                                                });
                                              }
                                            }
                                          },
                                  ),
                                ] else
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFF1F5F9),
                                      borderRadius: BorderRadius.circular(6),
                                      border: Border.all(
                                        color: const Color(0xFFCBD5E1),
                                      ),
                                    ),
                                    child: const Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.lock_outline,
                                          size: 12,
                                          color: Color(0xFF64748B),
                                        ),
                                        SizedBox(width: 3),
                                        Text(
                                          'Read-Only',
                                          style: TextStyle(
                                            fontSize: 10,
                                            fontWeight: FontWeight.w600,
                                            color: Color(0xFF64748B),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                            ),
                          );
                        }),
                        if (!isParent) const Divider(height: 20),
                      ] else if (isParent) ...[
                        Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Text(
                            'No school-wide or class events scheduled on $activeDateStr.',
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF64748B),
                            ),
                          ),
                        ),
                      ],
                      if (!isParent) ...[
                        Text(
                          editingEvent == null
                              ? (isTeacher
                                    ? 'Add Class Event on $activeDateStr'
                                    : 'Add Event on $activeDateStr')
                              : 'Editing "${editingEvent!.title}"',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: titleCtrl,
                          autofocus: editingEvent == null && dayEvents.isEmpty,
                          decoration: const InputDecoration(
                            labelText: 'Event Title *',
                            hintText:
                                'e.g. Science Exhibition / Mid-Term Break',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: schoolEventKinds.map((k) {
                            final selected = selectedKind == k.key;
                            final color = schoolEventKindColor(k.key);
                            return ChoiceChip(
                              avatar: Icon(
                                schoolEventKindIcon(k.key),
                                size: 15,
                                color: selected ? Colors.white : color,
                              ),
                              label: Text(
                                k.label,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: selected
                                      ? Colors.white
                                      : const Color(0xFF1E293B),
                                ),
                              ),
                              selected: selected,
                              selectedColor: color,
                              onSelected: isSubmitting
                                  ? null
                                  : (_) => setModalState(
                                      () => selectedKind = k.key,
                                    ),
                            );
                          }).toList(),
                        ),
                        const SizedBox(height: 10),
                        Builder(
                          builder: (ctx) {
                            final isCompactFields =
                                MediaQuery.sizeOf(modalCtx).width < 520;
                            final dateField = TextField(
                              controller: dateCtrl,
                              onChanged: (_) => setModalState(() {}),
                              decoration: InputDecoration(
                                labelText: 'Date (YYYY-MM-DD)',
                                border: const OutlineInputBorder(),
                                isDense: true,
                                suffixIcon: IconButton(
                                  tooltip: 'Pick Date',
                                  icon: const Icon(
                                    Icons.calendar_today_outlined,
                                    size: 16,
                                  ),
                                  onPressed: isSubmitting
                                      ? null
                                      : () async {
                                          final initial =
                                              parseCalendarDate(
                                                dateCtrl.text.trim(),
                                              ) ??
                                              date;
                                          final picked = await showDatePicker(
                                            context: modalCtx,
                                            initialDate: initial,
                                            firstDate: DateTime(2024, 1, 1),
                                            lastDate: DateTime(2032, 12, 31),
                                          );
                                          if (picked != null) {
                                            setModalState(() {
                                              dateCtrl.text =
                                                  formatCalendarDate(picked);
                                            });
                                          }
                                        },
                                ),
                              ),
                            );
                            final scopeItems = <DropdownMenuItem<String?>>[
                              if (isAdmin)
                                const DropdownMenuItem<String?>(
                                  value: null,
                                  child: Text('School-Wide (All)'),
                                ),
                              ...ecs.classrooms.map(
                                (c) => DropdownMenuItem<String?>(
                                  value: c.id,
                                  child: Text(
                                    c.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ];
                            final validSelectedScope =
                                ecs.classrooms.any(
                                  (c) => c.id == selectedClassroomId,
                                )
                                ? selectedClassroomId
                                : (isTeacher
                                      ? ecs.classrooms.firstOrNull?.id
                                      : null);
                            final scopeField = DropdownButtonFormField<String?>(
                              key: ValueKey((
                                'evt_scope',
                                validSelectedScope,
                                role.key,
                              )),
                              initialValue: validSelectedScope,
                              isExpanded: true,
                              decoration: InputDecoration(
                                labelText: isTeacher
                                    ? 'Target Classroom *'
                                    : 'Audience Scope',
                                border: const OutlineInputBorder(),
                                isDense: true,
                              ),
                              items: scopeItems,
                              onChanged: isSubmitting || scopeItems.isEmpty
                                  ? null
                                  : (v) => setModalState(
                                      () => selectedClassroomId = v,
                                    ),
                            );

                            if (isCompactFields) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  dateField,
                                  const SizedBox(height: 10),
                                  scopeField,
                                ],
                              );
                            }
                            return Row(
                              children: [
                                Expanded(child: dateField),
                                const SizedBox(width: 10),
                                Expanded(child: scopeField),
                              ],
                            );
                          },
                        ),
                        if (isTeacher && ecs.classrooms.isEmpty) ...[
                          const SizedBox(height: 8),
                          const Text(
                            'No classrooms exist yet. Ask an Admin to create a classroom before adding class events.',
                            style: TextStyle(
                              fontSize: 11,
                              color: Color(0xFFB45309),
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        TextField(
                          controller: descCtrl,
                          maxLines: 2,
                          decoration: const InputDecoration(
                            labelText: 'Description / Notes',
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ],
                      if (error != null) ...[
                        const SizedBox(height: 8),
                        Text(
                          error!,
                          style: const TextStyle(
                            color: Color(0xFFDC2626),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSubmitting
                      ? null
                      : () => Navigator.of(dialogCtx).pop(),
                  child: Text(isParent ? 'Close' : 'Done'),
                ),
                if (!isParent)
                  FilledButton.icon(
                    onPressed:
                        isSubmitting || (isTeacher && ecs.classrooms.isEmpty)
                        ? null
                        : () async {
                            final cleanTitle = titleCtrl.text.trim();
                            final cleanDate = dateCtrl.text.trim();
                            if (cleanTitle.isEmpty) {
                              setModalState(
                                () => error = 'Event title is required.',
                              );
                              return;
                            }
                            if (parseCalendarDate(cleanDate) == null) {
                              setModalState(
                                () => error = 'Enter date as YYYY-MM-DD.',
                              );
                              return;
                            }
                            if (isTeacher &&
                                (selectedClassroomId == null ||
                                    selectedClassroomId!.trim().isEmpty)) {
                              setModalState(
                                () => error =
                                    'Teachers must select a classroom for class-scoped events.',
                              );
                              return;
                            }
                            setModalState(() {
                              error = null;
                              isSubmitting = true;
                            });
                            try {
                              final wasEditing = editingEvent != null;
                              final entity = SchoolEventEntity(
                                id:
                                    editingEvent?.id ??
                                    'evt_${DateTime.now().millisecondsSinceEpoch}',
                                date: cleanDate,
                                title: cleanTitle,
                                description: descCtrl.text.trim(),
                                kind: selectedKind,
                                classroomId: selectedClassroomId,
                              );
                              await ref
                                  .read(schoolEcsProvider.notifier)
                                  .upsertSchoolEvent(entity);
                              setModalState(() {
                                isSubmitting = false;
                                resetToCreate(cleanDate, ecs.classrooms);
                              });
                              if (context.mounted) {
                                showActionSnackBar(
                                  context,
                                  kind: ActionFeedbackKind.success,
                                  message: wasEditing
                                      ? 'Updated "${entity.title}".'
                                      : 'Added "${entity.title}" on $cleanDate.',
                                );
                              }
                            } catch (e) {
                              setModalState(() {
                                isSubmitting = false;
                                error = 'Could not save event: $e';
                              });
                            }
                          },
                    icon: Icon(
                      editingEvent == null ? Icons.add : Icons.check,
                      size: 16,
                    ),
                    label: Text(
                      isSubmitting
                          ? 'Saving...'
                          : (editingEvent == null
                                ? 'Add Event'
                                : 'Save Changes'),
                    ),
                  ),
              ],
            );
          },
        );
      },
    ),
  );
}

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
    _visibleMonth = DateTime(
      widget.selectedDate.year,
      widget.selectedDate.month,
      1,
    );
    _rotateTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted || !_autoRotate) {
        return;
      }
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
      _visibleMonth = DateTime(
        widget.selectedDate.year,
        widget.selectedDate.month,
        1,
      );
    }
  }

  @override
  void dispose() {
    _rotateTimer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ecsState = ref.watch(schoolEcsProvider);
    final roleScopedEvents = visibleEventsForPortal(
      events: ecsState.schoolEvents,
      role: widget.role,
      learners: ecsState.learners,
      user: widget.user,
    );
    final filteredEvents = _kindFilter == 'all'
        ? roleScopedEvents
        : roleScopedEvents
              .where((e) => e.kind.toLowerCase() == _kindFilter)
              .toList();

    final dateStr = formatCalendarDate(widget.selectedDate);
    final selectedDayEvents = filteredEvents
        .where((e) => e.date == dateStr)
        .toList();
    final eventsByDate = <String, List<SchoolEventEntity>>{};
    for (final evt in filteredEvents) {
      eventsByDate.putIfAbsent(evt.date, () => []).add(evt);
    }

    final now = DateTime.now();
    final todayStr = formatCalendarDate(now);
    final upcomingEvents = filteredEvents
        .where((e) => e.date.compareTo(todayStr) >= 0)
        .toList();
    final spotlightPool = upcomingEvents.isNotEmpty
        ? upcomingEvents
        : filteredEvents;
    final pinnedEvent = _pinnedSpotlightEventId == null
        ? null
        : filteredEvents
              .where((e) => e.id == _pinnedSpotlightEventId)
              .firstOrNull;
    final activeSpotlight =
        pinnedEvent ??
        (spotlightPool.isEmpty
            ? null
            : spotlightPool[_spotlightIndex % spotlightPool.length]);

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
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
                  const Text(
                    'School Calendar & Events',
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  Text(
                    widget.role == PortalRole.admin
                        ? 'Click any date on the calendar to add, edit, or delete school & class events.'
                        : (widget.role == PortalRole.teacher
                              ? 'Click any date to view events or add/edit class-scoped events for your streams.'
                              : 'Click any date for a read-only day agenda, or watch the live switching event display.'),
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(
                        value: 'calendar',
                        icon: Icon(Icons.calendar_view_month, size: 15),
                        label: Text('Month'),
                      ),
                      ButtonSegment(
                        value: 'feed',
                        icon: Icon(Icons.view_agenda_outlined, size: 15),
                        label: Text('Upcoming'),
                      ),
                    ],
                    selected: {_displayMode},
                    onSelectionChanged: (s) =>
                        setState(() => _displayMode = s.first),
                  ),
                  FilledButton.icon(
                    onPressed: widget.isBusy
                        ? null
                        : () => showDayEventsCrudDialog(
                            context: context,
                            ref: ref,
                            date: widget.selectedDate,
                            role: widget.role,
                            user: widget.user,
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
                                ? 'Class Event ${dateStr.substring(5)}'
                                : 'Event on ${dateStr.substring(5)}'),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Live Event Switcher Display (prominent for Teachers & Parents, helpful for Admin too)
          _buildSpotlightSwitcher(
            context: context,
            spotlightPool: spotlightPool,
            activeEvent: activeSpotlight,
            classrooms: ecsState.classrooms,
            now: now,
          ),
          const SizedBox(height: 12),

          // Category Switch Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                ChoiceChip(
                  label: Text('All (${roleScopedEvents.length})'),
                  selected: _kindFilter == 'all',
                  onSelected: (_) => setState(() {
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
                  final selected = _kindFilter == k.key;
                  final color = schoolEventKindColor(k.key);
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      avatar: Icon(
                        schoolEventKindIcon(k.key),
                        size: 14,
                        color: selected ? Colors.white : color,
                      ),
                      label: Text('${k.label} ($count)'),
                      selected: selected,
                      selectedColor: color,
                      labelStyle: TextStyle(
                        fontSize: 12,
                        color: selected
                            ? Colors.white
                            : const Color(0xFF1E293B),
                      ),
                      onSelected: (_) => setState(() {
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
              now: now,
            )
          else ...[
            _buildMonthNavigator(now),
            const SizedBox(height: 8),
            _buildMonthGrid(
              context: context,
              eventsByDate: eventsByDate,
              spotlightPool: spotlightPool,
              todayStr: todayStr,
              selectedStr: dateStr,
            ),
            const Divider(height: 24),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    'Events on $dateStr (${selectedDayEvents.length})',
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF1E293B),
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: widget.isBusy
                      ? null
                      : () => showDayEventsCrudDialog(
                          context: context,
                          ref: ref,
                          date: widget.selectedDate,
                          role: widget.role,
                          user: widget.user,
                        ),
                  icon: Icon(
                    widget.role == PortalRole.parent
                        ? Icons.visibility_outlined
                        : Icons.edit_calendar_outlined,
                    size: 16,
                  ),
                  label: Text(
                    widget.role == PortalRole.admin
                        ? 'Manage Date'
                        : (widget.role == PortalRole.teacher
                              ? 'Class Events'
                              : 'View Date'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (selectedDayEvents.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  widget.role == PortalRole.admin
                      ? 'No events on $dateStr. Tap any date cell or "Manage Date" to add one.'
                      : (widget.role == PortalRole.teacher
                            ? 'No events on $dateStr. Tap any date cell or "Class Events" to add a class event.'
                            : 'No scheduled events or national holidays on this date.'),
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF64748B),
                    fontStyle: FontStyle.italic,
                  ),
                ),
              )
            else
              ...selectedDayEvents.map(
                (evt) => _buildEventRow(
                  context: context,
                  evt: evt,
                  classrooms: ecsState.classrooms,
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildSpotlightSwitcher({
    required BuildContext context,
    required List<SchoolEventEntity> spotlightPool,
    required SchoolEventEntity? activeEvent,
    required List<ClassroomEntity> classrooms,
    required DateTime now,
  }) {
    if (activeEvent == null) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFFF8FAFC),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE2E8F0)),
        ),
        child: const Text(
          'No events match the active filter yet.',
          style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
        ),
      );
    }

    final color = schoolEventKindColor(activeEvent.kind);
    final cls = activeEvent.classroomId == null
        ? null
        : classrooms.where((c) => c.id == activeEvent.classroomId).firstOrNull;
    final pinnedIdx = spotlightPool.indexWhere((e) => e.id == activeEvent.id);
    final idx = pinnedIdx >= 0
        ? pinnedIdx
        : (_spotlightIndex % spotlightPool.length);
    final countdown = relativeEventCountdown(activeEvent.date, now);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [color.withValues(alpha: 0.10), const Color(0xFFF8FAFC)],
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
        ),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.campaign_outlined, size: 16, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  pinnedIdx >= 0
                      ? 'Live Event Display · ${idx + 1} of ${spotlightPool.length}'
                      : 'Live Event Display · Selected Date',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: color,
                  ),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => setState(() => _autoRotate = !_autoRotate),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: _autoRotate
                        ? color.withValues(alpha: 0.16)
                        : const Color(0xFFE2E8F0),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _autoRotate
                            ? Icons.pause_circle_outline
                            : Icons.play_circle_outline,
                        size: 13,
                        color: _autoRotate ? color : const Color(0xFF475569),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _autoRotate ? 'Auto-Switch' : 'Paused',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: _autoRotate ? color : const Color(0xFF475569),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 4),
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
                        _spotlightIndex = (idx + 1) % spotlightPool.length;
                      }),
                icon: const Icon(Icons.chevron_right, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 6),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 280),
            child: InkWell(
              key: ValueKey(activeEvent.id),
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                final dt = parseCalendarDate(activeEvent.date);
                if (dt != null) {
                  widget.onDateSelected(dt);
                }
              },
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(9),
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      schoolEventKindIcon(activeEvent.kind),
                      color: Colors.white,
                      size: 18,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              activeEvent.title,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: Color(0xFF0F172A),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: color.withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '${activeEvent.date} · $countdown',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: color,
                                ),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFE2E8F0),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                cls?.name ?? 'School-Wide',
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF334155),
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (activeEvent.description.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            activeEvent.description,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF475569),
                            ),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (spotlightPool.length > 1) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: List.generate(spotlightPool.length, (i) {
                final isCurrent = pinnedIdx >= 0 && i == idx;
                final dotColor = schoolEventKindColor(spotlightPool[i].kind);
                return InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () => setState(() {
                    _pinnedSpotlightEventId = null;
                    _spotlightIndex = i;
                  }),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 200),
                    height: 7,
                    width: isCurrent ? 22 : 7,
                    decoration: BoxDecoration(
                      color: isCurrent
                          ? dotColor
                          : dotColor.withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                );
              }),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildMonthNavigator(DateTime now) {
    final monthLabel =
        '${_monthNames[_visibleMonth.month - 1]} ${_visibleMonth.year}';
    return Row(
      children: [
        IconButton(
          tooltip: 'Previous Month',
          onPressed: () => setState(() {
            _visibleMonth = DateTime(
              _visibleMonth.year,
              _visibleMonth.month - 1,
              1,
            );
          }),
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
          child: Text(
            monthLabel,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: Color(0xFF0F172A),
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
            _visibleMonth = DateTime(
              _visibleMonth.year,
              _visibleMonth.month + 1,
              1,
            );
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
  }) {
    final firstWeekdayOffset = _visibleMonth.weekday % 7; // Sun=0..Sat=6
    final daysInMonth = DateUtils.getDaysInMonth(
      _visibleMonth.year,
      _visibleMonth.month,
    );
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
                            fontWeight: FontWeight.w700,
                            color: const Color(0xFF64748B),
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
                childAspectRatio: isNarrow ? 0.88 : 1.05,
              ),
              itemBuilder: (ctx, index) {
                final dayNum = index - firstWeekdayOffset + 1;
                if (dayNum < 1 || dayNum > daysInMonth) {
                  return const SizedBox.shrink();
                }
                final cellDate = DateTime(
                  _visibleMonth.year,
                  _visibleMonth.month,
                  dayNum,
                );
                final cellStr = formatCalendarDate(cellDate);
                final dayEvents = eventsByDate[cellStr] ?? const [];
                final isSelected = cellStr == selectedStr;
                final isToday = cellStr == todayStr;

                return InkWell(
                  borderRadius: BorderRadius.circular(10),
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
                    showDayEventsCrudDialog(
                      context: context,
                      ref: ref,
                      date: cellDate,
                      role: widget.role,
                      user: widget.user,
                    );
                  },
                  child: Container(
                    padding: EdgeInsets.all(isNarrow ? 2 : 4),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFF2563EB).withValues(alpha: 0.12)
                          : (dayEvents.isNotEmpty
                                ? schoolEventKindColor(
                                    dayEvents.first.kind,
                                  ).withValues(alpha: 0.06)
                                : const Color(0xFFF8FAFC)),
                      borderRadius: BorderRadius.circular(isNarrow ? 8 : 10),
                      border: Border.all(
                        color: isSelected
                            ? const Color(0xFF2563EB)
                            : (isToday
                                  ? const Color(0xFF0EA5E9)
                                  : const Color(0xFFE2E8F0)),
                        width: isSelected || isToday ? 1.6 : 1.0,
                      ),
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                '$dayNum',
                                overflow: TextOverflow.clip,
                                softWrap: false,
                                style: TextStyle(
                                  fontSize: isNarrow ? 10.5 : 12,
                                  fontWeight: isSelected || isToday
                                      ? FontWeight.w800
                                      : FontWeight.w600,
                                  color: isSelected
                                      ? const Color(0xFF1D4ED8)
                                      : const Color(0xFF0F172A),
                                ),
                              ),
                            ),
                            if (dayEvents.isNotEmpty && !isNarrow)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 1,
                                ),
                                decoration: BoxDecoration(
                                  color: schoolEventKindColor(
                                    dayEvents.first.kind,
                                  ),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  '${dayEvents.length}',
                                  style: const TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.w700,
                                    color: Colors.white,
                                  ),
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
                                    width: isNarrow ? 4.5 : 6.0,
                                    height: isNarrow ? 4.5 : 6.0,
                                    decoration: BoxDecoration(
                                      color: schoolEventKindColor(evt.kind),
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                )
                                .toList(),
                          )
                        else
                          SizedBox(height: isNarrow ? 4.5 : 6.0),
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
    required DateTime now,
  }) {
    if (events.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 16),
        child: Center(
          child: Text(
            'No school events found for this filter.',
            style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
          ),
        ),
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
              showDateAndCountdown: true,
              now: now,
            ),
          )
          .toList(),
    );
  }

  Widget _buildEventRow({
    required BuildContext context,
    required SchoolEventEntity evt,
    required List<ClassroomEntity> classrooms,
    bool showDateAndCountdown = false,
    DateTime? now,
  }) {
    final color = schoolEventKindColor(evt.kind);
    final cls = evt.classroomId == null
        ? null
        : classrooms.where((c) => c.id == evt.classroomId).firstOrNull;
    final countdown = showDateAndCountdown && now != null
        ? relativeEventCountdown(evt.date, now)
        : null;

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: Icon(
              schoolEventKindIcon(evt.kind),
              color: Colors.white,
              size: 16,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      evt.title,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF0F172A),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: color.withValues(alpha: 0.2),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        evt.kind.toUpperCase(),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                          color: color,
                        ),
                      ),
                    ),
                    if (cls != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFE2E8F0),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          cls.name,
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF334155),
                          ),
                        ),
                      ),
                    if (showDateAndCountdown)
                      Text(
                        '${evt.date}${countdown != null ? ' ($countdown)' : ''}',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: color,
                        ),
                      ),
                  ],
                ),
                if (evt.description.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    evt.description,
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF475569),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (widget.role == PortalRole.admin ||
              (widget.role == PortalRole.teacher &&
                  evt.classroomId != null &&
                  evt.classroomId!.trim().isNotEmpty)) ...[
            const SizedBox(width: 8),
            IconButton(
              tooltip: 'Edit Event',
              icon: const Icon(Icons.edit_outlined, size: 18),
              onPressed: widget.isBusy
                  ? null
                  : () => showDayEventsCrudDialog(
                      context: context,
                      ref: ref,
                      date: parseCalendarDate(evt.date) ?? widget.selectedDate,
                      role: widget.role,
                      user: widget.user,
                      initialEditingEvent: evt,
                    ),
            ),
            IconButton(
              tooltip: 'Delete Event',
              icon: const Icon(
                Icons.delete_outline,
                size: 18,
                color: Colors.red,
              ),
              onPressed: widget.isBusy
                  ? null
                  : () => widget.onRunLocked(() async {
                      await ref
                          .read(schoolEcsProvider.notifier)
                          .deleteSchoolEvent(evt.id);
                      if (!context.mounted) {
                        return;
                      }
                      showActionSnackBar(
                        context,
                        kind: ActionFeedbackKind.info,
                        message: 'Removed event "${evt.title}".',
                      );
                    }),
            ),
          ] else if (widget.role == PortalRole.teacher) ...[
            const SizedBox(width: 8),
            const Tooltip(
              message: 'School-wide event (Admin only)',
              child: Icon(
                Icons.lock_outline,
                size: 16,
                color: Color(0xFF64748B),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
