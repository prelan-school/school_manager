import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/ecs/academic_year.dart';
import '../../../../core/ecs/ecs_providers.dart';
import '../../../../core/widgets/action_feedback.dart';
import '../../../../core/widgets/blocking_lottie_overlay.dart';
import '../../domain/learner.dart';

const List<String> _promoteReasons = [
  'Promoted to next grade',
  'Stream rebalancing',
  'Repeating current grade',
  'Administrative correction',
  'Other',
];

const List<String> _graduateReasons = [
  'Completed terminal grade',
  'End-of-year graduation',
  'Transitioned to next school level',
  'Other',
];

const List<String> _transferReasons = [
  'Family relocation',
  'Transferred to another school',
  'Withdrew',
  'Other',
];

const List<String> _reenrollReasons = [
  'Returning learner',
  'Re-admitted after transfer',
  'Undo accidental exit',
  'Other',
];

List<String> _reasonPresetsFor(BulkLearnerActionType action) => switch (action) {
  BulkLearnerActionType.promote => _promoteReasons,
  BulkLearnerActionType.graduate => _graduateReasons,
  BulkLearnerActionType.transfer => _transferReasons,
  BulkLearnerActionType.reenroll => _reenrollReasons,
};

String _titleFor(BulkLearnerActionType action) => switch (action) {
  BulkLearnerActionType.promote => 'Promote / Move Learners',
  BulkLearnerActionType.graduate => 'Graduate Learners',
  BulkLearnerActionType.transfer => 'Transfer Learners',
  BulkLearnerActionType.reenroll => 'Re-enroll Learners',
};

String _confirmVerbFor(BulkLearnerActionType action) => switch (action) {
  BulkLearnerActionType.promote => 'Move',
  BulkLearnerActionType.graduate => 'Graduate',
  BulkLearnerActionType.transfer => 'Transfer',
  BulkLearnerActionType.reenroll => 'Re-enroll',
};

/// Shows a two-step preview, reason, and safety-confirmation dialog for
/// collective learner actions. Returns the [BulkLearnerActionResult] if the
/// action was executed, or `null` if cancelled.
Future<BulkLearnerActionResult?> showBulkLearnerActionDialog({
  required BuildContext context,
  required SchoolEcsState ecs,
  required SchoolEcsNotifier notifier,
  required BulkLearnerActionType action,
  required List<LearnerEntity> learners,
}) async {
  if (learners.isEmpty) return null;

  final presets = _reasonPresetsFor(action);
  var selectedReasonPreset = presets.first;
  final customNoteCtrl = TextEditingController();
  final yearCtrl = TextEditingController(text: ecs.activeAcademicYear);
  final destSchoolCtrl = TextEditingController();
  final confirmCountCtrl = TextEditingController();

  final activeIds = learners.map((l) => l.id).toSet();
  String? targetClassroomId =
      action == BulkLearnerActionType.promote
          ? ecs.classrooms.firstOrNull?.id
          : (action == BulkLearnerActionType.reenroll ? '__KEEP__' : null);
  var showLearnerList = learners.length <= 12;
  var isSubmitting = false;
  String? error;

  final classNameById = {for (final c in ecs.classrooms) c.id: c.name};
  final isExitAction =
      action == BulkLearnerActionType.graduate ||
      action == BulkLearnerActionType.transfer;
  final requiresClassPicker =
      action == BulkLearnerActionType.promote ||
      action == BulkLearnerActionType.reenroll;

  BulkLearnerActionResult? outcome;

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (modalCtx, setModalState) {
        final p = modalCtx.schola;
        final includedLearners =
            learners.where((l) => activeIds.contains(l.id)).toList();
        final includedCount = includedLearners.length;
        final alreadyInTargetCount =
            action == BulkLearnerActionType.promote && targetClassroomId != null
                ? includedLearners
                    .where((l) => l.classroomId == targetClassroomId)
                    .length
                : 0;
        final effectiveMoveCount = includedCount - alreadyInTargetCount;
        final requiresTypedConfirm =
            includedCount > 0 && (isExitAction || includedCount >= 10);
        final typedMatches =
            !requiresTypedConfirm ||
            confirmCountCtrl.text.trim() == '$includedCount';

        return AlertDialog(
          title: Text('${_titleFor(action)} ($includedCount selected)'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isExitAction ? p.warningSoftBg : p.surfaceSubtle,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: isExitAction ? p.warningBorder : p.border,
                      ),
                    ),
                    child: Text(
                      switch (action) {
                        BulkLearnerActionType.promote =>
                          'Moves the selected learners to the target classroom and writes a single summary audit entry. You can undo right after saving.',
                        BulkLearnerActionType.graduate =>
                          'Moves the selected learners out of the active roster into Graduated history while keeping all past assessments, attendance, and diary records intact.',
                        BulkLearnerActionType.transfer =>
                          'Moves the selected learners out of the active roster into Transferred history with reason and optional destination school.',
                        BulkLearnerActionType.reenroll =>
                          'Restores the selected exited learners back into the active school roster. Admission number conflicts are skipped safely.',
                      },
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.45,
                        color: isExitAction ? p.warning : p.textSecondary,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (requiresClassPicker) ...[
                    DropdownButtonFormField<String>(
                      key: ValueKey(('bulk_cls', action, targetClassroomId)),
                      initialValue: targetClassroomId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: action == BulkLearnerActionType.promote
                            ? 'Target Class / Stream *'
                            : 'Restore to Class / Stream',
                      ),
                      items: [
                        if (action == BulkLearnerActionType.reenroll)
                          const DropdownMenuItem(
                            value: '__KEEP__',
                            child: Text('Keep each learner\'s previous class'),
                          ),
                        ...ecs.classrooms.map(
                          (c) => DropdownMenuItem(
                            value: c.id,
                            child: Text(c.name, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                      ],
                      onChanged: isSubmitting
                          ? null
                          : (v) => setModalState(() {
                              targetClassroomId = v;
                              error = null;
                            }),
                    ),
                    if (alreadyInTargetCount > 0) ...[
                      const SizedBox(height: 6),
                      Text(
                        '$alreadyInTargetCount of $includedCount selected learner(s) are already in ${classNameById[targetClassroomId] ?? 'that class'} and will be skipped.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: p.textMuted,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                  ],
                  if (isExitAction) ...[
                    TextField(
                      controller: yearCtrl,
                      enabled: !isSubmitting,
                      decoration: const InputDecoration(
                        labelText: 'Cohort Year *',
                        hintText: 'e.g. 2026',
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  DropdownButtonFormField<String>(
                    key: ValueKey(('bulk_reason', action, selectedReasonPreset)),
                    initialValue: selectedReasonPreset,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Reason *',
                    ),
                    items: presets
                        .map(
                          (r) => DropdownMenuItem(
                            value: r,
                            child: Text(r, overflow: TextOverflow.ellipsis),
                          ),
                        )
                        .toList(),
                    onChanged: isSubmitting
                        ? null
                        : (v) {
                            if (v != null) {
                              setModalState(() {
                                selectedReasonPreset = v;
                                error = null;
                              });
                            }
                          },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: customNoteCtrl,
                    enabled: !isSubmitting,
                    maxLength: 200,
                    decoration: InputDecoration(
                      labelText: selectedReasonPreset == 'Other'
                          ? 'Describe reason *'
                          : 'Additional note (optional)',
                      hintText: selectedReasonPreset == 'Other'
                          ? 'Enter the reason for this batch change'
                          : 'e.g. Term 3 board decision or class note',
                      counterText: '',
                    ),
                  ),
                  if (action == BulkLearnerActionType.transfer) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: destSchoolCtrl,
                      enabled: !isSubmitting,
                      maxLength: 160,
                      decoration: const InputDecoration(
                        labelText: 'Destination school (optional)',
                        hintText: 'Receiving school name',
                        counterText: '',
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () =>
                        setModalState(() => showLearnerList = !showLearnerList),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: p.surfaceSubtle,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            showLearnerList
                                ? Icons.expand_less
                                : Icons.expand_more,
                            size: 18,
                            color: p.textSecondary,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              'Review selected learners ($includedCount of ${learners.length}) — uncheck exceptions',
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
                  if (showLearnerList) ...[
                    const SizedBox(height: 6),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxHeight: 190),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.border),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: learners.length,
                          separatorBuilder: (_, __) =>
                              Divider(height: 1, color: p.divider),
                          itemBuilder: (_, idx) {
                            final l = learners[idx];
                            final checked = activeIds.contains(l.id);
                            final clsLabel =
                                classNameById[l.classroomId] ?? l.classroomId;
                            return CheckboxListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              value: checked,
                              onChanged: isSubmitting
                                  ? null
                                  : (val) => setModalState(() {
                                      if (val ?? false) {
                                        activeIds.add(l.id);
                                      } else {
                                        activeIds.remove(l.id);
                                      }
                                      error = null;
                                    }),
                              title: Text(
                                l.name,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: p.textPrimary,
                                ),
                              ),
                              subtitle: Text(
                                '${l.admissionNo} · $clsLabel',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: p.textMuted,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                  if (requiresTypedConfirm) ...[
                    const SizedBox(height: 14),
                    TextField(
                      controller: confirmCountCtrl,
                      enabled: !isSubmitting,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setModalState(() => error = null),
                      decoration: InputDecoration(
                        labelText:
                            'Type $includedCount to confirm this batch action *',
                        hintText: '$includedCount',
                        prefixIcon: const Icon(
                          Icons.shield_outlined,
                          size: 18,
                        ),
                      ),
                    ),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      error!,
                      style: TextStyle(
                        fontSize: 12,
                        color: p.danger,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: (isSubmitting ||
                      includedCount == 0 ||
                      !typedMatches ||
                      (action == BulkLearnerActionType.promote &&
                          effectiveMoveCount <= 0))
                  ? null
                  : () async {
                      final note = customNoteCtrl.text.trim();
                      if (selectedReasonPreset == 'Other' && note.isEmpty) {
                        setModalState(
                          () => error = 'Describe the reason for this action.',
                        );
                        return;
                      }
                      if (isExitAction &&
                          !isValidAcademicYearId(yearCtrl.text.trim())) {
                        setModalState(
                          () => error =
                              'Enter a valid 4-digit cohort year (2000 to 2099).',
                        );
                        return;
                      }
                      if (action == BulkLearnerActionType.promote &&
                          (targetClassroomId == null ||
                              targetClassroomId!.isEmpty)) {
                        setModalState(
                          () => error = 'Select a target classroom.',
                        );
                        return;
                      }

                      final combinedReason = selectedReasonPreset == 'Other'
                          ? note
                          : (note.isNotEmpty
                              ? '$selectedReasonPreset — $note'
                              : selectedReasonPreset);
                      final ids = includedLearners.map((l) => l.id).toList();

                      setModalState(() {
                        isSubmitting = true;
                        error = null;
                      });

                      try {
                        outcome = await UiBlockingController.instance.run(() {
                          return switch (action) {
                            BulkLearnerActionType.promote =>
                              notifier.bulkPromoteLearners(
                                learnerIds: ids,
                                targetClassroomId: targetClassroomId!,
                                reason: combinedReason,
                              ),
                            BulkLearnerActionType.graduate =>
                              notifier.bulkGraduateLearners(
                                learnerIds: ids,
                                year: yearCtrl.text.trim(),
                                reason: combinedReason,
                              ),
                            BulkLearnerActionType.transfer =>
                              notifier.bulkTransferLearners(
                                learnerIds: ids,
                                year: yearCtrl.text.trim(),
                                reason: combinedReason,
                                destinationSchool: destSchoolCtrl.text.trim(),
                              ),
                            BulkLearnerActionType.reenroll =>
                              notifier.bulkRestoreExitedLearners(
                                learnerIds: ids,
                                targetClassroomId:
                                    targetClassroomId == '__KEEP__'
                                        ? null
                                        : targetClassroomId,
                                reason: combinedReason,
                              ),
                          };
                        }, message: 'Updating $includedCount learners...');
                        if (dialogCtx.mounted) {
                          Navigator.of(dialogCtx).pop();
                        }
                      } catch (e) {
                        if (dialogCtx.mounted) {
                          setModalState(() {
                            isSubmitting = false;
                            error = 'Batch update failed: $e';
                          });
                        }
                      }
                    },
              child: Text(
                isSubmitting
                    ? 'Saving...'
                    : '${_confirmVerbFor(action)} $includedCount',
              ),
            ),
          ],
        );
      },
    ),
  );

  customNoteCtrl.dispose();
  yearCtrl.dispose();
  destSchoolCtrl.dispose();
  confirmCountCtrl.dispose();
  return outcome;
}

/// Shows a crisp post-batch SnackBar with exact updated/skipped/failed counts
/// and a one-click Undo action whenever the batch made changes.
void showBulkLearnerResultSnackBar({
  required BuildContext context,
  required SchoolEcsNotifier notifier,
  required BulkLearnerActionResult result,
  VoidCallback? onAfterUndo,
}) {
  if (!context.mounted) return;
  final kind = result.failures.isNotEmpty
      ? (result.updatedCount > 0
          ? ActionFeedbackKind.warning
          : ActionFeedbackKind.error)
      : (result.updatedCount > 0
          ? ActionFeedbackKind.success
          : ActionFeedbackKind.info);

  final snapshot = result.undoSnapshot;
  showActionSnackBar(
    context,
    kind: kind,
    duration: const Duration(seconds: 8),
    message: result.summaryMessage,
    action: (snapshot != null && result.updatedCount > 0)
        ? SnackBarAction(
            label: 'UNDO',
            textColor: Colors.white,
            onPressed: () async {
              final undone = await UiBlockingController.instance.run(
                () => notifier.undoBulkLearnerAction(snapshot),
                message: 'Undoing batch update...',
              );
              onAfterUndo?.call();
              if (!context.mounted) return;
              showActionSnackBar(
                context,
                kind: undone.failures.isEmpty
                    ? ActionFeedbackKind.info
                    : ActionFeedbackKind.warning,
                duration: const Duration(seconds: 5),
                message: undone.summaryMessage,
              );
            },
          )
        : null,
  );
}
