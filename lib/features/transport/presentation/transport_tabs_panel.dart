import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_theme.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/widgets/action_feedback.dart';
import '../data/transport_repository.dart';
import '../domain/transport_models.dart';

class TransportTabsPanel extends ConsumerStatefulWidget {
  const TransportTabsPanel({super.key});

  @override
  ConsumerState<TransportTabsPanel> createState() => _TransportTabsPanelState();
}

class _TransportTabsPanelState extends ConsumerState<TransportTabsPanel> {
  String _selectedRouteId = '';
  String _boardingDate = DateTime.now().toIso8601String().substring(0, 10);
  bool _isMorning = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(transportProvider.notifier).loadStaffTransport();
    });
  }

  Future<void> _openRouteDialog({BusRouteEntity? existing}) async {
    final ecs = ref.read(schoolEcsProvider);
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final plateCtrl = TextEditingController(text: existing?.vehiclePlate ?? '');
    final driverCtrl = TextEditingController(text: existing?.driverName ?? '');
    final driverPhoneCtrl =
        TextEditingController(text: existing?.driverPhone ?? '');
    final matronCtrl = TextEditingController(text: existing?.matronName ?? '');
    final matronPhoneCtrl =
        TextEditingController(text: existing?.matronPhone ?? '');
    final stopsCtrl = TextEditingController(
      text: (existing?.stops ?? const []).join(', '),
    );
    String? locationId = existing?.locationId;
    var active = existing?.active ?? true;
    var saving = false;
    String? errMsg;

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogCtx) => StatefulBuilder(
          builder: (ctx, setModalState) {
            final dp = ctx.schola;
            return AlertDialog(
              title: Text(existing == null ? 'Add Bus Route' : 'Edit Bus Route'),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: nameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Route Name * (e.g. Westlands Morning)',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: plateCtrl,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(
                          labelText: 'Vehicle Plate (e.g. KDA 123A)',
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: driverCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Driver Name',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: driverPhoneCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Driver Phone',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: matronCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Matron Name (Optional)',
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: TextField(
                              controller: matronPhoneCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Matron Phone (Optional)',
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (ecs.locations.isNotEmpty)
                        DropdownButtonFormField<String>(
                          key: ValueKey(('rt_loc', locationId ?? '')),
                          initialValue: ecs.locations
                                  .any((l) => l.id == locationId)
                              ? locationId
                              : null,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Linked Catchment Zone (Optional)',
                          ),
                          items: ecs.locations
                              .map(
                                (l) => DropdownMenuItem(
                                  value: l.id,
                                  child: Text(l.name),
                                ),
                              )
                              .toList(),
                          onChanged: saving
                              ? null
                              : (v) => setModalState(() => locationId = v),
                        ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: stopsCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Stops (comma-separated)',
                          hintText: 'Stage 1, Junction, Gate B',
                        ),
                      ),
                      const SizedBox(height: 6),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: active,
                        onChanged: saving
                            ? null
                            : (v) => setModalState(() => active = v),
                        title: const Text(
                          'Active Route',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                      if (errMsg != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          errMsg!,
                          style: TextStyle(fontSize: 12, color: dp.danger),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          if (nameCtrl.text.trim().isEmpty) {
                            setModalState(
                              () => errMsg = 'Route name is required.',
                            );
                            return;
                          }
                          setModalState(() {
                            saving = true;
                            errMsg = null;
                          });
                          final stops = stopsCtrl.text
                              .split(',')
                              .map((s) => s.trim())
                              .where((s) => s.isNotEmpty)
                              .toList();
                          final err = await ref
                              .read(transportProvider.notifier)
                              .saveRoute(
                                BusRouteEntity(
                                  id: existing?.id ?? '',
                                  name: nameCtrl.text.trim(),
                                  vehiclePlate: plateCtrl.text.trim(),
                                  driverName: driverCtrl.text.trim(),
                                  driverPhone: driverPhoneCtrl.text.trim(),
                                  matronName: matronCtrl.text.trim(),
                                  matronPhone: matronPhoneCtrl.text.trim(),
                                  stops: stops,
                                  locationId: locationId,
                                  active: active,
                                ),
                              );
                          if (!dialogCtx.mounted) return;
                          if (err != null) {
                            setModalState(() {
                              saving = false;
                              errMsg = err;
                            });
                            return;
                          }
                          Navigator.of(dialogCtx).pop();
                          if (mounted) {
                            showActionSnackBar(
                              context,
                              kind: ActionFeedbackKind.success,
                              message: existing == null
                                  ? 'Added bus route.'
                                  : 'Updated bus route.',
                            );
                          }
                        },
                  child: Text(saving ? 'Saving...' : 'Save Route'),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      nameCtrl.dispose();
      plateCtrl.dispose();
      driverCtrl.dispose();
      driverPhoneCtrl.dispose();
      matronCtrl.dispose();
      matronPhoneCtrl.dispose();
      stopsCtrl.dispose();
    }
  }

  Future<void> _openPickupDialog({PickupContactEntity? existing}) async {
    final ecs = ref.read(schoolEcsProvider);
    final learners = List.of(ecs.activeLearners)
      ..sort((a, b) => a.name.compareTo(b.name));
    var learnerId = existing?.learnerId ?? learners.firstOrNull?.id ?? '';
    final fullNameCtrl = TextEditingController(text: existing?.fullName ?? '');
    final relCtrl =
        TextEditingController(text: existing?.relationship ?? 'Parent');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final idNoteCtrl = TextEditingController(text: existing?.idNote ?? '');
    var active = existing?.active ?? true;
    var saving = false;
    String? errMsg;

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogCtx) => StatefulBuilder(
          builder: (ctx, setModalState) {
            final dp = ctx.schola;
            return AlertDialog(
              title: Text(
                existing == null
                    ? 'Add Authorized Pickup Contact'
                    : 'Edit Authorized Pickup Contact',
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (learners.isNotEmpty)
                        DropdownButtonFormField<String>(
                          key: ValueKey(('pk_lrn', learnerId)),
                          initialValue:
                              learners.any((l) => l.id == learnerId)
                                  ? learnerId
                                  : null,
                          isExpanded: true,
                          decoration:
                              const InputDecoration(labelText: 'Learner *'),
                          items: learners
                              .map(
                                (l) => DropdownMenuItem(
                                  value: l.id,
                                  child: Text(
                                    '${l.name} (${l.admissionNo})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: saving || existing != null
                              ? null
                              : (v) {
                                  if (v != null) {
                                    setModalState(() => learnerId = v);
                                  }
                                },
                        ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: fullNameCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Authorized Person Full Name *',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: relCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Relationship * (e.g. Aunt, Driver, Parent)',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: phoneCtrl,
                        decoration:
                            const InputDecoration(labelText: 'Phone Number *'),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: idNoteCtrl,
                        decoration: const InputDecoration(
                          labelText: 'ID Verification Note (Optional)',
                          hintText: 'e.g. Last 4 digits or pass note',
                        ),
                      ),
                      const SizedBox(height: 6),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: active,
                        onChanged: saving
                            ? null
                            : (v) => setModalState(() => active = v),
                        title: const Text(
                          'Active / Authorized',
                          style: TextStyle(fontSize: 13),
                        ),
                      ),
                      if (errMsg != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          errMsg!,
                          style: TextStyle(fontSize: 12, color: dp.danger),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: saving ? null : () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          if (learnerId.isEmpty ||
                              fullNameCtrl.text.trim().isEmpty ||
                              phoneCtrl.text.trim().length < 4) {
                            setModalState(() {
                              errMsg =
                                  'Select a learner and enter name and valid phone.';
                            });
                            return;
                          }
                          final learner = existing == null
                              ? ecs.activeLearners
                                  .where((l) => l.id == learnerId)
                                  .firstOrNull
                              : ecs.findAnyLearnerById(learnerId);
                          if (existing == null && learner == null) {
                            setModalState(() {
                              errMsg = 'Select an active learner.';
                            });
                            return;
                          }
                          setModalState(() {
                            saving = true;
                            errMsg = null;
                          });
                          final err = await ref
                              .read(transportProvider.notifier)
                              .savePickupContact(
                                PickupContactEntity(
                                  id: existing?.id ?? '',
                                  learnerId: learnerId,
                                  learnerName: learner?.name ?? 'Learner',
                                  fullName: fullNameCtrl.text.trim(),
                                  relationship: relCtrl.text.trim(),
                                  phone: phoneCtrl.text.trim(),
                                  idNote: idNoteCtrl.text.trim(),
                                  active: active,
                                  updatedBy: '',
                                ),
                              );
                          if (!dialogCtx.mounted) return;
                          if (err != null) {
                            setModalState(() {
                              saving = false;
                              errMsg = err;
                            });
                            return;
                          }
                          Navigator.of(dialogCtx).pop();
                          if (mounted) {
                            showActionSnackBar(
                              context,
                              kind: ActionFeedbackKind.success,
                              message: existing == null
                                  ? 'Saved authorized pickup contact.'
                                  : 'Updated authorized pickup contact.',
                            );
                          }
                        },
                  child: Text(saving ? 'Saving...' : 'Save Contact'),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      fullNameCtrl.dispose();
      relCtrl.dispose();
      phoneCtrl.dispose();
      idNoteCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final ecs = ref.watch(schoolEcsProvider);
    final tState = ref.watch(transportProvider);
    final activeRoute = tState.routes
            .where((r) => r.id == _selectedRouteId)
            .firstOrNull ??
        tState.routes.firstOrNull;
    if (activeRoute != null && _selectedRouteId != activeRoute.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        setState(() => _selectedRouteId = activeRoute.id);
        ref.read(transportProvider.notifier).loadBoardingLog(
              date: _boardingDate,
              route: activeRoute,
            );
      });
    }

    final routeLearners = activeRoute == null
        ? const []
        : ecs.activeLearners
            .where(
              (l) =>
                  activeRoute.locationId != null &&
                  l.locationId == activeRoute.locationId,
            )
            .toList();
    final logId = activeRoute == null
        ? ''
        : BusBoardingLogEntity.buildId(_boardingDate, activeRoute.id);
    final log = tState.boardingLogsById[logId];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScholaCollapsibleSection(
          icon: Icons.directions_bus_outlined,
          title: 'Bus Routes & Daily Boarding',
          subtitle:
              'Manage school vehicles, drivers, matrons, stops, and morning/evening boarding logs.',
          badgeText: '${tState.routes.length} Routes',
          initiallyExpanded: false,
          trailing: OutlinedButton.icon(
            onPressed: () => _openRouteDialog(),
            icon: const Icon(Icons.add, size: 15),
            label: const Text('Add Route'),
          ),
          child: tState.routes.isEmpty
              ? ScholaEmptyState(
                  icon: Icons.directions_bus_outlined,
                  title: 'No bus routes yet',
                  message:
                      'Add a route linked to a catchment zone to record daily morning and evening boarding.',
                  action: OutlinedButton.icon(
                    onPressed: () => _openRouteDialog(),
                    icon: const Icon(Icons.add, size: 15),
                    label: const Text('Add Bus Route'),
                  ),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    ...tState.routes.map(
                      (r) => ScholaCard(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(14),
                        child: Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    Text(
                                      r.name,
                                      style: TextStyle(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    if (r.vehiclePlate.isNotEmpty)
                                      ScholaBadge(
                                        label: r.vehiclePlate,
                                        foreground: p.primary,
                                        background: p.primarySoftBg,
                                        borderColor: p.primarySoftBorder,
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  'Driver: ${r.driverName.isEmpty ? "N/A" : r.driverName} (${r.driverPhone.isEmpty ? "-" : r.driverPhone})'
                                  '${r.stops.isNotEmpty ? " · Stops: ${r.stops.join(", ")}" : ""}',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                            Wrap(
                              spacing: 6,
                              children: [
                                OutlinedButton(
                                  onPressed: () {
                                    setState(() => _selectedRouteId = r.id);
                                    ref
                                        .read(transportProvider.notifier)
                                        .loadBoardingLog(
                                          date: _boardingDate,
                                          route: r,
                                        );
                                  },
                                  child: Text(
                                    activeRoute?.id == r.id
                                        ? 'Selected'
                                        : 'Boarding',
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Edit route',
                                  onPressed: () => _openRouteDialog(existing: r),
                                  icon:
                                      const Icon(Icons.edit_outlined, size: 18),
                                ),
                                IconButton(
                                  tooltip: 'Delete route',
                                  onPressed: () async {
                                    final err = await ref
                                        .read(transportProvider.notifier)
                                        .deleteRoute(r.id);
                                    if (!context.mounted) return;
                                    showActionSnackBar(
                                      context,
                                      kind: err == null
                                          ? ActionFeedbackKind.success
                                          : ActionFeedbackKind.error,
                                      message: err ?? 'Deleted bus route.',
                                    );
                                  },
                                  icon: Icon(
                                    Icons.delete_outline,
                                    size: 18,
                                    color: p.danger,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (activeRoute != null) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 10,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'Boarding Log · ${activeRoute.name} ($_boardingDate)',
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          ChoiceChip(
                            label: const Text('Morning'),
                            selected: _isMorning,
                            onSelected: (_) =>
                                setState(() => _isMorning = true),
                          ),
                          ChoiceChip(
                            label: const Text('Evening'),
                            selected: !_isMorning,
                            onSelected: (_) =>
                                setState(() => _isMorning = false),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      if (routeLearners.isEmpty)
                        Text(
                          activeRoute.locationId == null
                              ? 'Link this route to a catchment zone to load assigned learners.'
                              : 'No active learners are assigned to this route catchment zone yet.',
                          style: TextStyle(fontSize: 12, color: p.textSecondary),
                        )
                      else
                        ...routeLearners.map((learner) {
                          final map = _isMorning
                              ? (log?.morning ?? const <String, String>{})
                              : (log?.evening ?? const <String, String>{});
                          final current = BoardingStatus.fromKey(map[learner.id]);
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              learner.name,
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(
                              'Adm ${learner.admissionNo}',
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            trailing: Wrap(
                              spacing: 6,
                              children: BoardingStatus.values.map((st) {
                                final selected = current == st;
                                return ChoiceChip(
                                  label: Text(st.label),
                                  selected: selected,
                                  onSelected: (_) async {
                                    final err = await ref
                                        .read(transportProvider.notifier)
                                        .setBoardingStatus(
                                          date: _boardingDate,
                                          route: activeRoute,
                                          learnerId: learner.id,
                                          isMorning: _isMorning,
                                          status: selected ? null : st,
                                        );
                                    if (!context.mounted) return;
                                    if (err != null) {
                                      showActionSnackBar(
                                        context,
                                        kind: ActionFeedbackKind.error,
                                        message: err,
                                      );
                                    }
                                  },
                                );
                              }).toList(),
                            ),
                          );
                        }),
                    ],
                  ],
                ),
        ),
        const SizedBox(height: 16),
        ScholaCollapsibleSection(
          icon: Icons.verified_user_outlined,
          title: 'Authorized Pickup Contacts',
          subtitle:
              'Verified adults authorized to pick up learners at dismissal.',
          badgeText: '${tState.pickupContacts.length} Contacts',
          initiallyExpanded: false,
          trailing: OutlinedButton.icon(
            onPressed: () => _openPickupDialog(),
            icon: const Icon(Icons.person_add_outlined, size: 15),
            label: const Text('Add Contact'),
          ),
          child: tState.pickupContacts.isEmpty
              ? ScholaEmptyState(
                  icon: Icons.verified_user_outlined,
                  title: 'No authorized pickup contacts recorded',
                  message:
                      'Add verified guardians, relatives, or drivers permitted to collect each learner.',
                  action: OutlinedButton.icon(
                    onPressed: () => _openPickupDialog(),
                    icon: const Icon(Icons.person_add_outlined, size: 15),
                    label: const Text('Add Pickup Contact'),
                  ),
                )
              : Column(
                  children: tState.pickupContacts
                      .map(
                        (c) => ScholaCard(
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.all(12),
                          child: Wrap(
                            spacing: 12,
                            runSpacing: 6,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 8,
                                    children: [
                                      Text(
                                        '${c.fullName} (${c.relationship})',
                                        style: TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      ScholaBadge(
                                        label:
                                            c.active ? 'Authorized' : 'Paused',
                                        foreground: c.active
                                            ? p.success
                                            : p.textSecondary,
                                        background: c.active
                                            ? p.successSoftBg
                                            : p.surfaceMuted,
                                      ),
                                    ],
                                  ),
                                  Text(
                                    'Learner: ${c.learnerName} · Phone: ${c.phone}'
                                    '${(c.idNote?.isNotEmpty ?? false) ? " · ID Note: ${c.idNote}" : ""}',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                              Wrap(
                                spacing: 4,
                                children: [
                                  IconButton(
                                    tooltip: 'Edit contact',
                                    onPressed: () =>
                                        _openPickupDialog(existing: c),
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 18,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Delete contact',
                                    onPressed: () async {
                                      final err = await ref
                                          .read(transportProvider.notifier)
                                          .deletePickupContact(c.id);
                                      if (!context.mounted) return;
                                      showActionSnackBar(
                                        context,
                                        kind: err == null
                                            ? ActionFeedbackKind.success
                                            : ActionFeedbackKind.error,
                                        message:
                                            err ?? 'Removed pickup contact.',
                                      );
                                    },
                                    icon: Icon(
                                      Icons.delete_outline,
                                      size: 18,
                                      color: p.danger,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      )
                      .toList(),
                ),
        ),
      ],
    );
  }
}
