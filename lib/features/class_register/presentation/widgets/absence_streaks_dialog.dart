import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_theme.dart';
import '../../../../app/router.dart';
import '../../../../core/ecs/ecs_providers.dart';
import '../../../../core/ecs/school_entity.dart';
import '../../../../core/ecs/teacher_scope.dart';
import '../../../../core/platform/web_io.dart';
import '../../../../core/widgets/action_feedback.dart';
import '../../../auth/domain/auth_user.dart';
import '../../domain/absence_streak_helper.dart';

/// Opens the Absence Streaks (3+ consecutive recorded unexcused days) dialog
/// for admins and assigned teachers. Never queries `exited_learners`.
Future<void> showAbsenceStreaksDialog(
  BuildContext context,
  WidgetRef ref, {
  required PortalRole role,
  required AuthUser? user,
  String? initialClassroomId,
}) async {
  if (role == PortalRole.parent) return;
  await showDialog<void>(
    context: context,
    builder: (_) => _AbsenceStreaksDialog(
      role: role,
      user: user,
      initialClassroomId: initialClassroomId,
    ),
  );
}

class _AbsenceStreaksDialog extends ConsumerStatefulWidget {
  const _AbsenceStreaksDialog({
    required this.role,
    required this.user,
    this.initialClassroomId,
  });

  final PortalRole role;
  final AuthUser? user;
  final String? initialClassroomId;

  @override
  ConsumerState<_AbsenceStreaksDialog> createState() =>
      _AbsenceStreaksDialogState();
}

class _AbsenceStreaksDialogState extends ConsumerState<_AbsenceStreaksDialog> {
  static const int _lookbackDays = 30;

  String _classroomFilter = 'ALL';
  int _minStreak = 3;
  bool _loading = true;
  String? _loadError;
  final Set<String> _openedLearnerIds = {};

  @override
  void initState() {
    super.initState();
    final initCls = widget.initialClassroomId?.trim();
    if (initCls != null && initCls.isNotEmpty) {
      _classroomFilter = initCls;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadScopedData();
    });
  }

  Future<void> _loadScopedData({bool forceRefresh = false}) async {
    if (mounted) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    try {
      final notifier = ref.read(schoolEcsProvider.notifier);
      final targetClass =
          _classroomFilter == 'ALL' ? null : _classroomFilter;
      // Load ONLY active learners and recent roll calls — never exited_learners.
      await Future.wait([
        notifier.ensureLearnersLoaded(
          classroomId: targetClass,
          forceRefresh: forceRefresh,
        ),
        notifier.ensureAttendanceLoaded(
          classroomId: targetClass,
          forceRefresh: forceRefresh,
        ),
      ]);
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadError = 'Could not load attendance records: $e';
        });
      }
    } finally {
      if (mounted) {
        setState(() => _loading = false);
      }
    }
  }

  Future<void> _openInquiryPreview(
    BuildContext context, {
    required AbsenceStreakAlert alert,
    required String schoolName,
  }) async {
    final sent = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => _WhatsAppInquiryPreviewDialog(
        alert: alert,
        schoolName: schoolName,
      ),
    );
    if (sent == true && mounted) {
      setState(() => _openedLearnerIds.add(alert.learner.id));
    }
  }

  Future<void> _copySummary(
    BuildContext context, {
    required List<AbsenceStreakAlert> alerts,
    required String schoolName,
  }) async {
    final text = buildAbsenceSummaryText(
      alerts,
      schoolName: schoolName,
      minStreak: _minStreak,
    );
    await Clipboard.setData(ClipboardData(text: text));
    if (!context.mounted) return;
    showActionSnackBar(
      context,
      kind: ActionFeedbackKind.success,
      message: 'Copied absence summary for ${alerts.length} active learner(s).',
    );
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
    final effectiveClassroomFilter = (_classroomFilter == 'ALL' ||
            visibleClassrooms.any((c) => c.id == _classroomFilter))
        ? _classroomFilter
        : 'ALL';

    // Strictly active learners within the caller's role scope.
    final scopedActiveLearners = scope
        .visibleLearners(ecs.activeLearners)
        .where((l) => !l.isExited)
        .where(
          (l) =>
              effectiveClassroomFilter == 'ALL' ||
              l.classroomId == effectiveClassroomFilter,
        )
        .toList();

    final visibleClassIds = {for (final c in visibleClassrooms) c.id};
    final scopedAttendance = ecs.activeYearAttendanceRecords
        .where((r) => visibleClassIds.contains(r.classroomId))
        .where(
          (r) =>
              effectiveClassroomFilter == 'ALL' ||
              r.classroomId == effectiveClassroomFilter,
        )
        .toList();

    final alerts = computeAbsenceStreaks(
      activeLearners: scopedActiveLearners,
      classrooms: visibleClassrooms,
      attendanceRecords: scopedAttendance,
      minStreak: _minStreak,
      lookbackDays: _lookbackDays,
    );

    final affectedClassCount = alerts.map((a) => a.learner.classroomId).toSet().length;
    final reachableCount = alerts.where((a) => a.hasReachablePhone).length;
    final hasAnyRollCalls = scopedAttendance.isNotEmpty;
    final schoolName = ecs.schoolName;

    return Dialog(
      backgroundColor: p.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: p.border),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 720),
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: p.warningSoftBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.warningBorder),
                    ),
                    child: Icon(
                      Icons.event_busy_outlined,
                      size: 20,
                      color: p.warning,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Unexcused Absence Streaks',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Active learners marked absent for $_minStreak+ consecutive recorded school days (excused absences excluded, exited learners never loaded).',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Refresh',
                    onPressed: _loading
                        ? null
                        : () => _loadScopedData(forceRefresh: true),
                    icon: Icon(Icons.refresh, size: 19, color: p.textSecondary),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: Icon(Icons.close, size: 19, color: p.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 220,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(
                        ('streak_cls', effectiveClassroomFilter, visibleClassrooms.length),
                      ),
                      initialValue: effectiveClassroomFilter,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Classroom',
                        isDense: true,
                      ),
                      items: [
                        DropdownMenuItem(
                          value: 'ALL',
                          child: Text(
                            widget.role == PortalRole.admin
                                ? 'All Active Classes'
                                : 'All Assigned Classes',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        for (final c in visibleClassrooms)
                          DropdownMenuItem(
                            value: c.id,
                            child: Text(c.name, overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: _loading
                          ? null
                          : (val) {
                              if (val == null) return;
                              setState(() => _classroomFilter = val);
                              _loadScopedData();
                            },
                    ),
                  ),
                  ScholaSegmentedSwitch<int>(
                    selected: _minStreak,
                    onChanged: (val) => setState(() => _minStreak = val),
                    options: const [
                      ScholaSegmentOption(value: 3, label: '3+ days'),
                      ScholaSegmentOption(value: 4, label: '4+ days'),
                      ScholaSegmentOption(value: 5, label: '5+ days'),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ScholaBadge(
                    label: '${alerts.length} Flagged',
                    foreground: alerts.isEmpty ? p.success : p.warning,
                    background:
                        alerts.isEmpty ? p.successSoftBg : p.warningSoftBg,
                    borderColor:
                        alerts.isEmpty ? p.successBorder : p.warningBorder,
                  ),
                  ScholaBadge(
                    label: '$affectedClassCount Classes Affected',
                    foreground: p.textSecondary,
                    background: p.surfaceMuted,
                    borderColor: p.border,
                  ),
                  ScholaBadge(
                    label: '$reachableCount Reachable by Phone',
                    foreground: p.primary,
                    background: p.primarySoftBg,
                    borderColor: p.primarySoftBorder,
                  ),
                  ScholaBadge(
                    label: 'Last $_lookbackDays days',
                    foreground: p.textMuted,
                    background: p.surfaceSubtle,
                    borderColor: p.border,
                  ),
                ],
              ),
              const SizedBox(height: 14),
              const Divider(height: 1),
              const SizedBox(height: 12),
              Expanded(
                child: _loading
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const SizedBox(
                              width: 28,
                              height: 28,
                              child: CircularProgressIndicator(strokeWidth: 2.5),
                            ),
                            const SizedBox(height: 12),
                            Text(
                              'Checking recent roll calls for active learners...',
                              style: TextStyle(
                                fontSize: 13,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      )
                    : _loadError != null
                        ? ScholaEmptyState(
                            icon: Icons.error_outline,
                            title: 'Could not check absences',
                            message: _loadError!,
                            action: FilledButton.icon(
                              onPressed: () => _loadScopedData(forceRefresh: true),
                              icon: const Icon(Icons.refresh, size: 16),
                              label: const Text('Try Again'),
                            ),
                          )
                        : !hasAnyRollCalls
                            ? ScholaEmptyState(
                                icon: Icons.fact_check_outlined,
                                title: 'No recent roll calls found',
                                message:
                                    'No attendance records were saved in the last $_lookbackDays days for this selection.',
                                action: FilledButton.icon(
                                  onPressed: () {
                                    Navigator.of(context).pop();
                                    PortalNavigator.go(context, '/register');
                                  },
                                  icon: const Icon(Icons.fact_check_outlined, size: 16),
                                  label: const Text('Take Register'),
                                ),
                              )
                            : alerts.isEmpty
                                ? ScholaEmptyState(
                                    icon: Icons.verified_outlined,
                                    title: 'No $_minStreak+ day unexcused streaks',
                                    message:
                                        'All active learners checked across the last $_lookbackDays days have fewer than $_minStreak consecutive unexcused absences.',
                                  )
                                : ListView.separated(
                                    itemCount: alerts.length,
                                    separatorBuilder: (_, __) =>
                                        const SizedBox(height: 10),
                                    itemBuilder: (itemCtx, idx) {
                                      final alert = alerts[idx];
                                      final isSevere = alert.streakDays >= 5;
                                      final wasOpened = _openedLearnerIds
                                          .contains(alert.learner.id);
                                      return Container(
                                        padding: const EdgeInsets.all(14),
                                        decoration: BoxDecoration(
                                          color: p.surfaceSubtle,
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          border: Border.all(
                                            color: isSevere
                                                ? p.dangerBorder
                                                : p.border,
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment.start,
                                                    children: [
                                                      Wrap(
                                                        spacing: 8,
                                                        runSpacing: 6,
                                                        crossAxisAlignment:
                                                            WrapCrossAlignment
                                                                .center,
                                                        children: [
                                                          Text(
                                                            alert.learner.name,
                                                            style: TextStyle(
                                                              fontSize: 14.5,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                              color:
                                                                  p.textPrimary,
                                                            ),
                                                          ),
                                                          ScholaBadge(
                                                            label:
                                                                '${alert.streakDays} days absent',
                                                            foreground: isSevere
                                                                ? p.danger
                                                                : p.warning,
                                                            background: isSevere
                                                                ? p.dangerSoftBg
                                                                : p
                                                                    .warningSoftBg,
                                                            borderColor: isSevere
                                                                ? p.dangerBorder
                                                                : p
                                                                    .warningBorder,
                                                          ),
                                                          if (wasOpened)
                                                            ScholaBadge(
                                                              label:
                                                                  'Inquiry opened',
                                                              foreground:
                                                                  p.success,
                                                              background: p
                                                                  .successSoftBg,
                                                              borderColor: p
                                                                  .successBorder,
                                                            ),
                                                        ],
                                                      ),
                                                      const SizedBox(height: 4),
                                                      Text(
                                                        '${alert.learner.admissionNo} · ${alert.classroomName}'
                                                        '${alert.learner.parentName.trim().isNotEmpty ? ' · Guardian: ${alert.learner.parentName.trim()}' : ''}',
                                                        style: TextStyle(
                                                          fontSize: 12,
                                                          color: p.textMuted,
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                const SizedBox(width: 10),
                                                FilledButton.icon(
                                                  onPressed: () =>
                                                      _openInquiryPreview(
                                                    context,
                                                    alert: alert,
                                                    schoolName: schoolName,
                                                  ),
                                                  icon: const Icon(
                                                    Icons.chat_outlined,
                                                    size: 15,
                                                  ),
                                                  label: Text(
                                                    alert.hasReachablePhone
                                                        ? 'Message Parent'
                                                        : 'Draft Message',
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 8),
                                            Wrap(
                                              spacing: 6,
                                              runSpacing: 6,
                                              crossAxisAlignment:
                                                  WrapCrossAlignment.center,
                                              children: [
                                                Text(
                                                  'Missed dates:',
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    fontWeight: FontWeight.w600,
                                                    color: p.textSecondary,
                                                  ),
                                                ),
                                                for (final d
                                                    in alert.missedDates)
                                                  ScholaBadge(
                                                    label: d,
                                                    foreground: p.textSecondary,
                                                    background: p.surface,
                                                    borderColor: p.border,
                                                  ),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              alert.hasReachablePhone
                                                  ? 'WhatsApp contact: ${alert.maskedPhone}'
                                                  : 'No valid guardian phone on file — update profile to launch WhatsApp directly.',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: alert.hasReachablePhone
                                                    ? p.textSecondary
                                                    : p.danger,
                                              ),
                                            ),
                                            if (alert.latestRemark
                                                .trim()
                                                .isNotEmpty) ...[
                                              const SizedBox(height: 4),
                                              Text(
                                                'Last remark: ${alert.latestRemark}',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: p.textMuted,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      );
                                    },
                                  ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Opens a pre-filled WhatsApp Web/App message (ready to switch to a Meta template later).',
                      style: TextStyle(fontSize: 11.5, color: p.textMuted),
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (alerts.isNotEmpty)
                    OutlinedButton.icon(
                      onPressed: () => _copySummary(
                        context,
                        alerts: alerts,
                        schoolName: schoolName,
                      ),
                      icon: const Icon(Icons.copy_outlined, size: 15),
                      label: const Text('Copy Summary List'),
                    ),
                  const SizedBox(width: 8),
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('Close'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WhatsAppInquiryPreviewDialog extends StatefulWidget {
  const _WhatsAppInquiryPreviewDialog({
    required this.alert,
    required this.schoolName,
  });

  final AbsenceStreakAlert alert;
  final String schoolName;

  @override
  State<_WhatsAppInquiryPreviewDialog> createState() =>
      _WhatsAppInquiryPreviewDialogState();
}

class _WhatsAppInquiryPreviewDialogState
    extends State<_WhatsAppInquiryPreviewDialog> {
  late final TextEditingController _msgController;

  @override
  void initState() {
    super.initState();
    _msgController = TextEditingController(
      text: buildAbsenceInquiryMessage(
        widget.alert,
        schoolName: widget.schoolName,
      ),
    );
  }

  @override
  void dispose() {
    _msgController.dispose();
    super.dispose();
  }

  Future<void> _copyMessage() async {
    await Clipboard.setData(ClipboardData(text: _msgController.text.trim()));
    if (!mounted) return;
    showActionSnackBar(
      context,
      kind: ActionFeedbackKind.success,
      message: 'Copied WhatsApp inquiry message.',
    );
  }

  Future<void> _launchWhatsApp() async {
    final url = buildWhatsAppInquiryUrl(
      normalizedDigits: widget.alert.normalizedPhoneDigits,
      message: _msgController.text,
    );
    if (url == null) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.warning,
        message: 'No valid guardian phone number on file.',
      );
      return;
    }
    final opened = openExternalUrl(url);
    if (!mounted) return;
    if (opened) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.success,
        message: 'Opening WhatsApp with your pre-filled message.',
      );
      Navigator.of(context).pop(true);
    } else {
      await _copyMessage();
      if (!mounted) return;
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.info,
        message:
            'Could not open WhatsApp tab automatically — message copied to clipboard.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final alert = widget.alert;
    return AlertDialog(
      backgroundColor: p.surface,
      title: Text(
        'WhatsApp Inquiry · ${alert.learner.name}',
        style: TextStyle(
          fontSize: 16,
          fontWeight: FontWeight.w700,
          color: p.textPrimary,
        ),
      ),
      content: SizedBox(
        width: 520,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              alert.hasReachablePhone
                  ? 'Recipient: ${alert.maskedPhone} (${alert.classroomName})'
                  : 'No valid guardian phone number on file. Copy this draft to send manually.',
              style: TextStyle(
                fontSize: 12.5,
                color: alert.hasReachablePhone ? p.textSecondary : p.danger,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _msgController,
              maxLines: 8,
              minLines: 5,
              decoration: const InputDecoration(
                labelText: 'Inquiry message (editable before sending)',
                alignLabelWithHint: true,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Note: This opens WhatsApp Web or App with the text ready to review and send. When you add a Meta Utility template later, this action can switch to automated server sending.',
              style: TextStyle(fontSize: 11.5, color: p.textMuted),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        OutlinedButton.icon(
          onPressed: _copyMessage,
          icon: const Icon(Icons.copy_outlined, size: 15),
          label: const Text('Copy Message'),
        ),
        FilledButton.icon(
          onPressed: alert.hasReachablePhone ? _launchWhatsApp : null,
          icon: const Icon(Icons.open_in_new, size: 15),
          label: const Text('Send on WhatsApp'),
        ),
      ],
    );
  }
}
