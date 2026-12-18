import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../app/app_theme.dart';
import '../ecs/ecs_providers.dart';
import '../ecs/school_entity.dart';
import '../ecs/uniqueness_engine.dart';
import 'action_feedback.dart';
import 'unique_conflict_banner.dart';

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

/// Opens a full registration & management modal for reusable Learning Resources,
/// Assessment Methods, Core Competencies, Core Values, PCIs, and Rubric
/// Descriptors (accessible from Schemes, Lesson Plans, and Setup).
Future<void> showCatalogRegistryDialog(
  BuildContext context,
  WidgetRef ref, {
  int initialTab = 0,
  bool allowDelete = false,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogCtx) => AlertDialog(
      title: const Text('Reusable School Content Codes'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820, maxHeight: 590),
        child: SingleChildScrollView(
          child: ReusableCatalogRegistryView(
            initialTab: initialTab,
            allowDelete: allowDelete,
            compact: true,
          ),
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.of(dialogCtx).pop(),
          child: const Text('Done'),
        ),
      ],
    ),
  );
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

/// Embeddable six-tab registration widget used inside School Setup and modals.
class ReusableCatalogRegistryView extends ConsumerStatefulWidget {
  const ReusableCatalogRegistryView({
    super.key,
    this.initialTab = 0,
    this.allowDelete = false,
    this.compact = false,
  });

  final int initialTab;
  final bool allowDelete;
  final bool compact;

  @override
  ConsumerState<ReusableCatalogRegistryView> createState() =>
      _ReusableCatalogRegistryViewState();
}

class _ReusableCatalogRegistryViewState
    extends ConsumerState<ReusableCatalogRegistryView> {
  late int _tab = widget.initialTab;
  RubricLevel? _rubricLevelFilter;
  String _search = '';
  final _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  int _countResourceUsage(
    LearningResourceEntity item,
    List<dynamic> substrands,
    List<dynamic> lessonPlans,
  ) {
    final codeLower = item.code.toLowerCase();
    final nameLower = item.name.toLowerCase();
    var count = 0;
    for (final s in substrands) {
      final list = s.learningResources as List<String>;
      if (list.any(
        (t) => t.toLowerCase() == codeLower || t.toLowerCase() == nameLower,
      )) {
        count++;
      }
    }
    for (final lp in lessonPlans) {
      final list = lp.learningResources as List<String>;
      if (list.any(
        (t) => t.toLowerCase() == codeLower || t.toLowerCase() == nameLower,
      )) {
        count++;
      }
    }
    return count;
  }

  int _countMethodUsage(
    AssessmentMethodEntity item,
    List<dynamic> substrands,
    List<dynamic> lessonPlans,
  ) {
    final codeLower = item.code.toLowerCase();
    final nameLower = item.name.toLowerCase();
    var count = 0;
    for (final s in substrands) {
      final list = s.assessmentMethods as List<String>;
      if (list.any(
        (t) => t.toLowerCase() == codeLower || t.toLowerCase() == nameLower,
      )) {
        count++;
      }
    }
    for (final lp in lessonPlans) {
      final list = lp.assessmentMethods as List<String>;
      if (list.any(
        (t) => t.toLowerCase() == codeLower || t.toLowerCase() == nameLower,
      )) {
        count++;
      }
    }
    return count;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final ecs = ref.watch(schoolEcsProvider);
    final resources = ecs.learningResources.isNotEmpty
        ? ecs.learningResources
        : defaultLearningResources;
    final methods = ecs.assessmentMethods.isNotEmpty
        ? ecs.assessmentMethods
        : defaultAssessmentMethods;
    final q = _search.trim().toLowerCase();

    final filteredResources = resources.where((r) {
      if (q.isEmpty) return true;
      return r.code.toLowerCase().contains(q) ||
          r.name.toLowerCase().contains(q) ||
          r.category.toLowerCase().contains(q);
    }).toList();

    final filteredMethods = methods.where((m) {
      if (q.isEmpty) return true;
      return m.code.toLowerCase().contains(q) ||
          m.name.toLowerCase().contains(q) ||
          m.description.toLowerCase().contains(q);
    }).toList();

    final tagKind =
        _tab >= 2 && _tab <= 4 ? CurriculumTagKind.values[_tab - 2] : null;
    final tags = tagKind == null
        ? const <CurriculumTagEntity>[]
        : effectiveCurriculumTags(ecs.curriculumTags, tagKind);
    final filteredTags = tags.where((t) {
      if (q.isEmpty) return true;
      return t.code.toLowerCase().contains(q) ||
          t.name.toLowerCase().contains(q) ||
          t.description.toLowerCase().contains(q);
    }).toList();

    final rubrics = ecs.rubricDescriptors.isNotEmpty
        ? ecs.rubricDescriptors
        : defaultRubricDescriptors;
    final filteredRubrics = rubrics.where((r) {
      if (_rubricLevelFilter != null && r.level != _rubricLevelFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return r.code.toLowerCase().contains(q) ||
          r.level.shortCode.toLowerCase().contains(q) ||
          r.title.toLowerCase().contains(q) ||
          r.description.toLowerCase().contains(q);
    }).toList();

    final codeSummary = _tab == 0
        ? resources.map((r) => r.code).join(', ')
        : _tab == 1
            ? methods.map((m) => m.code).join(', ')
            : _tab == 5
                ? filteredRubrics.map((r) => r.code).join(', ')
                : tags.map((t) => t.code).join('; ');

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 10,
          children: [
            ScholaSegmentedSwitch<int>(
              compact: widget.compact,
              selected: _tab,
              onChanged: (v) => setState(() => _tab = v),
              options: [
                ScholaSegmentOption(
                  value: 0,
                  label: 'Learning Resources (${resources.length})',
                  icon: Icons.inventory_outlined,
                ),
                ScholaSegmentOption(
                  value: 1,
                  label: 'Assessment Methods (${methods.length})',
                  icon: Icons.fact_check_outlined,
                ),
                ScholaSegmentOption(
                  value: 2,
                  label:
                      'Competencies (${curriculumTagsOfKind(ecs.curriculumTags, CurriculumTagKind.competency).length})',
                  icon: Icons.psychology_outlined,
                ),
                ScholaSegmentOption(
                  value: 3,
                  label:
                      'Core Values (${curriculumTagsOfKind(ecs.curriculumTags, CurriculumTagKind.coreValue).length})',
                  icon: Icons.favorite_border,
                ),
                ScholaSegmentOption(
                  value: 4,
                  label:
                      'PCIs (${curriculumTagsOfKind(ecs.curriculumTags, CurriculumTagKind.pci).length})',
                  icon: Icons.public,
                ),
                ScholaSegmentOption(
                  value: 5,
                  label: 'Rubrics (${rubrics.length})',
                  icon: Icons.rule_folder_outlined,
                ),
              ],
            ),
            FilledButton.icon(
              onPressed: () {
                if (_tab == 0) {
                  showLearningResourceFormDialog(context, ref);
                } else if (_tab == 1) {
                  showAssessmentMethodFormDialog(context, ref);
                } else if (_tab == 5) {
                  showRubricDescriptorFormDialog(
                    context,
                    ref,
                    _rubricLevelFilter ?? RubricLevel.ee,
                  );
                } else if (tagKind != null) {
                  showCurriculumTagFormDialog(context, ref, tagKind);
                }
              },
              icon: const Icon(Icons.add, size: 16),
              label: Text(
                _tab == 0
                    ? 'Register Resource'
                    : _tab == 1
                        ? 'Register Method'
                        : _tab == 5
                            ? 'Register Rubric'
                            : 'Register ${tagKind?.label ?? 'Tag'}',
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: p.primarySoftBg,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: p.primarySoftBorder),
          ),
          child: Text(
            _tab == 5
                ? 'Spreadsheet rubric codes (rubric_ee..rubric_be): $codeSummary'
                : _tab < 2
                    ? 'Spreadsheet comma-separated codes: $codeSummary'
                    : 'Spreadsheet codes (separate several with ";"): $codeSummary',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: p.primary,
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _searchCtrl,
          onChanged: (v) => setState(() => _search = v),
          decoration: InputDecoration(
            labelText: _tab == 0
                ? 'Search learning resources by code, name, or category'
                : _tab == 1
                    ? 'Search assessment methods by code or name'
                    : _tab == 5
                        ? 'Search rubric descriptors by code, level (EE/ME/AE/BE), title, or wording'
                        : 'Search ${tagKind?.pluralLabel.toLowerCase() ?? 'tags'} by code or name',
            prefixIcon: const Icon(Icons.search, size: 18),
            suffixIcon: _search.isNotEmpty
                ? IconButton(
                    onPressed: () {
                      _searchCtrl.clear();
                      setState(() => _search = '');
                    },
                    icon: const Icon(Icons.close, size: 16),
                  )
                : null,
          ),
        ),
        if (_tab == 5) ...[
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              ChoiceChip(
                label: Text('All Levels (${rubrics.length})'),
                selected: _rubricLevelFilter == null,
                onSelected: (_) => setState(() => _rubricLevelFilter = null),
              ),
              for (final lvl in RubricLevel.values)
                ChoiceChip(
                  label: Text(
                    '${lvl.shortCode} (${rubricDescriptorsForLevel(rubrics, lvl).length})',
                  ),
                  selected: _rubricLevelFilter == lvl,
                  onSelected: (_) => setState(() => _rubricLevelFilter = lvl),
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        if (_tab == 0)
          ...filteredResources.map((r) {
            final usage = _countResourceUsage(
              r,
              ecs.substrands,
              ecs.lessonPlans,
            );
            return ScholaCard(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              color: p.surfaceSubtle,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ScholaBadge(
                              label: r.code,
                              foreground: p.primary,
                              background: p.primarySoftBg,
                              borderColor: p.primarySoftBorder,
                            ),
                            Text(
                              r.name,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            ScholaBadge(
                              label: r.category,
                              foreground: p.textSecondary,
                              background: p.surfaceMuted,
                              borderColor: p.border,
                            ),
                            if (usage > 0)
                              ScholaBadge(
                                label: '$usage linked',
                                foreground: p.success,
                                background: p.successSoftBg,
                                borderColor: p.successBorder,
                              ),
                          ],
                        ),
                        if (r.description.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            r.description,
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Edit Resource',
                    onPressed: () => showLearningResourceFormDialog(
                      context,
                      ref,
                      existing: r,
                    ),
                    icon: Icon(
                      Icons.edit_outlined,
                      size: 17,
                      color: p.textSecondary,
                    ),
                  ),
                  if (widget.allowDelete)
                    IconButton(
                      tooltip: 'Delete Resource',
                      onPressed: () async {
                        await ref
                            .read(schoolEcsProvider.notifier)
                            .deleteLearningResource(r.id);
                        if (context.mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.info,
                            message: 'Removed resource "${r.code}".',
                          );
                        }
                      },
                      icon: Icon(
                        Icons.delete_outline,
                        size: 17,
                        color: p.danger,
                      ),
                    ),
                ],
              ),
            );
          })
        else if (_tab == 1)
          ...filteredMethods.map((m) {
            final usage = _countMethodUsage(
              m,
              ecs.substrands,
              ecs.lessonPlans,
            );
            return ScholaCard(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              color: p.surfaceSubtle,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ScholaBadge(
                              label: m.code,
                              foreground: p.indigo,
                              background: p.indigoSoftBg,
                              borderColor: p.indigoSoftBorder,
                            ),
                            Text(
                              m.name,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            if (usage > 0)
                              ScholaBadge(
                                label: '$usage linked',
                                foreground: p.success,
                                background: p.successSoftBg,
                                borderColor: p.successBorder,
                              ),
                          ],
                        ),
                        if (m.description.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            m.description,
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Edit Method',
                    onPressed: () => showAssessmentMethodFormDialog(
                      context,
                      ref,
                      existing: m,
                    ),
                    icon: Icon(
                      Icons.edit_outlined,
                      size: 17,
                      color: p.textSecondary,
                    ),
                  ),
                  if (widget.allowDelete)
                    IconButton(
                      tooltip: 'Delete Method',
                      onPressed: () async {
                        await ref
                            .read(schoolEcsProvider.notifier)
                            .deleteAssessmentMethod(m.id);
                        if (context.mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.info,
                            message: 'Removed assessment method "${m.code}".',
                          );
                        }
                      },
                      icon: Icon(
                        Icons.delete_outline,
                        size: 17,
                        color: p.danger,
                      ),
                    ),
                ],
              ),
            );
          })
        else if (_tab == 5)
          ...filteredRubrics.map((r) {
            final usage = ecs.rubricDescriptorUsageCount(r);
            final builtIn = isBuiltInRubricDescriptorId(r.id);
            final (lvlFg, lvlBg, lvlBorder) = switch (r.level) {
              RubricLevel.ee => (p.success, p.successSoftBg, p.successBorder),
              RubricLevel.me => (p.primary, p.primarySoftBg, p.primarySoftBorder),
              RubricLevel.ae => (p.warning, p.warningSoftBg, p.warningBorder),
              RubricLevel.be => (p.danger, p.dangerSoftBg, p.dangerBorder),
            };
            return ScholaCard(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              color: p.surfaceSubtle,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ScholaBadge(
                              label: r.level.shortCode,
                              foreground: lvlFg,
                              background: lvlBg,
                              borderColor: lvlBorder,
                            ),
                            ScholaBadge(
                              label: r.code,
                              foreground: p.indigo,
                              background: p.indigoSoftBg,
                              borderColor: p.indigoSoftBorder,
                            ),
                            if (r.title.trim().isNotEmpty)
                              Text(
                                r.title,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                            if (builtIn)
                              ScholaBadge(
                                label: 'KICD built-in',
                                foreground: p.textSecondary,
                                background: p.surfaceMuted,
                                borderColor: p.border,
                              ),
                            if (usage > 0)
                              ScholaBadge(
                                label: '$usage linked',
                                foreground: p.success,
                                background: p.successSoftBg,
                                borderColor: p.successBorder,
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          r.description,
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Edit Rubric Descriptor',
                    onPressed: () => showRubricDescriptorFormDialog(
                      context,
                      ref,
                      r.level,
                      existing: r,
                    ),
                    icon: Icon(
                      Icons.edit_outlined,
                      size: 17,
                      color: p.textSecondary,
                    ),
                  ),
                  if (widget.allowDelete && !builtIn)
                    IconButton(
                      tooltip: 'Delete Rubric Descriptor',
                      onPressed: () async {
                        final refusal = await ref
                            .read(schoolEcsProvider.notifier)
                            .deleteRubricDescriptor(r.id);
                        if (context.mounted) {
                          showActionSnackBar(
                            context,
                            kind: refusal == null
                                ? ActionFeedbackKind.info
                                : ActionFeedbackKind.warning,
                            message:
                                refusal ?? 'Removed rubric descriptor "${r.code}".',
                          );
                        }
                      },
                      icon: Icon(
                        Icons.delete_outline,
                        size: 17,
                        color: p.danger,
                      ),
                    ),
                ],
              ),
            );
          })
        else
          ...filteredTags.map((t) {
            final usage = ecs.curriculumTagUsageCount(t);
            final builtIn = isBuiltInCurriculumTagId(t.id);
            return ScholaCard(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              color: p.surfaceSubtle,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            ScholaBadge(
                              label: t.code,
                              foreground: p.indigo,
                              background: p.indigoSoftBg,
                              borderColor: p.indigoSoftBorder,
                            ),
                            Text(
                              t.name,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            if (builtIn)
                              ScholaBadge(
                                label: 'KICD built-in',
                                foreground: p.textSecondary,
                                background: p.surfaceMuted,
                                borderColor: p.border,
                              ),
                            if (usage > 0)
                              ScholaBadge(
                                label: '$usage linked',
                                foreground: p.success,
                                background: p.successSoftBg,
                                borderColor: p.successBorder,
                              ),
                          ],
                        ),
                        if (t.description.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            t.description,
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textMuted,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Edit ${t.kind.label}',
                    onPressed: () => showCurriculumTagFormDialog(
                      context,
                      ref,
                      t.kind,
                      existing: t,
                    ),
                    icon: Icon(
                      Icons.edit_outlined,
                      size: 17,
                      color: p.textSecondary,
                    ),
                  ),
                  if (widget.allowDelete && !builtIn)
                    IconButton(
                      tooltip: 'Delete ${t.kind.label}',
                      onPressed: () async {
                        final refusal = await ref
                            .read(schoolEcsProvider.notifier)
                            .deleteCurriculumTag(t.id);
                        if (context.mounted) {
                          showActionSnackBar(
                            context,
                            kind: refusal == null
                                ? ActionFeedbackKind.info
                                : ActionFeedbackKind.warning,
                            message:
                                refusal ?? 'Removed ${t.kind.label.toLowerCase()} "${t.code}".',
                          );
                        }
                      },
                      icon: Icon(
                        Icons.delete_outline,
                        size: 17,
                        color: p.danger,
                      ),
                    ),
                ],
              ),
            );
          }),
      ],
    );

    if (widget.compact) return body;
    return ScholaCard(child: body);
  }
}
