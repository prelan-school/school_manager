import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../app/app_theme.dart';
import '../../features/auth/data/firebase_auth_repository.dart';
import '../ecs/academic_year.dart';
import '../ecs/annual_rollover.dart';
import '../ecs/ecs_providers.dart';
import 'action_feedback.dart';

Future<String?> _verifyAdminAuthorization({
  required WidgetRef ref,
  required String password,
}) async {
  final currentUser = ref.read(currentUserProvider).value;
  if (currentUser == null) {
    return 'No signed-in administrator account found.';
  }
  if (currentUser.isDemoMode || !ref.read(firebaseReadyProvider)) {
    return ref.read(localAuthAccountsProvider.notifier).verifyPassword(
          email: currentUser.email,
          password: password,
        );
  }
  final repo = FirebaseAuthRepository(
    ref.read(activeFirebaseAuthProvider),
    ref.read(activeFirestoreProvider),
  );
  if (repo.currentUserHasPasswordProvider()) {
    return repo.verifyCurrentAdminPassword(password);
  }
  return repo.reauthenticateWithGoogleForSensitiveAction();
}

bool _requiresAdminPasswordField(WidgetRef ref) {
  final currentUser = ref.read(currentUserProvider).value;
  if (currentUser == null) return true;
  if (currentUser.isDemoMode || !ref.read(firebaseReadyProvider)) {
    return true;
  }
  final repo = FirebaseAuthRepository(
    ref.read(activeFirebaseAuthProvider),
    ref.read(activeFirestoreProvider),
  );
  return repo.currentUserHasPasswordProvider();
}

Future<void> showAnnualRolloverDialog({
  required BuildContext context,
  required WidgetRef ref,
}) async {
  final notifier = ref.read(schoolEcsProvider.notifier);
  await Future.wait([
    notifier.ensureCatalogLoaded(),
    notifier.ensureLearnersLoaded(),
    notifier.ensureAnnualRolloversLoaded(),
  ]);
  if (!context.mounted) return;

  final initialState = ref.read(schoolEcsProvider);
  final fromYearCtrl = TextEditingController(
    text: initialState.activeAcademicYear,
  );
  final toYearCtrl = TextEditingController(
    text: AnnualRolloverPlanner.suggestNextYear(initialState.activeAcademicYear),
  );
  final confirmPhraseCtrl = TextEditingController();
  final passwordCtrl = TextEditingController();
  var acknowledged = false;
  var obscurePassword = true;
  var isExecuting = false;
  String? error;

  final needsPassword = _requiresAdminPasswordField(ref);
  final adminEmail = ref.read(currentUserProvider).value?.email ?? 'Admin';

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogCtx) => Consumer(
      builder: (ctx, modalRef, _) {
        final ecs = modalRef.watch(schoolEcsProvider);
        return StatefulBuilder(
          builder: (innerCtx, setModalState) {
            final p = innerCtx.schola;
            final fromYear = fromYearCtrl.text.trim();
            final toYear = toYearCtrl.text.trim();
            final yearsValid = isValidAcademicYearId(fromYear) &&
                isValidAcademicYearId(toYear) &&
                int.parse(toYear) > int.parse(fromYear);
            final expectedPhrase = yearsValid ? 'ROLL YEAR $toYear' : 'ROLL YEAR';
            final plan = yearsValid
                ? AnnualRolloverPlanner.buildPlan(
                    state: ecs,
                    fromYear: fromYear,
                    toYear: toYear,
                  )
                : null;
            final phraseMatches =
                confirmPhraseCtrl.text.trim().toUpperCase() == expectedPhrase;
            final canSubmit = !isExecuting &&
                yearsValid &&
                plan != null &&
                plan.totalAffected > 0 &&
                acknowledged &&
                phraseMatches &&
                (!needsPassword || passwordCtrl.text.isNotEmpty);

            return AlertDialog(
              title: const Text('Roll Yearly Updates to School'),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 560),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: p.warningSoftBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.warningBorder),
                        ),
                        child: Text(
                          'This school-wide operation automatically advances every active learner to the next grade (for example Grade 1 to Grade 2, Grade 2 to Grade 3), moves Grade 12 cohorts into the year-partitioned Graduated directory (graduated/{year}/students), and transitions the active academic year. You can inspect graduates anytime or reverse the rollover via Roll Back Annual Proceedings.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: p.textPrimary,
                            height: 1.4,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: fromYearCtrl,
                              enabled: !isExecuting,
                              onChanged: (_) => setModalState(() => error = null),
                              decoration: const InputDecoration(
                                labelText: 'Closing Academic Year *',
                                hintText: 'e.g. 2026',
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: toYearCtrl,
                              enabled: !isExecuting,
                              onChanged: (_) => setModalState(() => error = null),
                              decoration: const InputDecoration(
                                labelText: 'New Active Academic Year *',
                                hintText: 'e.g. 2027',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (!yearsValid)
                        Text(
                          'Enter valid 4-digit years where the new active year is later than the closing year.',
                          style: TextStyle(fontSize: 12, color: p.danger),
                        )
                      else if (plan != null) ...[
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: p.surfaceSubtle,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: p.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Promotion Preview ($fromYear -> $toYear)',
                                style: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  ScholaBadge(
                                    label: 'Promoting: ${plan.promotedCount}',
                                    foreground: p.primary,
                                    background: p.primarySoftBg,
                                    borderColor: p.primarySoftBorder,
                                  ),
                                  ScholaBadge(
                                    label: 'Graduating: ${plan.graduatedCount}',
                                    foreground: p.success,
                                    background: p.successSoftBg,
                                  ),
                                  ScholaBadge(
                                    label:
                                        'Auto-Created Streams: ${plan.autoCreatedClassrooms.length}',
                                    foreground: p.indigo,
                                    background: p.indigoSoftBg,
                                    borderColor: p.indigoSoftBorder,
                                  ),
                                  if (plan.skippedCount > 0)
                                    ScholaBadge(
                                      label: 'Unchanged: ${plan.skippedCount}',
                                      foreground: p.textSecondary,
                                      background: p.surfaceMuted,
                                    ),
                                ],
                              ),
                              if (plan.gradeTransitionCounts.isNotEmpty) ...[
                                const SizedBox(height: 10),
                                for (final entry
                                    in plan.gradeTransitionCounts.entries)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 3),
                                    child: Text(
                                      '- ${entry.key}: ${entry.value} learner${entry.value == 1 ? '' : 's'}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        color: p.textSecondary,
                                      ),
                                    ),
                                  ),
                              ],
                              if (plan.autoCreatedClassrooms.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Text(
                                  'Next-grade classrooms that will be created automatically:',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                for (final cls in plan.autoCreatedClassrooms)
                                  Text(
                                    '- ${cls.name} (Room ${cls.roomCode})',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: p.textMuted,
                                    ),
                                  ),
                              ],
                              if (plan.warnings.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                for (final w in plan.warnings)
                                  Text(
                                    '- $w',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: p.warning,
                                    ),
                                  ),
                              ],
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 12),
                      CheckboxListTile(
                        contentPadding: EdgeInsets.zero,
                        dense: true,
                        value: acknowledged,
                        onChanged: isExecuting
                            ? null
                            : (v) => setModalState(() {
                                  acknowledged = v ?? false;
                                  error = null;
                                }),
                        title: const Text(
                          'I confirm I have reviewed the grade counts above and want to advance all eligible learners to their next grade.',
                          style: TextStyle(fontSize: 12.5),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: confirmPhraseCtrl,
                        enabled: !isExecuting,
                        onChanged: (_) => setModalState(() => error = null),
                        decoration: InputDecoration(
                          labelText: 'Type "$expectedPhrase" to confirm *',
                          hintText: expectedPhrase,
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (needsPassword)
                        TextField(
                          controller: passwordCtrl,
                          enabled: !isExecuting,
                          obscureText: obscurePassword,
                          onChanged: (_) => setModalState(() => error = null),
                          decoration: InputDecoration(
                            labelText: 'Admin Password ($adminEmail) *',
                            hintText: 'Enter your administrator password',
                            suffixIcon: IconButton(
                              tooltip: obscurePassword
                                  ? 'Show password'
                                  : 'Hide password',
                              icon: Icon(
                                obscurePassword
                                    ? Icons.visibility_outlined
                                    : Icons.visibility_off_outlined,
                                size: 18,
                              ),
                              onPressed: () => setModalState(
                                () => obscurePassword = !obscurePassword,
                              ),
                            ),
                          ),
                        )
                      else
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: p.primarySoftBg,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: p.primarySoftBorder),
                          ),
                          child: Text(
                            'Your admin session ($adminEmail) uses Google Sign-In without an email password. Clicking Confirm will open a Google re-authentication check before proceeding.',
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      if (error != null) ...[
                        const SizedBox(height: 10),
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: p.dangerSoftBg,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: p.dangerBorder),
                          ),
                          child: Text(
                            error!,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: p.danger,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isExecuting
                      ? null
                      : () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton.icon(
                  onPressed: canSubmit
                      ? () async {
                          setModalState(() {
                            isExecuting = true;
                            error = null;
                          });
                          final authErr = await _verifyAdminAuthorization(
                            ref: modalRef,
                            password: passwordCtrl.text,
                          );
                          if (authErr != null) {
                            if (dialogCtx.mounted) {
                              setModalState(() {
                                isExecuting = false;
                                error = authErr;
                              });
                            }
                            return;
                          }
                          final result = await notifier.executeAnnualRollover(
                            fromYear: fromYear,
                            toYear: toYear,
                          );
                          if (result.error != null) {
                            if (dialogCtx.mounted) {
                              setModalState(() {
                                isExecuting = false;
                                error = result.error;
                              });
                            }
                            return;
                          }
                          if (dialogCtx.mounted) {
                            Navigator.of(dialogCtx).pop();
                          }
                          if (context.mounted) {
                            final rec = result.record!;
                            showActionSnackBar(
                              context,
                              kind: ActionFeedbackKind.success,
                              message:
                                  'Annual rollover complete (${rec.fromYear} -> ${rec.toYear}): promoted ${rec.promotedCount} learner(s), graduated ${rec.graduatedCount}.',
                            );
                          }
                        }
                      : null,
                  icon: Icon(
                    isExecuting ? Icons.sync : Icons.upgrade_outlined,
                    size: 16,
                  ),
                  label: Text(
                    isExecuting
                        ? 'Applying Rollover...'
                        : 'Confirm & Roll Yearly Updates',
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

Future<void> showRollbackAnnualProceedingsDialog({
  required BuildContext context,
  required WidgetRef ref,
  AnnualRolloverRecord? targetRecord,
}) async {
  final notifier = ref.read(schoolEcsProvider.notifier);
  await notifier.ensureAnnualRolloversLoaded();
  if (!context.mounted) return;

  final ecs = ref.read(schoolEcsProvider);
  final record = targetRecord ??
      ecs.annualRollovers.where((r) => r.isApplied).firstOrNull;
  if (record == null) {
    showActionSnackBar(
      context,
      kind: ActionFeedbackKind.info,
      message: 'No applied annual rollover is available to roll back.',
    );
    return;
  }

  final confirmPhraseCtrl = TextEditingController();
  final passwordCtrl = TextEditingController();
  var acknowledged = false;
  var obscurePassword = true;
  var isExecuting = false;
  String? error;

  final expectedPhrase = 'ROLL BACK ${record.toYear}';
  final needsPassword = _requiresAdminPasswordField(ref);
  final adminEmail = ref.read(currentUserProvider).value?.email ?? 'Admin';

  final restoreCounts = <String, int>{};
  for (final snap in record.learnerSnapshots) {
    final key = '${snap.toGrade} -> ${snap.fromGrade}';
    restoreCounts[key] = (restoreCounts[key] ?? 0) + 1;
  }

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogCtx) => Consumer(
      builder: (ctx, modalRef, _) => StatefulBuilder(
        builder: (innerCtx, setModalState) {
          final p = innerCtx.schola;
          final phraseMatches =
              confirmPhraseCtrl.text.trim().toUpperCase() == expectedPhrase;
          final canSubmit = !isExecuting &&
              acknowledged &&
              phraseMatches &&
              (!needsPassword || passwordCtrl.text.isNotEmpty);

          return AlertDialog(
            title: const Text('Roll Back Annual Proceedings'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: p.dangerSoftBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.dangerBorder),
                      ),
                      child: Text(
                        'Rolling back will revert annual rollover ${record.fromYear} -> ${record.toYear} (executed ${record.executedAt.replaceFirst('T', ' ')} by ${record.executedBy}). All ${record.learnerSnapshots.length} learner(s) will return to their previous classrooms and active academic year ${record.fromYear} will be restored.',
                        style: TextStyle(
                          fontSize: 12.5,
                          color: p.danger,
                          fontWeight: FontWeight.w500,
                          height: 1.4,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: p.surfaceSubtle,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Rollback Restoration Summary',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          for (final entry in restoreCounts.entries)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 3),
                              child: Text(
                                '- ${entry.key}: ${entry.value} learner${entry.value == 1 ? '' : 's'}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textSecondary,
                                ),
                              ),
                            ),
                          if (record.createdClassroomIds.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              '- Empty auto-created classrooms to remove: ${record.createdClassroomIds.length}',
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      value: acknowledged,
                      onChanged: isExecuting
                          ? null
                          : (v) => setModalState(() {
                                acknowledged = v ?? false;
                                error = null;
                              }),
                      title: Text(
                        'I confirm I want to roll back annual proceedings for ${record.fromYear} -> ${record.toYear}.',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: confirmPhraseCtrl,
                      enabled: !isExecuting,
                      onChanged: (_) => setModalState(() => error = null),
                      decoration: InputDecoration(
                        labelText: 'Type "$expectedPhrase" to confirm *',
                        hintText: expectedPhrase,
                      ),
                    ),
                    const SizedBox(height: 12),
                    if (needsPassword)
                      TextField(
                        controller: passwordCtrl,
                        enabled: !isExecuting,
                        obscureText: obscurePassword,
                        onChanged: (_) => setModalState(() => error = null),
                        decoration: InputDecoration(
                          labelText: 'Admin Password ($adminEmail) *',
                          hintText: 'Enter your administrator password',
                          suffixIcon: IconButton(
                            tooltip: obscurePassword
                                ? 'Show password'
                                : 'Hide password',
                            icon: Icon(
                              obscurePassword
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 18,
                            ),
                            onPressed: () => setModalState(
                              () => obscurePassword = !obscurePassword,
                            ),
                          ),
                        ),
                      )
                    else
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: p.primarySoftBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.primarySoftBorder),
                        ),
                        child: Text(
                          'Your admin session ($adminEmail) uses Google Sign-In without an email password. Clicking Confirm will open a Google re-authentication check before rolling back.',
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    if (error != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: p.dangerSoftBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.dangerBorder),
                        ),
                        child: Text(
                          error!,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: p.danger,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isExecuting
                    ? null
                    : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton.icon(
                onPressed: canSubmit
                    ? () async {
                        setModalState(() {
                          isExecuting = true;
                          error = null;
                        });
                        final authErr = await _verifyAdminAuthorization(
                          ref: modalRef,
                          password: passwordCtrl.text,
                        );
                        if (authErr != null) {
                          if (dialogCtx.mounted) {
                            setModalState(() {
                              isExecuting = false;
                              error = authErr;
                            });
                          }
                          return;
                        }
                        final result =
                            await notifier.rollBackAnnualProceedings(
                          rolloverId: record.id,
                        );
                        if (result.error != null) {
                          if (dialogCtx.mounted) {
                            setModalState(() {
                              isExecuting = false;
                              error = result.error;
                            });
                          }
                          return;
                        }
                        if (dialogCtx.mounted) {
                          Navigator.of(dialogCtx).pop();
                        }
                        if (context.mounted) {
                          final rec = result.record!;
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.success,
                            message:
                                'Rolled back annual proceedings (${rec.fromYear} restored): ${rec.learnerSnapshots.length} learner(s) reverted.',
                          );
                        }
                      }
                    : null,
                icon: Icon(
                  isExecuting ? Icons.sync : Icons.history_outlined,
                  size: 16,
                ),
                label: Text(
                  isExecuting
                      ? 'Rolling Back...'
                      : 'Confirm Roll Back Proceedings',
                ),
              ),
            ],
          );
        },
      ),
    ),
  );
}
