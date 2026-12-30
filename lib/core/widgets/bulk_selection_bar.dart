import 'package:material_ui/material_ui.dart';
import '../../app/app_theme.dart';

/// Reusable selection bar for scoped multi-select and bulk actions across
/// tables, directories, and card grids.
///
/// Only targets explicitly visible/loaded records so users never accidentally
/// mutate off-screen cohorts.
class BulkSelectionBar extends StatelessWidget {
  const BulkSelectionBar({
    super.key,
    required this.visibleCount,
    required this.selectedCount,
    required this.itemLabelPlural,
    required this.onToggleSelectAllVisible,
    required this.onClearSelection,
    required this.actions,
    this.isBusy = false,
  });

  final int visibleCount;
  final int selectedCount;
  final String itemLabelPlural;
  final VoidCallback onToggleSelectAllVisible;
  final VoidCallback onClearSelection;
  final List<Widget> actions;
  final bool isBusy;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final hasSelection = selectedCount > 0;
    final allSelected = visibleCount > 0 && selectedCount >= visibleCount;
    final bool? checkboxValue = allSelected
        ? true
        : (hasSelection ? null : false);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: hasSelection ? p.primarySoftBg : p.surfaceSubtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: hasSelection ? p.primarySoftBorder : p.border,
        ),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: Checkbox(
                  tristate: true,
                  value: checkboxValue,
                  onChanged: (isBusy || visibleCount == 0)
                      ? null
                      : (_) => onToggleSelectAllVisible(),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: (isBusy || visibleCount == 0)
                    ? null
                    : onToggleSelectAllVisible,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 4,
                    vertical: 2,
                  ),
                  child: Text(
                    hasSelection
                        ? '$selectedCount of $visibleCount visible $itemLabelPlural selected'
                        : 'Select all $visibleCount visible $itemLabelPlural',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: hasSelection ? p.primary : p.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              if (hasSelection)
                TextButton(
                  onPressed: isBusy ? null : onClearSelection,
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                  ),
                  child: const Text('Clear'),
                ),
            ],
          ),
          if (hasSelection && actions.isNotEmpty)
            Wrap(
              spacing: 8,
              runSpacing: 6,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: actions,
            ),
        ],
      ),
    );
  }
}
