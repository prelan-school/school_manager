import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/ecs/academic_year.dart';
import '../../../../core/ecs/dynamic_field_factory.dart';
import '../../../../core/ecs/ecs_providers.dart';
import '../../../../core/ecs/school_entity.dart';
import '../../../../core/platform/web_io.dart';
import '../../../../core/utils/print_report.dart';
import '../../../../core/widgets/action_feedback.dart';
import '../../../assessment_books/domain/cbe_assessment_book_system.dart';
import '../../domain/learner.dart';
import '../../domain/learner_longitudinal_system.dart';

Future<void> showLearnerExportReportDialog(
  BuildContext context,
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
              if (context.mounted) {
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

Future<void> showLearnerEditDialog(
  BuildContext context,
  WidgetRef ref,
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
                        if (context.mounted) {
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

Future<void> showLearnerConfigureWidgetsDialog(BuildContext context) async {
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
