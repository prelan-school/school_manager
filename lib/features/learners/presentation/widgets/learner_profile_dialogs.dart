import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/ecs/academic_year.dart';
import '../../../../core/ecs/dynamic_field_factory.dart';
import '../../../../core/ecs/ecs_providers.dart';
import '../../../../core/ecs/school_entity.dart';
import '../../../../core/ecs/uniqueness_engine.dart';
import '../../../../core/platform/web_io.dart';
import '../../../../core/utils/print_report.dart';
import '../../../../core/widgets/action_feedback.dart';
import '../../../../core/widgets/unique_conflict_banner.dart';
import '../../../assessment_books/domain/cbe_assessment_book_system.dart';
import '../../../auth/data/firebase_auth_repository.dart';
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
  List<ClassroomEntity> classrooms = const [],
  ExitedLearnerRecord? exitedRecord,
  required String defaultExitYear,
}) async {
  final nameCtrl = TextEditingController(text: learner.name);
  final admCtrl = TextEditingController(text: learner.admissionNo);
  var selectedClassroomId = learner.classroomId;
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
  final parentEmailCtrl = TextEditingController(text: learner.parentEmail);
  final phoneCtrl = TextEditingController(text: learner.guardianPhone);
  final healthCtrl = TextEditingController(text: learner.internalHealthNote);
  final customValues = Map<String, dynamic>.from(learner.customFields);
  String? error;
  UniqueConflict? serverConflict;
  var isSubmitting = false;
  var sendSetupEmailOnChange = true;

  final previousParentEmail = learner.parentEmail.trim().toLowerCase();
  final firebaseReady = ref.read(firebaseReadyProvider);
  final emailRegex = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  await showDialog<void>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final p = ctx.schola;
        final isExitedStatus = LearnerEntity.isTerminalStatus(status);
        final isTransferStatus = LearnerEntity.isTransferredStatus(status);
        final typedEmailLower = parentEmailCtrl.text.trim().toLowerCase();
        final emailChanged = typedEmailLower.isNotEmpty &&
            typedEmailLower != previousParentEmail;
        final typedAdm = admCtrl.text.trim();
        final liveConflict = typedAdm.isEmpty
            ? null
            : UniquenessRegistry.checkLearnerAdm(
                ref.read(schoolEcsProvider),
                typedAdm,
                ignoreLearnerId: learner.id,
              );
        final activeConflict = serverConflict ?? liveConflict;
        return AlertDialog(
          title: const Text('Edit Learner & Parent Details'),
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
                      labelText: 'Full Name *',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: admCtrl,
                    onChanged: (_) => setModalState(() {
                      serverConflict = null;
                      error = null;
                    }),
                    decoration: InputDecoration(
                      labelText: 'Admission Number',
                      helperText: learner.admissionNo.isNotEmpty
                          ? 'Leave empty to keep ${learner.admissionNo}'
                          : 'Enter an admission number',
                    ),
                  ),
                  if (classrooms.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey(('dd_learner_cls', selectedClassroomId)),
                      initialValue: classrooms.any(
                              (c) => c.id == selectedClassroomId)
                          ? selectedClassroomId
                          : classrooms.first.id,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Class / Stream',
                      ),
                      items: classrooms
                          .map(
                            (c) => DropdownMenuItem(
                              value: c.id,
                              child: Text(c.name, overflow: TextOverflow.ellipsis),
                            ),
                          )
                          .toList(),
                      onChanged: isSubmitting
                          ? null
                          : (v) {
                              if (v != null) {
                                setModalState(() => selectedClassroomId = v);
                              }
                            },
                    ),
                  ],
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: ValueKey(('dd_23', status)),
                    initialValue: statusOptions.contains(status)
                        ? status
                        : 'Active',
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Status',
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
                        labelText: 'Home Area / Bus Route',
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
                  const SizedBox(height: 16),
                  Text(
                    'Parent / Guardian Details',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: parentCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Parent / Guardian Name',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: parentEmailCtrl,
                    keyboardType: TextInputType.emailAddress,
                    onChanged: (_) => setModalState(() => error = null),
                    decoration: const InputDecoration(
                      labelText: 'Parent / Guardian Email',
                      hintText: 'e.g. parent@example.com',
                    ),
                  ),
                  if (firebaseReady && emailChanged) ...[
                    const SizedBox(height: 6),
                    CheckboxListTile(
                      value: sendSetupEmailOnChange,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      onChanged: isSubmitting
                          ? null
                          : (v) => setModalState(
                                () => sendSetupEmailOnChange = v ?? true,
                              ),
                      title: Text(
                        'Send password setup email to new address',
                        style: TextStyle(fontSize: 12.5, color: p.textPrimary),
                      ),
                      subtitle: Text(
                        'Also links this learner to the new email and unlinks the old one.',
                        style: TextStyle(fontSize: 11.5, color: p.textMuted),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  TextField(
                    controller: phoneCtrl,
                    keyboardType: TextInputType.phone,
                    decoration: const InputDecoration(
                      labelText: 'Parent / Guardian Phone',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: healthCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Staff Health Note',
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
                  if (activeConflict != null) ...[
                    const SizedBox(height: 10),
                    UniqueConflictBanner(
                      conflict: activeConflict,
                      busy: isSubmitting,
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
              onPressed: isSubmitting || liveConflict != null
                  ? null
                  : () async {
                      if (nameCtrl.text.trim().isEmpty) {
                        setModalState(
                          () => error = 'Learner name is required.',
                        );
                        return;
                      }
                      final cleanEmail = parentEmailCtrl.text.trim();
                      if (cleanEmail.isNotEmpty &&
                          !emailRegex.hasMatch(cleanEmail)) {
                        setModalState(
                          () => error =
                              'Enter a valid parent email address, or leave it blank.',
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
                        serverConflict = null;
                        isSubmitting = true;
                      });
                      try {
                        final conflict = await ref
                            .read(schoolEcsProvider.notifier)
                            .updateLearnerProfile(
                              learnerId: learner.id,
                              name: nameCtrl.text,
                              admissionNo: admCtrl.text,
                              classroomId: selectedClassroomId,
                              enrollmentStatus: status,
                              parentName: parentCtrl.text,
                              parentEmail: cleanEmail,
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
                        if (conflict != null) {
                          if (dialogCtx.mounted) {
                            setModalState(() {
                              isSubmitting = false;
                              serverConflict = conflict;
                            });
                          }
                          return;
                        }
                        var feedbackKind = ActionFeedbackKind.success;
                        var feedbackMsg = 'Saved learner and parent details.';
                        if (firebaseReady &&
                            cleanEmail.isNotEmpty &&
                            cleanEmail.toLowerCase() != previousParentEmail) {
                          try {
                            final currentUser =
                                ref.read(currentUserProvider).value;
                            final authRepo = FirebaseAuthRepository(
                              ref.read(activeFirebaseAuthProvider),
                              ref.read(activeFirestoreProvider),
                            );
                            final relinkRes =
                                await authRepo.relinkParentForLearner(
                              learnerId: learner.id,
                              previousEmail: previousParentEmail,
                              newEmail: cleanEmail,
                              displayName: parentCtrl.text.trim(),
                              invitedBy: currentUser?.displayName ??
                                  currentUser?.email,
                              sendResetLink: sendSetupEmailOnChange,
                            );
                            if (sendSetupEmailOnChange) {
                              if (relinkRes.linkSent) {
                                feedbackMsg =
                                    'Saved details, linked $cleanEmail, and sent a password setup email.';
                              } else if (relinkRes.linkError != null) {
                                feedbackKind = ActionFeedbackKind.warning;
                                feedbackMsg =
                                    'Saved details and linked $cleanEmail, but the setup email failed (${relinkRes.linkError}).';
                              }
                            } else {
                              feedbackMsg =
                                  'Saved details and linked $cleanEmail.';
                            }
                          } catch (authErr) {
                            feedbackKind = ActionFeedbackKind.warning;
                            feedbackMsg =
                                'Saved details, but could not update parent login for $cleanEmail: $authErr';
                          }
                        }
                        if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                        if (context.mounted) {
                          showActionSnackBar(
                            context,
                            kind: feedbackKind,
                            message: feedbackMsg,
                          );
                        }
                      } catch (e) {
                        setModalState(() {
                          isSubmitting = false;
                          error = 'Could not save changes: $e';
                        });
                      }
                    },
              child: Text(isSubmitting ? 'Saving...' : 'Save Changes'),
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
