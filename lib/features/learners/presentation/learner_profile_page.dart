import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../app/router.dart';
import '../../../core/ecs/academic_year.dart';
import '../../../core/ecs/dynamic_field_factory.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/teacher_scope.dart';
import '../../../core/i18n/i18n.dart';
import '../../../core/platform/web_io.dart';
import '../../../core/utils/print_report.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/analytics_charts.dart';
import '../../../core/widgets/blocking_lottie_overlay.dart';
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
  String _sectionSegment = 'all';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadLearnerData(widget.learnerId);
    });
  }

  @override
  void didUpdateWidget(covariant LearnerProfilePage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.learnerId != widget.learnerId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadLearnerData(widget.learnerId);
      });
    }
  }

  Future<void> _loadLearnerData(
    String learnerId, {
    bool forceRefresh = false,
  }) async {
    final notifier = ref.read(schoolEcsProvider.notifier);
    await Future.wait([
      notifier.ensureLearnersLoaded(forceRefresh: forceRefresh),
      notifier.ensureExitedLearnersLoaded(forceRefresh: forceRefresh),
    ]);
    final current = ref.read(schoolEcsProvider);
    final learner = current.findAnyLearnerById(learnerId);
    final clsId = learner?.classroomId;
    await Future.wait([
      notifier.ensureSchemesLoaded(
        classroomId: clsId,
        forceRefresh: forceRefresh,
      ),
      notifier.ensureAssessmentsLoaded(
        learnerIds: [learnerId],
        forceRefresh: forceRefresh,
      ),
      notifier.ensureDiaryLoaded(
        classroomId: clsId,
        forceRefresh: forceRefresh,
      ),
      notifier.ensureAttendanceLoaded(
        classroomId: clsId,
        forceRefresh: forceRefresh,
      ),
      notifier.ensureTimetableLoaded(
        classroomId: clsId,
        forceRefresh: forceRefresh,
      ),
      notifier.ensureAuditLogsLoaded(forceRefresh: forceRefresh),
    ]);
  }

  Future<void> _pickCustomDateRange(LearnerEntity learner) async {
    final todayStr = LearnerLongitudinalSystem.dynamicToday();
    final nowDate = DateTime.tryParse(todayStr) ?? DateTime.now();
    final initialStart =
        DateTime.tryParse(_customFrom ?? learner.registeredAt) ??
            DateTime(nowDate.year, 1, 1);
    final initialEnd = DateTime.tryParse(_customTo ?? todayStr) ?? nowDate;

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020, 1, 1),
      lastDate: DateTime(nowDate.year + 4, 12, 31),
      initialDateRange: DateTimeRange(
        start: initialStart.isAfter(initialEnd) ? initialEnd : initialStart,
        end: initialEnd,
      ),
    );
    if (picked == null) return;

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
    LearnerLongitudinalReport report, {
    Set<String>? allowedSubjectIds,
  }) async {
    final markdown = LearnerReportFormatter.toMarkdown(
      ecs,
      report,
      allowedSubjectIds: allowedSubjectIds,
    );
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        final p = dialogCtx.schola;
        return AlertDialog(
          title: Text('Term Progress Report · ${report.learner.name}'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 620, maxHeight: 460),
            child: SingleChildScrollView(
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.surfaceSubtle,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: p.border),
                ),
                child: SelectableText(
                  markdown,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.45,
                    fontFamily: 'monospace',
                    color: p.textPrimary,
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
            OutlinedButton.icon(
              onPressed: () {
                final cbe = buildLearnerCbeReport(
                  ecs,
                  report.learner.id,
                  allowedSubjectIds: allowedSubjectIds,
                );
                printHtml(
                  cbe != null
                      ? buildCbeTermReportHtml(
                          ecs,
                          cbe,
                          longitudinalReport: report,
                          allowedSubjectIds: allowedSubjectIds,
                        )
                      : markdownToPrintableHtml(
                          markdown,
                          title:
                              'Term Progress Report · ${report.learner.name}',
                        ),
                );
              },
              icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
              label: const Text('Print Official PDF'),
            ),
            FilledButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: markdown));
                if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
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
        );
      },
    );
  }

  Future<void> _openEditLearnerDialog(
    LearnerEntity learner,
    List<DynamicFieldDefinition> learnerFields,
    PortalRole role,
    List<LocationEntity> locations, {
    ExitedLearnerRecord? exitedRecord,
    required String defaultExitYear,
  }) async {
    final nameCtrl = TextEditingController(text: learner.name);
    var status = learner.enrollmentStatus;
    final statusOptions = <String>[
      'Active',
      'Probation',
      'Graduated',
      'Transferred',
      if (status == 'Alumni') 'Alumni',
    ];
    final exitYearCtrl = TextEditingController(
      text: exitedRecord?.exitYear ?? defaultExitYear,
    );
    final exitReasonCtrl = TextEditingController(
      text: exitedRecord?.exitReason ?? '',
    );
    final destSchoolCtrl = TextEditingController(
      text: exitedRecord?.destinationSchool ?? '',
    );
    String? selectedLocationId = locations.any((l) => l.id == learner.locationId)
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
        builder: (ctx, setModalState) {
          final p = ctx.schola;
          final isExitedStatus = LearnerEntity.isTerminalStatus(status);
          final isTransferStatus = LearnerEntity.isTransferredStatus(status);
          return AlertDialog(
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
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey(('dd_23', status)),
                      initialValue: statusOptions.contains(status)
                          ? status
                          : 'Active',
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Enrollment Status',
                      ),
                      items: statusOptions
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
                              if (v != null) setModalState(() => status = v);
                            },
                    ),
                    if (isExitedStatus) ...[
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: p.surfaceSubtle,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.border),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Text(
                              isTransferStatus
                                  ? 'Moves learner to exited_learners (Transferred)'
                                  : 'Moves learner to exited_learners (Graduated)',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: p.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: exitYearCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Cohort Year *',
                                hintText: 'e.g. 2026',
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: exitReasonCtrl,
                              decoration: InputDecoration(
                                labelText: isTransferStatus
                                    ? 'Transfer Reason *'
                                    : 'Graduation Note / Reason',
                                hintText: isTransferStatus
                                    ? 'e.g. Family relocation'
                                    : 'e.g. Completed Grade 12',
                              ),
                            ),
                            if (isTransferStatus) ...[
                              const SizedBox(height: 10),
                              TextField(
                                controller: destSchoolCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Destination School',
                                  hintText: 'Optional receiving school name',
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                    if (locations.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String?>(
                        key: ValueKey(('dd_24', selectedLocationId)),
                        initialValue: selectedLocationId,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Catchment / Bus Zone',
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
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: phoneCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Guardian Phone',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: healthCtrl,
                      maxLines: 2,
                      decoration: const InputDecoration(
                        labelText: 'Internal Staff Health Note',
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
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: p.dangerSoftBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.dangerBorder),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.error_outline, size: 16, color: p.danger),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                error!,
                                style: TextStyle(color: p.danger, fontSize: 12),
                              ),
                            ),
                          ],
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
                        if (isExitedStatus &&
                            !isValidAcademicYearId(exitYearCtrl.text.trim())) {
                          setModalState(
                            () => error =
                                'Enter a valid 4-digit Cohort Year (2000 to 2099).',
                          );
                          return;
                        }
                        if (isTransferStatus &&
                            exitReasonCtrl.text.trim().isEmpty) {
                          setModalState(
                            () => error = 'Enter a transfer reason.',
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
                                exitYear: isExitedStatus
                                    ? exitYearCtrl.text.trim()
                                    : null,
                                exitReason: isExitedStatus
                                    ? exitReasonCtrl.text.trim()
                                    : null,
                                destinationSchool: isTransferStatus
                                    ? destSchoolCtrl.text.trim()
                                    : null,
                              );
                          if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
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
          );
        },
      ),
    );
  }

  Future<void> _openConfigureWidgetsDialog() async {
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return Consumer(
          builder: (ctx, modalRef, _) {
            final p = ctx.schola;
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
                            color: p.surfaceSubtle,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: p.border),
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
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    Text(
                                      widgets[i].description,
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: p.textMuted,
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
                                      selected: widgets[i]
                                          .allowedRoles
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
                                      selected: widgets[i]
                                          .allowedRoles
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

  String tr(String en) => translate(ref.read(langProvider), en);

  @override
  Widget build(BuildContext context) {
    ref.watch(langProvider); // rebuild when the language changes
    final p = context.schola;
    final user = ref.watch(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final ecs = ref.watch(schoolEcsProvider);
    final selectedParentChildId = ref.watch(selectedParentLearnerIdProvider);

    final effectiveLearnerId = role == PortalRole.parent &&
            (user?.linkedLearnerIds.isNotEmpty ?? false)
        ? (user!.linkedLearnerIds.contains(widget.learnerId)
            ? widget.learnerId
            : (selectedParentChildId != null &&
                    user.linkedLearnerIds.contains(selectedParentChildId)
                ? selectedParentChildId
                : user.linkedLearnerIds.first))
        : widget.learnerId;

    final scope = TeacherScope.resolve(ecs, role: role, user: user);
    final allowedSubjectIds =
        role == PortalRole.teacher ? scope.assignedSubjectIds : null;

    final report = LearnerLongitudinalSystem.buildReport(
      ecs,
      effectiveLearnerId,
      role,
      LearnerTimeframe(
        preset: _preset,
        fromDate: _customFrom,
        toDate: _customTo,
      ),
      allowedSubjectIds: allowedSubjectIds,
    );
    final activeWidgets = LearnerLongitudinalSystem.getWidgetsForRole(ecs, role);

    if (report == null) {
      if (ecs.hasAnyLoadingScope) {
        return const ScholaPageContainer(
          children: [
            SizedBox(height: 64),
            Center(child: ScholaLottieLoader(size: 58)),
          ],
        );
      }
      return ScholaPageContainer(
        children: [
          ScholaEmptyState(
            icon: Icons.person_search_outlined,
            title: 'Learner record not found',
            message:
                'This learner profile could not be loaded or may have been archived.',
            action: FilledButton.icon(
              onPressed: () => PortalNavigator.go(context, '/learners'),
              icon: const Icon(Icons.arrow_back, size: 15),
              label: const Text('Return to Learners'),
            ),
          ),
        ],
      );
    }

    if (role == PortalRole.teacher && !scope.canViewLearner(report.learner)) {
      return ScholaPageContainer(
        children: [
          ScholaEmptyState(
            icon: Icons.lock_outline,
            title: 'Access restricted',
            message: scope.hasTeacherProfile
                ? 'You can only view learner profiles for classes/streams where you are the assigned class teacher.'
                : 'Your account is not linked to an active teacher profile.',
            action: FilledButton.icon(
              onPressed: () => PortalNavigator.go(context, '/learners'),
              icon: const Icon(Icons.arrow_back, size: 15),
              label: const Text('Return to Learners'),
            ),
          ),
        ],
      );
    }

    final exitedRecord = ecs.findExitedLearnerById(report.learner.id);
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
    final teacherId = role == PortalRole.teacher
        ? (scope.resolvedTeacherId ?? '')
        : (user?.teacherId ?? ecs.teachers.firstOrNull?.id ?? 'tch_amara');
    final learnerFields = ecs.dynamicFields
        .where(
          (f) => f.targetEntityType == EntityType.learner && f.isVisibleTo(role),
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

    final visibleWidgets =
        activeWidgets.where((w) => matchesSegment(w.id)).toList();

    return ScholaPageContainer(
      children: [
        if (ecs.hasAnyLoadingScope) ...[
          const LinearProgressIndicator(minHeight: 3),
          const SizedBox(height: 10),
        ],
        ScholaCard(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.start,
                spacing: 16,
                runSpacing: 12,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 720),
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
                                '${report.learner.admissionNo} · ${classroom?.name ?? exitedRecord?.previousClassroomName ?? ''}${location != null ? ' · ${location.name}' : ''} · Class Teacher: ${classTeacher?.name ?? 'Unassigned'} · Reg ${report.learner.registeredAt}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textMuted,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                report.learner.name,
                                style: TextStyle(
                                  fontSize: 20,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                              if (exitedRecord != null) ...[
                                const SizedBox(height: 8),
                                Wrap(
                                  spacing: 8,
                                  runSpacing: 6,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    ScholaBadge(
                                      label: exitedRecord.isGraduated
                                          ? 'Graduated · Class of ${exitedRecord.exitYear}'
                                          : 'Transferred · ${exitedRecord.exitYear}',
                                      foreground: exitedRecord.isGraduated
                                          ? p.primary
                                          : p.indigo,
                                      background: exitedRecord.isGraduated
                                          ? p.primarySoftBg
                                          : p.indigoSoftBg,
                                      borderColor: exitedRecord.isGraduated
                                          ? p.primarySoftBorder
                                          : p.indigoSoftBorder,
                                      icon: exitedRecord.isGraduated
                                          ? Icons.workspace_premium_outlined
                                          : Icons.swap_horiz_outlined,
                                    ),
                                    if (exitedRecord.destinationSchool != null)
                                      Text(
                                        'Destination: ${exitedRecord.destinationSchool}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: p.textSecondary,
                                        ),
                                      ),
                                    Text(
                                      exitedRecord.exitReason,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: p.textMuted,
                                      ),
                                    ),
                                    if (role == PortalRole.admin)
                                      OutlinedButton.icon(
                                        onPressed: isBusy
                                            ? null
                                            : () => runLockedAction(() async {
                                                final conflict = await ref
                                                    .read(
                                                      schoolEcsProvider
                                                          .notifier,
                                                    )
                                                    .restoreExitedLearnerToActive(
                                                      learnerId:
                                                          exitedRecord.id,
                                                    );
                                                if (!context.mounted) return;
                                                if (conflict != null) {
                                                  showActionSnackBar(
                                                    context,
                                                    kind: ActionFeedbackKind
                                                        .warning,
                                                    message: conflict.message,
                                                  );
                                                  return;
                                                }
                                                showActionSnackBar(
                                                  context,
                                                  kind: ActionFeedbackKind
                                                      .success,
                                                  message:
                                                      '${report.learner.name} re-enrolled to active learners.',
                                                );
                                              }),
                                        icon: const Icon(
                                          Icons.restore_outlined,
                                          size: 15,
                                        ),
                                        label: const Text('Re-enroll to Active'),
                                      ),
                                  ],
                                ),
                              ] else if (role == PortalRole.admin &&
                                  classroom != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 6),
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(6),
                                    onTap: () => PortalNavigator.go(
                                      context,
                                      '/classrooms/${classroom.id}',
                                    ),
                                    child: ScholaBadge(
                                      label:
                                          'Inspect ${classroom.name} Analytics',
                                      foreground: p.primary,
                                      background: p.primarySoftBg,
                                      borderColor: p.primarySoftBorder,
                                      icon: Icons.class_outlined,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _openExportReportDialog(
                          ecs,
                          report,
                          allowedSubjectIds: allowedSubjectIds,
                        ),
                        icon: const Icon(Icons.description_outlined, size: 16),
                        label: Text(tr('Export Report')),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          final cbe = buildLearnerCbeReport(
                            ecs,
                            report.learner.id,
                            allowedSubjectIds: allowedSubjectIds,
                          );
                          printHtml(
                            cbe != null
                                ? buildCbeTermReportHtml(
                                    ecs,
                                    cbe,
                                    longitudinalReport: report,
                                    allowedSubjectIds: allowedSubjectIds,
                                  )
                                : markdownToPrintableHtml(
                                    LearnerReportFormatter.toMarkdown(
                                      ecs,
                                      report,
                                      allowedSubjectIds: allowedSubjectIds,
                                    ),
                                    title:
                                        'Term Progress Report · ${report.learner.name}',
                                  ),
                          );
                        },
                        icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                        label: Text(tr('Print / Save as PDF')),
                      ),
                      if (role == PortalRole.admin) ...[
                        FilledButton.icon(
                          onPressed: () => _openEditLearnerDialog(
                            report.learner,
                            learnerFields.where((f) => !f.archived).toList(),
                            role,
                            ecs.locations,
                            exitedRecord: exitedRecord,
                            defaultExitYear: ecs.activeAcademicYear,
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
                ],
              ),
              const SizedBox(height: 16),
              Divider(height: 1, color: p.divider),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Time Period:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: p.textSecondary,
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ScholaSegmentedSwitch<TimeframePreset>(
                      compact: true,
                      selected: _preset,
                      onChanged: (presetVal) {
                        if (presetVal == TimeframePreset.custom) {
                          _pickCustomDateRange(report.learner);
                        } else {
                          setState(() => _preset = presetVal);
                        }
                      },
                      options: TimeframePreset.values
                          .map(
                            (tp) => ScholaSegmentOption(
                              value: tp,
                              label: tp == TimeframePreset.custom &&
                                      _preset == TimeframePreset.custom &&
                                      _customFrom != null &&
                                      _customTo != null
                                  ? 'Custom ($_customFrom -> $_customTo)'
                                  : tp.label,
                            ),
                          )
                          .toList(),
                    ),
                  ),
                  Text(
                    '${report.fromDate} -> ${report.toDate} · ${visibleWidgets.length} sections for ${role.label}',
                    style: TextStyle(fontSize: 12, color: p.textMuted),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Section:',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: p.textSecondary,
                    ),
                  ),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: ScholaSegmentedSwitch<String>(
                      compact: true,
                      selected: _sectionSegment,
                      onChanged: (seg) => setState(() => _sectionSegment = seg),
                      options: const [
                        ScholaSegmentOption(value: 'all', label: 'All Sections'),
                        ScholaSegmentOption(
                          value: 'overview',
                          label: 'Overview & Timetable',
                        ),
                        ScholaSegmentOption(
                          value: 'assessments',
                          label: 'Academic & Charts',
                        ),
                        ScholaSegmentOption(
                          value: 'diary',
                          label: 'Diary & Reading',
                        ),
                        ScholaSegmentOption(
                          value: 'attendance',
                          label: 'Attendance',
                        ),
                        ScholaSegmentOption(
                          value: 'timeline',
                          label: 'Timeline & Audit',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (visibleWidgets.isEmpty)
          ScholaEmptyState(
            icon: Icons.layers_clear_outlined,
            title: 'No sections match this filter',
            message: _sectionSegment == 'all'
                ? 'All profile sections are currently hidden for ${role.label}.'
                : 'This profile section is empty or hidden for ${role.label}.',
            action: _sectionSegment != 'all'
                ? OutlinedButton.icon(
                    onPressed: () => setState(() => _sectionSegment = 'all'),
                    icon: const Icon(Icons.filter_alt_off_outlined, size: 15),
                    label: const Text('Show All Sections'),
                  )
                : null,
          )
        else
          ...visibleWidgets.map(
            (w) => _buildWidget(
              context,
              w.id,
              ecs,
              report,
              role,
              scope,
              teacherId,
              learnerFields,
              p,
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
    TeacherScope scope,
    String teacherId,
    List<DynamicFieldDefinition> learnerFields,
    ScholaPalette p,
  ) {
    final canLog = role == PortalRole.admin ||
        (role == PortalRole.teacher && scope.hasTeacherProfile);
    final canAssess = role == PortalRole.admin ||
        (role == PortalRole.teacher &&
            scope.hasTeacherProfile &&
            scope.assignedSubjects.isNotEmpty);
    final allowedSubjectIds =
        role == PortalRole.teacher ? scope.assignedSubjectIds : null;
    final diaryFields = ecs.dynamicFields
        .where(
          (f) =>
              f.targetEntityType == EntityType.diaryEntry && f.isVisibleTo(role),
        )
        .toList();
    final assessFields = ecs.dynamicFields
        .where(
          (f) =>
              f.targetEntityType == EntityType.assessmentEntry &&
              f.isVisibleTo(role),
        )
        .toList();

    return ScholaCard(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(20),
      child: switch (widgetId) {
        PageWidgetId.learnerOverview => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LayoutBuilder(
                builder: (ctx, constraints) {
                  final cols = constraints.maxWidth >= 680
                      ? 4
                      : (constraints.maxWidth >= 380 ? 2 : 1);
                  final width = (constraints.maxWidth - (cols - 1) * 12) / cols;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      SizedBox(
                        width: width,
                        child: _kpi('Registered', report.learner.registeredAt, p),
                      ),
                      SizedBox(
                        width: width,
                        child: _kpi(
                          'Avg Assessment',
                          report.averageScore != null
                              ? '${report.averageScore}%'
                              : '—',
                          p,
                        ),
                      ),
                      SizedBox(
                        width: width,
                        child: _kpi(
                          'Attendance Rate',
                          report.attendanceRate != null
                              ? '${report.attendanceRate}%'
                              : '—',
                          p,
                        ),
                      ),
                      SizedBox(
                        width: width,
                        child: _kpi(
                          'Awards / Logs',
                          '${report.awardsCount} / ${report.diary.length}',
                          p,
                        ),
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
        PageWidgetId.learnerTimeline => Builder(
            builder: (context) {
              final filteredTimeline = report.timeline
                  .where(
                    (e) =>
                        _timelineFilter == 'all' ||
                        e.category == _timelineFilter,
                  )
                  .toList();
              final learnerLogs = ecs.activeYearAuditLogs
                  .where((log) => log.learnerId == report.learner.id)
                  .toList();
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Text(
                        'Unified Longitudinal Timeline (${filteredTimeline.length} events)',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: ScholaSegmentedSwitch<String>(
                          compact: true,
                          selected: _timelineFilter,
                          onChanged: (cat) =>
                              setState(() => _timelineFilter = cat),
                          options: const [
                            ScholaSegmentOption(value: 'all', label: 'All'),
                            ScholaSegmentOption(
                              value: 'assessment',
                              label: 'Assessments',
                            ),
                            ScholaSegmentOption(value: 'diary', label: 'Diary'),
                            ScholaSegmentOption(
                              value: 'attendance',
                              label: 'Attendance',
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Divider(height: 1, color: p.divider),
                  const SizedBox(height: 12),
                  if (filteredTimeline.isEmpty)
                    ScholaEmptyState(
                      icon: Icons.timeline_outlined,
                      title: 'No timeline events in range',
                      message: _timelineFilter == 'all'
                          ? 'Try expanding the selected time period above.'
                          : 'No $_timelineFilter events recorded for this period.',
                      action: _timelineFilter != 'all'
                          ? OutlinedButton.icon(
                              onPressed: () =>
                                  setState(() => _timelineFilter = 'all'),
                              icon: const Icon(
                                Icons.filter_alt_off_outlined,
                                size: 15,
                              ),
                              label: const Text('Show All Events'),
                            )
                          : null,
                    )
                  else
                    ...filteredTimeline.map(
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
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: p.textMuted,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                  Text(
                                    ev.title,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  if (ev.detail.isNotEmpty)
                                    Text(
                                      ev.detail,
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: p.textSecondary,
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
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (role != PortalRole.parent) ...[
                    const SizedBox(height: 12),
                    ScholaCollapsibleSection(
                      icon: Icons.history_edu_outlined,
                      title: 'Audit Events (Learner Scope)',
                      subtitle:
                          'Tracked staff and parent actions for this learner.',
                      badgeText: '${learnerLogs.length} Logs',
                      initiallyExpanded: false,
                      child: learnerLogs.isEmpty
                          ? Text(
                              'No tracked learner-specific audit events yet.',
                              style: TextStyle(fontSize: 12, color: p.textMuted),
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: learnerLogs
                                  .take(12)
                                  .map(
                                    (log) => Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        crossAxisAlignment:
                                            WrapCrossAlignment.center,
                                        children: [
                                          AuditAttributionPill(
                                            who:
                                                '${log.actorName} (${log.actorRole})',
                                            when: log.timestamp
                                                .replaceFirst('T', ' '),
                                          ),
                                          Text(
                                            '${log.action} ${log.entityType.replaceAll('_', ' ')}: ${log.detail}',
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: p.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                    ),
                  ],
                ],
              );
            },
          ),
        PageWidgetId.learnerAssessments => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Assessment Book & Subject Progression',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  if (canAssess) ...[
                    const SizedBox(width: 8),
                    FilledButton.tonalIcon(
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
                  ],
                ],
              ),
              const SizedBox(height: 12),
              if (report.assessments.isEmpty)
                ScholaEmptyState(
                  icon: Icons.assessment_outlined,
                  title: 'No assessments in selected timeframe',
                  message: canAssess
                      ? 'Record an evaluation or adjust the time period above to inspect subject progression.'
                      : 'No assessment records match this time period yet.',
                  action: canAssess
                      ? OutlinedButton.icon(
                          onPressed: () => showAssessmentEntryDialog(
                            context: context,
                            ref: ref,
                            role: role,
                            teacherId: teacherId,
                            initialLearnerId: report.learner.id,
                          ),
                          icon: const Icon(Icons.add, size: 15),
                          label: const Text('Record Assessment'),
                        )
                      : null,
                )
              else ...[
                Builder(
                  builder: (context) {
                    final progression =
                        LearnerLongitudinalSystem.computeSubjectProgression(
                      ecs,
                      report.learner.id,
                      report.fromDate,
                      report.toDate,
                      allowedSubjectIds: allowedSubjectIds,
                    );
                    final candles =
                        SyllabusCoverageSystem.buildScoreCandlesticks(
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
                            secondaryValue:
                                series.points.first.scorePercent.toDouble(),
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
                                  .where(
                                      (a) => a.mastery == MasteryLevel.exceeding)
                                  .length,
                              meetingCount: report.assessments
                                  .where(
                                      (a) => a.mastery == MasteryLevel.meeting)
                                  .length,
                              approachingCount: report.assessments
                                  .where((a) =>
                                      a.mastery == MasteryLevel.approaching)
                                  .length,
                              developingCount: report.assessments
                                  .where((a) =>
                                      a.mastery == MasteryLevel.developing)
                                  .length,
                            );
                            final bar = GranularBarChart(
                              title:
                                  'Subject Baseline vs Latest Score (Bar Chart)',
                              primaryLabel: 'Latest %',
                              secondaryLabel: 'Baseline %',
                              primaryColor: p.primary,
                              secondaryColor: p.textMuted,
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
                              children: [
                                candle,
                                const SizedBox(height: 14),
                                line,
                              ],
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
                  allowedSubjectIds: allowedSubjectIds,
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
                      color: p.surfaceSubtle,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                series.subjectName,
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                            ),
                            Text(
                              'Latest ${series.latestScore}% · $deltaText',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: series.delta >= 0 ? p.success : p.warning,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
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
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: p.textMuted,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                                Expanded(
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(4),
                                    child: LinearProgressIndicator(
                                      value: (pt.scorePercent / 100)
                                          .clamp(0.0, 1.0),
                                      minHeight: 8,
                                      backgroundColor: p.surfaceMuted,
                                      color: p.primary,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                SizedBox(
                                  width: 42,
                                  child: Text(
                                    '${pt.scorePercent}%',
                                    textAlign: TextAlign.end,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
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
                  final assessor =
                      ecs.teachers.where((t) => t.id == a.teacherId).firstOrNull;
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
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: p.textPrimary,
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
                          style: TextStyle(fontSize: 12, color: p.textSecondary),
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
              ],
              Builder(
                builder: (context) {
                  final cbeReport = buildLearnerCbeReport(
                    ecs,
                    report.learner.id,
                    allowedSubjectIds: allowedSubjectIds,
                  );
                  if (cbeReport == null ||
                      !cbeReport.subjects.any((s) => s.strands.isNotEmpty)) {
                    return const SizedBox.shrink();
                  }
                  return Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: ScholaCollapsibleSection(
                      icon: Icons.menu_book_outlined,
                      title: 'CBE Scheme Portfolio',
                      subtitle:
                          '${cbeReport.proficientRate}% Proficient across assessed substrands',
                      badgeText:
                          '${cbeReport.assessedCount}/${cbeReport.totalSubstrands}',
                      initiallyExpanded: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: cbeReport.subjects
                            .where((s) => s.strands.isNotEmpty)
                            .map((subj) {
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${subj.subjectName} (${subj.assessedCount}/${subj.totalSubstrands})',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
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
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: p.textSecondary,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            asm != null
                                                ? '${asm.mastery.shortCode} (${asm.scorePercent}%)'
                                                : 'Pending',
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              fontWeight: FontWeight.w700,
                                              color: asm != null
                                                  ? p.primary
                                                  : p.textMuted,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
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
                        }).toList(),
                      ),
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
                  Expanded(
                    child: Text(
                      'School Diary & Dynamic Awards',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  if (canLog) ...[
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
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
                  ],
                ],
              ),
              const SizedBox(height: 10),
              if (report.diary.isEmpty)
                ScholaEmptyState(
                  icon: Icons.book_outlined,
                  title: 'No diary entries in this timeframe',
                  message: canLog
                      ? 'Log a homework task, reading log, or observation for this learner.'
                      : 'No diary notes have been recorded for this period yet.',
                  action: canLog
                      ? OutlinedButton.icon(
                          onPressed: () => showDiaryEntryDialog(
                            context: context,
                            ref: ref,
                            role: role,
                            teacherId: teacherId,
                            initialLearnerId: report.learner.id,
                          ),
                          icon: const Icon(Icons.add, size: 15),
                          label: const Text('Add Diary Entry'),
                        )
                      : null,
                )
              else ...[
                if (report.diary
                    .any((d) => d.customFields['reading_minutes'] is num)) ...[
                  GranularBarChart(
                    title: 'Home Reading Minutes Trend (Bar Chart)',
                    primaryLabel: 'Reading Minutes',
                    primaryColor: const Color(0xFF10B981),
                    unitSuffix: 'm',
                    data: ([...report.diary]
                          ..sort((a, b) => a.date.compareTo(b.date)))
                        .map(
                          (d) => MetricBarDatum(
                            label: d.date.length >= 10
                                ? d.date.substring(5)
                                : d.date,
                            primaryValue:
                                ((d.customFields['reading_minutes'] as num?) ?? 0)
                                    .toDouble(),
                          ),
                        )
                        .toList(),
                  ),
                  const SizedBox(height: 12),
                ],
                ...report.diary.map(
                  (d) {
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
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w600,
                                        color: p.textPrimary,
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
                                            final wasSigned =
                                                d.parentAcknowledged;
                                            await ref
                                                .read(schoolEcsProvider.notifier)
                                                .toggleDiaryAcknowledgment(d.id);
                                            if (!context.mounted) return;
                                            showActionSnackBar(
                                              context,
                                              kind: wasSigned
                                                  ? ActionFeedbackKind.info
                                                  : ActionFeedbackKind.success,
                                              message: wasSigned
                                                  ? tr('Diary sign-off reopened.')
                                                  : tr('Diary signed off.'),
                                            );
                                          }),
                                  child: Text(
                                    isBusy
                                        ? tr('Saving...')
                                        : (d.parentAcknowledged
                                            ? tr('Signed')
                                            : tr('Sign Off')),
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
                                  'Competency: ${formatCurriculumTagName(d.coreCompetency, ecs.curriculumTags, CurriculumTagKind.competency)}',
                                if (d.coreValue?.isNotEmpty ?? false)
                                  'Value: ${formatCurriculumTagName(d.coreValue, ecs.curriculumTags, CurriculumTagKind.coreValue)}',
                                if (d.pciFocus?.isNotEmpty ?? false)
                                  'PCI: ${formatCurriculumTagName(d.pciFocus, ecs.curriculumTags, CurriculumTagKind.pci)}',
                              ].join(' · '),
                              style: TextStyle(
                                fontSize: 11,
                                color: p.indigo,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                          if (d.cslActivity != null && d.cslActivity!.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                'CSL Home Activity: ${d.cslActivity}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          if (d.teacherNote.isNotEmpty)
                            Text(
                              d.teacherNote,
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textSecondary,
                              ),
                            ),
                          if (d.parentComment != null &&
                              d.parentComment!.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                'Guardian PE&E Note: ${d.parentComment}',
                                style: TextStyle(fontSize: 12, color: p.success),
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
                  },
                ),
              ],
            ],
          ),
        PageWidgetId.learnerAttendance => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Class Register History',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 10),
              if (report.attendance.isEmpty)
                const ScholaEmptyState(
                  icon: Icons.fact_check_outlined,
                  title: 'No attendance records in timeframe',
                  message:
                      'Try expanding the selected time period or recording attendance in Class Register.',
                )
              else ...[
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
                ...report.attendance.map(
                  (r) {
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
                            style: TextStyle(fontSize: 12, color: p.textPrimary),
                          ),
                          AuditAttributionPill(
                            who: marker?.name ?? r.teacherId,
                            when: r.date,
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ],
            ],
          ),
        PageWidgetId.learnerTimetable => Builder(
            builder: (context) {
              final dayOrder = {
                for (final d in ecs.scheduleDays)
                  d.code.toLowerCase(): d.order,
              };
              final sortedSlots = ecs.activeYearTimetableSlots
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
                  Text(
                    'Weekly Class Timetable',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (sortedSlots.isEmpty)
                    const ScholaEmptyState(
                      icon: Icons.schedule_outlined,
                      title: 'No timetable slots scheduled',
                      message:
                          'Assign weekly periods to this classroom from the Timetable module.',
                    )
                  else
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: sortedSlots.map((slot) {
                        final subj = ecs.subjects
                            .where((s) => s.id == slot.subjectId)
                            .firstOrNull;
                        return ScholaBadge(
                          label:
                              '${slot.day} P${slot.period} (${slot.timeRange}): ${subj?.name ?? ''} · ${slot.room}',
                          foreground: p.textPrimary,
                          background: p.surfaceSubtle,
                          borderColor: p.border,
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
              Text(
                'Registration & Confidential Staff Health Note',
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Guardian: ${report.learner.parentName} · ${report.learner.guardianPhone} (${report.learner.enrollmentStatus})',
                style: TextStyle(fontSize: 13, color: p.textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                'Staff Note: ${report.learner.internalHealthNote}',
                style: TextStyle(fontSize: 12.5, color: p.textSecondary),
              ),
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

  Widget _kpi(String label, String value, ScholaPalette p) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: p.surfaceSubtle,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 11, color: p.textMuted)),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
