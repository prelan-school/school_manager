import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../app/app_theme.dart';
import '../ecs/ecs_providers.dart';
import '../ecs/school_entity.dart';
import '../ecs/uniqueness_engine.dart';
import 'action_feedback.dart';
import 'unique_conflict_banner.dart';


export 'curriculum_tag_rubric_pickers.dart';
export 'catalog_registry_dialog.dart';

const List<String> learningResourceCategories = [
  'Print & Text',
  'Visual Chart',
  'Hands-On Kit',
  'Print & Cards',
  'Lab Equipment',
  'Digital / AV',
  'General',
];

class CatalogPickerOption {
  const CatalogPickerOption({
    required this.code,
    required this.name,
    this.subtitle = '',
  });

  final String code;
  final String name;
  final String subtitle;
}

/// Interactive dropdown-style multi-select picker backed by a searchable
/// checklist dialog and optional inline quick registration.
class ReusableCatalogMultiSelect extends StatelessWidget {
  const ReusableCatalogMultiSelect({
    super.key,
    required this.label,
    required this.hint,
    required this.selectedTokens,
    required this.options,
    required this.resolveDisplayLabel,
    required this.onChanged,
    this.onOpenPicker,
    this.onQuickRegister,
    this.onOpenRegistry,
    this.enabled = true,
  });

  final String label;
  final String hint;
  final List<String> selectedTokens;
  final List<CatalogPickerOption> options;
  final String Function(String token) resolveDisplayLabel;
  final ValueChanged<List<String>> onChanged;
  final Future<List<String>?> Function()? onOpenPicker;
  final Future<String?> Function()? onQuickRegister;
  final VoidCallback? onOpenRegistry;
  final bool enabled;

  Future<void> _handleOpen(BuildContext context) async {
    if (!enabled) return;
    if (onOpenPicker != null) {
      final picked = await onOpenPicker!();
      if (picked != null) {
        onChanged(picked);
      }
      return;
    }
    final picked = await showCatalogMultiSelectDialog(
      context: context,
      title: 'Select $label',
      options: options,
      initialSelected: selectedTokens,
      onQuickRegister: onQuickRegister,
    );
    if (picked != null) {
      onChanged(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: p.textSecondary,
                ),
              ),
            ),
            if (enabled && onQuickRegister != null)
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                ),
                onPressed: () async {
                  final newCode = await onQuickRegister!();
                  if (newCode != null && newCode.trim().isNotEmpty) {
                    final lowerSet =
                        selectedTokens.map((e) => e.toLowerCase()).toSet();
                    if (!lowerSet.contains(newCode.toLowerCase())) {
                      onChanged([...selectedTokens, newCode]);
                    }
                  }
                },
                icon: const Icon(Icons.add, size: 15),
                label: const Text(
                  'Register New',
                  style: TextStyle(fontSize: 11.5),
                ),
              ),
            if (onOpenRegistry != null)
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                ),
                onPressed: onOpenRegistry,
                child: const Text(
                  'Catalog',
                  style: TextStyle(fontSize: 11.5),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: enabled ? () => _handleOpen(context) : null,
          child: InputDecorator(
            decoration: InputDecoration(
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 10,
              ),
              suffixIcon: Icon(
                Icons.arrow_drop_down,
                color: enabled ? p.textSecondary : p.textMuted,
              ),
            ),
            child: selectedTokens.isEmpty
                ? Text(
                    hint,
                    style: TextStyle(fontSize: 13, color: p.textMuted),
                  )
                : Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final token in selectedTokens)
                        InputChip(
                          label: Text(
                            resolveDisplayLabel(token),
                            style: const TextStyle(fontSize: 11.5),
                          ),
                          visualDensity: VisualDensity.compact,
                          materialTapTargetSize:
                              MaterialTapTargetSize.shrinkWrap,
                          deleteIconColor: p.textSecondary,
                          onDeleted: enabled
                              ? () => onChanged(
                                    selectedTokens
                                        .where((t) => t != token)
                                        .toList(),
                                  )
                              : null,
                        ),
                    ],
                  ),
          ),
        ),
      ],
    );
  }
}

/// Generic searchable multi-select checklist dialog supporting custom legacy
/// tokens and optional inline quick-registration.
Future<List<String>?> showCatalogMultiSelectDialog({
  required BuildContext context,
  required String title,
  required List<CatalogPickerOption> options,
  required List<String> initialSelected,
  Future<String?> Function()? onQuickRegister,
  String registerLabel = 'Register New Code',
}) async {
  final currentOptions = [...options];
  final selected = <String>[];
  final seen = <String>{};

  for (final raw in initialSelected) {
    final clean = raw.trim();
    if (clean.isEmpty) continue;
    final key = clean.toLowerCase();
    if (seen.add(key)) {
      selected.add(clean);
    }
  }

  var search = '';
  final searchCtrl = TextEditingController();

  return showDialog<List<String>>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final p = ctx.schola;
        final q = search.trim().toLowerCase();
        final filtered = currentOptions.where((opt) {
          if (q.isEmpty) return true;
          return opt.code.toLowerCase().contains(q) ||
              opt.name.toLowerCase().contains(q) ||
              opt.subtitle.toLowerCase().contains(q);
        }).toList();

        final optionKeys = currentOptions
            .expand((o) => [o.code.toLowerCase(), o.name.toLowerCase()])
            .toSet();
        final customTokens = selected
            .where((t) => !optionKeys.contains(t.toLowerCase()))
            .toList();

        bool isCodeSelected(CatalogPickerOption opt) {
          return selected.any(
            (t) =>
                t.toLowerCase() == opt.code.toLowerCase() ||
                t.toLowerCase() == opt.name.toLowerCase(),
          );
        }

        void toggleOption(CatalogPickerOption opt, bool checked) {
          setModalState(() {
            selected.removeWhere(
              (t) =>
                  t.toLowerCase() == opt.code.toLowerCase() ||
                  t.toLowerCase() == opt.name.toLowerCase(),
            );
            if (checked) {
              selected.add(opt.code);
            }
          });
        }

        final double dialogWidth = math.min(
          500.0,
          math.max(260.0, MediaQuery.sizeOf(ctx).width - 80),
        );

        return AlertDialog(
          title: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (onQuickRegister != null) ...[
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed: () async {
                    final created = await onQuickRegister();
                    if (created != null &&
                        created.trim().isNotEmpty &&
                        ctx.mounted) {
                      final code = created.trim();
                      setModalState(() {
                        if (!selected.any(
                          (t) => t.toLowerCase() == code.toLowerCase(),
                        )) {
                          selected.add(code);
                        }
                        if (!currentOptions.any(
                          (o) => o.code.toLowerCase() == code.toLowerCase(),
                        )) {
                          currentOptions.insert(
                            0,
                            CatalogPickerOption(
                              code: code,
                              name: code,
                              subtitle: 'Newly registered',
                            ),
                          );
                        }
                      });
                    }
                  },
                  icon: const Icon(Icons.add, size: 15),
                  label: Text(registerLabel),
                ),
              ],
            ],
          ),
          content: SizedBox(
            width: dialogWidth,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 460),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: searchCtrl,
                    onChanged: (v) => setModalState(() => search = v),
                    decoration: InputDecoration(
                      labelText: 'Search by code or name',
                      prefixIcon: const Icon(Icons.search, size: 18),
                      suffixIcon: search.isNotEmpty
                          ? IconButton(
                              onPressed: () {
                                searchCtrl.clear();
                                setModalState(() => search = '');
                              },
                              icon: const Icon(Icons.close, size: 16),
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 10),
                  if (customTokens.isNotEmpty) ...[
                    Text(
                      'Custom / Legacy Entries Selected:',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: p.textMuted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final token in customTokens)
                          InputChip(
                            label: Text(
                              token,
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            visualDensity: VisualDensity.compact,
                            onDeleted: () => setModalState(
                              () => selected.remove(token),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                  ],
                  Flexible(
                    child: filtered.isEmpty
                        ? Padding(
                            padding: const EdgeInsets.symmetric(vertical: 20),
                            child: Text(
                              'No catalog items match "$search".',
                              textAlign: TextAlign.center,
                              style:
                                  TextStyle(fontSize: 12.5, color: p.textMuted),
                            ),
                          )
                        : SingleChildScrollView(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                for (var idx = 0;
                                    idx < filtered.length;
                                    idx++) ...[
                                  if (idx > 0) const Divider(height: 1),
                                  Builder(
                                    builder: (_) {
                                      final opt = filtered[idx];
                                      final checked = isCodeSelected(opt);
                                      return CheckboxListTile(
                                        dense: true,
                                        controlAffinity:
                                            ListTileControlAffinity.leading,
                                        value: checked,
                                        onChanged: (val) =>
                                            toggleOption(opt, val ?? false),
                                        title: Row(
                                          children: [
                                            ScholaBadge(
                                              label: opt.code,
                                              foreground: p.primary,
                                              background: p.primarySoftBg,
                                              borderColor: p.primarySoftBorder,
                                            ),
                                            const SizedBox(width: 8),
                                            Expanded(
                                              child: Text(
                                                opt.name,
                                                style: TextStyle(
                                                  fontSize: 13,
                                                  fontWeight: FontWeight.w600,
                                                  color: p.textPrimary,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        subtitle: opt.subtitle.isNotEmpty
                                            ? Text(
                                                opt.subtitle,
                                                style: TextStyle(
                                                  fontSize: 11.5,
                                                  color: p.textMuted,
                                                ),
                                              )
                                            : null,
                                      );
                                    },
                                  ),
                                ],
                              ],
                            ),
                          ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Selected (${selected.length}): ${selected.isEmpty ? 'None' : selected.join(', ')}',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: p.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(null),
              child: const Text('Cancel'),
            ),
            if (selected.isNotEmpty)
              TextButton(
                onPressed: () => setModalState(selected.clear),
                child: const Text('Clear All'),
              ),
            FilledButton(
              onPressed: () => Navigator.of(dialogCtx).pop([...selected]),
              child: const Text('Apply Selection'),
            ),
          ],
        );
      },
    ),
  );
}

/// Dialog for creating or updating a reusable Learning Resource catalog record.
Future<String?> showLearningResourceFormDialog(
  BuildContext context,
  WidgetRef ref, {
  LearningResourceEntity? existing,
}) async {
  final codeCtrl = TextEditingController(text: existing?.code ?? 'LR-');
  final nameCtrl = TextEditingController(text: existing?.name ?? '');
  final descCtrl = TextEditingController(text: existing?.description ?? '');
  var category = existing?.category.isNotEmpty == true &&
          learningResourceCategories.contains(existing!.category)
      ? existing.category
      : learningResourceCategories.first;
  String? error;
  UniqueConflict? serverConflict;
  var isSubmitting = false;

  return showDialog<String>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final p = ctx.schola;
        final normalizedPreview = normalizeCatalogCode(codeCtrl.text);
        final liveConflict = UniquenessRegistry.checkLearningResource(
          ref.read(schoolEcsProvider),
          normalizedPreview,
          ignoreId: existing?.id,
        );
        final activeConflict = serverConflict ?? liveConflict;
        return AlertDialog(
          title: Text(
            existing == null
                ? 'Register Reusable Learning Resource'
                : 'Edit Learning Resource (${existing.code})',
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
                    onChanged: (_) => setModalState(() {
                      serverConflict = null;
                      error = null;
                    }),
                    decoration: const InputDecoration(
                      labelText: 'Short Code * (e.g. LR-GEO)',
                      helperText:
                          'Uppercase code used in spreadsheet uploads and multi-select pickers.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Resource Name * (e.g. Geometry Compass Set)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: ValueKey(('lr_cat', category)),
                    initialValue: category,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: learningResourceCategories
                        .map(
                          (c) => DropdownMenuItem(
                            value: c,
                            child: Text(c, overflow: TextOverflow.ellipsis),
                          ),
                        )
                        .toList(),
                    onChanged: isSubmitting
                        ? null
                        : (v) {
                            if (v != null) {
                              setModalState(() => category = v);
                            }
                          },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Usage Notes (optional)',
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
                      final normalizedCode = normalizeCatalogCode(codeCtrl.text);
                      final name = nameCtrl.text.trim();
                      if (normalizedCode.isEmpty || name.isEmpty) {
                        setModalState(() {
                          error = 'Enter both a short code and resource name.';
                        });
                        return;
                      }
                      final conflictNow =
                          UniquenessRegistry.checkLearningResource(
                        ref.read(schoolEcsProvider),
                        normalizedCode,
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
                      final item = LearningResourceEntity(
                        id: existing?.id ??
                            'lr_${slugifyFieldKey(normalizedCode)}_${DateTime.now().millisecondsSinceEpoch % 10000}',
                        code: normalizedCode,
                        name: name,
                        category: category,
                        description: descCtrl.text.trim(),
                      );
                      final savedConflict = await ref
                          .read(schoolEcsProvider.notifier)
                          .upsertLearningResource(item);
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
                              'Saved learning resource "${item.code}: ${item.name}".',
                        );
                      }
                    },
              child: Text(
                isSubmitting
                    ? 'Saving...'
                    : (existing == null ? 'Register Resource' : 'Save Changes'),
              ),
            ),
          ],
        );
      },
    ),
  );
}

/// Dialog for creating or updating a reusable Assessment Method catalog record.
Future<String?> showAssessmentMethodFormDialog(
  BuildContext context,
  WidgetRef ref, {
  AssessmentMethodEntity? existing,
}) async {
  final codeCtrl = TextEditingController(text: existing?.code ?? '');
  final nameCtrl = TextEditingController(text: existing?.name ?? '');
  final descCtrl = TextEditingController(text: existing?.description ?? '');
  String? error;
  UniqueConflict? serverConflict;
  var isSubmitting = false;

  return showDialog<String>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final p = ctx.schola;
        final normalizedPreview = normalizeCatalogCode(codeCtrl.text);
        final liveConflict = UniquenessRegistry.checkAssessmentMethod(
          ref.read(schoolEcsProvider),
          normalizedPreview,
          ignoreId: existing?.id,
        );
        final activeConflict = serverConflict ?? liveConflict;
        return AlertDialog(
          title: Text(
            existing == null
                ? 'Register Reusable Assessment Method'
                : 'Edit Assessment Method (${existing.code})',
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
                    onChanged: (_) => setModalState(() {
                      serverConflict = null;
                      error = null;
                    }),
                    decoration: const InputDecoration(
                      labelText: 'Short Code * (e.g. DEB, QUIZ, JRN)',
                      helperText:
                          'Uppercase code accepted in comma-separated spreadsheets.',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Method Name * (e.g. Structured Debate)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: descCtrl,
                    maxLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Evidence Description (optional)',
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
                      final normalizedCode = normalizeCatalogCode(codeCtrl.text);
                      final name = nameCtrl.text.trim();
                      if (normalizedCode.isEmpty || name.isEmpty) {
                        setModalState(() {
                          error = 'Enter both a short code and method name.';
                        });
                        return;
                      }
                      final conflictNow =
                          UniquenessRegistry.checkAssessmentMethod(
                        ref.read(schoolEcsProvider),
                        normalizedCode,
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
                      final item = AssessmentMethodEntity(
                        id: existing?.id ??
                            'am_${slugifyFieldKey(normalizedCode)}_${DateTime.now().millisecondsSinceEpoch % 10000}',
                        code: normalizedCode,
                        name: name,
                        description: descCtrl.text.trim(),
                      );
                      final savedConflict = await ref
                          .read(schoolEcsProvider.notifier)
                          .upsertAssessmentMethod(item);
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
                              'Saved assessment method "${item.code}: ${item.name}".',
                        );
                      }
                    },
              child: Text(
                isSubmitting
                    ? 'Saving...'
                    : (existing == null ? 'Register Method' : 'Save Changes'),
              ),
            ),
          ],
        );
      },
    ),
  );
}

Future<List<String>?> showLearningResourceMultiSelectDialog(
  BuildContext context,
  WidgetRef ref, {
  required List<String> initialSelected,
  String title = 'Select Learning Resources',
}) {
  final catalog = ref.read(schoolEcsProvider).learningResources;
  final effective = catalog.isNotEmpty ? catalog : defaultLearningResources;
  return showCatalogMultiSelectDialog(
    context: context,
    title: title,
    initialSelected: initialSelected,
    registerLabel: 'New Resource',
    options: [
      for (final r in effective)
        CatalogPickerOption(
          code: r.code,
          name: r.name,
          subtitle: r.description.isNotEmpty
              ? '${r.category} · ${r.description}'
              : r.category,
        ),
    ],
    onQuickRegister: () => showLearningResourceFormDialog(context, ref),
  );
}

Future<List<String>?> showAssessmentMethodMultiSelectDialog(
  BuildContext context,
  WidgetRef ref, {
  required List<String> initialSelected,
  String title = 'Select Assessment Methods',
}) {
  final catalog = ref.read(schoolEcsProvider).assessmentMethods;
  final effective = catalog.isNotEmpty ? catalog : defaultAssessmentMethods;
  return showCatalogMultiSelectDialog(
    context: context,
    title: title,
    initialSelected: initialSelected,
    registerLabel: 'New Method',
    options: [
      for (final m in effective)
        CatalogPickerOption(
          code: m.code,
          name: m.name,
          subtitle: m.description,
        ),
    ],
    onQuickRegister: () => showAssessmentMethodFormDialog(context, ref),
  );
}

