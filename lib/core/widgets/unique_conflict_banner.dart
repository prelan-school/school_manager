import 'package:material_ui/material_ui.dart';
import '../../app/app_theme.dart';
import '../ecs/uniqueness_engine.dart';

/// Displays an inline data-uniqueness conflict or secondary warning banner
/// inside registration/edit dialogs, with an optional one-click restore button
/// when the identifier is reserved by an archived record.
class UniqueConflictBanner extends StatelessWidget {
  const UniqueConflictBanner({
    super.key,
    required this.conflict,
    this.onRestoreArchived,
    this.restoreLabel = 'Restore Existing Record',
    this.busy = false,
  });

  final UniqueConflict conflict;
  final VoidCallback? onRestoreArchived;
  final String restoreLabel;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final useWarningPalette = conflict.isSecondaryWarning || conflict.isArchived;
    final fg = useWarningPalette ? p.warning : p.danger;
    final bg = useWarningPalette ? p.warningSoftBg : p.dangerSoftBg;
    final border = useWarningPalette ? p.warningBorder : p.dangerBorder;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(
                  useWarningPalette
                      ? Icons.warning_amber_outlined
                      : Icons.error_outline,
                  size: 16,
                  color: fg,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  conflict.message,
                  style: TextStyle(
                    color: fg,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    height: 1.35,
                  ),
                ),
              ),
            ],
          ),
          if (conflict.isArchived && onRestoreArchived != null) ...[
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: OutlinedButton.icon(
                onPressed: busy ? null : onRestoreArchived,
                icon: const Icon(Icons.unarchive_outlined, size: 15),
                label: Text(restoreLabel),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
