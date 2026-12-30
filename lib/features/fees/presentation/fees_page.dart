import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_theme.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/platform/web_io.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/bulk_selection_bar.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../data/fee_repository.dart';
import '../domain/fee_models.dart';
import '../domain/fee_print_formatter.dart';

class FeesPage extends ConsumerStatefulWidget {
  const FeesPage({super.key});

  @override
  ConsumerState<FeesPage> createState() => _FeesPageState();
}

class _FeesPageState extends ConsumerState<FeesPage> {
  String _selectedTerm = kFeeTerms.first;
  int _activeTab = 0; // 0: Invoices, 1: Structures, 2: Payments, 3: Reminders
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  String _statusFilter = 'all';
  final Set<String> _selectedInvoiceIds = {};
  bool _isWorking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadData();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadData({bool forceRefresh = false}) async {
    final user = ref.read(currentUserProvider).value;
    final ecs = ref.read(schoolEcsProvider);
    final repo = ref.read(feeProvider.notifier);
    if (user?.role == PortalRole.parent) {
      await repo.loadParentData(
        learnerIds: user?.linkedLearnerIds ?? const [],
        forceRefresh: forceRefresh,
      );
      return;
    }
    if (user?.role != PortalRole.admin) return;
    await Future.wait([
      ref.read(schoolEcsProvider.notifier).ensureCatalogLoaded(),
      ref.read(schoolEcsProvider.notifier).ensureLearnersLoaded(),
      repo.loadAdminData(
        academicYear: ecs.activeAcademicYear,
        term: _selectedTerm,
        forceRefresh: forceRefresh,
      ),
    ]);
  }

  Future<void> _openStructureDialog({FeeStructureEntity? existing}) async {
    final ecs = ref.read(schoolEcsProvider);
    final grades = ecs.classrooms
        .map((c) => normalizeGradeLevel(c.gradeLevel))
        .where((g) => g.isNotEmpty)
        .toSet()
        .toList()
      ..sort();
    if (existing != null && !grades.contains(existing.gradeLevel)) {
      grades.insert(0, existing.gradeLevel);
    }
    var selectedGrade = existing?.gradeLevel ?? grades.firstOrNull ?? 'Grade 1';
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    final lines = existing == null
        ? <({TextEditingController label, TextEditingController amount, String cat})>[
            (
              label: TextEditingController(text: 'Tuition'),
              amount: TextEditingController(text: ''),
              cat: 'tuition',
            ),
            (
              label: TextEditingController(text: 'Lunch Program'),
              amount: TextEditingController(text: ''),
              cat: 'lunch',
            ),
          ]
        : [
            for (final l in existing.lines)
              (
                label: TextEditingController(text: l.label),
                amount: TextEditingController(
                  text: l.amount.toStringAsFixed(0),
                ),
                cat: kFeeCategories.contains(l.category) ? l.category : 'other',
              ),
          ];
    var saving = false;
    String? errMsg;

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogCtx) => StatefulBuilder(
          builder: (ctx, setModalState) {
            final dp = ctx.schola;
            double runningTotal() {
              var sum = 0.0;
              for (final l in lines) {
                sum += double.tryParse(l.amount.text.trim()) ?? 0.0;
              }
              return sum;
            }

            return AlertDialog(
              title: Text(
                existing == null ? 'New Fee Structure' : 'Edit Fee Structure',
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (grades.isNotEmpty)
                        DropdownButtonFormField<String>(
                          key: ValueKey(('fs_grade', selectedGrade)),
                          initialValue: grades.contains(selectedGrade)
                              ? selectedGrade
                              : null,
                          decoration:
                              const InputDecoration(labelText: 'Grade Level'),
                          items: grades
                              .map(
                                (g) =>
                                    DropdownMenuItem(value: g, child: Text(g)),
                              )
                              .toList(),
                          onChanged: saving || existing != null
                              ? null
                              : (v) {
                                  if (v != null) {
                                    setModalState(() => selectedGrade = v);
                                  }
                                },
                        )
                      else
                        TextFormField(
                          initialValue: selectedGrade,
                          decoration: const InputDecoration(
                            labelText: 'Grade Level',
                          ),
                          onChanged: (v) => selectedGrade = v.trim(),
                        ),
                      const SizedBox(height: 12),
                      ...List.generate(lines.length, (idx) {
                        final row = lines[idx];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Row(
                            children: [
                              Expanded(
                                flex: 3,
                                child: TextField(
                                  controller: row.label,
                                  decoration: const InputDecoration(
                                    labelText: 'Item Label',
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                flex: 2,
                                child: TextField(
                                  controller: row.amount,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  onChanged: (_) => setModalState(() {}),
                                  decoration: const InputDecoration(
                                    labelText: 'KES',
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Remove line',
                                onPressed: lines.length <= 1
                                    ? null
                                    : () {
                                        setModalState(() {
                                          final removed = lines.removeAt(idx);
                                          removed.label.dispose();
                                          removed.amount.dispose();
                                        });
                                      },
                                icon: const Icon(Icons.close, size: 18),
                              ),
                            ],
                          ),
                        );
                      }),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: TextButton.icon(
                          onPressed: () {
                            setModalState(() {
                              lines.add((
                                label: TextEditingController(),
                                amount: TextEditingController(),
                                cat: 'other',
                              ));
                            });
                          },
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('Add Fee Line'),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Total: ${formatKes(runningTotal())}',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: dp.primary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: notesCtrl,
                        maxLines: 2,
                        maxLength: 500,
                        decoration: const InputDecoration(
                          labelText: 'Notes (Optional)',
                        ),
                      ),
                      if (errMsg != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          errMsg!,
                          style: TextStyle(
                            fontSize: 12,
                            color: dp.danger,
                            fontWeight: FontWeight.w600,
                          ),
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
                          final parsedLines = <FeeLineItem>[];
                          for (final row in lines) {
                            final lbl = row.label.text.trim();
                            final amt =
                                double.tryParse(row.amount.text.trim()) ?? -1;
                            if (lbl.isEmpty && amt <= 0) continue;
                            if (lbl.isEmpty || amt < 0) {
                              setModalState(() {
                                errMsg =
                                    'Enter a valid label and non-negative amount for every line.';
                              });
                              return;
                            }
                            parsedLines.add(
                              FeeLineItem(
                                label: lbl,
                                amount: amt,
                                category: row.cat,
                              ),
                            );
                          }
                          if (parsedLines.isEmpty) {
                            setModalState(() {
                              errMsg = 'Add at least one fee line item.';
                            });
                            return;
                          }
                          setModalState(() {
                            saving = true;
                            errMsg = null;
                          });
                          final total = parsedLines.fold<double>(
                            0,
                            (acc, l) => acc + l.amount,
                          );
                          final err =
                              await ref.read(feeProvider.notifier).saveStructure(
                                    FeeStructureEntity(
                                      id: existing?.id ?? '',
                                      academicYear: ecs.activeAcademicYear,
                                      term: _selectedTerm,
                                      gradeLevel: selectedGrade,
                                      lines: parsedLines,
                                      totalAmount: total,
                                      notes: notesCtrl.text.trim(),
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
                              message: 'Saved fee structure for $selectedGrade.',
                            );
                          }
                        },
                  child: Text(saving ? 'Saving...' : 'Save Structure'),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      notesCtrl.dispose();
      for (final row in lines) {
        row.label.dispose();
        row.amount.dispose();
      }
    }
  }

  Future<void> _openGenerateInvoicesDialog(FeeStructureEntity structure) async {
    final ecs = ref.read(schoolEcsProvider);
    final dueCtrl = TextEditingController();
    final normGrade = normalizeGradeLevel(structure.gradeLevel);
    final matchingClassIds = ecs.classrooms
        .where((c) => normalizeGradeLevel(c.gradeLevel) == normGrade)
        .map((c) => c.id)
        .toSet();
    final targets = ecs.activeLearners
        .where((l) => matchingClassIds.contains(l.classroomId))
        .toList();
    var running = false;

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogCtx) => StatefulBuilder(
          builder: (ctx, setModalState) => AlertDialog(
            title: Text('Generate Invoices · ${structure.gradeLevel}'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Creates ${_selectedTerm} ${ecs.activeAcademicYear} invoices of ${formatKes(structure.totalAmount)} for ${targets.length} active learner(s) in ${structure.gradeLevel}. Existing invoices are skipped automatically.',
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: dueCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Due Date (Optional)',
                      hintText: 'e.g. 2026-02-15',
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: running ? null : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: (running || targets.isEmpty)
                    ? null
                    : () async {
                        setModalState(() => running = true);
                        final map = {
                          for (final c in ecs.classrooms) c.id: c,
                        };
                        final res = await ref
                            .read(feeProvider.notifier)
                            .generateInvoices(
                              structure: structure,
                              targetLearners: targets,
                              classroomsById: map,
                              dueDate: dueCtrl.text.trim(),
                            );
                        if (!dialogCtx.mounted) return;
                        Navigator.of(dialogCtx).pop();
                        if (!mounted) return;
                        if (res.error != null) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.error,
                            message: res.error!,
                          );
                          return;
                        }
                        showActionSnackBar(
                          context,
                          kind: ActionFeedbackKind.success,
                          message:
                              'Generated ${res.created} invoice(s), skipped ${res.skipped} existing.',
                        );
                      },
                child: Text(running ? 'Generating...' : 'Generate Invoices'),
              ),
            ],
          ),
        ),
      );
    } finally {
      dueCtrl.dispose();
    }
  }

  Future<void> _openRecordPaymentDialog(FeeInvoiceEntity invoice) async {
    final amountCtrl = TextEditingController(
      text: invoice.balance > 0 ? invoice.balance.toStringAsFixed(0) : '',
    );
    final refCtrl = TextEditingController();
    final phoneCtrl = TextEditingController(text: invoice.guardianPhone);
    final payerCtrl = TextEditingController();
    final dateCtrl = TextEditingController(
      text: DateTime.now().toIso8601String().substring(0, 10),
    );
    final notesCtrl = TextEditingController();
    var method = FeePaymentMethod.mpesa;
    var saving = false;
    String? errMsg;

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogCtx) => StatefulBuilder(
          builder: (ctx, setModalState) {
            final dp = ctx.schola;
            return AlertDialog(
              title: Text('Record Payment · ${invoice.learnerName}'),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        '${invoice.term} ${invoice.academicYear} · Balance: ${formatKes(invoice.balance)}',
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: dp.primary,
                        ),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<FeePaymentMethod>(
                        key: ValueKey(('pm_m', method.key)),
                        initialValue: method,
                        decoration:
                            const InputDecoration(labelText: 'Payment Method'),
                        items: FeePaymentMethod.values
                            .map(
                              (m) => DropdownMenuItem(
                                value: m,
                                child: Text(m.label),
                              ),
                            )
                            .toList(),
                        onChanged: saving
                            ? null
                            : (v) {
                                if (v != null) {
                                  setModalState(() => method = v);
                                }
                              },
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: amountCtrl,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration:
                            const InputDecoration(labelText: 'Amount (KES)'),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: refCtrl,
                        textCapitalization: TextCapitalization.characters,
                        decoration: InputDecoration(
                          labelText: method == FeePaymentMethod.cash
                              ? 'Receipt / Ref (Optional)'
                              : 'Reference Code * (e.g. QBC7XY1234)',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: dateCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Payment Date (YYYY-MM-DD)',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: phoneCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Payer Phone (Optional)',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: payerCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Payer Name (Optional)',
                        ),
                      ),
                      const SizedBox(height: 10),
                      TextField(
                        controller: notesCtrl,
                        maxLength: 300,
                        decoration: const InputDecoration(
                          labelText: 'Notes (Optional)',
                        ),
                      ),
                      if (errMsg != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          errMsg!,
                          style: TextStyle(
                            fontSize: 12,
                            color: dp.danger,
                            fontWeight: FontWeight.w600,
                          ),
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
                          final amt =
                              double.tryParse(amountCtrl.text.trim()) ?? 0;
                          if (amt <= 0) {
                            setModalState(() {
                              errMsg = 'Enter a positive amount.';
                            });
                            return;
                          }
                          if (method != FeePaymentMethod.cash &&
                              refCtrl.text.trim().isEmpty) {
                            setModalState(() {
                              errMsg =
                                  'Enter the M-Pesa or bank reference code.';
                            });
                            return;
                          }
                          setModalState(() {
                            saving = true;
                            errMsg = null;
                          });
                          final res = await ref
                              .read(feeProvider.notifier)
                              .recordPayment(
                                invoice: invoice,
                                amount: amt,
                                method: method,
                                referenceCode: refCtrl.text.trim(),
                                paidDate: dateCtrl.text.trim(),
                                payerPhone: phoneCtrl.text.trim(),
                                payerName: payerCtrl.text.trim(),
                                notes: notesCtrl.text.trim(),
                              );
                          if (!dialogCtx.mounted) return;
                          if (res.error != null) {
                            setModalState(() {
                              saving = false;
                              errMsg = res.error;
                            });
                            return;
                          }
                          Navigator.of(dialogCtx).pop();
                          if (mounted && res.payment != null) {
                            showActionSnackBar(
                              context,
                              kind: ActionFeedbackKind.success,
                              message:
                                  'Recorded ${formatKes(amt)} (${res.payment!.receiptNo}).',
                            );
                          }
                        },
                  child: Text(saving ? 'Saving...' : 'Save Payment'),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      amountCtrl.dispose();
      refCtrl.dispose();
      phoneCtrl.dispose();
      payerCtrl.dispose();
      dateCtrl.dispose();
      notesCtrl.dispose();
    }
  }

  Future<void> _openMpesaCsvDialog() async {
    final csvCtrl = TextEditingController();
    List<MpesaCsvMatchRow> preview = const [];
    var importing = false;

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogCtx) => StatefulBuilder(
          builder: (ctx, setModalState) {
            final dp = ctx.schola;
            final feeState = ref.read(feeProvider);
            final validCount = preview.where((r) => r.isValid).length;
            return AlertDialog(
              title: const Text('Import M-Pesa Statement CSV'),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 620, maxHeight: 520),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Paste CSV/TSV rows with columns: reference, amount, date, admission_no, phone, payer_name.',
                        style: TextStyle(fontSize: 12, color: dp.textSecondary),
                      ),
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerLeft,
                        child: OutlinedButton.icon(
                          onPressed: importing
                              ? null
                              : () async {
                                  final picked = await pickTextFile();
                                  if (picked != null && picked.isNotEmpty) {
                                    csvCtrl.text = picked;
                                    final parsed = parseMpesaCsvRows(
                                      rawCsv: picked,
                                      invoices: feeState.invoices,
                                      existingReferenceCodes: feeState.payments
                                          .map((p) => p.referenceCode)
                                          .toSet(),
                                    );
                                    setModalState(() => preview = parsed);
                                  }
                                },
                          icon: const Icon(Icons.upload_file_outlined, size: 15),
                          label: const Text('Pick CSV File'),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextField(
                        controller: csvCtrl,
                        maxLines: 5,
                        decoration: const InputDecoration(
                          hintText:
                              'reference,amount,date,admission_no,phone,payer_name\nQBC7XY1234,12500,2026-02-01,ADM-001,0712345678,Parent Name',
                        ),
                      ),
                      const SizedBox(height: 8),
                      OutlinedButton(
                        onPressed: importing
                            ? null
                            : () {
                                final parsed = parseMpesaCsvRows(
                                  rawCsv: csvCtrl.text,
                                  invoices: feeState.invoices,
                                  existingReferenceCodes: feeState.payments
                                      .map((p) => p.referenceCode)
                                      .toSet(),
                                );
                                setModalState(() => preview = parsed);
                              },
                        child: const Text('Preview Matches'),
                      ),
                      if (preview.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          '$validCount matched · ${preview.length - validCount} skipped/errors',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: validCount > 0 ? dp.success : dp.danger,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ...preview.take(25).map(
                              (r) => Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Text(
                                  r.isValid
                                      ? 'Line ${r.lineNumber}: ${r.referenceCode} -> ${r.matchedInvoice!.learnerName} (${formatKes(r.amount)})'
                                      : 'Line ${r.lineNumber}: ${r.referenceCode.isEmpty ? "NO-REF" : r.referenceCode} - ${r.error}',
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: r.isValid ? dp.textPrimary : dp.danger,
                                  ),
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
                  onPressed: importing ? null : () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Close'),
                ),
                FilledButton(
                  onPressed: (importing || validCount == 0)
                      ? null
                      : () async {
                          setModalState(() => importing = true);
                          final validRows =
                              preview.where((r) => r.isValid).toList();
                          final res = await ref
                              .read(feeProvider.notifier)
                              .importMpesaRows(validRows);
                          if (!dialogCtx.mounted) return;
                          Navigator.of(dialogCtx).pop();
                          if (mounted) {
                            showActionSnackBar(
                              context,
                              kind: res.failed == 0
                                  ? ActionFeedbackKind.success
                                  : ActionFeedbackKind.warning,
                              message:
                                  'Imported ${res.imported} payment(s), ${res.failed} failed.',
                            );
                          }
                        },
                  child: Text(
                    importing ? 'Importing...' : 'Import $validCount Matched',
                  ),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      csvCtrl.dispose();
    }
  }

  Future<void> _copyReminders(List<FeeInvoiceEntity> list) async {
    if (list.isEmpty) return;
    final schoolName = ref.read(schoolEcsProvider).displaySchoolName;
    final text = list
        .map(
          (i) => buildFeeReminderWhatsAppText(
            schoolName: schoolName,
            invoice: i,
          ),
        )
        .join('\n\n---\n\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.success,
        message: 'Copied ${list.length} fee reminder message(s) for WhatsApp.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final user = ref.watch(currentUserProvider).value;
    final isParent = user?.role == PortalRole.parent;
    final ecs = ref.watch(schoolEcsProvider);
    final feeState = ref.watch(feeProvider);

    if (isParent) {
      return _buildParentView(context, p, ecs.displaySchoolName, feeState);
    }

    final totalBilled =
        feeState.invoices.fold<double>(0, (acc, i) => acc + i.totalDue);
    final totalCollected =
        feeState.invoices.fold<double>(0, (acc, i) => acc + i.amountPaid);
    final totalOutstanding =
        feeState.invoices.fold<double>(0, (acc, i) => acc + (i.balance > 0 ? i.balance : 0));
    final collectionRate = totalBilled <= 0
        ? 0
        : ((totalCollected / totalBilled) * 100).round();

    return ScholaPageContainer(
      children: [
        ScholaSectionHeader(
          title: 'Fees & M-Pesa Billing',
          subtitle:
              'Manage grade fee structures, termly learner invoices, manual/CSV M-Pesa reconciliation, receipts, and balance reminders.',
          actions: [
            SizedBox(
              width: 120,
              child: DropdownButtonFormField<String>(
                key: ValueKey(('fee_term', _selectedTerm)),
                initialValue: _selectedTerm,
                isExpanded: true,
                decoration: const InputDecoration(
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                ),
                items: kFeeTerms
                    .map((t) => DropdownMenuItem(value: t, child: Text(t)))
                    .toList(),
                onChanged: (v) {
                  if (v != null && v != _selectedTerm) {
                    setState(() {
                      _selectedTerm = v;
                      _selectedInvoiceIds.clear();
                    });
                    _loadData(forceRefresh: true);
                  }
                },
              ),
            ),
            OutlinedButton.icon(
              onPressed: feeState.loading
                  ? null
                  : () => _loadData(forceRefresh: true),
              icon: const Icon(Icons.refresh, size: 15),
              label: const Text('Refresh'),
            ),
            OutlinedButton.icon(
              onPressed: _isWorking ? null : _openMpesaCsvDialog,
              icon: const Icon(Icons.upload_file_outlined, size: 15),
              label: const Text('Import M-Pesa CSV'),
            ),
            FilledButton.icon(
              onPressed: _isWorking ? null : () => _openStructureDialog(),
              icon: const Icon(Icons.add, size: 15),
              label: const Text('Fee Structure'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (ctx, c) {
            final cols = c.maxWidth >= 900 ? 4 : 2;
            final w = (c.maxWidth - (cols - 1) * 12) / cols;
            return Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                SizedBox(
                  width: w,
                  child: ScholaKpiCard(
                    label: 'Total Billed',
                    value: formatKes(totalBilled),
                    subtitle: '${feeState.invoices.length} invoices',
                    icon: Icons.receipt_long_outlined,
                    accentColor: p.primary,
                    softBgColor: p.primarySoftBg,
                  ),
                ),
                SizedBox(
                  width: w,
                  child: ScholaKpiCard(
                    label: 'Collected',
                    value: formatKes(totalCollected),
                    subtitle: '${feeState.payments.length} payments',
                    icon: Icons.payments_outlined,
                    accentColor: p.success,
                    softBgColor: p.successSoftBg,
                  ),
                ),
                SizedBox(
                  width: w,
                  child: ScholaKpiCard(
                    label: 'Outstanding',
                    value: formatKes(totalOutstanding),
                    subtitle: 'Pending balances',
                    icon: Icons.pending_actions_outlined,
                    accentColor: p.warning,
                    softBgColor: p.warningSoftBg,
                  ),
                ),
                SizedBox(
                  width: w,
                  child: ScholaKpiCard(
                    label: 'Collection Rate',
                    value: '$collectionRate%',
                    subtitle: '$_selectedTerm ${ecs.activeAcademicYear}',
                    icon: Icons.analytics_outlined,
                    accentColor: p.indigo,
                    softBgColor: p.indigoSoftBg,
                  ),
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 16),
        Align(
          alignment: Alignment.centerLeft,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ScholaSegmentedSwitch<int>(
              selected: _activeTab,
              onChanged: (v) => setState(() => _activeTab = v),
              options: const [
                ScholaSegmentOption(
                  value: 0,
                  label: 'Invoices',
                  icon: Icons.receipt_long_outlined,
                ),
                ScholaSegmentOption(
                  value: 1,
                  label: 'Fee Structures',
                  icon: Icons.layers_outlined,
                ),
                ScholaSegmentOption(
                  value: 2,
                  label: 'Payments Ledger',
                  icon: Icons.payments_outlined,
                ),
                ScholaSegmentOption(
                  value: 3,
                  label: 'Balances & Reminders',
                  icon: Icons.sms_outlined,
                ),
              ],
            ),
          ),
        ),
        if (feeState.error != null) ...[
          const SizedBox(height: 12),
          ScholaCard(
            color: p.dangerSoftBg,
            borderColor: p.dangerBorder,
            padding: const EdgeInsets.all(12),
            child: Text(
              feeState.error!,
              style: TextStyle(fontSize: 12.5, color: p.danger),
            ),
          ),
        ],
        const SizedBox(height: 14),
        if (_activeTab == 0 || _activeTab == 3)
          _buildInvoicesTab(
            context,
            p,
            ecs.displaySchoolName,
            feeState,
            balancesOnly: _activeTab == 3,
          )
        else if (_activeTab == 1)
          _buildStructuresTab(context, p, feeState)
        else
          _buildPaymentsTab(context, p, ecs.displaySchoolName, feeState),
      ],
    );
  }

  Widget _buildInvoicesTab(
    BuildContext context,
    ScholaPalette p,
    String schoolName,
    FeeState feeState, {
    required bool balancesOnly,
  }) {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = feeState.invoices.where((inv) {
      if (balancesOnly && inv.balance <= 0) return false;
      if (!balancesOnly &&
          _statusFilter != 'all' &&
          inv.status.key != _statusFilter) {
        return false;
      }
      if (q.isNotEmpty) {
        return inv.learnerName.toLowerCase().contains(q) ||
            inv.admissionNo.toLowerCase().contains(q) ||
            inv.classroomName.toLowerCase().contains(q) ||
            inv.guardianPhone.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    final selected = filtered
        .where((i) => _selectedInvoiceIds.contains(i.id))
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScholaCard(
          padding: const EdgeInsets.all(14),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 260,
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (v) => setState(() => _searchQuery = v),
                  decoration: const InputDecoration(
                    hintText: 'Search learner, adm no, phone...',
                    prefixIcon: Icon(Icons.search, size: 18),
                  ),
                ),
              ),
              if (!balancesOnly)
                SizedBox(
                  width: 160,
                  child: DropdownButtonFormField<String>(
                    key: ValueKey(('inv_st', _statusFilter)),
                    initialValue: _statusFilter,
                    isExpanded: true,
                    decoration: const InputDecoration(labelText: 'Status'),
                    items: const [
                      DropdownMenuItem(value: 'all', child: Text('All')),
                      DropdownMenuItem(value: 'unpaid', child: Text('Unpaid')),
                      DropdownMenuItem(value: 'partial', child: Text('Partial')),
                      DropdownMenuItem(value: 'paid', child: Text('Paid')),
                    ],
                    onChanged: (v) {
                      if (v != null) setState(() => _statusFilter = v);
                    },
                  ),
                ),
            ],
          ),
        ),
        if (filtered.isNotEmpty) ...[
          const SizedBox(height: 12),
          BulkSelectionBar(
            visibleCount: filtered.length,
            selectedCount: selected.length,
            itemLabelPlural: 'invoices',
            isBusy: _isWorking,
            onToggleSelectAllVisible: () {
              setState(() {
                final allSelected = selected.length >= filtered.length;
                _selectedInvoiceIds.clear();
                if (!allSelected) {
                  _selectedInvoiceIds.addAll(filtered.map((i) => i.id));
                }
              });
            },
            onClearSelection: () => setState(() => _selectedInvoiceIds.clear()),
            actions: [
              OutlinedButton.icon(
                onPressed: () => _copyReminders(selected),
                icon: const Icon(Icons.content_copy_outlined, size: 15),
                label: const Text('Copy WhatsApp Reminders'),
              ),
              FilledButton.icon(
                onPressed: () {
                  final html = buildFeeStatementHtml(
                    schoolName: schoolName,
                    items: [
                      for (final inv in selected)
                        (
                          invoice: inv,
                          payments: feeState.payments
                              .where((pay) => pay.invoiceId == inv.id)
                              .toList(),
                        ),
                    ],
                  );
                  printHtml(html);
                },
                icon: const Icon(Icons.print_outlined, size: 15),
                label: const Text('Print Statements'),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        if (filtered.isEmpty)
          ScholaEmptyState(
            icon: Icons.receipt_long_outlined,
            title: balancesOnly
                ? 'No outstanding balances'
                : 'No invoices found',
            message: balancesOnly
                ? 'All invoiced learners for this term are fully paid.'
                : 'Create a Fee Structure and generate invoices for a grade level.',
          )
        else
          ...filtered.map((inv) {
            final checked = _selectedInvoiceIds.contains(inv.id);
            final (Color fg, Color bg, Color brd) = switch (inv.status) {
              FeeInvoiceStatus.paid => (
                p.success,
                p.successSoftBg,
                p.successBorder,
              ),
              FeeInvoiceStatus.partial => (
                p.warning,
                p.warningSoftBg,
                p.warningBorder,
              ),
              FeeInvoiceStatus.unpaid => (
                p.danger,
                p.dangerSoftBg,
                p.dangerBorder,
              ),
            };
            final invPayments = feeState.payments
                .where((pay) => pay.invoiceId == inv.id)
                .toList();
            return ScholaCard(
              margin: const EdgeInsets.only(bottom: 10),
              padding: const EdgeInsets.all(14),
              child: Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Checkbox(
                        value: checked,
                        onChanged: (v) {
                          setState(() {
                            if (v == true) {
                              _selectedInvoiceIds.add(inv.id);
                            } else {
                              _selectedInvoiceIds.remove(inv.id);
                            }
                          });
                        },
                      ),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 380),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  inv.learnerName,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                                ScholaBadge(
                                  label: inv.status.label,
                                  foreground: fg,
                                  background: bg,
                                  borderColor: brd,
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Adm ${inv.admissionNo} · ${inv.classroomName} · Billed ${formatKes(inv.totalDue)} · Paid ${formatKes(inv.amountPaid)} · Bal ${formatKes(inv.balance)}',
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textSecondary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      if (inv.balance > 0)
                        OutlinedButton.icon(
                          onPressed: () => _copyReminders([inv]),
                          icon:
                              const Icon(Icons.content_copy_outlined, size: 15),
                          label: const Text('Reminder'),
                        ),
                      OutlinedButton.icon(
                        onPressed: () {
                          printHtml(
                            buildFeeStatementHtml(
                              schoolName: schoolName,
                              items: [(invoice: inv, payments: invPayments)],
                            ),
                          );
                        },
                        icon: const Icon(Icons.print_outlined, size: 15),
                        label: const Text('Statement'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => _openRecordPaymentDialog(inv),
                        icon: const Icon(Icons.payments_outlined, size: 15),
                        label: const Text('Record Payment'),
                      ),
                      if (inv.amountPaid == 0)
                        IconButton(
                          tooltip: 'Delete unpaid invoice',
                          onPressed: () async {
                            final err = await ref
                                .read(feeProvider.notifier)
                                .deleteUnpaidInvoice(inv);
                            if (!context.mounted) return;
                            showActionSnackBar(
                              context,
                              kind: err == null
                                  ? ActionFeedbackKind.success
                                  : ActionFeedbackKind.error,
                              message: err ?? 'Deleted unpaid invoice.',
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
            );
          }),
      ],
    );
  }

  Widget _buildStructuresTab(
    BuildContext context,
    ScholaPalette p,
    FeeState feeState,
  ) {
    if (feeState.structures.isEmpty) {
      return ScholaEmptyState(
        icon: Icons.layers_outlined,
        title: 'No fee structures for $_selectedTerm',
        message:
            'Define itemized term fees per grade level, then generate learner invoices in one click.',
        action: FilledButton.icon(
          onPressed: () => _openStructureDialog(),
          icon: const Icon(Icons.add, size: 16),
          label: const Text('New Fee Structure'),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: feeState.structures.map((st) {
        return ScholaCard(
          margin: const EdgeInsets.only(bottom: 10),
          padding: const EdgeInsets.all(16),
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${st.gradeLevel} · ${st.term} ${st.academicYear}',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    st.lines
                        .map((l) => '${l.label}: ${formatKes(l.amount)}')
                        .join(' · '),
                    style: TextStyle(fontSize: 12, color: p.textSecondary),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Total: ${formatKes(st.totalAmount)}',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: p.primary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  OutlinedButton.icon(
                    onPressed: () => _openStructureDialog(existing: st),
                    icon: const Icon(Icons.edit_outlined, size: 15),
                    label: const Text('Edit'),
                  ),
                  FilledButton.icon(
                    onPressed: () => _openGenerateInvoicesDialog(st),
                    icon: const Icon(Icons.receipt_long_outlined, size: 15),
                    label: const Text('Generate Invoices'),
                  ),
                  IconButton(
                    tooltip: 'Delete structure',
                    onPressed: () async {
                      final err = await ref
                          .read(feeProvider.notifier)
                          .deleteStructure(st);
                      if (!context.mounted) return;
                      showActionSnackBar(
                        context,
                        kind: err == null
                            ? ActionFeedbackKind.success
                            : ActionFeedbackKind.error,
                        message: err ?? 'Deleted fee structure.',
                      );
                    },
                    icon: Icon(Icons.delete_outline, size: 18, color: p.danger),
                  ),
                ],
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildPaymentsTab(
    BuildContext context,
    ScholaPalette p,
    String schoolName,
    FeeState feeState,
  ) {
    if (feeState.payments.isEmpty) {
      return const ScholaEmptyState(
        icon: Icons.payments_outlined,
        title: 'No confirmed payments yet',
        message:
            'Record manual payments or import an M-Pesa statement CSV to populate the append-only ledger.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: feeState.payments.map((pay) {
        final inv = feeState.invoices
            .where((i) => i.id == pay.invoiceId)
            .firstOrNull;
        return ScholaCard(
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
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        '${pay.learnerName} · ${formatKes(pay.amount)}',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      ScholaBadge(
                        label: pay.method.label,
                        foreground: p.success,
                        background: p.successSoftBg,
                        borderColor: p.successBorder,
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Ref: ${pay.referenceCode} · Receipt: ${pay.receiptNo} · ${pay.paidDate} · By ${pay.recordedBy}',
                    style: TextStyle(
                      fontSize: 12,
                      color: p.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              OutlinedButton.icon(
                onPressed: () {
                  printHtml(
                    buildFeeReceiptHtml(
                      schoolName: schoolName,
                      payment: pay,
                      invoice: inv,
                    ),
                  );
                },
                icon: const Icon(Icons.print_outlined, size: 15),
                label: const Text('Print Receipt'),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _buildParentView(
    BuildContext context,
    ScholaPalette p,
    String schoolName,
    FeeState feeState,
  ) {
    final totalBalance = feeState.invoices.fold<double>(
      0,
      (acc, i) => acc + (i.balance > 0 ? i.balance : 0),
    );
    return ScholaPageContainer(
      children: [
        ScholaSectionHeader(
          title: 'My Fees & Receipts',
          subtitle:
              'View termly fee statements, remaining balances, and printable receipts for your linked children.',
          actions: [
            OutlinedButton.icon(
              onPressed: feeState.loading
                  ? null
                  : () => _loadData(forceRefresh: true),
              icon: const Icon(Icons.refresh, size: 15),
              label: const Text('Refresh'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        ScholaCard(
          padding: const EdgeInsets.all(16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Total Outstanding Balance',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: p.textSecondary,
                ),
              ),
              Text(
                formatKes(totalBalance),
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                  color: totalBalance > 0 ? p.warning : p.success,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (feeState.invoices.isEmpty)
          const ScholaEmptyState(
            icon: Icons.receipt_long_outlined,
            title: 'No fee statements yet',
            message:
                'Invoices and receipts will appear here once published by the school bursar.',
          )
        else
          ...feeState.invoices.map((inv) {
            final pays = feeState.payments
                .where((pay) => pay.invoiceId == inv.id)
                .toList();
            return ScholaCard(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${inv.learnerName} · ${inv.term} ${inv.academicYear}',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          Text(
                            'Billed ${formatKes(inv.totalDue)} · Paid ${formatKes(inv.amountPaid)} · Balance ${formatKes(inv.balance)}',
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textSecondary,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          printHtml(
                            buildFeeStatementHtml(
                              schoolName: schoolName,
                              items: [(invoice: inv, payments: pays)],
                            ),
                          );
                        },
                        icon: const Icon(Icons.print_outlined, size: 15),
                        label: const Text('Statement PDF'),
                      ),
                    ],
                  ),
                  if (pays.isNotEmpty) ...[
                    const Divider(height: 16),
                    ...pays.map(
                      (pay) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${formatKes(pay.amount)} (${pay.method.label} · ${pay.referenceCode})',
                          style: const TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: Text(
                          'Receipt ${pay.receiptNo} · ${pay.paidDate}',
                          style: const TextStyle(fontSize: 11.5),
                        ),
                        trailing: TextButton(
                          onPressed: () {
                            printHtml(
                              buildFeeReceiptHtml(
                                schoolName: schoolName,
                                payment: pay,
                                invoice: inv,
                              ),
                            );
                          },
                          child: const Text('Receipt'),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
          }),
      ],
    );
  }
}
