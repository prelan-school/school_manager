import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../app/app_theme.dart';
import '../ecs/ecs_providers.dart';
import '../ecs/school_entity.dart';
import '../ecs/uniqueness_engine.dart';
import 'action_feedback.dart';
import 'reusable_catalog_pickers.dart';
import 'unique_conflict_banner.dart';

/// Dialog for registering or editing a reusable Core Competency, Core Value
/// or PCI. Codes are fixed once registered so existing links stay valid.
Future<String?> showCurriculumTagFormDialog(
  BuildContext context,
  WidgetRef ref,
  CurriculumTagKind kind, {
  CurriculumTagEntity? existing,
}) async {
  final codeCtrl = TextEditingController(text: existing?.code ?? '');
  final nameCtrl = TextEditingController(text: existing?.name ?? '');
  final descCtrl = TextEditingController(text: existing?.description ?? '');
  final codeLocked = existing != null;
  String? error;
  UniqueConflict? serverConflict;
  var isSubmitting = false;

  String withPrefix(String raw) {
    final normalized = normalizeCatalogCode(raw);
    if (normalized.isEmpty) return '';
    final prefix = '${kind.codePrefix}-';
    return normalized.startsWith(prefix) ? normalized : '$prefix$normalized';
  }

  return showDialog<String>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final p = ctx.schola;
        final normalizedPreview = existing?.code ?? withPrefix(codeCtrl.text);
        final liveConflict = UniquenessRegistry.checkCurriculumTag(
          ref.read(schoolEcsProvider),
          normalizedPreview,
          ignoreId: existing?.id,
        );
        final activeConflict = serverConflict ?? liveConflict;
        return AlertDialog(
          title: Text(
            existing == null
                ? 'Register ${kind.label}'
                : 'Edit ${kind.label} (${existing.code})',
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: codeCtrl,
                    enabled: !codeLocked,
                    onChanged: (_) => setModalState(() {
                      serverConflict = null;
                      error = null;
                    }),
                    decoration: InputDecoration(
                      labelText:
                          'Short Code * (e.g. ${kind.codePrefix}-XYZ)',
                      helperText: codeLocked
                          ? 'Codes stay fixed so schemes and diary entries keep their link.'
                          : 'Saved as ${normalizedPreview.isEmpty ? '${kind.codePrefix}-…' : normalizedPreview}. Use it in spreadsheets.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    decoration: InputDecoration(
                      labelText: '${kind.label} Name *',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Description (optional)',
                    ),
                  ),
                  if (activeConflict != null) ...[
                    const SizedBox(height: 10),
                    UniqueConflictBanner(conflict: activeConflict),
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
                      child: Text(
                        error!,
                        style: TextStyle(
                          color: p.danger,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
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
              onPressed:
                  isSubmitting ? null : () => Navigator.of(dialogCtx).pop(null),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: isSubmitting || liveConflict != null
                  ? null
                  : () async {
                      final code = existing?.code ?? withPrefix(codeCtrl.text);
                      final name = nameCtrl.text.trim();
                      if (code.isEmpty || name.isEmpty) {
                        setModalState(() {
                          error = 'Enter both a short code and a name.';
                        });
                        return;
                      }
                      final conflictNow = UniquenessRegistry.checkCurriculumTag(
                        ref.read(schoolEcsProvider),
                        code,
                        ignoreId: existing?.id,
                      );
                      if (conflictNow != null) {
                        setModalState(() => serverConflict = conflictNow);
                        return;
                      }
                      setModalState(() {
                        isSubmitting = true;
                        error = null;
                        serverConflict = null;
                      });
                      final item = CurriculumTagEntity(
                        id: existing?.id ??
                            '${kind.codePrefix.toLowerCase()}_${slugifyFieldKey(code)}_${DateTime.now().millisecondsSinceEpoch % 10000}',
                        kind: kind,
                        code: code,
                        name: name,
                        description: descCtrl.text.trim(),
                      );
                      final savedConflict = await ref
                          .read(schoolEcsProvider.notifier)
                          .upsertCurriculumTag(item);
                      if (savedConflict != null) {
                        if (dialogCtx.mounted) {
                          setModalState(() {
                            isSubmitting = false;
                            serverConflict = savedConflict;
                          });
                        }
                        return;
                      }
                      if (dialogCtx.mounted) {
                        Navigator.of(dialogCtx).pop(item.code);
                      }
                      if (context.mounted) {
                        showActionSnackBar(
                          context,
                          kind: ActionFeedbackKind.success,
                          message:
                              'Saved ${kind.label.toLowerCase()} "${item.code}: ${item.name}".',
                        );
                      }
                    },
              child: Text(
                isSubmitting
                    ? 'Saving...'
                    : (existing == null ? 'Register ${kind.label}' : 'Save Changes'),
              ),
            ),
          ],
        );
      },
    ),
  );
}

Future<List<String>?> showCurriculumTagMultiSelectDialog(
  BuildContext context,
  WidgetRef ref,
  CurriculumTagKind kind, {
  required List<String> initialSelected,
  String? title,
}) {
  final pool = effectiveCurriculumTags(
    ref.read(schoolEcsProvider).curriculumTags,
    kind,
  );
  return showCatalogMultiSelectDialog(
    context: context,
    title: title ?? 'Select ${kind.pluralLabel}',
    initialSelected: initialSelected,
    registerLabel: 'New ${kind.label}',
    options: [
      for (final t in pool)
        CatalogPickerOption(
          code: t.code,
          name: t.name,
          subtitle: t.description,
        ),
    ],
    onQuickRegister: () => showCurriculumTagFormDialog(context, ref, kind),
  );
}

/// Dropdown items for a single-select tag field. Values are catalog codes and
/// labels are names; an unknown legacy value is kept selectable so the
/// dropdown never asserts on a value that is not in its items.
List<DropdownMenuItem<String>> curriculumTagDropdownItems(
  List<CurriculumTagEntity> catalog,
  CurriculumTagKind kind,
  String selected,
) {
  final pool = effectiveCurriculumTags(catalog, kind);
  final items = <DropdownMenuItem<String>>[
    for (final t in pool)
      DropdownMenuItem<String>(
        value: t.code,
        child: Text(t.name, overflow: TextOverflow.ellipsis),
      ),
  ];
  final sel = selected.trim();
  if (sel.isNotEmpty && !pool.any((t) => t.code == sel)) {
    items.insert(
      0,
      DropdownMenuItem<String>(
        value: sel,
        child: Text(sel, overflow: TextOverflow.ellipsis),
      ),
    );
  }
  return items;
}

/// Dialog for registering or editing a reusable EE/ME/AE/BE rubric descriptor.
/// Codes stay fixed once created so Scheme Substrands keep their references.
Future<String?> showRubricDescriptorFormDialog(
  BuildContext context,
  WidgetRef ref,
  RubricLevel initialLevel, {
  RubricDescriptorEntity? existing,
}) async {
  var selectedLevel = existing?.level ?? initialLevel;
  final codeCtrl = TextEditingController(text: existing?.code ?? '');
  final titleCtrl = TextEditingController(text: existing?.title ?? '');
  final descCtrl = TextEditingController(text: existing?.description ?? '');
  final codeLocked = existing != null;
  String? error;
  UniqueConflict? serverConflict;
  var isSubmitting = false;

  String withPrefix(String raw, RubricLevel lvl) {
    final normalized = normalizeCatalogCode(raw);
    if (normalized.isEmpty) return '';
    if (normalized.startsWith('RUB-')) return normalized;
    final shortPrefix = '${lvl.shortCode}-';
    if (normalized.startsWith(shortPrefix)) {
      return 'RUB-$normalized';
    }
    return '${lvl.codePrefix}-$normalized';
  }

  return showDialog<String>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final p = ctx.schola;
        final normalizedPreview =
            existing?.code ?? withPrefix(codeCtrl.text, selectedLevel);
        final liveConflict = UniquenessRegistry.checkRubricDescriptor(
          ref.read(schoolEcsProvider),
          normalizedPreview,
          ignoreId: existing?.id,
        );
        final activeConflict = serverConflict ?? liveConflict;
        return AlertDialog(
          title: Text(
            existing == null
                ? 'Register Reusable Rubric (${selectedLevel.shortCode})'
                : 'Edit Rubric Descriptor (${existing.code})',
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<RubricLevel>(
                    key: ValueKey(('rub_lvl', selectedLevel)),
                    initialValue: selectedLevel,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Mastery Level *',
                    ),
                    items: [
                      for (final lvl in RubricLevel.values)
                        DropdownMenuItem<RubricLevel>(
                          value: lvl,
                          child: Text(
                            '${lvl.shortCode} · ${lvl.label}',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                    ],
                    onChanged: codeLocked || isSubmitting
                        ? null
                        : (v) {
                            if (v != null) {
                              setModalState(() {
                                selectedLevel = v;
                                serverConflict = null;
                                error = null;
                              });
                            }
                          },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: codeCtrl,
                    enabled: !codeLocked,
                    onChanged: (_) => setModalState(() {
                      serverConflict = null;
                      error = null;
                    }),
                    decoration: InputDecoration(
                      labelText:
                          'Short Code * (e.g. ${selectedLevel.codePrefix}-FRAC1)',
                      helperText: codeLocked
                          ? 'Codes stay fixed so existing Schemes of Work keep their link.'
                          : 'Saved as ${normalizedPreview.isEmpty ? '${selectedLevel.codePrefix}-…' : normalizedPreview}. Enter this code in rubric_${selectedLevel.shortCode.toLowerCase()}.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(
                      labelText:
                          'Short Focus Label (optional, e.g. Multi-Step Calculation)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      labelText: 'Rubric Descriptor Wording *',
                      helperText:
                          'Shown in Schemes of Work, Assessment Entry, and CBE Report Cards.',
                    ),
                  ),
                  if (activeConflict != null) ...[
                    const SizedBox(height: 10),
                    UniqueConflictBanner(conflict: activeConflict),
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
                      child: Text(
                        error!,
                        style: TextStyle(
                          color: p.danger,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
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
              onPressed:
                  isSubmitting ? null : () => Navigator.of(dialogCtx).pop(null),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: isSubmitting || liveConflict != null
                  ? null
                  : () async {
                      final code = existing?.code ??
                          withPrefix(codeCtrl.text, selectedLevel);
                      final description = descCtrl.text.trim();
                      if (code.isEmpty || description.isEmpty) {
                        setModalState(() {
                          error =
                              'Enter both a short rubric code and descriptor wording.';
                        });
                        return;
                      }
                      final conflictNow =
                          UniquenessRegistry.checkRubricDescriptor(
                        ref.read(schoolEcsProvider),
                        code,
                        ignoreId: existing?.id,
                      );
                      if (conflictNow != null) {
                        setModalState(() => serverConflict = conflictNow);
                        return;
                      }
                      setModalState(() {
                        isSubmitting = true;
                        error = null;
                        serverConflict = null;
                      });
                      final item = RubricDescriptorEntity(
                        id: existing?.id ??
                            'rub_${selectedLevel.shortCode.toLowerCase()}_${slugifyFieldKey(code)}_${DateTime.now().millisecondsSinceEpoch % 10000}',
                        level: selectedLevel,
                        code: code,
                        title: titleCtrl.text.trim(),
                        description: description,
                      );
                      final savedConflict = await ref
                          .read(schoolEcsProvider.notifier)
                          .upsertRubricDescriptor(item);
                      if (savedConflict != null) {
                        if (dialogCtx.mounted) {
                          setModalState(() {
                            isSubmitting = false;
                            serverConflict = savedConflict;
                          });
                        }
                        return;
                      }
                      if (dialogCtx.mounted) {
                        Navigator.of(dialogCtx).pop(item.code);
                      }
                      if (context.mounted) {
                        showActionSnackBar(
                          context,
                          kind: ActionFeedbackKind.success,
                          message:
                              'Saved ${item.level.shortCode} rubric "${item.code}: ${item.displayHeading}".',
                        );
                      }
                    },
              child: Text(
                isSubmitting
                    ? 'Saving...'
                    : (existing == null ? 'Register Rubric' : 'Save Changes'),
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// Picker for selecting a registered reusable rubric descriptor (or falling
/// back to one-off custom wording) inside the Scheme Substrand form.
class ReusableRubricDescriptorField extends StatefulWidget {
  const ReusableRubricDescriptorField({
    super.key,
    required this.level,
    required this.value,
    required this.catalog,
    required this.onChanged,
    this.onQuickRegister,
    this.onOpenRegistry,
    this.enabled = true,
  });

  final RubricLevel level;
  final String value;
  final List<RubricDescriptorEntity> catalog;
  final ValueChanged<String> onChanged;
  final Future<String?> Function()? onQuickRegister;
  final VoidCallback? onOpenRegistry;
  final bool enabled;

  @override
  State<ReusableRubricDescriptorField> createState() =>
      _ReusableRubricDescriptorFieldState();
}

class _ReusableRubricDescriptorFieldState
    extends State<ReusableRubricDescriptorField> {
  static const String _customSentinel = '__custom__';
  late bool _customMode;
  late final TextEditingController _customCtrl;

  @override
  void initState() {
    super.initState();
    final matched = findRubricDescriptorByToken(
      widget.catalog,
      widget.level,
      widget.value,
    );
    _customMode = widget.value.trim().isNotEmpty && matched == null;
    _customCtrl = TextEditingController(text: _customMode ? widget.value : '');
  }

  @override
  void didUpdateWidget(covariant ReusableRubricDescriptorField oldWidget) {
    super.didUpdateWidget(oldWidget);
    final matched = findRubricDescriptorByToken(
      widget.catalog,
      widget.level,
      widget.value,
    );
    if (matched != null) {
      if (_customMode) {
        _customMode = false;
      }
    } else if (widget.value.trim().isNotEmpty && _customCtrl.text != widget.value) {
      _customMode = true;
      _customCtrl.text = widget.value;
    }
  }

  @override
  void dispose() {
    _customCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final pool = effectiveRubricDescriptors(widget.catalog, widget.level);
    final matched = findRubricDescriptorByToken(
      widget.catalog,
      widget.level,
      widget.value,
    );
    final dropdownValue = _customMode
        ? _customSentinel
        : (matched != null ? matched.code : '');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${widget.level.shortCode} · ${widget.level.label}',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: p.textSecondary,
                ),
              ),
            ),
            if (widget.enabled && widget.onQuickRegister != null)
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                ),
                onPressed: () async {
                  final newCode = await widget.onQuickRegister!();
                  if (newCode != null && newCode.trim().isNotEmpty) {
                    setState(() => _customMode = false);
                    widget.onChanged(newCode.trim());
                  }
                },
                icon: const Icon(Icons.add, size: 15),
                label: const Text(
                  'Register New',
                  style: TextStyle(fontSize: 11.5),
                ),
              ),
            if (widget.onOpenRegistry != null)
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                ),
                onPressed: widget.onOpenRegistry,
                child: const Text(
                  'Catalog',
                  style: TextStyle(fontSize: 11.5),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        DropdownButtonFormField<String>(
          key: ValueKey(('rub_sel_${widget.level.shortCode}', dropdownValue)),
          initialValue: dropdownValue,
          isExpanded: true,
          decoration: const InputDecoration(
            isDense: true,
            contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
          items: [
            const DropdownMenuItem<String>(
              value: '',
              child: Text('None (Not specified)'),
            ),
            for (final item in pool)
              DropdownMenuItem<String>(
                value: item.code,
                child: Text(
                  formatRubricDescriptorOptionLabel(item),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            const DropdownMenuItem<String>(
              value: _customSentinel,
              child: Text('Custom one-off text...'),
            ),
          ],
          onChanged: !widget.enabled
              ? null
              : (v) {
                  if (v == null || v.isEmpty) {
                    setState(() {
                      _customMode = false;
                      _customCtrl.clear();
                    });
                    widget.onChanged('');
                  } else if (v == _customSentinel) {
                    setState(() {
                      _customMode = true;
                      if (_customCtrl.text.trim().isEmpty && matched != null) {
                        _customCtrl.text = matched.description;
                      }
                    });
                    widget.onChanged(_customCtrl.text);
                  } else {
                    setState(() => _customMode = false);
                    widget.onChanged(v);
                  }
                },
        ),
        if (!_customMode && matched != null) ...[
          const SizedBox(height: 5),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: p.surfaceSubtle,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: p.border),
            ),
            child: Text(
              matched.description,
              style: TextStyle(fontSize: 11.5, color: p.textSecondary),
            ),
          ),
        ],
        if (_customMode) ...[
          const SizedBox(height: 6),
          TextField(
            controller: _customCtrl,
            enabled: widget.enabled,
            maxLines: 2,
            onChanged: widget.onChanged,
            decoration: InputDecoration(
              labelText: 'Custom ${widget.level.shortCode} Wording',
              helperText:
                  'Stored only on this substrand. Register in Content Codes to reuse without duplicating text.',
            ),
          ),
        ],
      ],
    );
  }
}

