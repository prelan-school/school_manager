import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/router.dart';
import '../../../core/ecs/dynamic_field_factory.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/analytics_charts.dart';
import '../../admin_dashboard/domain/syllabus_coverage_system.dart';
import '../../assessment_books/domain/assessment_entry.dart';
import '../../assessment_books/domain/cbe_assessment_book_system.dart';
import '../../assessment_books/presentation/assessment_entry_dialog.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../../class_register/domain/attendance_record.dart';
import '../../school_diary/presentation/diary_dialogs.dart';
import '../domain/learner.dart';
import '../domain/learner_longitudinal_system.dart';

class LearnerProfilePage extends ConsumerStatefulWidget {
  const LearnerProfilePage({super.key, required this.learnerId});

  final String learnerId;

  @override
  ConsumerState<LearnerProfilePage> createState() => _LearnerProfilePageState();
}

class _LearnerProfilePageState extends ConsumerState<LearnerProfilePage>
    with BusyActionMixin {
  TimeframePreset _preset = TimeframePreset.sinceRegistration;
  String? _customFrom;
  String? _customTo;
  String _timelineFilter = 'all';
  String _sectionSegment =
      'all'; // all | overview | assessments | diary | attendance | timeline

  Future<void> _pickCustomDateRange(LearnerEntity learner) async {
    final initialStart =
        DateTime.tryParse(_customFrom ?? learner.registeredAt) ??
        DateTime(2026, 9, 1);
    final initialEnd =
        DateTime.tryParse(
          _customTo ?? LearnerLongitudinalSystem.referenceToday,
        ) ??
        DateTime(2026, 11, 25);

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(2030, 12, 31),
      initialDateRange: DateTimeRange(
        start: initialStart.isAfter(initialEnd) ? initialEnd : initialStart,
        end: initialEnd,
      ),
    );
    if (picked == null) {
      return;
    }
    String fmt(DateTime d) =>
        '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

    setState(() {
      _preset = TimeframePreset.custom;
      _customFrom = fmt(picked.start);
      _customTo = fmt(picked.end);
    });
  }

  Future<void> _openExportReportDialog(
    SchoolEcsState ecs,
    LearnerLongitudinalReport report,
  ) async {
    final markdown = LearnerReportFormatter.toMarkdown(ecs, report);
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text('Term Progress Report · ${report.learner.name}'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620, maxHeight: 460),
          child: SingleChildScrollView(
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: SelectableText(
                markdown,
                style: const TextStyle(
                  fontSize: 12,
                  height: 1.45,
                  fontFamily: 'monospace',
                ),
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: markdown));
              if (dialogCtx.mounted) {
                Navigator.of(dialogCtx).pop();
              }
              if (mounted) {
                showActionSnackBar(
                  context,
                  kind: ActionFeedbackKind.info,
                  message: 'Progress report copied to clipboard.',
                );
              }
            },
            icon: const Icon(Icons.copy, size: 16),
            label: const Text('Copy Report'),
          ),
        ],
      ),
    );
  }

  Future<void> _openEditLearnerDialog(
    LearnerEntity learner,
    List<DynamicFieldDefinition> learnerFields,
    PortalRole role,
    List<LocationEntity> locations,
  ) async {
    final nameCtrl = TextEditingController(text: learner.name);
    var status = learner.enrollmentStatus;
    String? selectedLocationId =
        locations.any((l) => l.id == learner.locationId)
        ? learner.locationId
        : null;
    final parentCtrl = TextEditingController(text: learner.parentName);
    final phoneCtrl = TextEditingController(text: learner.guardianPhone);
    final healthCtrl = TextEditingController(text: learner.internalHealthNote);
    final customValues = Map<String, dynamic>.from(learner.customFields);
    String? error;
    var isSubmitting = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Edit Learner Profile & Fields'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 500),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Learner Name *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: ValueKey(('dd_23', status)),
                    initialValue: status,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Enrollment Status',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                    items: const ['Active', 'Probation', 'Alumni']
                        .map(
                          (s) => DropdownMenuItem(
                            value: s,
                            child: Text(s, overflow: TextOverflow.ellipsis),
                          ),
                        )
                        .toList(),
                    onChanged: isSubmitting
                        ? null
                        : (v) {
                            if (v != null) {
                              setModalState(() {
                                status = v;
                              });
                            }
                          },
                  ),
                  if (locations.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String?>(
                      key: ValueKey(('dd_24', selectedLocationId)),
                      initialValue: selectedLocationId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Catchment / Bus Zone',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text(
                            'Unassigned',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        ...locations.map(
                          (loc) => DropdownMenuItem<String?>(
                            value: loc.id,
                            child: Text(
                              '${loc.name} (${loc.zone})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: isSubmitting
                          ? null
                          : (v) => setModalState(() => selectedLocationId = v),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: parentCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Guardian Name',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: phoneCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Guardian Phone',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: healthCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Internal Staff Health Note',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (learnerFields.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DynamicFieldInputs(
                      fields: learnerFields,
                      values: customValues,
                      role: role,
                      onChanged: (k, v) => customValues[k] = v,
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
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: isSubmitting
                  ? null
                  : () async {
                      if (nameCtrl.text.trim().isEmpty) {
                        setModalState(
                          () => error = 'Learner name is required.',
                        );
                        return;
                      }
                      setModalState(() {
                        error = null;
                        isSubmitting = true;
                      });
                      try {
                        await ref
                            .read(schoolEcsProvider.notifier)
                            .updateLearnerProfile(
                              learnerId: learner.id,
                              name: nameCtrl.text,
                              enrollmentStatus: status,
                              parentName: parentCtrl.text,
                              guardianPhone: phoneCtrl.text,
                              internalHealthNote: healthCtrl.text,
                              customFields: customValues,
                              locationId: selectedLocationId,
                              clearLocation: selectedLocationId == null,
                            );
                        if (dialogCtx.mounted) {
                          Navigator.of(dialogCtx).pop();
                        }
                        if (mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.success,
                            message: 'Learner profile updated successfully.',
                          );
                        }
                      } catch (e) {
                        setModalState(() {
                          isSubmitting = false;
                          error = 'Failed to update learner: $e';
                        });
                      }
                    },
              child: Text(isSubmitting ? 'Saving...' : 'Save Learner Fields'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _openConfigureWidgetsDialog() async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return Consumer(
          builder: (ctx, modalRef, _) {
            final widgets = [...modalRef.watch(schoolEcsProvider).pageWidgets]
              ..sort((a, b) => a.order.compareTo(b.order));
            final notifier = modalRef.read(schoolEcsProvider.notifier);

            return AlertDialog(
              title: const Text('Learner Page Widget Composition'),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var i = 0; i < widgets.length; i++)
                        Container(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: const Color(0xFFE2E8F0)),
                          ),
                          child: Row(
                            children: [
                              Checkbox(
                                value: widgets[i].enabled,
                                onChanged: (_) => notifier
                                    .togglePageWidgetEnabled(widgets[i].id),
                              ),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      widgets[i].title,
                                      style: const TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      widgets[i].description,
                                      style: const TextStyle(
                                        fontSize: 11,
                                        color: Color(0xFF64748B),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 8),
                              Flexible(
                                child: Wrap(
                                  spacing: 4,
                                  runSpacing: 4,
                                  alignment: WrapAlignment.end,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    FilterChip(
                                      label: const Text(
                                        'Teacher',
                                        style: TextStyle(fontSize: 11),
                                      ),
                                      selected: widgets[i].allowedRoles
                                          .contains(PortalRole.teacher),
                                      onSelected: (_) =>
                                          notifier.togglePageWidgetRole(
                                            widgets[i].id,
                                            PortalRole.teacher,
                                          ),
                                    ),
                                    FilterChip(
                                      label: const Text(
                                        'Parent',
                                        style: TextStyle(fontSize: 11),
                                      ),
                                      selected: widgets[i].allowedRoles
                                          .contains(PortalRole.parent),
                                      onSelected: (_) =>
                                          notifier.togglePageWidgetRole(
                                            widgets[i].id,
                                            PortalRole.parent,
                                          ),
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.arrow_upward,
                                        size: 16,
                                      ),
                                      onPressed: i == 0
                                          ? null
                                          : () => notifier.movePageWidget(
                                              widgets[i].id,
                                              -1,
                                            ),
                                    ),
                                    IconButton(
                                      icon: const Icon(
                                        Icons.arrow_downward,
                                        size: 16,
                                      ),
                                      onPressed: i == widgets.length - 1
                                          ? null
                                          : () => notifier.movePageWidget(
                                              widgets[i].id,
                                              1,
                                            ),
                                    ),
                                  ],
                                ),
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
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final ecs = ref.watch(schoolEcsProvider);
    final selectedParentChildId = ref.watch(selectedParentLearnerIdProvider);

    final effectiveLearnerId =
        role == PortalRole.parent &&
            (user?.linkedLearnerIds.isNotEmpty ?? false)
        ? (user!.linkedLearnerIds.contains(widget.learnerId)
              ? widget.learnerId
              : (selectedParentChildId != null &&
                        user.linkedLearnerIds.contains(selectedParentChildId)
                    ? selectedParentChildId
                    : user.linkedLearnerIds.first))
        : widget.learnerId;

    final report = LearnerLongitudinalSystem.buildReport(
      ecs,
      effectiveLearnerId,
      role,
      LearnerTimeframe(
        preset: _preset,
        fromDate: _customFrom,
        toDate: _customTo,
      ),
    );
    final activeWidgets = LearnerLongitudinalSystem.getWidgetsForRole(
      ecs,
      role,
    );

    if (report == null) {
      return Center(
        child: FilledButton(
          onPressed: () => PortalNavigator.go(context, '/learners'),
          child: const Text('Return to Learners'),
        ),
      );
    }

    final classroom = ecs.classrooms
        .where((c) => c.id == report.learner.classroomId)
        .firstOrNull;
    final location = report.learner.locationId == null
        ? null
        : ecs.locations
              .where((loc) => loc.id == report.learner.locationId)
              .firstOrNull;
    final classTeacher = classroom?.classTeacherId == null
        ? null
        : ecs.teachers
              .where((t) => t.id == classroom!.classTeacherId)
              .firstOrNull;
    final teacherId =
        user?.teacherId ?? ecs.teachers.firstOrNull?.id ?? 'tch_amara';
    final learnerFields = ecs.dynamicFields
        .where(
          (f) =>
              f.targetEntityType == EntityType.learner && f.isVisibleTo(role),
        )
        .toList();

    bool matchesSegment(PageWidgetId id) {
      switch (_sectionSegment) {
        case 'overview':
          return id == PageWidgetId.learnerOverview ||
              id == PageWidgetId.learnerEnrollment ||
              id == PageWidgetId.learnerTimetable;
        case 'assessments':
          return id == PageWidgetId.learnerAssessments;
        case 'diary':
          return id == PageWidgetId.learnerDiary;
        case 'attendance':
          return id == PageWidgetId.learnerAttendance;
        case 'timeline':
          return id == PageWidgetId.learnerTimeline;
        default:
          return true;
      }
    }

    final visibleWidgets = activeWidgets
        .where((w) => matchesSegment(w.id))
        .toList();

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () =>
                              PortalNavigator.go(context, '/learners'),
                          icon: const Icon(Icons.arrow_back, size: 15),
                          label: const Text('Back'),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${report.learner.admissionNo} · ${classroom?.name ?? ''}${location != null ? ' · ${location.name}' : ''} · Class Teacher: ${classTeacher?.name ?? 'Unassigned'} · Registered ${report.learner.registeredAt}',
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                              Text(
                                report.learner.name,
                                style: const TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (role == PortalRole.admin && classroom != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: ActionChip(
                                    avatar: const Icon(
                                      Icons.class_outlined,
                                      size: 14,
                                      color: Color(0xFF2563EB),
                                    ),
                                    label: Text(
                                      'Inspect ${classroom.name} Analytics',
                                      style: const TextStyle(fontSize: 11),
                                    ),
                                    onPressed: () => PortalNavigator.go(
                                      context,
                                      '/classrooms/${classroom.id}',
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Flexible(
                    flex: 0,
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.end,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _openExportReportDialog(ecs, report),
                          icon: const Icon(
                            Icons.description_outlined,
                            size: 16,
                          ),
                          label: const Text('Export Report'),
                        ),
                        if (role == PortalRole.admin) ...[
                          FilledButton.icon(
                            onPressed: () => _openEditLearnerDialog(
                              report.learner,
                              learnerFields.where((f) => !f.archived).toList(),
                              role,
                              ecs.locations,
                            ),
                            icon: const Icon(Icons.edit_outlined, size: 16),
                            label: const Text('Edit Learner Fields'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _openConfigureWidgetsDialog,
                            icon: const Icon(Icons.tune, size: 16),
                            label: const Text('Configure Page Widgets'),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
              const Divider(height: 24),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'Time Period:',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  ...TimeframePreset.values
                      .where((p) => p != TimeframePreset.custom)
                      .map(
                        (p) => ChoiceChip(
                          label: Text(
                            p.label,
                            style: const TextStyle(fontSize: 12),
                          ),
                          selected: _preset == p,
                          onSelected: (_) => setState(() => _preset = p),
                        ),
                      ),
                  ChoiceChip(
                    label: Text(
                      _preset == TimeframePreset.custom &&
                              _customFrom != null &&
                              _customTo != null
                          ? 'Custom ($_customFrom → $_customTo)'
                          : 'Custom Range',
                      style: const TextStyle(fontSize: 12),
                    ),
                    selected: _preset == TimeframePreset.custom,
                    onSelected: (_) => _pickCustomDateRange(report.learner),
                  ),
                  Text(
                    'Showing ${report.fromDate} -> ${report.toDate} · ${visibleWidgets.length} widgets for ${role.label}',
                    style: const TextStyle(
                      fontSize: 12,
                      color: Color(0xFF64748B),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  const Text(
                    'Segment:',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  for (final seg in const [
                    ('all', 'All Sections'),
                    ('overview', 'Overview & Timetable'),
                    ('assessments', 'Academic & Charts'),
                    ('diary', 'Diary & Reading'),
                    ('attendance', 'Attendance & Habits'),
                    ('timeline', 'Timeline & Audit'),
                  ])
                    ChoiceChip(
                      label: Text(seg.$2, style: const TextStyle(fontSize: 11)),
                      selected: _sectionSegment == seg.$1,
                      onSelected: (_) =>
                          setState(() => _sectionSegment = seg.$1),
                    ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ...visibleWidgets.map(
          (w) => _buildWidget(
            context,
            w.id,
            ecs,
            report,
            role,
            teacherId,
            learnerFields,
          ),
        ),
      ],
    );
  }

  Widget _buildWidget(
    BuildContext context,
    PageWidgetId widgetId,
    SchoolEcsState ecs,
    LearnerLongitudinalReport report,
    PortalRole role,
    String teacherId,
    List<DynamicFieldDefinition> learnerFields,
  ) {
    final canLog = role == PortalRole.admin || role == PortalRole.teacher;
    final diaryFields = ecs.dynamicFields
        .where(
          (f) =>
              f.targetEntityType == EntityType.diaryEntry &&
              f.isVisibleTo(role),
        )
        .toList();
    final assessFields = ecs.dynamicFields
        .where(
          (f) =>
              f.targetEntityType == EntityType.assessmentEntry &&
              f.isVisibleTo(role),
        )
        .toList();

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: switch (widgetId) {
        PageWidgetId.learnerOverview => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (ctx, constraints) {
                if (constraints.maxWidth >= 560) {
                  return Row(
                    children: [
                      Expanded(
                        child: _kpi('Registered', report.learner.registeredAt),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _kpi(
                          'Avg Assessment',
                          report.averageScore != null
                              ? '${report.averageScore}%'
                              : '—',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _kpi(
                          'Attendance',
                          report.attendanceRate != null
                              ? '${report.attendanceRate}%'
                              : '—',
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: _kpi(
                          'Awards / Logs',
                          '${report.awardsCount} / ${report.diary.length}',
                        ),
                      ),
                    ],
                  );
                }
                return Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _kpi(
                            'Registered',
                            report.learner.registeredAt,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _kpi(
                            'Avg Assessment',
                            report.averageScore != null
                                ? '${report.averageScore}%'
                                : '—',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: _kpi(
                            'Attendance',
                            report.attendanceRate != null
                                ? '${report.attendanceRate}%'
                                : '—',
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: _kpi(
                            'Awards / Logs',
                            '${report.awardsCount} / ${report.diary.length}',
                          ),
                        ),
                      ],
                    ),
                  ],
                );
              },
            ),
            DynamicFieldReadout(
              fields: learnerFields,
              values: report.learner.customFields,
              role: role,
            ),
          ],
        ),
        PageWidgetId.learnerTimeline => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Text(
                  'Unified Longitudinal Timeline (${report.timeline.length} events)',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: ['all', 'assessment', 'diary', 'attendance'].map((
                    cat,
                  ) {
                    return ChoiceChip(
                      label: Text(cat, style: const TextStyle(fontSize: 11)),
                      selected: _timelineFilter == cat,
                      onSelected: (_) => setState(() => _timelineFilter = cat),
                    );
                  }).toList(),
                ),
              ],
            ),
            const Divider(height: 20),
            ...report.timeline
                .where(
                  (e) =>
                      _timelineFilter == 'all' || e.category == _timelineFilter,
                )
                .map(
                  (ev) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${ev.date} · ${ev.category.toUpperCase()}',
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                              Text(
                                ev.title,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              Text(
                                ev.detail,
                                style: const TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF475569),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          flex: 0,
                          child: Text(
                            ev.meta,
                            textAlign: TextAlign.end,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            if (role != PortalRole.parent) ...[
              const Divider(height: 22),
              const Text(
                'Who & When Audit Events (Learner Scope)',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              if (ecs.auditLogs
                  .where((log) => log.learnerId == report.learner.id)
                  .isEmpty)
                const Text(
                  'No tracked learner-specific audit events yet.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                )
              else
                ...ecs.auditLogs
                    .where((log) => log.learnerId == report.learner.id)
                    .take(12)
                    .map(
                      (log) => Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            AuditAttributionPill(
                              who: '${log.actorName} (${log.actorRole})',
                              when: log.timestamp.replaceFirst('T', ' '),
                            ),
                            Text(
                              '${log.action} ${log.entityType.replaceAll('_', ' ')}: ${log.detail}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF334155),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
            ],
          ],
        ),
        PageWidgetId.learnerAssessments => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Assessment Book & Subject Progression',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
                if (canLog) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    flex: 0,
                    child: FilledButton.tonalIcon(
                      onPressed: () => showAssessmentEntryDialog(
                        context: context,
                        ref: ref,
                        role: role,
                        teacherId: teacherId,
                        initialLearnerId: report.learner.id,
                      ),
                      icon: const Icon(Icons.add, size: 15),
                      label: const Text('Record Assessment'),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            Builder(
              builder: (context) {
                final progression =
                    LearnerLongitudinalSystem.computeSubjectProgression(
                      ecs,
                      report.learner.id,
                      report.fromDate,
                      report.toDate,
                    );
                final candles = SyllabusCoverageSystem.buildScoreCandlesticks(
                  ecs,
                  report.assessments,
                );
                final chronoAssessments = [...report.assessments]
                  ..sort((a, b) => a.date.compareTo(b.date));
                final trendPoints = chronoAssessments
                    .map(
                      (a) => TrendPoint(
                        label: a.date.length >= 10
                            ? a.date.substring(5)
                            : a.date,
                        value: a.scorePercent.toDouble(),
                      ),
                    )
                    .toList();
                final barData = progression
                    .map(
                      (series) => MetricBarDatum(
                        label: series.subjectName.split(' ').first,
                        primaryValue: series.latestScore.toDouble(),
                        secondaryValue: series.points.first.scorePercent
                            .toDouble(),
                      ),
                    )
                    .toList();

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    LayoutBuilder(
                      builder: (ctx, c) {
                        final wide = c.maxWidth >= 820;
                        final pie = MasteryBreakdownChart(
                          title: 'Mastery Distribution (Pie Chart)',
                          exceedingCount: report.assessments
                              .where((a) => a.mastery == MasteryLevel.exceeding)
                              .length,
                          meetingCount: report.assessments
                              .where((a) => a.mastery == MasteryLevel.meeting)
                              .length,
                          approachingCount: report.assessments
                              .where(
                                (a) => a.mastery == MasteryLevel.approaching,
                              )
                              .length,
                          developingCount: report.assessments
                              .where(
                                (a) => a.mastery == MasteryLevel.developing,
                              )
                              .length,
                        );
                        final bar = GranularBarChart(
                          title: 'Subject Baseline vs Latest Score (Bar Chart)',
                          primaryLabel: 'Latest %',
                          secondaryLabel: 'Baseline %',
                          primaryColor: const Color(0xFF2563EB),
                          secondaryColor: const Color(0xFF94A3B8),
                          maxY: 100,
                          unitSuffix: '%',
                          data: barData,
                        );
                        if (wide) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: pie),
                              const SizedBox(width: 14),
                              Expanded(child: bar),
                            ],
                          );
                        }
                        return Column(
                          children: [pie, const SizedBox(height: 14), bar],
                        );
                      },
                    ),
                    const SizedBox(height: 14),
                    LayoutBuilder(
                      builder: (ctx, c) {
                        final wide = c.maxWidth >= 820;
                        final candle = ScoreCandlestickChart(
                          title:
                              'Subject Open-Close & Score Range (Candlestick)',
                          candles: candles,
                        );
                        final line = MetricTrendLineChart(
                          title: 'Score Progression Timeline (Line Chart)',
                          points: trendPoints,
                          lineColor: const Color(0xFF7C3AED),
                        );
                        if (wide) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: candle),
                              const SizedBox(width: 14),
                              Expanded(child: line),
                            ],
                          );
                        }
                        return Column(
                          children: [candle, const SizedBox(height: 14), line],
                        );
                      },
                    ),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            ...LearnerLongitudinalSystem.computeSubjectProgression(
              ecs,
              report.learner.id,
              report.fromDate,
              report.toDate,
            ).map((series) {
              final deltaText = series.delta == 0
                  ? 'Steady'
                  : (series.delta > 0
                        ? '+${series.delta}%'
                        : '${series.delta}%');
              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8FAFC),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFE2E8F0)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            series.subjectName,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        Flexible(
                          flex: 0,
                          child: Text(
                            'Latest ${series.latestScore}% · $deltaText',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: series.delta >= 0
                                  ? const Color(0xFF15803D)
                                  : const Color(0xFFB45309),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ...series.points.map(
                      (pt) => Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(
                          children: [
                            SizedBox(
                              width: 84,
                              child: Text(
                                pt.date,
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: Color(0xFF64748B),
                                ),
                              ),
                            ),
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(4),
                                child: LinearProgressIndicator(
                                  value: (pt.scorePercent / 100).clamp(
                                    0.0,
                                    1.0,
                                  ),
                                  minHeight: 8,
                                  backgroundColor: const Color(0xFFE2E8F0),
                                  color: const Color(0xFF2563EB),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            SizedBox(
                              width: 42,
                              child: Text(
                                '${pt.scorePercent}%',
                                textAlign: TextAlign.end,
                                style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
            const SizedBox(height: 4),
            ...report.assessments.map((a) {
              final sub = ecs.substrands
                  .where((s) => s.id == a.substrandId)
                  .firstOrNull;
              final assessor = ecs.teachers
                  .where((t) => t.id == a.teacherId)
                  .firstOrNull;
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${sub?.code ?? ''} ${sub?.title ?? ''} · ${a.mastery.label} (${a.scorePercent}%)',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        AuditAttributionPill(
                          who: assessor?.name ?? a.teacherId,
                          when: a.date,
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      a.performanceComment,
                      style: const TextStyle(fontSize: 12),
                    ),
                    DynamicFieldReadout(
                      fields: assessFields,
                      values: a.customFields,
                      role: role,
                    ),
                  ],
                ),
              );
            }),
            Builder(
              builder: (context) {
                final cbeReport = buildLearnerCbeReport(ecs, report.learner.id);
                if (cbeReport == null ||
                    !cbeReport.subjects.any((s) => s.strands.isNotEmpty)) {
                  return const SizedBox.shrink();
                }
                return Container(
                  margin: const EdgeInsets.only(top: 12),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFFE2E8F0)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'CBE Scheme Portfolio (${cbeReport.assessedCount}/${cbeReport.totalSubstrands} assessed)',
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            '${cbeReport.proficientRate}% Proficient',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF047857),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      ...cbeReport.subjects.where((s) => s.strands.isNotEmpty).map((
                        subj,
                      ) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${subj.subjectName} (${subj.assessedCount}/${subj.totalSubstrands})',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF1E293B),
                                ),
                              ),
                              const SizedBox(height: 4),
                              ...subj.strands.expand(
                                (st) => st.substrands.map((sub) {
                                  final asm = sub.assessment;
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 3),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${st.strandCode} · ${sub.substrandCode} ${sub.substrandTitle}',
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontSize: 11,
                                              color: Color(0xFF475569),
                                            ),
                                          ),
                                        ),
                                        Text(
                                          asm != null
                                              ? '${asm.mastery.shortCode} (${asm.scorePercent}%)'
                                              : 'Pending',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w700,
                                            color: asm != null
                                                ? const Color(0xFF1D4ED8)
                                                : const Color(0xFF94A3B8),
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                );
              },
            ),
          ],
        ),
        PageWidgetId.learnerDiary => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'School Diary & Dynamic Awards',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
                if (canLog) ...[
                  const SizedBox(width: 8),
                  Flexible(
                    flex: 0,
                    child: OutlinedButton.icon(
                      onPressed: () => showDiaryEntryDialog(
                        context: context,
                        ref: ref,
                        role: role,
                        teacherId: teacherId,
                        initialLearnerId: report.learner.id,
                      ),
                      icon: const Icon(Icons.add, size: 15),
                      label: const Text('Add Diary Entry'),
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            if (report.diary.any(
              (d) => d.customFields['reading_minutes'] is num,
            )) ...[
              GranularBarChart(
                title: 'Home Reading Minutes Trend (Bar Chart)',
                primaryLabel: 'Reading Minutes',
                primaryColor: const Color(0xFF10B981),
                unitSuffix: 'm',
                data:
                    ([...report.diary]
                          ..sort((a, b) => a.date.compareTo(b.date)))
                        .map(
                          (d) => MetricBarDatum(
                            label: d.date.length >= 10
                                ? d.date.substring(5)
                                : d.date,
                            primaryValue:
                                ((d.customFields['reading_minutes'] as num?) ??
                                        0)
                                    .toDouble(),
                          ),
                        )
                        .toList(),
              ),
              const SizedBox(height: 12),
            ],
            ...report.diary.map((d) {
              final logger = ecs.teachers
                  .where((t) => t.id == d.teacherId)
                  .firstOrNull;
              final subj = ecs.subjects
                  .where((s) => s.id == d.subjectId)
                  .firstOrNull;
              return Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                d.homeworkSummary,
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              AuditAttributionPill(
                                who: logger?.name ?? d.teacherId,
                                when: d.date,
                              ),
                            ],
                          ),
                        ),
                        if (role == PortalRole.parent) ...[
                          const SizedBox(width: 8),
                          FilledButton.tonal(
                            onPressed: isBusy
                                ? null
                                : () => runLockedAction(() async {
                                    final wasSigned = d.parentAcknowledged;
                                    await ref
                                        .read(schoolEcsProvider.notifier)
                                        .toggleDiaryAcknowledgment(d.id);
                                    if (!context.mounted) {
                                      return;
                                    }
                                    showActionSnackBar(
                                      context,
                                      kind: wasSigned
                                          ? ActionFeedbackKind.info
                                          : ActionFeedbackKind.success,
                                      message: wasSigned
                                          ? 'Diary sign-off reopened.'
                                          : 'Diary signed off.',
                                    );
                                  }),
                            child: Text(
                              isBusy
                                  ? 'Saving...'
                                  : (d.parentAcknowledged
                                        ? 'Signed'
                                        : 'Sign Off'),
                              style: const TextStyle(fontSize: 11),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (subj != null ||
                        (d.coreCompetency?.isNotEmpty ?? false) ||
                        (d.coreValue?.isNotEmpty ?? false) ||
                        (d.pciFocus?.isNotEmpty ?? false)) ...[
                      const SizedBox(height: 4),
                      Text(
                        [
                          if (subj != null) subj.name,
                          if (d.coreCompetency?.isNotEmpty ?? false)
                            'Competency: ${d.coreCompetency}',
                          if (d.coreValue?.isNotEmpty ?? false)
                            'Value: ${d.coreValue}',
                          if (d.pciFocus?.isNotEmpty ?? false)
                            'PCI: ${d.pciFocus}',
                        ].join(' · '),
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFF4338CA),
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                    if (d.cslActivity != null && d.cslActivity!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          'CSL Home Activity: ${d.cslActivity}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF334155),
                          ),
                        ),
                      ),
                    if (d.teacherNote.isNotEmpty)
                      Text(d.teacherNote, style: const TextStyle(fontSize: 12)),
                    if (d.parentComment != null && d.parentComment!.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(
                          'Guardian PE&E Note: ${d.parentComment}',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF047857),
                          ),
                        ),
                      ),
                    DynamicFieldReadout(
                      fields: diaryFields,
                      values: d.customFields,
                      role: role,
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
        PageWidgetId.learnerAttendance => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Class Register History',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 10),
            GranularBarChart(
              title: 'Attendance Status Breakdown (Bar Chart)',
              primaryLabel: 'Days Recorded',
              primaryColor: const Color(0xFF0284C7),
              data: AttendanceStatus.values
                  .map(
                    (st) => MetricBarDatum(
                      label: st.label,
                      primaryValue: report.attendance
                          .where((r) => r.status == st)
                          .length
                          .toDouble(),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: 12),
            ...report.attendance.map((r) {
              final marker = ecs.teachers
                  .where((t) => t.id == r.teacherId)
                  .firstOrNull;
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      '${r.status.label} · ${r.remark.isEmpty ? 'Daily roll' : r.remark}',
                      style: const TextStyle(fontSize: 12),
                    ),
                    AuditAttributionPill(
                      who: marker?.name ?? r.teacherId,
                      when: r.date,
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
        PageWidgetId.learnerTimetable => Builder(
          builder: (context) {
            final dayOrder = {
              for (final d in ecs.scheduleDays) d.code.toLowerCase(): d.order,
            };
            final sortedSlots =
                ecs.timetableSlots
                    .where((s) => s.classroomId == report.learner.classroomId)
                    .toList()
                  ..sort((a, b) {
                    final da = dayOrder[a.day.toLowerCase()] ?? 99;
                    final db = dayOrder[b.day.toLowerCase()] ?? 99;
                    return da != db
                        ? da.compareTo(db)
                        : a.period.compareTo(b.period);
                  });
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Weekly Class Timetable',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: sortedSlots.map((slot) {
                    final subj = ecs.subjects
                        .where((s) => s.id == slot.subjectId)
                        .firstOrNull;
                    final plan = ecs.lessonPlans
                        .where(
                          (lp) =>
                              lp.id == slot.lessonPlanId ||
                              lp.timetableSlotId == slot.id,
                        )
                        .firstOrNull;
                    final suffix = plan != null ? ' · ${plan.title}' : '';
                    return Chip(
                      label: Text(
                        '${slot.day} P${slot.period} (${slot.timeRange}): ${subj?.name ?? ''} · ${slot.room}$suffix',
                      ),
                    );
                  }).toList(),
                ),
              ],
            );
          },
        ),
        PageWidgetId.learnerEnrollment => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Registration & Confidential Staff Health Note',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              'Guardian: ${report.learner.parentName} · ${report.learner.guardianPhone} (${report.learner.enrollmentStatus})',
            ),
            Text('Staff Note: ${report.learner.internalHealthNote}'),
            DynamicFieldReadout(
              fields: learnerFields,
              values: report.learner.customFields,
              role: role,
            ),
          ],
        ),
      },
    );
  }

  Widget _kpi(String label, String value) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11, color: Color(0xFF64748B)),
        ),
        const SizedBox(height: 4),
        Text(
          value,
          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
      ],
    );
  }
}
