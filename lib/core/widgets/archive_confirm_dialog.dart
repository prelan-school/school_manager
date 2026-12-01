import 'package:material_ui/material_ui.dart';

const List<String> defaultArchiveReasons = [
  'Graduated / Completed Cohort',
  'Transferred / Left Institution',
  'Stream or Subject Consolidated',
  'Staff Contract Ended / Reassigned',
  'Entered in Error / Duplicate',
];

Future<String?> showProtectedArchiveDialog({
  required BuildContext context,
  required String entityLabel,
  required String recordName,
  required String confirmationToken,
  required String archiveCollection,
  required String impactSummary,
}) async {
  final reasonCtrl = TextEditingController();
  final confirmCtrl = TextEditingController();
  String? selectedQuickReason;
  String? error;

  final result = await showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final typedReason = reasonCtrl.text.trim();
        final typedConfirm = confirmCtrl.text.trim();
        final matchesToken =
            typedConfirm.toLowerCase() ==
            confirmationToken.trim().toLowerCase();
        final canArchive = typedReason.length >= 3 && matchesToken;

        return AlertDialog(
          title: Row(
            children: [
              const Icon(
                Icons.inventory_2_outlined,
                color: Color(0xFFB45309),
                size: 22,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Archive $entityLabel',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFFBEB),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFFDE68A)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Protected Institutional Record: $recordName',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF92400E),
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Sensitive records cannot be permanently deleted with one click (even by Admins). Archiving moves this record to "$archiveCollection" and preserves linked CBE assessments, diary logs, and audit history.',
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF78350F),
                            height: 1.35,
                          ),
                        ),
                        if (impactSummary.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            'Impact: $impactSummary',
                            style: const TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF92400E),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  const Text(
                    'Select or Enter Archive Reason *',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: defaultArchiveReasons.map((preset) {
                      final selected = selectedQuickReason == preset;
                      return ChoiceChip(
                        label: Text(
                          preset,
                          style: const TextStyle(fontSize: 11),
                        ),
                        selected: selected,
                        onSelected: (_) {
                          setModalState(() {
                            selectedQuickReason = preset;
                            reasonCtrl.text = preset;
                            error = null;
                          });
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: reasonCtrl,
                    onChanged: (_) => setModalState(() => error = null),
                    decoration: const InputDecoration(
                      labelText: 'Archive Reason (min 3 characters) *',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 12),
                  RichText(
                    text: TextSpan(
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF334155),
                      ),
                      children: [
                        const TextSpan(text: 'Type '),
                        TextSpan(
                          text: confirmationToken,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontFamily: 'monospace',
                            color: Color(0xFFB45309),
                          ),
                        ),
                        const TextSpan(text: ' to confirm archiving:'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 6),
                  TextField(
                    controller: confirmCtrl,
                    onChanged: (_) => setModalState(() => error = null),
                    decoration: InputDecoration(
                      hintText: confirmationToken,
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      error!,
                      style: const TextStyle(
                        color: Color(0xFFDC2626),
                        fontSize: 12,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFB45309),
              ),
              onPressed: canArchive
                  ? () => Navigator.of(dialogCtx).pop(reasonCtrl.text.trim())
                  : () {
                      setModalState(() {
                        if (typedReason.length < 3) {
                          error =
                              'Please enter an archive reason (at least 3 characters).';
                        } else if (!matchesToken) {
                          error =
                              'Type "$confirmationToken" exactly to confirm.';
                        }
                      });
                    },
              icon: const Icon(Icons.inventory_2_outlined, size: 16),
              label: const Text('Move to Archive'),
            ),
          ],
        );
      },
    ),
  );

  return result;
}
