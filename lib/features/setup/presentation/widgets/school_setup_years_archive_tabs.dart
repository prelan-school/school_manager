import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/ecs/academic_year.dart';
import '../../../../core/ecs/archived_record.dart';
import '../../../../core/ecs/ecs_providers.dart';
import '../../../../core/ecs/school_entity.dart';
import '../../../../core/ecs/uniqueness_engine.dart';
import '../../../../core/widgets/action_feedback.dart';
import '../../../../core/widgets/annual_rollover_dialog.dart';
import '../../../learners/domain/learner.dart';
import 'school_setup_structure_dialogs.dart';

class SchoolSetupArchiveVaultTab extends StatelessWidget {
  const SchoolSetupArchiveVaultTab({
    super.key,
    required this.ecs,
    required this.notifier,
    required this.isBusy,
    required this.onRunLocked,
  });

  final SchoolEcsState ecs;
  final SchoolEcsNotifier notifier;
  final bool isBusy;
  final Future<void> Function(Future<void> Function() task) onRunLocked;

    @override
    Widget build(BuildContext context) {
    final p = context.schola;
    return ScholaCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.shield_outlined, color: p.warning, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Protected Archive Vault (Dedicated Archive Collections)',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Sensitive school records (Classrooms, Teachers, Learners, Subjects, and Catchment Zones) cannot be permanently deleted without moving to their dedicated archive collection first. Administrators can audit reasons and restore any record below.',
            style: TextStyle(fontSize: 12.5, color: p.textSecondary),
          ),
          const SizedBox(height: 16),
          if (ecs.totalArchivedCount == 0)
            const ScholaEmptyState(
              icon: Icons.inventory_2_outlined,
              title: 'Archive Vault is empty',
              message:
                  'Archived classrooms, teachers, learners, subjects, and zones can be restored from here anytime.',
            )
          else ...[
            _archiveSection<LearnerEntity>(
              context: context,
              title: 'Archived Learners',
              records: ecs.archivedLearners,
              labelOf: (l) => '${l.name} (${l.admissionNo})',
              subtitleOf: (l) =>
                  'Class: ${l.classroomId} · Guardian: ${l.parentName}',
              onRestore: (r) => notifier.restoreLearner(r.id),
            ),
            _archiveSection<TeacherEntity>(
              context: context,
              title: 'Archived Teachers',
              records: ecs.archivedTeachers,
              labelOf: (t) => t.name,
              subtitleOf: (t) => t.email,
              onRestore: (r) => notifier.restoreTeacher(r.id),
            ),
            _archiveSection<ClassroomEntity>(
              context: context,
              title: 'Archived Classrooms',
              records: ecs.archivedClassrooms,
              labelOf: (c) => c.name,
              subtitleOf: (c) => '${c.gradeLevel} · Room ${c.roomCode}',
              onRestore: (r) => notifier.restoreClassroom(r.id),
            ),
            _archiveSection<SubjectEntity>(
              context: context,
              title: 'Archived Subjects',
              records: ecs.archivedSubjects,
              labelOf: (s) => '${s.code}: ${s.name}',
              subtitleOf: (s) => 'Curriculum Track ID: ${s.id}',
              onRestore: (r) => notifier.restoreSubject(r.id),
            ),
            _archiveSection<LocationEntity>(
              context: context,
              title: 'Archived Catchment Zones',
              records: ecs.archivedLocations,
              labelOf: (loc) => loc.name,
              subtitleOf: (loc) => loc.zone,
              onRestore: (r) => notifier.restoreLocation(r.id),
            ),
          ],
        ],
      ),
    );
  }


  Widget _archiveSection<T>({
    required BuildContext context,
    required String title,
    required List<ArchivedRecord<T>> records,
    required String Function(T entity) labelOf,
    required String Function(T entity) subtitleOf,
    required Future<UniqueConflict?> Function(ArchivedRecord<T> record)
    onRestore,
  }) {
    if (records.isEmpty) {
      return const SizedBox.shrink();
    }
    final p = context.schola;
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '$title (${records.length})',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: p.warning,
            ),
          ),
          const SizedBox(height: 8),
          ...records.map((rec) {
            final label = labelOf(rec.entity);
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: ScholaCard(
                padding: const EdgeInsets.all(12),
                radius: 10,
                color: p.warningSoftBg,
                borderColor: p.warningBorder,
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            label,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            '${subtitleOf(rec.entity)} · Reason: ${rec.archiveReason}',
                            style: TextStyle(
                              fontSize: 11.5,
                              color: p.textSecondary,
                            ),
                          ),
                          Text(
                            'Archived by ${rec.archivedBy} on ${rec.archivedDatePart}',
                            style: TextStyle(fontSize: 11, color: p.warning),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: isBusy
                          ? null
                          : () => onRunLocked(() async {
                              final conflict = await onRestore(rec);
                              if (!context.mounted) {
                                return;
                              }
                              if (conflict != null) {
                                showActionSnackBar(
                                  context,
                                  kind: ActionFeedbackKind.warning,
                                  message: conflict.message,
                                );
                                return;
                              }
                              showActionSnackBar(
                                context,
                                kind: ActionFeedbackKind.success,
                                message: '"$label" restored from archive.',
                              );
                            }),
                      icon: const Icon(Icons.restore_outlined, size: 16),
                      label: const Text('Restore'),
                    ),
                  ],
                ),
              ),
            );
          }),
        ],
      ),
    );
  }

}

class SchoolSetupAcademicYearsTab extends ConsumerWidget {
  const SchoolSetupAcademicYearsTab({
    super.key,
    required this.ecs,
    required this.notifier,
    required this.isBusy,
    required this.onRunLocked,
  });

  final SchoolEcsState ecs;
  final SchoolEcsNotifier notifier;
  final bool isBusy;
  final Future<void> Function(Future<void> Function() task) onRunLocked;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final p = context.schola;
    final years = ecs.academicYears.isNotEmpty
        ? ecs.academicYears
        : defaultAcademicYears;
    final appliedRollovers = ecs.annualRollovers
        .where((r) => r.isApplied)
        .toList();
    final eligibleLearners = ecs.activeLearners.length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScholaCard(
          borderColor: p.primarySoftBorder,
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
                        'Annual Grade Promotion & Proceedings',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Automatically advance all $eligibleLearners active learner(s) to their next grade level (for example Grade 1 to Grade 2, Grade 2 to Grade 3) and transition the active year. Requires admin password and typed confirmation.',
                        style: TextStyle(fontSize: 12, color: p.textMuted),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: isBusy || appliedRollovers.isEmpty
                            ? null
                            : () => showRollbackAnnualProceedingsDialog(
                                context: context,
                                ref: ref,
                                targetRecord: appliedRollovers.first,
                              ),
                        icon: Icon(
                          Icons.history_outlined,
                          size: 16,
                          color: appliedRollovers.isEmpty
                              ? p.textMuted
                              : p.danger,
                        ),
                        label: Text(
                          'Roll Back Annual Proceedings',
                          style: TextStyle(
                            color: appliedRollovers.isEmpty
                                ? p.textMuted
                                : p.danger,
                          ),
                        ),
                      ),
                      FilledButton.icon(
                        onPressed: isBusy
                            ? null
                            : () => showAnnualRolloverDialog(
                                context: context,
                                ref: ref,
                              ),
                        icon: const Icon(Icons.upgrade_outlined, size: 16),
                        label: const Text('Roll Yearly Updates to School'),
                      ),
                    ],
                  ),
                ],
              ),
              if (ecs.annualRollovers.isNotEmpty) ...[
                const SizedBox(height: 14),
                Text(
                  'Annual Proceedings Log',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                ...ecs.annualRollovers.take(8).map((roll) {
                  final isApplied = roll.isApplied;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ScholaCard(
                      padding: const EdgeInsets.all(12),
                      radius: 10,
                      color: isApplied ? p.surfaceSubtle : p.surfaceMuted,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 10,
                        runSpacing: 6,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    'Annual Rollover ${roll.fromYear} -> ${roll.toYear}',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  ScholaBadge(
                                    label: roll.status.label,
                                    foreground: isApplied
                                        ? p.success
                                        : p.textSecondary,
                                    background: isApplied
                                        ? p.successSoftBg
                                        : p.surface,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 3),
                              Text(
                                'Promoted: ${roll.promotedCount} · Graduated: ${roll.graduatedCount} · Auto-streams: ${roll.createdClassroomIds.length} · By ${roll.executedBy} on ${roll.executedAt.replaceFirst('T', ' ')}${roll.rolledBackAt != null ? ' · Rolled back on ${roll.rolledBackAt!.replaceFirst('T', ' ')}' : ''}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: p.textMuted,
                                ),
                              ),
                            ],
                          ),
                          if (isApplied)
                            OutlinedButton(
                              onPressed: isBusy
                                  ? null
                                  : () => showRollbackAnnualProceedingsDialog(
                                      context: context,
                                      ref: ref,
                                      targetRecord: roll,
                                    ),
                              child: const Text('Roll Back'),
                            ),
                        ],
                      ),
                    ),
                  );
                }),
              ],
            ],
          ),
        ),
        const SizedBox(height: 16),
        ScholaCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Academic Years & Audit Logs',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                      Text(
                        'Schemes of work are year-independent. Operational records use flat collections filtered by year, and audit trails are organized under audits/{year}/{category}.',
                        style: TextStyle(fontSize: 12, color: p.textMuted),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: isBusy
                            ? null
                            : () => onRunLocked(() async {
                                final res = await notifier
                                    .consolidateLegacyCollections();
                                if (!context.mounted) return;
                                final totalMoved =
                                    res.consolidatedCount + res.schemesMerged;
                                showActionSnackBar(
                                  context,
                                  kind: totalMoved > 0
                                      ? ActionFeedbackKind.success
                                      : ActionFeedbackKind.info,
                                  message: totalMoved > 0
                                      ? 'Consolidated ${res.consolidatedCount} legacy records and ${res.schemesMerged} scheme strands.'
                                      : 'All collections and categorized audits are already consolidated.',
                                );
                              }),
                        icon: const Icon(Icons.sync_alt_outlined, size: 16),
                        label: const Text('Consolidate Legacy Data'),
                      ),
                      FilledButton.icon(
                        onPressed: isBusy
                            ? null
                            : () => showAcademicYearFormDialog(
                                context,
                                notifier,
                                null,
                              ),
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Add Academic Year'),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              ...years.map((yr) {
                final isViewing = yr.year == ecs.activeAcademicYear;
                final statusColor = yr.status == AcademicYearStatus.active
                    ? p.success
                    : (yr.status == AcademicYearStatus.planned
                          ? p.primary
                          : p.textMuted);
                final statusBg = yr.status == AcademicYearStatus.active
                    ? p.successSoftBg
                    : (yr.status == AcademicYearStatus.planned
                          ? p.primarySoftBg
                          : p.surfaceMuted);
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: ScholaCard(
                    padding: const EdgeInsets.all(14),
                    radius: 10,
                    color: isViewing ? p.primarySoftBg : p.surfaceSubtle,
                    borderColor: isViewing ? p.primarySoftBorder : p.border,
                    child: Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  yr.label,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                                ScholaBadge(
                                  label: yr.status.label,
                                  foreground: statusColor,
                                  background: statusBg,
                                ),
                                if (isViewing)
                                  ScholaBadge(
                                    label: 'Currently Viewing',
                                    foreground: p.primary,
                                    background: p.surface,
                                    borderColor: p.primarySoftBorder,
                                  ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Partition ID: ${yr.year} · Default Term: ${yr.activeTerm}${yr.updatedBy != null ? ' · Updated by ${yr.updatedBy}' : ''}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            if (!isViewing)
                              OutlinedButton(
                                onPressed: isBusy
                                    ? null
                                    : () => onRunLocked(() async {
                                        await notifier.setActiveAcademicYear(
                                          yr.year,
                                        );
                                        if (!context.mounted) return;
                                        showActionSnackBar(
                                          context,
                                          kind: ActionFeedbackKind.info,
                                          message:
                                              'Switched workspace view to ${yr.year}.',
                                        );
                                      }),
                                child: const Text('View Year'),
                              ),
                            if (yr.status != AcademicYearStatus.active)
                              OutlinedButton(
                                onPressed: isBusy
                                    ? null
                                    : () => onRunLocked(() async {
                                        await notifier.upsertAcademicYear(
                                          yr.copyWith(
                                            status: AcademicYearStatus.active,
                                          ),
                                          setAsActive: true,
                                        );
                                        if (!context.mounted) return;
                                        showActionSnackBar(
                                          context,
                                          kind: ActionFeedbackKind.success,
                                          message:
                                              '${yr.year} marked as Active Academic Year.',
                                        );
                                      }),
                                child: const Text('Set Active'),
                              ),
                            IconButton(
                              tooltip: 'Edit Academic Year',
                              icon: Icon(
                                Icons.edit_outlined,
                                size: 18,
                                color: p.textSecondary,
                              ),
                              onPressed: isBusy
                                  ? null
                                  : () => showAcademicYearFormDialog(
                                      context,
                                      notifier,
                                      yr,
                                    ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ),
        ),
      ],
    );
  }
}
