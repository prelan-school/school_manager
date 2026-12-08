import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../app/router.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/analytics_charts.dart';
import '../../../core/widgets/archive_confirm_dialog.dart';
import '../../learners/domain/learner.dart';
import '../../learners/domain/learner_longitudinal_system.dart';

class AdminParentsPage extends ConsumerStatefulWidget {
  const AdminParentsPage({super.key});

  @override
  ConsumerState<AdminParentsPage> createState() => _AdminParentsPageState();
}

class _AdminParentsPageState extends ConsumerState<AdminParentsPage>
    with BusyActionMixin {
  final TextEditingController _searchCtrl = TextEditingController();
  String _search = '';
  String _selectedParentKey = 'all';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadParentAnalyticsData();
    });
  }

  Future<void> _loadParentAnalyticsData({bool forceRefresh = false}) async {
    final notifier = ref.read(schoolEcsProvider.notifier);
    await Future.wait([
      notifier.ensureLearnersLoaded(forceRefresh: forceRefresh),
      notifier.ensureAssessmentsLoaded(forceRefresh: forceRefresh),
      notifier.ensureDiaryLoaded(forceRefresh: forceRefresh),
    ]);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openLocationDialog({LocationEntity? existing}) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final zoneCtrl = TextEditingController(text: existing?.zone ?? '');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    String? error;
    var isSubmitting = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final dp = ctx.schola;
          return AlertDialog(
            title: Text(
              existing == null ? 'Add Catchment / Bus Zone' : 'Edit Zone',
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Location Name * (e.g. Lavington)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: zoneCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Route / Zone Label',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: notesCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Pickup / Drop-off Notes',
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: dp.dangerSoftBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: dp.dangerBorder),
                      ),
                      child: Row(
                        children: [
                          Icon(Icons.error_outline, size: 16, color: dp.danger),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              error!,
                              style: TextStyle(color: dp.danger, fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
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
                            () => error = 'Zone / location name is required.',
                          );
                          return;
                        }
                        setModalState(() {
                          error = null;
                          isSubmitting = true;
                        });
                        final err = await ref
                            .read(schoolEcsProvider.notifier)
                            .upsertLocation(
                              LocationEntity(
                                id:
                                    existing?.id ??
                                    'loc_${DateTime.now().millisecondsSinceEpoch}',
                                name: nameCtrl.text,
                                zone: zoneCtrl.text,
                                notes: notesCtrl.text,
                              ),
                            );
                        if (err != null) {
                          setModalState(() {
                            isSubmitting = false;
                            error = err;
                          });
                          return;
                        }
                        if (dialogCtx.mounted) {
                          Navigator.of(dialogCtx).pop();
                        }
                        if (mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.success,
                            message: existing == null
                                ? 'Catchment zone "${nameCtrl.text.trim()}" added.'
                                : 'Catchment zone "${nameCtrl.text.trim()}" updated.',
                          );
                        }
                      },
                child: Text(isSubmitting ? 'Saving...' : 'Save Zone'),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final ecs = ref.watch(schoolEcsProvider);
    final families = ref.watch(parentSummariesProvider);

    final filtered = families.where((f) {
      final q = _search.trim().toLowerCase();
      final matchesSearch =
          q.isEmpty ||
          f.parentName.toLowerCase().contains(q) ||
          f.parentEmail.toLowerCase().contains(q) ||
          f.guardianPhone.toLowerCase().contains(q) ||
          f.children.any((c) => c.name.toLowerCase().contains(q));
      final matchesSelected =
          _selectedParentKey == 'all' || f.parentKey == _selectedParentKey;
      return matchesSearch && matchesSelected;
    }).toList();

    final totalChildren = families.fold<int>(
      0,
      (s, f) => s + f.children.length,
    );
    final totalSigned = families.fold<int>(0, (s, f) => s + f.diarySigned);
    final totalDiary = families.fold<int>(0, (s, f) => s + f.diaryTotal);
    final overallAckRate = totalDiary == 0
        ? 100
        : ((totalSigned / totalDiary) * 100).round();

    return ScholaPageContainer(
      children: [
        if (ecs.hasAnyLoadingScope) ...[
          const LinearProgressIndicator(minHeight: 3),
          const SizedBox(height: 10),
        ],
        ScholaSectionHeader(
          title: 'Parents, Households & Catchment Zones',
          subtitle:
              'Inspect guardian accounts, transport zones, linked children, and engagement.',
          actions: [
            OutlinedButton.icon(
              onPressed: isBusy ? null : () => _openLocationDialog(),
              icon: const Icon(Icons.add_location_alt_outlined, size: 16),
              label: const Text('Add Zone'),
            ),
            SizedBox(
              width: 240,
              child: TextField(
                controller: _searchCtrl,
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search, size: 18),
                  hintText: 'Search parent, phone, or child...',
                  suffixIcon: _search.isNotEmpty
                      ? IconButton(
                          tooltip: 'Clear search',
                          icon: const Icon(Icons.close, size: 16),
                          onPressed: () {
                            _searchCtrl.clear();
                            setState(() => _search = '');
                          },
                        )
                      : null,
                ),
                onChanged: (val) => setState(() => _search = val),
              ),
            ),
            SizedBox(
              width: 210,
              child: DropdownButtonFormField<String>(
                key: ValueKey((
                  'dd_1',
                  families.any((f) => f.parentKey == _selectedParentKey)
                      ? _selectedParentKey
                      : 'all',
                )),
                initialValue:
                    families.any((f) => f.parentKey == _selectedParentKey)
                    ? _selectedParentKey
                    : 'all',
                isExpanded: true,
                items: [
                  const DropdownMenuItem(
                    value: 'all',
                    child: Text('All Parents', overflow: TextOverflow.ellipsis),
                  ),
                  ...families.map(
                    (f) => DropdownMenuItem(
                      value: f.parentKey,
                      child: Text(
                        f.parentName,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: (v) {
                  if (v != null) {
                    setState(() {
                      _selectedParentKey = v;
                    });
                  }
                },
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (ctx, constraints) {
            final width = constraints.maxWidth;
            final cols = width >= 920 ? 4 : (width >= 520 ? 2 : 1);
            final tileWidth = (width - (cols - 1) * 12) / cols;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: tileWidth,
                  child: ScholaKpiCard(
                    label: 'Registered Guardians',
                    value: '${families.length} Parents',
                    icon: Icons.family_restroom_outlined,
                    accentColor: p.primary,
                    softBgColor: p.primarySoftBg,
                  ),
                ),
                SizedBox(
                  width: tileWidth,
                  child: ScholaKpiCard(
                    label: 'Linked Learners',
                    value: '$totalChildren Children',
                    icon: Icons.groups_outlined,
                    accentColor: p.success,
                    softBgColor: p.successSoftBg,
                  ),
                ),
                SizedBox(
                  width: tileWidth,
                  child: ScholaKpiCard(
                    label: 'Multi-Child Families',
                    value:
                        '${families.where((f) => f.children.length > 1).length} Households',
                    icon: Icons.home_outlined,
                    accentColor: p.indigo,
                    softBgColor: p.indigoSoftBg,
                  ),
                ),
                SizedBox(
                  width: tileWidth,
                  child: ScholaKpiCard(
                    label: 'Diary Sign-Off Rate',
                    value: '$overallAckRate% ($totalSigned/$totalDiary)',
                    icon: Icons.fact_check_outlined,
                    accentColor: p.warning,
                    softBgColor: p.warningSoftBg,
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        ScholaCollapsibleSection(
          icon: Icons.route_outlined,
          title: 'Transport & Catchment Zones',
          subtitle:
              'Pickup and neighborhood catchment areas linked to enrolled learners.',
          badgeText: '${ecs.locations.length} Zones',
          initiallyExpanded: true,
          trailing: OutlinedButton.icon(
            onPressed: isBusy ? null : () => _openLocationDialog(),
            icon: const Icon(Icons.add_location_alt_outlined, size: 15),
            label: const Text('Add Zone'),
          ),
          child: ecs.locations.isEmpty
              ? ScholaEmptyState(
                  icon: Icons.add_location_alt_outlined,
                  title: 'No catchment zones configured',
                  message:
                      'Add transport or neighborhood zones to organize school pickup routes.',
                  action: OutlinedButton.icon(
                    onPressed: isBusy ? null : () => _openLocationDialog(),
                    icon: const Icon(Icons.add, size: 15),
                    label: const Text('Add First Zone'),
                  ),
                )
              : Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: ecs.locations.map((loc) {
                    final learnerCount = ecs.learners
                        .where((l) => l.locationId == loc.id)
                        .length;
                    return Container(
                      width: 255,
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
                                  loc.name,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                              IconButton(
                                icon: Icon(
                                  Icons.edit_outlined,
                                  size: 16,
                                  color: p.textSecondary,
                                ),
                                constraints: const BoxConstraints(),
                                padding: EdgeInsets.zero,
                                onPressed: isBusy
                                    ? null
                                    : () => _openLocationDialog(existing: loc),
                              ),
                              const SizedBox(width: 6),
                              IconButton(
                                icon: Icon(
                                  Icons.archive_outlined,
                                  size: 16,
                                  color: p.warning,
                                ),
                                tooltip: 'Archive Zone',
                                constraints: const BoxConstraints(),
                                padding: EdgeInsets.zero,
                                onPressed: isBusy
                                    ? null
                                    : () => runLockedAction(() async {
                                        final reason =
                                            await showProtectedArchiveDialog(
                                              context: context,
                                              entityLabel: 'Catchment Zone',
                                              recordName: loc.name,
                                              confirmationToken: loc.name,
                                              archiveCollection:
                                                  'archived_locations',
                                              impactSummary:
                                                  'Clears pickup zone link for $learnerCount learner${learnerCount == 1 ? '' : 's'} and moves "${loc.name}" to the Archive Vault.',
                                            );
                                        if (reason == null ||
                                            !context.mounted) {
                                          return;
                                        }
                                        await ref
                                            .read(schoolEcsProvider.notifier)
                                            .archiveLocation(
                                              loc.id,
                                              reason: reason,
                                            );
                                        if (!context.mounted) {
                                          return;
                                        }
                                        showActionSnackBar(
                                          context,
                                          kind: ActionFeedbackKind.info,
                                          message:
                                              'Catchment zone "${loc.name}" moved to Archive Vault.',
                                        );
                                      }),
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${loc.zone} · $learnerCount learner${learnerCount == 1 ? '' : 's'}',
                            style: TextStyle(
                              fontSize: 11,
                              color: p.textSecondary,
                            ),
                          ),
                          if (loc.notes.isNotEmpty)
                            Text(
                              loc.notes,
                              style: TextStyle(
                                fontSize: 11,
                                color: p.textMuted,
                              ),
                            ),
                        ],
                      ),
                    );
                  }).toList(),
                ),
        ),
        const SizedBox(height: 16),
        if (filtered.isEmpty)
          ScholaEmptyState(
            icon: Icons.family_restroom_outlined,
            title: families.isEmpty
                ? 'No parent households registered'
                : 'No matching households',
            message: families.isEmpty
                ? 'Enroll learners with guardian contact details in School Setup.'
                : 'Try adjusting your search query or guardian dropdown filter.',
            action: (_search.trim().isNotEmpty || _selectedParentKey != 'all')
                ? OutlinedButton.icon(
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() {
                        _search = '';
                        _selectedParentKey = 'all';
                      });
                    },
                    icon: const Icon(Icons.filter_alt_off_outlined, size: 15),
                    label: const Text('Reset Filters'),
                  )
                : null,
          )
        else ...[
          GranularBarChart(
            title: 'Family Engagement: Avg Mastery vs Diary Ack % (Bar Chart)',
            subtitle:
                'Compares average learner mastery score and diary acknowledgment across guardians.',
            primaryLabel: 'Avg Mastery %',
            secondaryLabel: 'Diary Signed %',
            primaryColor: const Color(0xFF2563EB),
            secondaryColor: const Color(0xFF10B981),
            maxY: 100,
            unitSuffix: '%',
            data: filtered
                .map(
                  (f) => MetricBarDatum(
                    label: f.parentName.split(' ').first,
                    primaryValue: (f.averageScore ?? 0).toDouble(),
                    secondaryValue: f.diaryAckRate.toDouble(),
                  ),
                )
                .toList(),
          ),
          const SizedBox(height: 16),
          ...filtered.map((family) {
            return ScholaCard(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(16),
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
                            family.parentName,
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${family.parentEmail} · ${family.guardianPhone}',
                            style: TextStyle(fontSize: 12, color: p.textMuted),
                          ),
                        ],
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          ScholaBadge(
                            label: '${family.children.length} Child(ren)',
                            foreground: p.primary,
                            background: p.primarySoftBg,
                            borderColor: p.primarySoftBorder,
                          ),
                          ScholaBadge(
                            label:
                                'Mastery: ${family.averageScore != null ? '${family.averageScore}%' : '—'}',
                            foreground: p.success,
                            background: p.successSoftBg,
                            borderColor: p.successBorder,
                          ),
                          ScholaBadge(
                            label:
                                'Diary Signed: ${family.diarySigned}/${family.diaryTotal}',
                            foreground: p.warning,
                            background: p.warningSoftBg,
                            borderColor: p.warningBorder,
                          ),
                        ],
                      ),
                    ],
                  ),
                  const Divider(height: 22),
                  Text(
                    'Linked Children & Classroom Analytics',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ...family.children.map((child) {
                    final cls = ecs.classrooms
                        .where((c) => c.id == child.classroomId)
                        .firstOrNull;
                    final loc = child.locationId == null
                        ? null
                        : ecs.locations
                              .where((z) => z.id == child.locationId)
                              .firstOrNull;
                    final classTeacher = cls?.classTeacherId == null
                        ? null
                        : ecs.teachers
                              .where((t) => t.id == cls!.classTeacherId)
                              .firstOrNull;
                    final report = LearnerLongitudinalSystem.buildReport(
                      ecs,
                      child.id,
                      PortalRole.admin,
                      const LearnerTimeframe(
                        preset: TimeframePreset.sinceRegistration,
                      ),
                    );
                    return Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: p.surfaceSubtle,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: p.border),
                      ),
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 12,
                        runSpacing: 10,
                        children: [
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${child.name} (${child.admissionNo})',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${cls?.name ?? child.classroomId}${loc != null ? ' · ${loc.name}' : ''} · Class Teacher: ${classTeacher?.name ?? 'Unassigned'}',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: p.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Avg Score: ${report?.averageScore != null ? '${report!.averageScore}%' : '—'} · Attendance: ${report?.attendanceRate != null ? '${report!.attendanceRate}%' : '—'} · Assessments: ${report?.assessments.length ?? 0} · Diary: ${report?.diary.length ?? 0}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: p.textMuted,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              if (cls != null)
                                OutlinedButton.icon(
                                  onPressed: () => PortalNavigator.go(
                                    context,
                                    '/classrooms/${cls.id}',
                                  ),
                                  icon: const Icon(
                                    Icons.analytics_outlined,
                                    size: 15,
                                  ),
                                  label: const Text('Class Analytics'),
                                ),
                              FilledButton.icon(
                                onPressed: () => PortalNavigator.go(
                                  context,
                                  '/learners/${child.id}',
                                ),
                                icon: const Icon(Icons.person_search, size: 15),
                                label: const Text('Learner Charts'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            );
          }),
        ],
      ],
    );
  }
}
