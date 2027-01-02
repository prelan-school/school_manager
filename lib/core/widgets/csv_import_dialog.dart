import 'package:material_ui/material_ui.dart';
import '../../app/app_theme.dart';
import '../ecs/csv_imports.dart';
import '../ecs/ecs_seed_data.dart';
import '../ecs/upload_reference_guide.dart';
import '../platform/web_io.dart';
import '../utils/csv_parse.dart';
import 'action_feedback.dart';

class CsvImportOutcome {
  const CsvImportOutcome(this.imported, this.errors, {this.summaryMessage});
  final int imported;
  final List<String> errors;
  final String? summaryMessage;
}

class SpreadsheetMetric {
  const SpreadsheetMetric({
    required this.label,
    required this.value,
    this.tone = SpreadsheetMetricTone.neutral,
  });

  final String label;
  final String value;
  final SpreadsheetMetricTone tone;
}

enum SpreadsheetMetricTone { neutral, primary, success, warning, danger }

class SpreadsheetPreviewSummary {
  const SpreadsheetPreviewSummary({
    required this.validCount,
    required this.errors,
    this.warnings = const [],
    this.conflicts = const [],
    this.metrics = const [],
    this.sampleLines = const [],
  });

  final int validCount;
  final List<String> errors;
  final List<String> warnings;
  final List<ImportConflictItem> conflicts;
  final List<SpreadsheetMetric> metrics;
  final List<String> sampleLines;
}

String withUtf8Bom(String text) =>
    text.startsWith('\uFEFF') ? text : '\uFEFF$text';

/// Paste-or-upload CSV import dialog with template download and row-level
/// error reporting. [onImport] performs the actual import.
Future<void> showCsvImportDialog({
  required BuildContext context,
  required String title,
  required String subtitle,
  required String noun,
  required String templateCsv,
  required String templateFileName,
  String? prefilledTemplateCsv,
  String? prefilledTemplateFileName,
  SchoolEcsState? referenceState,
  String? referenceFocusTemplateId,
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
                                if (!dialogCtx.mounted) return;
                                if (text != null) {
                                  setModalState(() => controller.text = text);
                                }
                              },
                        icon: const Icon(Icons.upload_file_outlined, size: 16),
                        label: const Text('Upload .csv / .tsv File'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          downloadTextFile(
                            templateFileName,
                            withUtf8Bom(templateCsv),
                          );
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.info,
                            message: 'Downloaded $templateFileName.',
                          );
                        },
                        icon: const Icon(Icons.download_outlined, size: 16),
                        label: const Text('Download Template'),
                      ),
                      if (prefilledTemplateCsv != null &&
                          prefilledTemplateFileName != null)
                        OutlinedButton.icon(
                          onPressed: () {
                            downloadTextFile(
                              prefilledTemplateFileName,
                              withUtf8Bom(prefilledTemplateCsv),
                            );
                            showActionSnackBar(
                              context,
                              kind: ActionFeedbackKind.info,
                              message:
                                  'Downloaded $prefilledTemplateFileName.',
                            );
                          },
                          icon: const Icon(Icons.table_view_outlined, size: 16),
                          label: const Text('Pre-filled for Class'),
                        ),
                      if (referenceState != null) ...[
                        OutlinedButton.icon(
                          onPressed: busy
                              ? null
                              : () {
                                  final file =
                                      'school-upload-guide-${referenceState.activeAcademicYear}.html';
                                  downloadTextFile(
                                    file,
                                    buildUploadSupportGuideHtml(
                                      referenceState,
                                      focusTemplateId:
                                          referenceFocusTemplateId,
                                    ),
                                    mime: 'text/html;charset=utf-8',
                                  );
                                  showActionSnackBar(
                                    context,
                                    kind: ActionFeedbackKind.info,
                                    message: 'Downloaded $file.',
                                  );
                                },
                          icon: const Icon(Icons.menu_book_outlined, size: 16),
                          label: const Text('Upload Guide (.html)'),
                        ),
                        OutlinedButton.icon(
                          onPressed: busy
                              ? null
                              : () {
                                  final file =
                                      'school-reference-codes-${referenceState.activeAcademicYear}.csv';
                                  downloadTextFile(
                                    file,
                                    withUtf8Bom(
                                      buildUploadReferenceCodesCsv(
                                        referenceState,
                                        focusTemplateId:
                                            referenceFocusTemplateId,
                                      ),
                                    ),
                                  );
                                  showActionSnackBar(
                                    context,
                                    kind: ActionFeedbackKind.info,
                                    message: 'Downloaded $file.',
                                  );
                                },
                          icon: const Icon(Icons.table_chart_outlined, size: 16),
                          label: const Text('School Codes (.csv)'),
                        ),
                      ],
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
                          '- $err',
                          style: TextStyle(color: p.danger, fontSize: 12),
                        ),
                      ),
                    if (outcome!.errors.length > 8)
                      Text(
                        '...and ${outcome!.errors.length - 8} more.',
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

/// Teacher-friendly spreadsheet upload and paste dialog supporting Excel CSV,
/// semicolon CSV, and direct Excel / Google Sheets tab-separated paste,
/// complete with dry-run diff preview and row-level validation.
Future<void> showSpreadsheetImportDialog({
  required BuildContext context,
  required String title,
  required String subtitle,
  required List<String> requiredColumns,
  required List<String> optionalColumns,
  required String noun,
  required String templateCsv,
  required String templateFileName,
  String? prefilledTemplateCsv,
  String? prefilledTemplateFileName,
  String? normalizationNote,
  SchoolEcsState? referenceState,
  String? referenceFocusTemplateId,
  bool supportsConflictResolution = false,
  String? conflictSkipHint,
  String? conflictUpdateHint,
  SpreadsheetPreviewSummary Function(String rawText)? onPreview,
  Future<CsvImportOutcome> Function(String rawText)? onImport,
  SpreadsheetPreviewSummary Function(
    String rawText,
    ImportConflictMode conflictMode,
  )? onPreviewWithMode,
  Future<CsvImportOutcome> Function(
    String rawText,
    ImportConflictMode conflictMode,
  )? onImportWithMode,
}) {
  assert(
    onPreview != null || onPreviewWithMode != null,
    'Provide either onPreview or onPreviewWithMode',
  );
  assert(
    onImport != null || onImportWithMode != null,
    'Provide either onImport or onImportWithMode',
  );
  final controller = TextEditingController();
  CsvImportOutcome? outcome;
  var busy = false;
  var showColumns = false;
  var conflictMode = ImportConflictMode.skip;

  return showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final p = ctx.schola;
        final rawText = controller.text;
        final hasInput = rawText.trim().isNotEmpty;
        final delimiter = hasInput ? detectSpreadsheetDelimiter(rawText) : ',';
        final formatLabel = switch (delimiter) {
          '\t' => 'Tab-separated (Excel / Sheets Paste)',
          ';' => 'Semicolon-separated (CSV)',
          _ => 'Comma-separated (CSV)',
        };
        final preview = hasInput
            ? (onPreviewWithMode != null
                ? onPreviewWithMode(rawText, conflictMode)
                : onPreview!(rawText))
            : null;

        (Color, Color, Color) metricColors(SpreadsheetMetricTone tone) {
          switch (tone) {
            case SpreadsheetMetricTone.primary:
              return (p.primary, p.primarySoftBg, p.primarySoftBorder);
            case SpreadsheetMetricTone.success:
              return (p.success, p.successSoftBg, p.successBorder);
            case SpreadsheetMetricTone.warning:
              return (p.warning, p.warningSoftBg, p.warningBorder);
            case SpreadsheetMetricTone.danger:
              return (p.danger, p.dangerSoftBg, p.dangerBorder);
            case SpreadsheetMetricTone.neutral:
              return (p.textSecondary, p.surfaceMuted, p.border);
          }
        }

        final maxDialogHeight = MediaQuery.sizeOf(ctx).height * 0.9;
        return Dialog(
          backgroundColor: p.surface,
          insetPadding: const EdgeInsets.symmetric(
            horizontal: 20,
            vertical: 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 720,
              maxHeight: maxDialogHeight,
            ),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    title,
                    style: Theme.of(ctx).textTheme.titleLarge?.copyWith(
                          color: p.textPrimary,
                          fontWeight: FontWeight.w700,
                        ),
                  ),
                  const SizedBox(height: 12),
                  Flexible(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: busy
                            ? null
                            : () async {
                                final text = await pickTextFile();
                                if (!dialogCtx.mounted) return;
                                if (text != null) {
                                  setModalState(() {
                                    controller.text = text;
                                    outcome = null;
                                  });
                                }
                              },
                        icon: const Icon(Icons.upload_file_outlined, size: 16),
                        label: const Text('Upload .csv / .tsv File'),
                      ),
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () {
                                downloadTextFile(
                                  templateFileName,
                                  withUtf8Bom(templateCsv),
                                );
                                showActionSnackBar(
                                  context,
                                  kind: ActionFeedbackKind.info,
                                  message: 'Downloaded $templateFileName.',
                                );
                              },
                        icon: const Icon(Icons.download_outlined, size: 16),
                        label: const Text('Blank Template (.csv)'),
                      ),
                      if (prefilledTemplateCsv != null &&
                          prefilledTemplateFileName != null)
                        OutlinedButton.icon(
                          onPressed: busy
                              ? null
                              : () {
                                  downloadTextFile(
                                    prefilledTemplateFileName,
                                    withUtf8Bom(prefilledTemplateCsv),
                                  );
                                  showActionSnackBar(
                                    context,
                                    kind: ActionFeedbackKind.info,
                                    message:
                                        'Downloaded $prefilledTemplateFileName.',
                                  );
                                },
                          icon: const Icon(
                            Icons.table_view_outlined,
                            size: 16,
                          ),
                          label: const Text('Pre-filled Sheet (.csv)'),
                        ),
                      OutlinedButton.icon(
                        onPressed: busy
                            ? null
                            : () {
                                final baseName = templateFileName.endsWith('.csv')
                                    ? '${templateFileName.substring(0, templateFileName.length - 4)}.tsv'
                                    : '$templateFileName.tsv';
                                downloadTextFile(
                                  baseName,
                                  withUtf8Bom(
                                    convertCsvToTsv(
                                      prefilledTemplateCsv ?? templateCsv,
                                    ),
                                  ),
                                  mime:
                                      'text/tab-separated-values;charset=utf-8',
                                );
                                showActionSnackBar(
                                  context,
                                  kind: ActionFeedbackKind.info,
                                  message: 'Downloaded $baseName.',
                                );
                              },
                        icon: const Icon(Icons.grid_on_outlined, size: 16),
                        label: const Text('Excel TSV (.tsv)'),
                      ),
                      if (referenceState != null) ...[
                        OutlinedButton.icon(
                          onPressed: busy
                              ? null
                              : () {
                                  final file =
                                      'school-upload-guide-${referenceState.activeAcademicYear}.html';
                                  downloadTextFile(
                                    file,
                                    buildUploadSupportGuideHtml(
                                      referenceState,
                                      focusTemplateId:
                                          referenceFocusTemplateId,
                                    ),
                                    mime: 'text/html;charset=utf-8',
                                  );
                                  showActionSnackBar(
                                    context,
                                    kind: ActionFeedbackKind.info,
                                    message: 'Downloaded $file.',
                                  );
                                },
                          icon: const Icon(Icons.menu_book_outlined, size: 16),
                          label: const Text('Upload Guide (.html)'),
                        ),
                        OutlinedButton.icon(
                          onPressed: busy
                              ? null
                              : () {
                                  final file =
                                      'school-reference-codes-${referenceState.activeAcademicYear}.csv';
                                  downloadTextFile(
                                    file,
                                    withUtf8Bom(
                                      buildUploadReferenceCodesCsv(
                                        referenceState,
                                        focusTemplateId:
                                            referenceFocusTemplateId,
                                      ),
                                    ),
                                  );
                                  showActionSnackBar(
                                    context,
                                    kind: ActionFeedbackKind.info,
                                    message: 'Downloaded $file.',
                                  );
                                },
                          icon: const Icon(Icons.table_chart_outlined, size: 16),
                          label: const Text('School Codes (.csv)'),
                        ),
                      ],
                      TextButton.icon(
                        onPressed: () =>
                            setModalState(() => showColumns = !showColumns),
                        icon: Icon(
                          showColumns
                              ? Icons.keyboard_arrow_up
                              : Icons.table_chart_outlined,
                          size: 16,
                        ),
                        label: Text(
                          showColumns ? 'Hide Columns' : 'Column Reference',
                        ),
                      ),
                    ],
                  ),
                  if (showColumns) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: p.surfaceSubtle,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Required Spreadsheet Headers',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            children: requiredColumns
                                .map(
                                  (col) => ScholaBadge(
                                    label: col,
                                    foreground: p.primary,
                                    background: p.primarySoftBg,
                                    borderColor: p.primarySoftBorder,
                                  ),
                                )
                                .toList(),
                          ),
                          if (optionalColumns.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              'Optional / Inherited Headers',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: p.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: optionalColumns
                                  .map(
                                    (col) => ScholaBadge(
                                      label: col,
                                      foreground: p.textSecondary,
                                      background: p.surfaceMuted,
                                      borderColor: p.border,
                                    ),
                                  )
                                  .toList(),
                            ),
                          ],
                          if (normalizationNote != null &&
                              normalizationNote.trim().isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Text(
                              normalizationNote,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: p.textSecondary,
                                height: 1.35,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Spreadsheet Data (Paste directly from Excel / Google Sheets or upload file)',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: p.textSecondary,
                        ),
                      ),
                      if (hasInput)
                        ScholaBadge(
                          label: formatLabel,
                          foreground: p.primary,
                          background: p.primarySoftBg,
                          borderColor: p.primarySoftBorder,
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: controller,
                    enabled: !busy,
                    minLines: 6,
                    maxLines: 10,
                    onChanged: (_) => setModalState(() {
                      outcome = null;
                    }),
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12,
                    ),
                    decoration: const InputDecoration(
                      hintText:
                          'Paste cells copied from Microsoft Excel / Google Sheets (tab-separated or comma-separated)...',
                      alignLabelWithHint: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  if (preview != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: p.surfaceSubtle,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: preview.errors.isNotEmpty
                              ? p.dangerBorder
                              : (preview.validCount > 0
                                  ? p.successBorder
                                  : p.border),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                'Dry-Run Validation Preview',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                              ScholaBadge(
                                label: '${preview.validCount} ready',
                                foreground: preview.validCount > 0
                                    ? p.success
                                    : p.textMuted,
                                background: preview.validCount > 0
                                    ? p.successSoftBg
                                    : p.surfaceMuted,
                              ),
                            ],
                          ),
                          if (preview.metrics.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: preview.metrics.map((m) {
                                final cols = metricColors(m.tone);
                                return ScholaBadge(
                                  label: '${m.label}: ${m.value}',
                                  foreground: cols.$1,
                                  background: cols.$2,
                                  borderColor: cols.$3,
                                );
                              }).toList(),
                            ),
                          ],
                          if (supportsConflictResolution &&
                              preview.conflicts.any((c) => c.isOverwritable)) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: conflictMode == ImportConflictMode.update
                                    ? p.primarySoftBg
                                    : p.warningSoftBg,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: conflictMode == ImportConflictMode.update
                                      ? p.primarySoftBorder
                                      : p.warningBorder,
                                ),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 10,
                                    runSpacing: 8,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    alignment: WrapAlignment.spaceBetween,
                                    children: [
                                      Text(
                                        'Existing Record Handling',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w700,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      IgnorePointer(
                                        ignoring: busy,
                                        child: Opacity(
                                          opacity: busy ? 0.55 : 1,
                                          child: ScholaSegmentedSwitch<
                                              ImportConflictMode>(
                                            compact: true,
                                            selected: conflictMode,
                                            onChanged: (next) =>
                                                setModalState(() {
                                              conflictMode = next;
                                              outcome = null;
                                            }),
                                            options: const [
                                              ScholaSegmentOption(
                                                value: ImportConflictMode.skip,
                                                label: 'Skip Conflicts',
                                              ),
                                              ScholaSegmentOption(
                                                value:
                                                    ImportConflictMode.update,
                                                label: 'Update Existing',
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    conflictMode == ImportConflictMode.update
                                        ? (conflictUpdateHint ??
                                              'Matching existing records will be updated with the values provided in your spreadsheet.')
                                        : (conflictSkipHint ??
                                              'Matching existing records will stay unchanged. Switch to "Update Existing" above to replace their details.'),
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                          if (preview.conflicts.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Container(
                              padding: const EdgeInsets.all(10),
                              decoration: BoxDecoration(
                                color: p.surface,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(color: p.border),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Conflict & Duplicate Check (${preview.conflicts.length})',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  for (final c in preview.conflicts.take(5))
                                    Padding(
                                      padding: const EdgeInsets.only(bottom: 6),
                                      child: Container(
                                        padding: const EdgeInsets.only(left: 8),
                                        decoration: BoxDecoration(
                                          border: Border(
                                            left: BorderSide(
                                              width: 2.5,
                                              color: c.kind ==
                                                      ImportConflictKind
                                                          .existingActive
                                                  ? p.warning
                                                  : p.danger,
                                            ),
                                          ),
                                        ),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              'Row ${c.rowNumber} · ${c.identifier} · ${c.kind == ImportConflictKind.existingArchived ? 'Archived Record' : (c.kind == ImportConflictKind.duplicateInFile ? 'Duplicate in File' : (conflictMode == ImportConflictMode.update ? 'Will Update Existing' : 'Will Skip Conflict'))}',
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                                color: c.kind ==
                                                        ImportConflictKind
                                                            .existingActive
                                                    ? p.warning
                                                    : p.danger,
                                              ),
                                            ),
                                            Text(
                                              c.kind ==
                                                      ImportConflictKind
                                                          .existingActive
                                                  ? 'Incoming: ${c.incomingLabel}\nExisting: ${c.existingLabel}'
                                                  : 'Incoming: ${c.incomingLabel} | Existing: ${c.existingLabel}',
                                              maxLines: 3,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: p.textSecondary,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  if (preview.conflicts.length > 5)
                                    Text(
                                      '...and ${preview.conflicts.length - 5} more conflict(s).',
                                      style: TextStyle(
                                        fontSize: 11,
                                        color: p.textSecondary,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ],
                          if (preview.sampleLines.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              'Preview of Parsed Records',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: p.textSecondary,
                              ),
                            ),
                            const SizedBox(height: 4),
                            for (final line in preview.sampleLines.take(4))
                              Padding(
                                padding: const EdgeInsets.only(bottom: 2),
                                child: Text(
                                  line,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: p.textPrimary,
                                  ),
                                ),
                              ),
                          ],
                          if (preview.warnings.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            for (final warn in preview.warnings.take(6))
                              Padding(
                                padding: const EdgeInsets.only(bottom: 2),
                                child: Text(
                                  'Note: $warn',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: p.warning,
                                  ),
                                ),
                              ),
                            if (preview.warnings.length > 6)
                              Text(
                                '...and ${preview.warnings.length - 6} more notes.',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: p.warning,
                                ),
                              ),
                          ],
                          if (preview.errors.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            for (final err in preview.errors.take(6))
                              Padding(
                                padding: const EdgeInsets.only(bottom: 2),
                                child: Text(
                                  'Error: $err',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: p.danger,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            if (preview.errors.length > 6)
                              Text(
                                '...and ${preview.errors.length - 6} more errors.',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: p.danger,
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ],
                  if (outcome != null) ...[
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: outcome!.imported > 0
                            ? p.successSoftBg
                            : p.dangerSoftBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: outcome!.imported > 0
                              ? p.successBorder
                              : p.dangerBorder,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            outcome!.summaryMessage ??
                                'Saved ${outcome!.imported} $noun${outcome!.imported == 1 ? '' : 's'} cleanly.',
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 12.5,
                              color: outcome!.imported > 0
                                  ? p.success
                                  : p.danger,
                            ),
                          ),
                          if (outcome!.errors.isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(
                              '${outcome!.errors.length} row(s) skipped or blocked:',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: p.warning,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            for (final err in outcome!.errors.take(5))
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  '- $err',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ),
                            if (outcome!.errors.length > 5)
                              Padding(
                                padding: const EdgeInsets.only(top: 2),
                                child: Text(
                                  '...and ${outcome!.errors.length - 5} more.',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: p.textMuted,
                                  ),
                                ),
                              ),
                          ],
                        ],
                      ),
                    ),
                  ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.end,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton(
                        onPressed:
                            busy ? null : () => Navigator.of(dialogCtx).pop(),
                        child: const Text('Close'),
                      ),
                      FilledButton.icon(
                        onPressed:
                            busy || preview == null || preview.validCount == 0
                                ? null
                                : () async {
                                    setModalState(() => busy = true);
                                    CsvImportOutcome result;
                                    try {
                                      result = onImportWithMode != null
                                          ? await onImportWithMode(
                                              controller.text,
                                              conflictMode,
                                            )
                                          : await onImport!(controller.text);
                                    } catch (e) {
                                      result = CsvImportOutcome(
                                        0,
                                        ['Import failed: $e'],
                                      );
                                    }
                                    if (dialogCtx.mounted) {
                                      setModalState(() {
                                        busy = false;
                                        outcome = result;
                                      });
                                    }
                                  },
                        icon: const Icon(Icons.check_circle_outline, size: 16),
                        label: Text(
                          busy
                              ? 'Saving Batch...'
                              : (preview == null || preview.validCount == 0
                                  ? 'Import $noun'
                                  : 'Confirm Import (${preview.validCount})'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

