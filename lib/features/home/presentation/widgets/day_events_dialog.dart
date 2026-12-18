import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/ecs/ecs_providers.dart';
import '../../../../core/ecs/school_entity.dart';
import '../../../../core/ecs/teacher_scope.dart';
import '../../../../core/widgets/action_feedback.dart';
import '../../../auth/domain/auth_user.dart';
import '../../domain/school_event.dart';
import 'school_event_style.dart';

/// Opens a calm role-scoped Day modal when clicking any calendar date.
/// Admin & Teacher get a 2-tab workspace (Day Events / Add or Edit Event);
/// Parents get a clean read-only agenda view.
Future<void> showDayEventsCrudDialog({
  required BuildContext context,
  required WidgetRef ref,
  required DateTime date,
  required PortalRole role,
  AuthUser? user,
  SchoolEventEntity? initialEditingEvent,
  int initialTabIndex = 0,
}) async {
  await showDialog<void>(
    context: context,
    builder: (dialogCtx) => _DayEventsDialog(
      hostContext: context,
      date: date,
      role: role,
      user: user,
      initialEditingEvent: initialEditingEvent,
      initialTabIndex: initialTabIndex,
    ),
  );
}

class _DayEventsDialog extends ConsumerStatefulWidget {
  const _DayEventsDialog({
    required this.hostContext,
    required this.date,
    required this.role,
    this.user,
    this.initialEditingEvent,
    this.initialTabIndex = 0,
  });

  final BuildContext hostContext;
  final DateTime date;
  final PortalRole role;
  final AuthUser? user;
  final SchoolEventEntity? initialEditingEvent;
  final int initialTabIndex;

  @override
  ConsumerState<_DayEventsDialog> createState() => _DayEventsDialogState();
}

class _DayEventsDialogState extends ConsumerState<_DayEventsDialog>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  late final TextEditingController _titleCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _dateCtrl;

  SchoolEventEntity? _editingEvent;
  String _selectedKind = 'event';
  String? _selectedClassroomId;
  bool _isSubmitting = false;
  String? _error;

  bool get _isAdmin => widget.role == PortalRole.admin;
  bool get _isTeacher => widget.role == PortalRole.teacher;
  bool get _canManage => _isAdmin || _isTeacher;

  bool _canEditEvent(SchoolEventEntity evt, [TeacherScope? scope]) {
    if (_isAdmin) return true;
    if (_isTeacher) {
      return evt.classroomId != null &&
          evt.classroomId!.trim().isNotEmpty &&
          (scope == null || scope.canViewClassroom(evt.classroomId));
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    final initialState = ref.read(schoolEcsProvider);
    final initialScope = TeacherScope.resolve(
      initialState,
      role: widget.role,
      user: widget.user,
    );
    final defaultTeacherClassId =
        initialScope.visibleClassrooms(initialState).firstOrNull?.id;
    final initialEvt = widget.initialEditingEvent != null &&
            _canEditEvent(widget.initialEditingEvent!, initialScope)
        ? widget.initialEditingEvent
        : null;

    _editingEvent = initialEvt;
    _titleCtrl = TextEditingController(text: initialEvt?.title ?? '');
    _descCtrl = TextEditingController(text: initialEvt?.description ?? '');
    _dateCtrl = TextEditingController(
      text: initialEvt?.date ?? formatCalendarDate(widget.date),
    );
    _selectedKind = initialEvt?.kind ?? 'event';
    _selectedClassroomId =
        initialEvt?.classroomId ?? (_isTeacher ? defaultTeacherClassId : null);

    final startTab = _canManage
        ? ((initialEvt != null || widget.initialTabIndex == 1) ? 1 : 0)
        : 0;
    _tabController = TabController(
      length: _canManage ? 2 : 1,
      vsync: this,
      initialIndex: startTab,
    );
    _tabController.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    _titleCtrl.dispose();
    _descCtrl.dispose();
    _dateCtrl.dispose();
    super.dispose();
  }

  void _loadForEdit(SchoolEventEntity evt) {
    if (!_canEditEvent(evt)) return;
    setState(() {
      _editingEvent = evt;
      _titleCtrl.text = evt.title;
      _descCtrl.text = evt.description;
      _dateCtrl.text = evt.date;
      _selectedKind = evt.kind;
      _selectedClassroomId = evt.classroomId;
      _error = null;
    });
    _tabController.animateTo(1);
  }

  void _resetToCreate(String defaultDate, List<ClassroomEntity> classrooms) {
    setState(() {
      _editingEvent = null;
      _titleCtrl.clear();
      _descCtrl.clear();
      _dateCtrl.text = defaultDate;
      _selectedKind = 'event';
      _selectedClassroomId = _isTeacher ? classrooms.firstOrNull?.id : null;
      _error = null;
    });
  }

  Future<void> _deleteEvent(
    SchoolEventEntity evt,
    String activeDateStr,
    List<ClassroomEntity> classrooms,
  ) async {
    setState(() {
      _error = null;
      _isSubmitting = true;
    });
    try {
      await ref.read(schoolEcsProvider.notifier).deleteSchoolEvent(evt.id);
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        if (_editingEvent?.id == evt.id) {
          _editingEvent = null;
          _titleCtrl.clear();
          _descCtrl.clear();
          _dateCtrl.text = activeDateStr;
          _selectedKind = 'event';
          _selectedClassroomId = _isTeacher ? classrooms.firstOrNull?.id : null;
        }
      });
      if (widget.hostContext.mounted) {
        showActionSnackBar(
          widget.hostContext,
          kind: ActionFeedbackKind.info,
          message: 'Deleted "${evt.title}".',
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _error = 'Could not delete event: $e';
      });
    }
  }

  Future<void> _saveEvent(List<ClassroomEntity> classrooms) async {
    final cleanTitle = _titleCtrl.text.trim();
    final cleanDate = _dateCtrl.text.trim();
    if (cleanTitle.isEmpty) {
      setState(() => _error = 'Event title is required.');
      return;
    }
    if (parseCalendarDate(cleanDate) == null) {
      setState(() => _error = 'Enter date as YYYY-MM-DD.');
      return;
    }
    if (_isTeacher &&
        (_selectedClassroomId == null ||
            _selectedClassroomId!.trim().isEmpty)) {
      setState(
        () => _error =
            'Teachers must select a classroom for class-scoped events.',
      );
      return;
    }

    setState(() {
      _error = null;
      _isSubmitting = true;
    });

    try {
      final wasEditing = _editingEvent != null;
      final clsGrade = _selectedClassroomId == null
          ? null
          : classrooms
              .where((c) => c.id == _selectedClassroomId)
              .firstOrNull
              ?.gradeLevel;
      final entity = SchoolEventEntity(
        id: _editingEvent?.id ??
            'evt_${DateTime.now().millisecondsSinceEpoch}',
        date: cleanDate,
        title: cleanTitle,
        description: _descCtrl.text.trim(),
        kind: _selectedKind,
        classroomId: _selectedClassroomId,
        academicYear: cleanDate.length >= 4
            ? cleanDate.substring(0, 4)
            : ref.read(schoolEcsProvider).activeAcademicYear,
        gradeLevel: _editingEvent?.gradeLevel ?? clsGrade,
      );
      await ref.read(schoolEcsProvider.notifier).upsertSchoolEvent(entity);
      if (!mounted) return;
      _resetToCreate(cleanDate, classrooms);
      setState(() => _isSubmitting = false);
      _tabController.animateTo(0);

      if (widget.hostContext.mounted) {
        showActionSnackBar(
          widget.hostContext,
          kind: ActionFeedbackKind.success,
          message: wasEditing
              ? 'Updated "${entity.title}".'
              : 'Added "${entity.title}" on $cleanDate.',
        );
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isSubmitting = false;
        _error = 'Could not save event: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final ecs = ref.watch(schoolEcsProvider);
    final scope = TeacherScope.resolve(
      ecs,
      role: widget.role,
      user: widget.user,
    );
    final visibleClassrooms = scope.visibleClassrooms(ecs);
    final activeDateStr = _dateCtrl.text.trim().isNotEmpty
        ? _dateCtrl.text.trim()
        : formatCalendarDate(widget.date);

    final scopedAllEvents = visibleEventsForPortal(
      events: ecs.activeYearSchoolEvents,
      role: widget.role,
      learners: [
        ...ecs.activeLearners,
        if (widget.role == PortalRole.parent)
          for (final id in widget.user?.linkedLearnerIds ?? const <String>[])
            if (ecs.findExitedLearnerById(id) != null)
              ecs.findExitedLearnerById(id)!.learner,
      ],
      user: widget.user,
      allowedClassroomIds: _isTeacher ? scope.homeroomClassroomIds : null,
    );
    final dayEvents =
        scopedAllEvents.where((e) => e.date == activeDateStr).toList();

    if (_isTeacher &&
        (_selectedClassroomId == null ||
            !visibleClassrooms.any((c) => c.id == _selectedClassroomId))) {
      _selectedClassroomId = visibleClassrooms.firstOrNull?.id;
    }

    final size = MediaQuery.sizeOf(context);
    final dialogWidth = (size.width - 40).clamp(300.0, 520.0);
    final maxBodyHeight = (size.height * 0.56).clamp(240.0, 480.0);

    return Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.border),
      ),
      child: SizedBox(
        width: dialogWidth,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Clean Header
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 12, 12),
              child: Row(
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: p.surfaceMuted,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: p.border),
                    ),
                    child: Icon(
                      Icons.calendar_month_outlined,
                      size: 17,
                      color: p.primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _canManage
                              ? 'Schedule · $activeDateStr'
                              : 'Day Agenda · $activeDateStr',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _isAdmin
                              ? 'Inspect scheduled events or switch tabs to add one.'
                              : (_isTeacher
                                  ? 'Manage class events or view school-wide notices.'
                                  : 'Read-only schedule for school and linked classes.'),
                          style: TextStyle(
                            fontSize: 11.5,
                            color: p.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed:
                        _isSubmitting ? null : () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close, size: 18),
                  ),
                ],
              ),
            ),

            // 2-Tab Navigation Bar for Admin & Teacher
            if (_canManage) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: p.surfaceMuted,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: _DialogTabButton(
                          label: 'Day Events (${dayEvents.length})',
                          icon: Icons.view_agenda_outlined,
                          selected: _tabController.index == 0,
                          onTap: _isSubmitting
                              ? null
                              : () => _tabController.animateTo(0),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: _DialogTabButton(
                          label: _editingEvent != null
                              ? 'Edit Event'
                              : 'Add Event',
                          icon: _editingEvent != null
                              ? Icons.edit_outlined
                              : Icons.add,
                          selected: _tabController.index == 1,
                          onTap: _isSubmitting
                              ? null
                              : () => _tabController.animateTo(1),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],

            Divider(height: 1, color: p.divider),

            // Scrollable Body scoped cleanly within maxBodyHeight
            ConstrainedBox(
              constraints: BoxConstraints(maxHeight: maxBodyHeight),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                child: (!_canManage || _tabController.index == 0)
                    ? _buildDayEventsTab(
                        p: p,
                        dayEvents: dayEvents,
                        classrooms: visibleClassrooms,
                        scope: scope,
                        activeDateStr: activeDateStr,
                      )
                    : _buildEventFormTab(
                        p: p,
                        classrooms: visibleClassrooms,
                        activeDateStr: activeDateStr,
                      ),
              ),
            ),

            if (_error != null) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: p.dangerSoftBg,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: p.dangerBorder),
                  ),
                  child: Text(
                    _error!,
                    style: TextStyle(color: p.danger, fontSize: 12),
                  ),
                ),
              ),
            ],

            Divider(height: 1, color: p.divider),

            // Footer Actions
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 14),
              child: _buildFooter(
                p: p,
                classrooms: visibleClassrooms,
                activeDateStr: activeDateStr,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildDayEventsTab({
    required ScholaPalette p,
    required List<SchoolEventEntity> dayEvents,
    required List<ClassroomEntity> classrooms,
    required TeacherScope scope,
    required String activeDateStr,
  }) {
    if (dayEvents.isEmpty) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
        decoration: BoxDecoration(
          color: p.surfaceSubtle,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: p.border),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.event_note_outlined, size: 24, color: p.textMuted),
            const SizedBox(height: 8),
            Text(
              'No events on $activeDateStr',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              _canManage
                  ? 'Nothing scheduled for this date yet.'
                  : 'No school-wide or class events scheduled for this day.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12, color: p.textMuted),
            ),
            if (_canManage) ...[
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: _isSubmitting
                    ? null
                    : () {
                        _resetToCreate(activeDateStr, classrooms);
                        _tabController.animateTo(1);
                      },
                icon: const Icon(Icons.add, size: 15),
                label: const Text('Add Event on This Date'),
              ),
            ],
          ],
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: dayEvents.map((evt) {
        final color = schoolEventKindColor(evt.kind);
        final editable = _canEditEvent(evt, scope);
        final isEditingThis = _editingEvent?.id == evt.id;
        final clsName = evt.classroomId == null
            ? 'School-Wide'
            : classrooms
                    .where((c) => c.id == evt.classroomId)
                    .firstOrNull
                    ?.name ??
                evt.classroomId!;

        return Container(
          margin: const EdgeInsets.only(bottom: 8),
          decoration: BoxDecoration(
            color: isEditingThis ? p.primarySoftBg : p.surfaceSubtle,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: isEditingThis ? p.primarySoftBorder : p.border,
            ),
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
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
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
                              const SizedBox(height: 3),
                              Text(
                                '${schoolEventKindLabel(evt.kind)} · $clsName',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: p.textMuted,
                                ),
                              ),
                              if (evt.description.isNotEmpty) ...[
                                const SizedBox(height: 5),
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
                          IconButton(
                            tooltip: 'Edit Event',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.edit_outlined,
                              size: 16,
                              color: p.textSecondary,
                            ),
                            onPressed: _isSubmitting
                                ? null
                                : () => _loadForEdit(evt),
                          ),
                          IconButton(
                            tooltip: 'Delete Event',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.delete_outline,
                              size: 16,
                              color: p.danger,
                            ),
                            onPressed: _isSubmitting
                                ? null
                                : () => _deleteEvent(
                                      evt,
                                      activeDateStr,
                                      classrooms,
                                    ),
                          ),
                        ] else if (_isTeacher) ...[
                          Padding(
                            padding: const EdgeInsets.only(top: 4, left: 6),
                            child: Tooltip(
                              message: 'School-wide notice (Admin only)',
                              child: Icon(
                                Icons.lock_outline,
                                size: 15,
                                color: p.textMuted,
                              ),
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
      }).toList(),
    );
  }

  Widget _buildEventFormTab({
    required ScholaPalette p,
    required List<ClassroomEntity> classrooms,
    required String activeDateStr,
  }) {
    final isCompactFields = MediaQuery.sizeOf(context).width < 480;

    final kindField = DropdownButtonFormField<String>(
      key: ValueKey(('evt_kind', _selectedKind)),
      initialValue: schoolEventKinds.any((k) => k.key == _selectedKind)
          ? _selectedKind
          : 'event',
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Category'),
      items: schoolEventKinds
          .map(
            (k) => DropdownMenuItem<String>(
              value: k.key,
              child: Row(
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      color: schoolEventKindColor(k.key),
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      k.label,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ],
              ),
            ),
          )
          .toList(),
      onChanged: _isSubmitting
          ? null
          : (v) {
              if (v != null) setState(() => _selectedKind = v);
            },
    );

    final dateField = TextField(
      controller: _dateCtrl,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        labelText: 'Date (YYYY-MM-DD)',
        suffixIcon: IconButton(
          tooltip: 'Pick Date',
          icon: const Icon(Icons.calendar_today_outlined, size: 16),
          onPressed: _isSubmitting
              ? null
              : () async {
                  final initial =
                      parseCalendarDate(_dateCtrl.text.trim()) ?? widget.date;
                  final picked = await showDatePicker(
                    context: context,
                    initialDate: initial,
                    firstDate: DateTime(2024, 1, 1),
                    lastDate: DateTime(2032, 12, 31),
                  );
                  if (picked != null && mounted) {
                    setState(() {
                      _dateCtrl.text = formatCalendarDate(picked);
                    });
                  }
                },
        ),
      ),
    );

    final scopeItems = <DropdownMenuItem<String?>>[
      if (_isAdmin)
        const DropdownMenuItem<String?>(
          value: null,
          child: Text('School-Wide (All)'),
        ),
      ...classrooms.map(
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
        classrooms.any((c) => c.id == _selectedClassroomId)
            ? _selectedClassroomId
            : (_isTeacher ? classrooms.firstOrNull?.id : null);

    final scopeField = DropdownButtonFormField<String?>(
      key: ValueKey(('evt_scope', validSelectedScope, widget.role.key)),
      initialValue: validSelectedScope,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: _isTeacher ? 'Target Classroom *' : 'Audience Scope',
      ),
      items: scopeItems,
      onChanged: _isSubmitting || scopeItems.isEmpty
          ? null
          : (v) => setState(() => _selectedClassroomId = v),
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_editingEvent != null) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: p.primarySoftBg,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: p.primarySoftBorder),
            ),
            child: Row(
              children: [
                Icon(Icons.edit_outlined, size: 15, color: p.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Editing "${_editingEvent!.title}"',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: p.primary,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _isSubmitting
                      ? null
                      : () => _resetToCreate(activeDateStr, classrooms),
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text('New Instead', style: TextStyle(fontSize: 11.5)),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        TextField(
          controller: _titleCtrl,
          decoration: const InputDecoration(
            labelText: 'Event Title *',
            hintText: 'e.g. Science Exhibition or Mid-Term Break',
          ),
        ),
        const SizedBox(height: 12),
        if (isCompactFields) ...[
          kindField,
          const SizedBox(height: 12),
          dateField,
        ] else
          Row(
            children: [
              Expanded(child: kindField),
              const SizedBox(width: 10),
              Expanded(child: dateField),
            ],
          ),
        const SizedBox(height: 12),
        scopeField,
        if (_isTeacher && classrooms.isEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'No homeroom stream is assigned to your teacher profile yet. Ask an Admin to assign a homeroom stream before adding class events.',
            style: TextStyle(fontSize: 11.5, color: p.warning),
          ),
        ],
        const SizedBox(height: 12),
        TextField(
          controller: _descCtrl,
          maxLines: 2,
          decoration: const InputDecoration(
            labelText: 'Notes (Optional)',
            hintText: 'Time, venue, or preparation details',
          ),
        ),
      ],
    );
  }

  Widget _buildFooter({
    required ScholaPalette p,
    required List<ClassroomEntity> classrooms,
    required String activeDateStr,
  }) {
    if (!_canManage) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      );
    }

    if (_tabController.index == 0) {
      return Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          TextButton(
            onPressed: _isSubmitting ? null : () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: _isSubmitting
                ? null
                : () {
                    _resetToCreate(activeDateStr, classrooms);
                    _tabController.animateTo(1);
                  },
            icon: const Icon(Icons.add, size: 16),
            label: Text(_isTeacher ? 'Add Class Event' : 'Add Event'),
          ),
        ],
      );
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        TextButton(
          onPressed: _isSubmitting
              ? null
              : () {
                  if (_editingEvent != null) {
                    _resetToCreate(activeDateStr, classrooms);
                    _tabController.animateTo(0);
                  } else {
                    _tabController.animateTo(0);
                  }
                },
          child: Text(_editingEvent != null ? 'Cancel Edit' : 'Back to List'),
        ),
        FilledButton.icon(
          onPressed:
              _isSubmitting || (_isTeacher && classrooms.isEmpty)
                  ? null
                  : () => _saveEvent(classrooms),
          icon: Icon(
            _editingEvent == null ? Icons.add : Icons.check,
            size: 16,
          ),
          label: Text(
            _isSubmitting
                ? 'Saving...'
                : (_editingEvent == null ? 'Save Event' : 'Save Changes'),
          ),
        ),
      ],
    );
  }
}

class _DialogTabButton extends StatelessWidget {
  const _DialogTabButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    return Material(
      color: selected ? p.surface : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        borderRadius: BorderRadius.circular(7),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: selected
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: p.border),
                )
              : null,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                icon,
                size: 14,
                color: selected ? p.primary : p.textSecondary,
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                    color: selected ? p.primary : p.textSecondary,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
