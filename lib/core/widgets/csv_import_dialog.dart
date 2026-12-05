import 'package:material_ui/material_ui.dart';
import '../../app/app_theme.dart';
import '../platform/web_io.dart';

class CsvImportOutcome {
  const CsvImportOutcome(this.imported, this.errors);
  final int imported;
  final List<String> errors;
}

/// Paste-or-upload CSV import dialog with template download and row-level
/// error reporting. [onImport] performs the actual import.
Future<void> showCsvImportDialog({
  required BuildContext context,
  required String title,
  required String subtitle,
  required String noun,
  required String templateCsv,
  required String templateFileName,
  required Future<CsvImportOutcome> Function(String csv) onImport,
}) {
  final controller = TextEditingController();
  CsvImportOutcome? outcome;
  var busy = false;

  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final p = ctx.schola;
        return AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: p.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () async {
                                final text = await pickTextFile();
                                if (text != null) {
                                  setModalState(() => controller.text = text);
                                }
                              },
                        icon: const Icon(Icons.upload_file_outlined, size: 16),
                        label: const Text('Upload .csv File'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () =>
                            downloadTextFile(templateFileName, templateCsv),
                        icon: const Icon(Icons.download_outlined, size: 16),
                        label: const Text('Download Template'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    enabled: !busy,
                    minLines: 6,
                    maxLines: 10,
                    onChanged: (_) => setModalState(() {}),
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'CSV Rows *',
                      alignLabelWithHint: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (outcome != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      'Imported ${outcome!.imported} $noun${outcome!.imported == 1 ? '' : 's'}.',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: outcome!.errors.isEmpty
                            ? p.success
                            : p.textPrimary,
                      ),
                    ),
                    for (final err in outcome!.errors.take(8))
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          '• $err',
                          style: TextStyle(color: p.danger, fontSize: 12),
                        ),
                      ),
                    if (outcome!.errors.length > 8)
                      Text(
                        '…and ${outcome!.errors.length - 8} more.',
                        style: TextStyle(fontSize: 12, color: p.textMuted),
                      ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: busy ? null : () => Navigator.of(dialogCtx).pop(),
              child: const Text('Close'),
            ),
            FilledButton(
              onPressed: busy || controller.text.trim().isEmpty
                  ? null
                  : () async {
                      setModalState(() => busy = true);
                      CsvImportOutcome result;
                      try {
                        result = await onImport(controller.text);
                      } catch (e) {
                        result = CsvImportOutcome(0, ['Import failed: $e']);
                      }
                      setModalState(() {
                        busy = false;
                        outcome = result;
                      });
                    },
              child: Text(busy ? 'Importing...' : 'Import'),
            ),
          ],
        );
      },
    ),
  );
}
