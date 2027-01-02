import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../app/router.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/uniqueness_engine.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/analytics_charts.dart';
import '../../../core/widgets/archive_confirm_dialog.dart';
import '../../../core/widgets/lottie_loading_widgets.dart';
import '../../../core/widgets/unique_conflict_banner.dart';
import '../../learners/domain/learner.dart';
import '../../learners/domain/learner_longitudinal_system.dart';
import '../../transport/presentation/transport_tabs_panel.dart';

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
  String _selectedZoneFilter = 'all';
  bool _hasLoadedFamilies = false;
  bool _pageDataLoading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final ecs = ref.read(schoolEcsProvider);
      if (ecs.isLiveSynced) {
        await ref.read(schoolEcsProvider.notifier).ensureCatalogLoaded();
      } else if (mounted) {
        setState(() => _hasLoadedFamilies = true);
      }
    });
  }

  Future<void> _loadParentAnalyticsData({bool forceRefresh = false}) async {
    if (mounted) {
      setState(() => _pageDataLoading = true);
    }
    try {
      final notifier = ref.read(schoolEcsProvider.notifier);
      await notifier.ensureCatalogLoaded(forceRefresh: forceRefresh);
      await notifier.ensureLearnersLoaded(forceRefresh: forceRefresh);
      if (mounted) {
        setState(() => _hasLoadedFamilies = true);
      }
    } finally {
      if (mounted) {
        setState(() => _pageDataLoading = false);
      }
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openLocationDialog({LocationEntity? existing}) async {
    await ref
        .read(schoolEcsProvider.notifier)
        .ensureLocationUniquenessLoaded(forceRefresh: true);
    if (!mounted) return;
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final zoneCtrl = TextEditingController(text: existing?.zone ?? '');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    String? error;
    UniqueConflict? serverConflict;
    var isSubmitting = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final dp = ctx.schola;
          final liveConflict = UniquenessRegistry.checkLocation(
            ref.read(schoolEcsProvider),
            normalizeLocationName(nameCtrl.text),
            ignoreLocationId: existing?.id,
          );
          final activeConflict = serverConflict ?? liveConflict;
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
                    onChanged: (_) => setModalState(() {
                      serverConflict = null;
                      error = null;
                    }),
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
                  if (activeConflict != null) ...[
                    const SizedBox(height: 10),
                    UniqueConflictBanner(
                      conflict: activeConflict,
                      busy: isSubmitting,
                      restoreLabel: 'Restore Archived Zone',
                      onRestoreArchived: activeConflict.isArchived
                          ? () async {
                              setModalState(() => isSubmitting = true);
                              final restoreErr = await ref
                                  .read(schoolEcsProvider.notifier)
                                  .restoreLocation(
                                    activeConflict.conflictingEntityId,
                                  );
                              if (restoreErr != null) {
                                if (dialogCtx.mounted) {
                                  setModalState(() {
                                    isSubmitting = false;
                                    serverConflict = restoreErr;
                                  });
                                }
                                return;
                              }
                              if (dialogCtx.mounted) {
                                Navigator.of(dialogCtx).pop();
                              }
                              if (mounted) {
                                showActionSnackBar(
                                  context,
                                  kind: ActionFeedbackKind.success,
                                  message:
                                      'Restored ${activeConflict.ownerLabel} from archive.',
                                );
                              }
                            }
                          : null,
                    ),
                  ],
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
                onPressed: isSubmitting || liveConflict != null
                    ? null
                    : () async {
                        final cleanName = normalizeLocationName(nameCtrl.text);
                        if (cleanName.isEmpty) {
                          setModalState(
                            () => error = 'Zone / location name is required.',
                          );
                          return;
                        }
                        if (canonicalCompactKey(cleanName).isEmpty) {
                          setModalState(
                            () => error =
                                'Zone / location name must contain letters or numbers.',
                          );
                          return;
                        }
                        setModalState(() {
                          error = null;
                          serverConflict = null;
                          isSubmitting = true;
                        });
                        final err = await ref
                            .read(schoolEcsProvider.notifier)
                            .upsertLocation(
                              LocationEntity(
                                id:
                                    existing?.id ??
                                    'loc_${DateTime.now().millisecondsSinceEpoch}',
                                name: cleanName,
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
      final matchesZone = _selectedZoneFilter == 'all' ||
          (_selectedZoneFilter == 'unassigned'
              ? f.children.any(
                  (c) => c.locationId == null || c.locationId!.isEmpty,
                )
              : f.children.any((c) => c.locationId == _selectedZoneFilter));
      return matchesSearch && matchesSelected && matchesZone;
    }).toList();

    final totalChildren = families.fold<int>(
      0,
      (s, f) => s + f.children.length,
    );
    final unassignedZoneCount = ecs.activeLearners
        .where((l) => l.locationId == null || l.locationId!.isEmpty)
        .length;
    final totalSigned = families.fold<int>(0, (s, f) => s + f.diarySigned);
    final totalDiary = families.fold<int>(0, (s, f) => s + f.diaryTotal);
    final overallAckRate = totalDiary == 0
        ? 100
        : ((totalSigned / totalDiary) * 100).round();

    final isLoaded = !ecs.isLiveSynced || _hasLoadedFamilies;
    final showPageOverlay = _pageDataLoading;

    return ScholaPageContainer(
      children: [
        ScholaLoadingOverlay(
          isLoading: showPageOverlay,
          message: 'Loading families & catchment routes...',
          subtitle: 'Syncing guardians, learner links, and transport zones...',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ScholaSectionHeader(
          title: 'Families & Catchment Zones',
          subtitle:
              'Manage transport catchment routes and view guardian-to-child links on demand.',
          actions: [
            OutlinedButton.icon(
              onPressed: _pageDataLoading
                  ? null
                  : () => _loadParentAnalyticsData(forceRefresh: isLoaded),
              icon: Icon(
                isLoaded ? Icons.refresh : Icons.download_outlined,
                size: 16,
              ),
              label: Text(
                _pageDataLoading
                    ? 'Loading...'
                    : (isLoaded ? 'Refresh' : 'Load Families'),
              ),
            ),
            FilledButton.icon(
              onPressed: isBusy ? null : () => _openLocationDialog(),
              icon: const Icon(Icons.add_location_alt_outlined, size: 16),
              label: const Text('Add Catchment Zone'),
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
                    value: '${families.length}',
                    subtitle: 'Active parent households',
                    icon: Icons.family_restroom_outlined,
                    accentColor: p.primary,
                    softBgColor: p.primarySoftBg,
                  ),
                ),
                SizedBox(
                  width: tileWidth,
                  child: ScholaKpiCard(
                    label: 'Linked Learners',
                    value: '$totalChildren',
                    subtitle: unassignedZoneCount > 0
                        ? '$unassignedZoneCount unassigned to a route'
                        : 'All learners assigned to routes',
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
                        '${families.where((f) => f.children.length > 1).length}',
                    subtitle: 'Households with 2+ learners',
                    icon: Icons.home_outlined,
                    accentColor: p.indigo,
                    softBgColor: p.indigoSoftBg,
                  ),
                ),
                SizedBox(
                  width: tileWidth,
                  child: ScholaKpiCard(
                    label: 'Diary Sign-Off Rate',
                    value: '$overallAckRate%',
                    subtitle: '$totalSigned of $totalDiary entries signed',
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
              'Pickup and neighborhood catchment areas mapped to enrolled learners.',
          badgeText: '${ecs.locations.length} Routes',
          initiallyExpanded: true,
          trailing: Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (unassignedZoneCount > 0)
                ScholaBadge(
                  label: '$unassignedZoneCount Unmapped',
                  foreground: p.warning,
                  background: p.warningSoftBg,
                  borderColor: p.warningBorder,
                ),
              OutlinedButton.icon(
                onPressed: isBusy ? null : () => _openLocationDialog(),
                icon: const Icon(Icons.add_location_alt_outlined, size: 15),
                label: const Text('Add Zone'),
              ),
            ],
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
                    final learnerCount = ecs.activeLearners
                        .where((l) => l.locationId == loc.id)
                        .length;
                    return Container(
                      width: 265,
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
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Edit Zone',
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
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: [
                              if (loc.zone.isNotEmpty)
                                ScholaBadge(
                                  label: loc.zone,
                                  foreground: p.primary,
                                  background: p.primarySoftBg,
                                ),
                              ScholaBadge(
                                label:
                                    '$learnerCount ${learnerCount == 1 ? 'learner' : 'learners'}',
                                foreground: p.textSecondary,
                                background: p.surfaceMuted,
                                borderColor: p.border,
                              ),
                            ],
                          ),
                          if (loc.notes.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              loc.notes,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: p.textMuted,
                              ),
                            ),
                          ],
                        ],
                      ),
                    );
                  }).toList(),
                ),
        ),
        const SizedBox(height: 16),
        ScholaCard(
          padding: const EdgeInsets.all(14),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 10,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 260,
                    child: TextField(
                      controller: _searchCtrl,
                      decoration: InputDecoration(
                        prefixIcon: const Icon(Icons.search, size: 18),
                        hintText: 'Search guardian, phone, or child...',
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
                    child: ScholaLottieDropdownField(
                      isLoading: ecs.hasAnyLoadingScope && families.isEmpty,
                      labelText: 'Guardian Filter',
                      loadingMessage: 'Loading families...',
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
                        decoration: const InputDecoration(
                          labelText: 'Guardian Filter',
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: 'all',
                            child: Text(
                              'All Families',
                              overflow: TextOverflow.ellipsis,
                            ),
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
                  ),
                  SizedBox(
                    width: 210,
                    child: ScholaLottieDropdownField(
                      isLoading: ecs.hasAnyLoadingScope && ecs.locations.isEmpty,
                      labelText: 'Catchment Route',
                      loadingMessage: 'Loading routes...',
                      child: DropdownButtonFormField<String>(
                        key: ValueKey((
                          'dd_zone',
                          _selectedZoneFilter == 'all' ||
                                  _selectedZoneFilter == 'unassigned' ||
                                  ecs.locations
                                      .any((z) => z.id == _selectedZoneFilter)
                              ? _selectedZoneFilter
                              : 'all',
                        )),
                        initialValue: _selectedZoneFilter == 'all' ||
                                _selectedZoneFilter == 'unassigned' ||
                                ecs.locations
                                    .any((z) => z.id == _selectedZoneFilter)
                            ? _selectedZoneFilter
                            : 'all',
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Catchment Route',
                        ),
                        items: [
                          const DropdownMenuItem(
                            value: 'all',
                            child: Text(
                              'All Catchment Zones',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const DropdownMenuItem(
                            value: 'unassigned',
                            child: Text(
                              'Unassigned Route',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          ...ecs.locations.map(
                            (z) => DropdownMenuItem(
                              value: z.id,
                              child: Text(
                                z.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged: (v) {
                          if (v != null) {
                            setState(() {
                              _selectedZoneFilter = v;
                            });
                          }
                        },
                      ),
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ScholaBadge(
                    label:
                        '${filtered.length} ${filtered.length == 1 ? 'family' : 'families'}',
                    foreground: p.textSecondary,
                    background: p.surfaceMuted,
                    borderColor: p.border,
                  ),
                  if (_search.trim().isNotEmpty ||
                      _selectedParentKey != 'all' ||
                      _selectedZoneFilter != 'all') ...[
                    const SizedBox(width: 8),
                    TextButton.icon(
                      onPressed: () {
                        _searchCtrl.clear();
                        setState(() {
                          _search = '';
                          _selectedParentKey = 'all';
                          _selectedZoneFilter = 'all';
                        });
                      },
                      icon: const Icon(Icons.filter_alt_off_outlined, size: 15),
                      label: const Text('Reset'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (!isLoaded)
          ScholaEmptyState(
            icon: Icons.family_restroom_outlined,
            title: 'Ready to load families',
            message:
                'Click Load Families when you want to view guardian households and learner links.',
            action: FilledButton.icon(
              onPressed: _pageDataLoading
                  ? null
                  : () => _loadParentAnalyticsData(),
              icon: const Icon(Icons.download_outlined, size: 16),
              label: const Text('Load Families'),
            ),
          )
        else if (filtered.isEmpty)
          ScholaEmptyState(
            icon: Icons.family_restroom_outlined,
            title: families.isEmpty
                ? 'No parent households registered'
                : 'No matching households',
            message: families.isEmpty
                ? 'Enroll learners with guardian contact details in School Setup.'
                : 'Try adjusting your search query, guardian filter, or catchment route.',
            action: (_search.trim().isNotEmpty ||
                    _selectedParentKey != 'all' ||
                    _selectedZoneFilter != 'all')
                ? OutlinedButton.icon(
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() {
                        _search = '';
                        _selectedParentKey = 'all';
                        _selectedZoneFilter = 'all';
                      });
                    },
                    icon: const Icon(Icons.filter_alt_off_outlined, size: 15),
                    label: const Text('Reset Filters'),
                  )
                : null,
          )
        else ...[
          GranularBarChart(
            title: 'Family Engagement: Average Score vs Diary Sign-Off',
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
                            label:
                                '${family.children.length} ${family.children.length == 1 ? 'Child' : 'Children'}',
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
                    'Linked Children & Classroom Context',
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
                                '${cls?.name ?? child.classroomId}${loc != null ? ' · ${loc.name}' : ' · No route assigned'} · Class Teacher: ${classTeacher?.name ?? 'Unassigned'}',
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
                                label: const Text('Learner Profile'),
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
        const SizedBox(height: 16),
        const TransportTabsPanel(),
            ],
          ),
        ),
      ],
    );
  }
}
