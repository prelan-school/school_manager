import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/ecs/ecs_providers.dart';
import '../../../../core/ecs/school_entity.dart';
import '../../../../core/ecs/teacher_scope.dart';
import '../../../../core/widgets/action_feedback.dart';
import '../../../auth/domain/auth_user.dart';
import '../../domain/timetable_slot.dart';
import 'timetable_dialogs.dart';

class TimetableAllClassesMatrix extends ConsumerWidget {
  const TimetableAllClassesMatrix({
    super.key,
    required this.p,
    required this.ecs,
    required this.isAdmin,
    required this.defaultClassroomId,
    required this.onClassroomSelected,
  });

  final ScholaPalette p;
  final SchoolEcsState ecs;
  final bool isAdmin;
  final String defaultClassroomId;
  final ValueChanged<String> onClassroomSelected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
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
                                    if (context.mounted) {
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
                                onPressed: () => showTimetableSlotEditorDialog(
                                    context,
                                    ref,
                                    defaultClassroomId: defaultClassroomId,
                                    onClassroomSelected: onClassroomSelected,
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
                                onTap: () => showTimetableSlotDialog(
                                  context,
                                  ref,
                                  sl,
                                  isAdmin ? PortalRole.admin : PortalRole.teacher,
                                  defaultClassroomId: defaultClassroomId,
                                  onClassroomSelected: onClassroomSelected,
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 3),
                                  child: Text(
                                    !sl.isTeachingBlock
                                        ? 'P${sl.period} (${sl.timeRange}) · ${sl.displayTitle}${sl.room.trim().isNotEmpty ? ' · ${sl.room.trim()}' : ''}'
                                        : 'P${sl.period} (${sl.timeRange}) · ${subj?.code ?? ''} · ${tch?.name ?? ''} · ${sl.room}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: sl.isTeachingBlock
                                          ? FontWeight.w400
                                          : FontWeight.w600,
                                      color: sl.isTeachingBlock
                                          ? p.textSecondary
                                          : p.warning,
                                    ),
                                  ),
                                ),
                              );
                            }),
                            if (isAdmin)
                              TextButton.icon(
                                onPressed: () => showTimetableSlotEditorDialog(
                                    context,
                                    ref,
                                    defaultClassroomId: defaultClassroomId,
                                    onClassroomSelected: onClassroomSelected,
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

}

class TimetableTeacherCoverageTable extends ConsumerWidget {
  const TimetableTeacherCoverageTable({
    super.key,
    required this.p,
    required this.ecs,
    required this.user,
    required this.role,
    required this.scope,
    required this.selectedTeacherId,
    required this.onTeacherSelected,
    required this.matrixSubjectFilter,
    required this.onMatrixSubjectFilterChanged,
    required this.matrixShowAllClasses,
    required this.onMatrixShowAllClassesChanged,
    required this.defaultClassroomId,
    required this.onClassroomSelected,
  });

  final ScholaPalette p;
  final SchoolEcsState ecs;
  final AuthUser? user;
  final PortalRole role;
  final TeacherScope scope;
  final String? selectedTeacherId;
  final ValueChanged<String?> onTeacherSelected;
  final String matrixSubjectFilter;
  final ValueChanged<String> onMatrixSubjectFilterChanged;
  final bool matrixShowAllClasses;
  final ValueChanged<bool> onMatrixShowAllClassesChanged;
  final String defaultClassroomId;
  final ValueChanged<String> onClassroomSelected;

  TeacherEntity? _resolveAdminMatrixTeacher(
    SchoolEcsState ecs,
    AuthUser? user,
  ) {
    if (ecs.teachers.isEmpty) return null;
    if (selectedTeacherId != null) {
      final picked =
          ecs.teachers.where((t) => t.id == selectedTeacherId).firstOrNull;
      if (picked != null) return picked;
    }
    return ecs.teachers.first;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAdmin = role == PortalRole.admin;
    final isTeacher = role == PortalRole.teacher;
    if (isTeacher && !scope.hasTeacherProfile) {
      return const ScholaEmptyState(
        icon: Icons.badge_outlined,
        title: 'No Teacher Profile Linked',
        message:
            'Your account is not linked to a teacher profile yet. Ask your administrator to map your staff record so your timetable appears here.',
      );
    }

    final teacher =
        isTeacher ? scope.teacher : _resolveAdminMatrixTeacher(ecs, user);
    final teacherIds = <String>{
      if (isTeacher) ...scope.teacherIds,
      if (!isTeacher && teacher != null) teacher.id,
    };

    final days = [...ecs.scheduleDays]
      ..sort((a, b) => a.order.compareTo(b.order));
    final allClassrooms = sortClassroomsByGrade(ecs.classrooms);
    final subjectById = {for (final s in ecs.subjects) s.id: s};

    final allTeacherSlots = ecs.activeYearTimetableSlots
        .where((s) => s.isTeachingBlock && teacherIds.any(s.involvesTeacher))
        .toList();

    final coveredSubjectIds = <String>{
      if (teacher != null) ...teacher.subjectIds,
      for (final s in allTeacherSlots) s.subjectId,
    };
    final teacherSubjects = ecs.subjects
        .where((s) => coveredSubjectIds.contains(s.id))
        .toList()
      ..sort((a, b) => a.code.compareTo(b.code));

    final effectiveSubjectFilter = (matrixSubjectFilter != 'ALL' &&
            teacherSubjects.any((s) => s.id == matrixSubjectFilter))
        ? matrixSubjectFilter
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
    };

    final visibleClassrooms = isTeacher
        ? allClassrooms
            .where((c) => assignedClassroomIds.contains(c.id))
            .toList()
        : ((matrixShowAllClasses || assignedClassroomIds.isEmpty)
            ? allClassrooms
            : allClassrooms
                .where((c) => assignedClassroomIds.contains(c.id))
                .toList());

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
                            onTeacherSelected(nextId);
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
                            onMatrixSubjectFilterChanged('ALL'),
                      ),
                      for (final subj in teacherSubjects)
                        ChoiceChip(
                          label: Text('${subj.code} · ${subj.name}'),
                          selected: effectiveSubjectFilter == subj.id,
                          selectedColor: p.successSoftBg,
                          onSelected: (_) =>
                              onMatrixSubjectFilterChanged(subj.id),
                        ),
                    ],
                  ),
                  if (isAdmin &&
                      assignedClassroomIds.isNotEmpty &&
                      assignedClassroomIds.length < allClassrooms.length)
                    ScholaSegmentedSwitch<bool>(
                      compact: true,
                      selected: matrixShowAllClasses,
                      onChanged: (showAll) =>
                          onMatrixShowAllClassesChanged(showAll),
                      options: [
                        ScholaSegmentOption(
                          value: false,
                          label:
                              'Teacher Classes (${assignedClassroomIds.length})',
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
                                  context: context,
                                  ref: ref,
                                  p: p,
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
                                  defaultClassroomId: defaultClassroomId,
                                  onClassroomSelected: onClassroomSelected,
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
  required BuildContext context,
  required WidgetRef ref,
  required ScholaPalette p,
  required PortalRole role,
  required ClassroomEntity cls,
  required ScheduleDayEntity day,
  required bool isHomeroom,
  required List<TimetableSlotEntity> daySlots,
  required Map<String, SubjectEntity> subjectById,
  required String defaultClassroomId,
  required ValueChanged<String> onClassroomSelected,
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
              context: context,
              ref: ref,
              p: p,
              role: role,
              slot: daySlots[i],
              subject: subjectById[daySlots[i].subjectId],
              defaultClassroomId: defaultClassroomId,
              onClassroomSelected: onClassroomSelected,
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

  if (isHomeroom) {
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
            'Homeroom Active',
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: p.warning,
            ),
          ),
          Text(
            'Class day mapped · no period',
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
  required BuildContext context,
  required WidgetRef ref,
  required ScholaPalette p,
  required PortalRole role,
  required TimetableSlotEntity slot,
  required SubjectEntity? subject,
  required String defaultClassroomId,
  required ValueChanged<String> onClassroomSelected,
}) {
  final subjCode = subject?.code ?? slot.subjectId;
  final subjName = subject?.name ?? 'Learning Area';
  final isCover = slot.hasSubstituteCover;
  final accent = isCover ? p.warning : p.success;
  final bg = isCover ? p.warningSoftBg : p.successSoftBg;
  final border = isCover ? p.warningBorder : p.successBorder;

  return Material(
    color: bg,
    borderRadius: BorderRadius.circular(8),
    child: InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: () => showTimetableSlotDialog(
          context,
          ref,
          slot,
          role,
          defaultClassroomId: defaultClassroomId,
          onClassroomSelected: onClassroomSelected,
        ),
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: border, width: 1.2),
        ),
        clipBehavior: Clip.antiAlias,
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                width: 4,
                color: accent,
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
                                color: accent,
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(
                                isCover ? '$subjCode COVER' : subjCode,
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
                              color: accent,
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
