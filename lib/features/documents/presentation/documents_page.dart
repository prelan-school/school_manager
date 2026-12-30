import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_theme.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/platform/web_io.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../data/document_repository.dart';
import '../domain/document_models.dart';
import '../domain/document_print_formatter.dart';

class DocumentsPage extends ConsumerStatefulWidget {
  const DocumentsPage({super.key});

  @override
  ConsumerState<DocumentsPage> createState() => _DocumentsPageState();
}

class _DocumentsPageState extends ConsumerState<DocumentsPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  String _typeFilter = 'all';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final user = ref.read(currentUserProvider).value;
      if (user?.role != PortalRole.parent) {
        ref.read(schoolEcsProvider.notifier).ensureCatalogLoaded();
        ref.read(schoolEcsProvider.notifier).ensureLearnersLoaded();
      }
      ref.read(documentProvider.notifier).loadDocuments(
            parentLearnerIds: user?.linkedLearnerIds ?? const [],
          );
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openIssueDialog() async {
    final ecs = ref.read(schoolEcsProvider);
    final active = ecs.activeLearners;
    final exited = [...ecs.graduatedLearners, ...ecs.transferredLearners];
    final options = <({
      String id,
      String name,
      String admNo,
      String className,
      String parentName,
      String destSchool,
      String exitReason,
      bool isExited,
    })>[
      for (final l in active)
        (
          id: l.id,
          name: l.name,
          admNo: l.admissionNo,
          className: ecs.classrooms
                  .where((c) => c.id == l.classroomId)
                  .firstOrNull
                  ?.name ??
              'Class',
          parentName: l.parentName,
          destSchool: '',
          exitReason: '',
          isExited: false,
        ),
      for (final e in exited)
        (
          id: e.learner.id,
          name: '${e.learner.name} (Exited)',
          admNo: e.learner.admissionNo,
          className: e.previousClassroomName?.trim().isNotEmpty == true
              ? e.previousClassroomName!.trim()
              : (e.fromGrade ?? 'Alumni'),
          parentName: e.learner.parentName,
          destSchool: e.destinationSchool ?? '',
          exitReason: e.exitReason,
          isExited: true,
        ),
    ];

    if (options.isEmpty) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.warning,
        message: 'No enrolled or exited learners loaded yet.',
      );
      return;
    }

    var selectedType = IssuedDocumentType.admissionLetter;
    var selectedLearnerId = options.first.id;
    final destCtrl = TextEditingController(text: options.first.destSchool);
    final reasonCtrl = TextEditingController(text: options.first.exitReason);
    final reportingCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    var saving = false;
    String? errMsg;

    final allowedTypes = const [
      IssuedDocumentType.admissionLetter,
      IssuedDocumentType.leavingCertificate,
      IssuedDocumentType.transferCertificate,
    ];

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogCtx) => StatefulBuilder(
          builder: (ctx, setModalState) {
            final dp = ctx.schola;
            final chosen =
                options.firstWhere((o) => o.id == selectedLearnerId);
            return AlertDialog(
              title: const Text('Issue Official Certificate / Letter'),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      DropdownButtonFormField<IssuedDocumentType>(
                        key: ValueKey(('doc_t', selectedType.key)),
                        initialValue: selectedType,
                        decoration:
                            const InputDecoration(labelText: 'Document Type'),
                        items: allowedTypes
                            .map(
                              (t) => DropdownMenuItem(
                                value: t,
                                child: Text(t.label),
                              ),
                            )
                            .toList(),
                        onChanged: saving
                            ? null
                            : (v) {
                                if (v != null) {
                                  setModalState(() => selectedType = v);
                                }
                              },
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<String>(
                        key: ValueKey(('doc_l', selectedLearnerId)),
                        initialValue: selectedLearnerId,
                        isExpanded: true,
                        decoration:
                            const InputDecoration(labelText: 'Learner'),
                        items: options
                            .map(
                              (o) => DropdownMenuItem(
                                value: o.id,
                                child: Text(
                                  '${o.name} (${o.admNo})',
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: saving
                            ? null
                            : (v) {
                                if (v == null) return;
                                final next =
                                    options.firstWhere((o) => o.id == v);
                                setModalState(() {
                                  selectedLearnerId = v;
                                  destCtrl.text = next.destSchool;
                                  reasonCtrl.text = next.exitReason;
                                });
                              },
                      ),
                      if (selectedType ==
                          IssuedDocumentType.admissionLetter) ...[
                        const SizedBox(height: 10),
                        TextField(
                          controller: reportingCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Reporting Date (Optional)',
                            hintText: 'e.g. 2026-01-12',
                          ),
                        ),
                      ],
                      if (selectedType ==
                          IssuedDocumentType.transferCertificate) ...[
                        const SizedBox(height: 10),
                        TextField(
                          controller: destCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Destination School (Optional)',
                          ),
                        ),
                      ],
                      if (selectedType !=
                          IssuedDocumentType.admissionLetter) ...[
                        const SizedBox(height: 10),
                        TextField(
                          controller: reasonCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Exit / Completion Remark',
                          ),
                        ),
                      ],
                      const SizedBox(height: 10),
                      TextField(
                        controller: notesCtrl,
                        maxLines: 2,
                        maxLength: 300,
                        decoration: const InputDecoration(
                          labelText: 'Additional Notes (Optional)',
                        ),
                      ),
                      if (errMsg != null) ...[
                        const SizedBox(height: 6),
                        Text(
                          errMsg!,
                          style: TextStyle(fontSize: 12, color: dp.danger),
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
                          setModalState(() {
                            saving = true;
                            errMsg = null;
                          });
                          final cleanName = chosen.name
                              .replaceAll(' (Exited)', '')
                              .trim();
                          final res = await ref
                              .read(documentProvider.notifier)
                              .issueDocument(
                                docType: selectedType,
                                learnerId: chosen.id,
                                learnerName: cleanName,
                                admissionNo: chosen.admNo,
                                classroomName: chosen.className,
                                academicYear: ecs.activeAcademicYear,
                                summary: selectedType.label,
                                payload: {
                                  'parentName': chosen.parentName,
                                  'destinationSchool': destCtrl.text.trim(),
                                  'exitReason': reasonCtrl.text.trim(),
                                  'reportingDate': reportingCtrl.text.trim(),
                                  'notes': notesCtrl.text.trim(),
                                },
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
                          if (mounted && res.doc != null) {
                            printHtml(
                              buildIssuedDocumentHtml(
                                schoolName: ecs.displaySchoolName,
                                doc: res.doc!,
                              ),
                            );
                            showActionSnackBar(
                              context,
                              kind: ActionFeedbackKind.success,
                              message:
                                  'Issued ${res.doc!.referenceNo} and saved to Document Vault.',
                            );
                          }
                        },
                  child: Text(saving ? 'Issuing...' : 'Issue & Print PDF'),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      destCtrl.dispose();
      reasonCtrl.dispose();
      reportingCtrl.dispose();
      notesCtrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final user = ref.watch(currentUserProvider).value;
    final isAdmin = user?.role == PortalRole.admin;
    final isParent = user?.role == PortalRole.parent;
    final ecs = ref.watch(schoolEcsProvider);
    final docState = ref.watch(documentProvider);

    final q = _searchQuery.trim().toLowerCase();
    final filtered = docState.documents.where((d) {
      if (_typeFilter != 'all' && d.docType.key != _typeFilter) return false;
      if (q.isNotEmpty) {
        return d.learnerName.toLowerCase().contains(q) ||
            d.referenceNo.toLowerCase().contains(q) ||
            d.admissionNo.toLowerCase().contains(q) ||
            d.title.toLowerCase().contains(q);
      }
      return true;
    }).toList();

    return ScholaPageContainer(
      children: [
        ScholaSectionHeader(
          title: isParent ? 'My Documents' : 'Certificates & Document Vault',
          subtitle: isParent
              ? 'Official admission letters, certificates, and archived school documents for your children.'
              : 'Generate printable admission letters and leaving or transfer certificates with an immutable archive vault.',
          actions: [
            OutlinedButton.icon(
              onPressed: docState.loading
                  ? null
                  : () => ref.read(documentProvider.notifier).loadDocuments(
                        parentLearnerIds: user?.linkedLearnerIds ?? const [],
                        forceRefresh: true,
                      ),
              icon: const Icon(Icons.refresh, size: 15),
              label: const Text('Refresh'),
            ),
            if (isAdmin)
              FilledButton.icon(
                onPressed: _openIssueDialog,
                icon: const Icon(Icons.add, size: 15),
                label: const Text('Issue Certificate'),
              ),
          ],
        ),
        const SizedBox(height: 16),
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
                    hintText: 'Search learner, ref no, adm no...',
                    prefixIcon: Icon(Icons.search, size: 18),
                  ),
                ),
              ),
              SizedBox(
                width: 200,
                child: DropdownButtonFormField<String>(
                  key: ValueKey(('doc_flt', _typeFilter)),
                  initialValue: _typeFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Document Type'),
                  items: [
                    const DropdownMenuItem(
                      value: 'all',
                      child: Text('All Documents'),
                    ),
                    ...IssuedDocumentType.values.map(
                      (t) => DropdownMenuItem(
                        value: t.key,
                        child: Text(t.label),
                      ),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _typeFilter = v);
                  },
                ),
              ),
            ],
          ),
        ),
        if (docState.error != null) ...[
          const SizedBox(height: 12),
          ScholaCard(
            color: p.dangerSoftBg,
            borderColor: p.dangerBorder,
            padding: const EdgeInsets.all(12),
            child: Text(
              docState.error!,
              style: TextStyle(fontSize: 12.5, color: p.danger),
            ),
          ),
        ],
        const SizedBox(height: 14),
        if (docState.loading && docState.documents.isEmpty)
          const ScholaCard(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (filtered.isEmpty)
          ScholaEmptyState(
            icon: Icons.folder_shared_outlined,
            title: isParent ? 'No documents issued yet' : 'Document vault is empty',
            message: isParent
                ? 'Admission letters, certificates, and archived school records will appear here when issued.'
                : 'Issue an admission letter, leaving certificate, or transfer certificate to save a permanent PDF snapshot.',
            action: isAdmin
                ? FilledButton.icon(
                    onPressed: _openIssueDialog,
                    icon: const Icon(Icons.add, size: 15),
                    label: const Text('Issue Certificate'),
                  )
                : null,
          )
        else
          ...filtered.map(
            (doc) => ScholaCard(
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
                            doc.learnerName,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                          ScholaBadge(
                            label: doc.docType.label,
                            foreground: p.primary,
                            background: p.primarySoftBg,
                            borderColor: p.primarySoftBorder,
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        'Ref: ${doc.referenceNo} · Adm ${doc.admissionNo} · ${doc.classroomName} · Issued ${doc.issueDate} by ${doc.issuedBy}',
                        style: TextStyle(
                          fontSize: 12,
                          color: p.textSecondary,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () {
                          printHtml(
                            buildIssuedDocumentHtml(
                              schoolName: ecs.displaySchoolName,
                              doc: doc,
                            ),
                          );
                        },
                        icon: const Icon(Icons.print_outlined, size: 15),
                        label: const Text('Print / PDF'),
                      ),
                      if (isAdmin)
                        IconButton(
                          tooltip: 'Delete vault record',
                          onPressed: () async {
                            final err = await ref
                                .read(documentProvider.notifier)
                                .deleteDocument(doc.id);
                            if (!context.mounted) return;
                            showActionSnackBar(
                              context,
                              kind: err == null
                                  ? ActionFeedbackKind.success
                                  : ActionFeedbackKind.error,
                              message: err ?? 'Deleted vault record.',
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
            ),
          ),
      ],
    );
  }
}
