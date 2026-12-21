import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../app/app_theme.dart';
import '../ecs/ecs_providers.dart';
import '../ecs/school_entity.dart';
import 'action_feedback.dart';
import 'curriculum_tag_rubric_pickers.dart';
import 'reusable_catalog_pickers.dart';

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
