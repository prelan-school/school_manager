import 'dart:convert';

import 'package:firebase_ai/firebase_ai.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../app/app_theme.dart';
import '../../../../core/ecs/ecs_providers.dart';
import '../../../../core/ecs/school_entity.dart';
import '../../../../core/ecs/teacher_scope.dart';
import '../../../../core/platform/web_io.dart';
import '../../../../core/services/admin_ai_service.dart';
import '../../../../core/widgets/action_feedback.dart';
import '../../../../core/widgets/bulk_selection_bar.dart';
import '../../../learners/domain/learner.dart';
import '../../data/term_report_repository.dart';
import '../../domain/cbe_assessment_book_system.dart';
import '../../domain/term_report_models.dart';
import '../../domain/term_report_print_formatter.dart';

class AssessmentTermReportsTab extends ConsumerStatefulWidget {
  const AssessmentTermReportsTab({
    super.key,
    required this.p,
    required this.ecs,
    required this.scope,
    required this.visibleClassrooms,
    required this.isParent,
    required this.parentLearners,
    required this.selectedClassroomId,
    required this.onClassroomSelected,
  });

  final ScholaPalette p;
  final SchoolEcsState ecs;
  final TeacherScope scope;
  final List<ClassroomEntity> visibleClassrooms;
  final bool isParent;
  final List<LearnerEntity> parentLearners;
  final String selectedClassroomId;
  final ValueChanged<String> onClassroomSelected;

  @override
  ConsumerState<AssessmentTermReportsTab> createState() =>
      _AssessmentTermReportsTabState();
}

class _AssessmentTermReportsTabState
    extends ConsumerState<AssessmentTermReportsTab> {
  String _selectedTerm = 'Term 1';
  final Set<String> _selectedLearnerIds = {};
  bool _loadingAttendance = false;
  bool _isWorking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadData();
    });
  }

  @override
  void didUpdateWidget(covariant AssessmentTermReportsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedClassroomId != widget.selectedClassroomId ||
        oldWidget.ecs.activeAcademicYear != widget.ecs.activeAcademicYear) {
      _selectedLearnerIds.clear();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _loadData();
      });
    }
  }

  String get _effectiveClassroomId {
    if (widget.visibleClassrooms.any((c) => c.id == widget.selectedClassroomId)) {
      return widget.selectedClassroomId;
    }
    return widget.visibleClassrooms.firstOrNull?.id ?? '';
  }

  Future<void> _loadData({bool forceRefresh = false}) async {
    if (!mounted) return;
    final repo = ref.read(termReportProvider.notifier);
    final ecsNotifier = ref.read(schoolEcsProvider.notifier);
    final year = widget.ecs.activeAcademicYear;

    if (widget.isParent) {
      await repo.loadPublishedReportsForLearners(
        learnerIds: widget.parentLearners.map((l) => l.id).toList(),
        academicYear: year,
      );
      return;
    }

    final classId = _effectiveClassroomId;
    if (classId.isEmpty) return;

    setState(() => _loadingAttendance = true);
    try {
      await Future.wait([
        ecsNotifier.ensureLearnersLoaded(
          classroomId: classId,
          forceRefresh: forceRefresh,
        ),
        ecsNotifier.ensureAssessmentsLoaded(
          classroomId: classId,
          forceRefresh: forceRefresh,
        ),
        ecsNotifier.ensureAttendanceLoaded(
          classroomId: classId,
          forceRefresh: forceRefresh,
        ),
        repo.loadReportsForClassroom(
          classroomId: classId,
          academicYear: year,
          term: _selectedTerm,
          forceRefresh: forceRefresh,
        ),
      ]);
    } finally {
      if (mounted) {
        setState(() => _loadingAttendance = false);
      }
    }
  }

  TermReportRecord _buildRecordForLearner({
    required LearnerEntity learner,
    required TermReportState reportState,
    required LearnerCbeReport? cbeReport,
  }) {
    final year = widget.ecs.activeAcademicYear;
    final id = TermReportRecord.buildId(
      academicYear: year,
      term: _selectedTerm,
      learnerId: learner.id,
    );
    final existing = reportState.reportsById[id];
    final resolvedClassName = widget.ecs.classrooms
            .where((c) => c.id == learner.classroomId)
            .firstOrNull
            ?.name ??
        learner.classroomId;
    final clsName =
        resolvedClassName.trim().isNotEmpty ? resolvedClassName.trim() : 'Class';
    final att = summarizeLearnerAttendance(
      widget.ecs.activeYearAttendanceRecords,
      learner.id,
    );

    return TermReportRecord(
      id: id,
      academicYear: year,
      term: _selectedTerm,
      learnerId: learner.id,
      learnerName: learner.name.trim().isNotEmpty ? learner.name.trim() : 'Learner',
      admissionNo: learner.admissionNo,
      classroomId: learner.classroomId,
      classroomName: clsName,
      published: existing?.published ?? false,
      presentDays: att.present,
      absentDays: att.absent,
      lateDays: att.late,
      totalDays: att.total,
      overallAverageScore: cbeReport?.overallAverageScore.toDouble() ?? 0.0,
      proficientRate: cbeReport?.proficientRate.toDouble() ?? 0.0,
      closingDate: existing?.closingDate,
      openingDate: existing?.openingDate,
      teacherComment: existing?.teacherComment,
      headteacherComment: existing?.headteacherComment,
      updatedBy: existing?.updatedBy,
      updatedAt: existing?.updatedAt,
    );
  }

  Future<String?> _draftAiRemark(TermReportRecord record) async {
    final model = AdminAiService.createStructuredModel(
      systemInstruction:
          'You write concise, encouraging, professional Kenyan CBC/CBE end-of-term report card remarks for primary/junior school learners. Never use emojis. Return JSON with one field "remark" under 45 words.',
      schema: Schema.object(
        properties: {'remark': Schema.string()},
        optionalProperties: [],
      ),
      temperature: 0.35,
    );
    final prompt =
        'Draft a class teacher remark for ${record.term} ${record.academicYear}: '
        'average score ${record.overallAverageScore.round()}%, '
        'proficient rate ${record.proficientRate.round()}%, '
        'attendance ${record.totalDays > 0 ? '${record.attendanceRate}%' : 'not recorded'} '
        '(${record.presentDays} present, ${record.absentDays} absent, ${record.lateDays} late).';
    final res = await model.generateContent([Content.text(prompt)]);
    final raw = (res.text ?? '').trim();
    if (raw.isEmpty) return null;
    final decoded = jsonDecode(raw);
    if (decoded is Map && decoded['remark'] is String) {
      return (decoded['remark'] as String).trim();
    }
    return null;
  }

  Future<void> _openEditDialog(
    BuildContext context,
    TermReportRecord record,
    LearnerCbeReport? cbeReport,
  ) async {
    final teacherCtrl = TextEditingController(text: record.teacherComment ?? '');
    final headCtrl = TextEditingController(text: record.headteacherComment ?? '');
    final closingCtrl = TextEditingController(text: record.closingDate ?? '');
    final openingCtrl = TextEditingController(text: record.openingDate ?? '');
    var published = record.published;
    var saving = false;
    var draftingAi = false;
    String? errMsg;

    try {
      await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final dp = ctx.schola;
          return AlertDialog(
            title: Text('Term Report · ${record.learnerName}'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 540),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '${record.term} ${record.academicYear} · ${record.classroomName} · Adm ${record.admissionNo}',
                      style: TextStyle(fontSize: 12, color: dp.textSecondary),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Average: ${record.overallAverageScore.round()}% · Proficient: ${record.proficientRate.round()}% · Attendance: ${record.totalDays > 0 ? '${record.attendanceRate}%' : 'N/A'} (${record.presentDays}P/${record.absentDays}A/${record.lateDays}L)',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: dp.primary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: closingCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Closing Date (Optional)',
                              hintText: 'e.g. 2026-04-03',
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: TextField(
                            controller: openingCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Next Term Opens (Optional)',
                              hintText: 'e.g. 2026-05-04',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Class Teacher Remarks',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: dp.textPrimary,
                          ),
                        ),
                        TextButton.icon(
                          onPressed: (draftingAi || saving)
                              ? null
                              : () async {
                                  setModalState(() {
                                    draftingAi = true;
                                    errMsg = null;
                                  });
                                  try {
                                    final draft = await _draftAiRemark(record);
                                    if (draft != null && draft.isNotEmpty) {
                                      teacherCtrl.text = draft;
                                    }
                                  } catch (e) {
                                    setModalState(() {
                                      errMsg =
                                          'Could not draft remark right now: $e';
                                    });
                                  } finally {
                                    if (dialogCtx.mounted) {
                                      setModalState(() => draftingAi = false);
                                    }
                                  }
                                },
                          icon: const Icon(Icons.auto_awesome_outlined, size: 15),
                          label: Text(draftingAi ? 'Drafting...' : 'AI Draft'),
                        ),
                      ],
                    ),
                    TextField(
                      controller: teacherCtrl,
                      maxLines: 3,
                      maxLength: 1000,
                      decoration: const InputDecoration(
                        hintText:
                            'Enter progress observations and encouragement...',
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: headCtrl,
                      maxLines: 2,
                      maxLength: 1000,
                      decoration: const InputDecoration(
                        labelText: 'Headteacher Remarks (Optional)',
                        hintText: 'Optional headteacher comment...',
                      ),
                    ),
                    const SizedBox(height: 4),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: published,
                      onChanged: saving
                          ? null
                          : (v) => setModalState(() => published = v),
                      title: const Text(
                        'Publish to Parent Portal',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: const Text(
                        'Parents can only view published report cards.',
                        style: TextStyle(fontSize: 11.5),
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
                onPressed: saving
                    ? null
                    : () {
                        final html = buildTermReportPacketHtml(
                          ecs: widget.ecs,
                          items: [(record: record, cbeReport: cbeReport)],
                        );
                        printHtml(html);
                      },
                child: const Text('Print PDF'),
              ),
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
                        final updated = record.copyWith(
                          closingDate: closingCtrl.text.trim(),
                          openingDate: openingCtrl.text.trim(),
                          teacherComment: teacherCtrl.text.trim(),
                          headteacherComment: headCtrl.text.trim(),
                          published: published,
                        );
                        final err = await ref
                            .read(termReportProvider.notifier)
                            .saveReport(updated);
                        if (!dialogCtx.mounted) return;
                        if (err != null) {
                          setModalState(() {
                            saving = false;
                            errMsg = err;
                          });
                          return;
                        }
                        Navigator.of(dialogCtx).pop();
                        if (context.mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.success,
                            message: published
                                ? 'Saved & published report card for ${record.learnerName}.'
                                : 'Saved draft report card for ${record.learnerName}.',
                          );
                        }
                      },
                child: Text(saving ? 'Saving...' : 'Save Report'),
              ),
            ],
          );
        },
      ),
      );
    } finally {
      teacherCtrl.dispose();
      headCtrl.dispose();
      closingCtrl.dispose();
      openingCtrl.dispose();
    }
  }

  Future<void> _copyWhatsAppSummaries(
    BuildContext context,
    List<TermReportRecord> records,
  ) async {
    if (records.isEmpty) return;
    final text = records
        .map(
          (r) => buildTermReportWhatsAppText(
            schoolName: widget.ecs.displaySchoolName,
            record: r,
          ),
        )
        .join('\n\n---\n\n');
    await Clipboard.setData(ClipboardData(text: text));
    if (context.mounted) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.success,
        message: records.length == 1
            ? 'Copied WhatsApp summary for ${records.first.learnerName}.'
            : 'Copied WhatsApp summaries for ${records.length} learners.',
      );
    }
  }

  Future<void> _bulkPublish(
    BuildContext context,
    List<TermReportRecord> records,
    bool publish,
  ) async {
    if (records.isEmpty || _isWorking) return;
    setState(() => _isWorking = true);
    try {
      final res = await ref
          .read(termReportProvider.notifier)
          .bulkSetPublished(records, published: publish);
      if (!context.mounted) return;
      if (res.error != null) {
        showActionSnackBar(
          context,
          kind: ActionFeedbackKind.error,
          message: res.error!,
        );
        return;
      }
      setState(() => _selectedLearnerIds.clear());
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.success,
        message: publish
            ? 'Published ${res.updated} report card(s) to parent portal.'
            : 'Moved ${res.updated} report card(s) back to draft.',
      );
    } finally {
      if (mounted) {
        setState(() => _isWorking = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final reportState = ref.watch(termReportProvider);

    if (widget.isParent) {
      return _buildParentView(context, p, reportState);
    }

    final classId = _effectiveClassroomId;
    final learners = widget.ecs.activeLearners
        .where((l) => l.classroomId == classId)
        .toList()
      ..sort((a, b) => a.name.compareTo(b.name));

    final items = <({
      LearnerEntity learner,
      LearnerCbeReport? cbeReport,
      TermReportRecord record,
    })>[
      for (final learner in learners)
        () {
          final cbe = buildLearnerCbeReport(widget.ecs, learner.id);
          final rec = _buildRecordForLearner(
            learner: learner,
            reportState: reportState,
            cbeReport: cbe,
          );
          return (learner: learner, cbeReport: cbe, record: rec);
        }(),
    ];

    final publishedCount = items.where((i) => i.record.published).length;
    final withRemarksCount = items.where((i) => i.record.hasRemarks).length;
    final selectedItems = items
        .where((i) => _selectedLearnerIds.contains(i.learner.id))
        .toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScholaCard(
          padding: const EdgeInsets.all(14),
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            alignment: WrapAlignment.spaceBetween,
            children: [
              Wrap(
                spacing: 12,
                runSpacing: 10,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  SizedBox(
                    width: 220,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(('tr_cls', classId)),
                      initialValue: classId.isEmpty ? null : classId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Classroom'),
                      items: widget.visibleClassrooms
                          .map(
                            (c) => DropdownMenuItem(
                              value: c.id,
                              child: Text(
                                c.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null && v != classId) {
                          widget.onClassroomSelected(v);
                        }
                      },
                    ),
                  ),
                  SizedBox(
                    width: 150,
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(('tr_term', _selectedTerm)),
                      initialValue: _selectedTerm,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Term'),
                      items: TermReportRecord.terms
                          .map(
                            (t) => DropdownMenuItem(value: t, child: Text(t)),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null && v != _selectedTerm) {
                          setState(() {
                            _selectedTerm = v;
                            _selectedLearnerIds.clear();
                          });
                          _loadData(forceRefresh: true);
                        }
                      },
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: (_loadingAttendance || reportState.loading)
                        ? null
                        : () => _loadData(forceRefresh: true),
                    icon: const Icon(Icons.refresh, size: 15),
                    label: const Text('Refresh'),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  ScholaBadge(
                    label: '${items.length} Learners',
                    foreground: p.primary,
                    background: p.primarySoftBg,
                    borderColor: p.primarySoftBorder,
                  ),
                  ScholaBadge(
                    label: '$publishedCount Published',
                    foreground: p.success,
                    background: p.successSoftBg,
                    borderColor: p.successBorder,
                  ),
                  ScholaBadge(
                    label: '$withRemarksCount With Remarks',
                    foreground: p.textSecondary,
                    background: p.surfaceMuted,
                  ),
                ],
              ),
            ],
          ),
        ),
        if (reportState.error != null) ...[
          const SizedBox(height: 10),
          ScholaCard(
            padding: const EdgeInsets.all(12),
            child: Text(
              reportState.error!,
              style: TextStyle(fontSize: 12.5, color: p.danger),
            ),
          ),
        ],
        if (items.isNotEmpty) ...[
          const SizedBox(height: 12),
          BulkSelectionBar(
            visibleCount: items.length,
            selectedCount: selectedItems.length,
            itemLabelPlural: 'report cards',
            isBusy: _isWorking,
            onToggleSelectAllVisible: () {
              setState(() {
                final allSelected = selectedItems.length >= items.length;
                _selectedLearnerIds.clear();
                if (!allSelected) {
                  _selectedLearnerIds.addAll(items.map((i) => i.learner.id));
                }
              });
            },
            onClearSelection: () => setState(() => _selectedLearnerIds.clear()),
            actions: [
              OutlinedButton.icon(
                onPressed: _isWorking
                    ? null
                    : () {
                        final html = buildTermReportPacketHtml(
                          ecs: widget.ecs,
                          items: [
                            for (final i in selectedItems)
                              (record: i.record, cbeReport: i.cbeReport),
                          ],
                        );
                        printHtml(html);
                        showActionSnackBar(
                          context,
                          kind: ActionFeedbackKind.success,
                          message:
                              'Opened printable packet for ${selectedItems.length} learner(s).',
                        );
                      },
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 15),
                label: const Text('Print Packet'),
              ),
              OutlinedButton.icon(
                onPressed: _isWorking
                    ? null
                    : () => _copyWhatsAppSummaries(
                          context,
                          selectedItems.map((i) => i.record).toList(),
                        ),
                icon: const Icon(Icons.content_copy_outlined, size: 15),
                label: const Text('Copy WhatsApp'),
              ),
              FilledButton.icon(
                onPressed: _isWorking
                    ? null
                    : () => _bulkPublish(
                          context,
                          selectedItems.map((i) => i.record).toList(),
                          true,
                        ),
                icon: const Icon(Icons.publish_outlined, size: 15),
                label: const Text('Publish'),
              ),
              OutlinedButton(
                onPressed: _isWorking
                    ? null
                    : () => _bulkPublish(
                          context,
                          selectedItems.map((i) => i.record).toList(),
                          false,
                        ),
                child: const Text('Unpublish'),
              ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        if (classId.isEmpty)
          const ScholaEmptyState(
            icon: Icons.meeting_room_outlined,
            title: 'No classroom selected',
            message: 'Create or select a classroom to generate term report cards.',
          )
        else if (items.isEmpty)
          const ScholaEmptyState(
            icon: Icons.assignment_outlined,
            title: 'No learners enrolled in this class',
            message: 'Enroll learners first to compile end-of-term report cards.',
          )
        else
          ...items.map((item) {
            final rec = item.record;
            final checked = _selectedLearnerIds.contains(item.learner.id);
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
                              _selectedLearnerIds.add(item.learner.id);
                            } else {
                              _selectedLearnerIds.remove(item.learner.id);
                            }
                          });
                        },
                      ),
                      const SizedBox(width: 4),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 360),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Text(
                                  rec.learnerName,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                  ),
                                ),
                                ScholaBadge(
                                  label: rec.published ? 'Published' : 'Draft',
                                  foreground:
                                      rec.published ? p.success : p.textSecondary,
                                  background: rec.published
                                      ? p.successSoftBg
                                      : p.surfaceMuted,
                                  borderColor: rec.published
                                      ? p.successBorder
                                      : p.border,
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            Text(
                              'Adm ${rec.admissionNo} · Avg ${rec.overallAverageScore.round()}% · Proficient ${rec.proficientRate.round()}% · Attendance ${rec.totalDays > 0 ? '${rec.attendanceRate}%' : 'N/A'}',
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textSecondary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            if (rec.teacherComment?.isNotEmpty ?? false) ...[
                              const SizedBox(height: 3),
                              Text(
                                rec.teacherComment!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: p.textMuted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () =>
                            _copyWhatsAppSummaries(context, [rec]),
                        icon: const Icon(Icons.content_copy_outlined, size: 15),
                        label: const Text('WhatsApp Text'),
                      ),
                      OutlinedButton.icon(
                        onPressed: () {
                          final html = buildTermReportPacketHtml(
                            ecs: widget.ecs,
                            items: [(record: rec, cbeReport: item.cbeReport)],
                          );
                          printHtml(html);
                        },
                        icon: const Icon(Icons.picture_as_pdf_outlined, size: 15),
                        label: const Text('Print PDF'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () =>
                            _openEditDialog(context, rec, item.cbeReport),
                        icon: const Icon(Icons.edit_outlined, size: 15),
                        label: const Text('Remarks'),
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

  Widget _buildParentView(
    BuildContext context,
    ScholaPalette p,
    TermReportState reportState,
  ) {
    final learnerIds = widget.parentLearners.map((l) => l.id).toSet();
    final published = reportState.reportsById.values
        .where((r) => r.published && learnerIds.contains(r.learnerId))
        .toList()
      ..sort((a, b) => b.term.compareTo(a.term));

    if (published.isEmpty) {
      return const ScholaEmptyState(
        icon: Icons.assignment_outlined,
        title: 'No published report cards yet',
        message:
            'Official end-of-term report cards will appear here once published by the school.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: published.map((rec) {
        final cbe = buildLearnerCbeReport(widget.ecs, rec.learnerId);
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
                  Text(
                    '${rec.learnerName} · ${rec.term} ${rec.academicYear}',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    'Average ${rec.overallAverageScore.round()}% · Proficient ${rec.proficientRate.round()}% · Attendance ${rec.totalDays > 0 ? '${rec.attendanceRate}%' : 'N/A'}',
                    style: TextStyle(
                      fontSize: 12,
                      color: p.textSecondary,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
              FilledButton.icon(
                onPressed: () {
                  final html = buildTermReportPacketHtml(
                    ecs: widget.ecs,
                    items: [(record: rec, cbeReport: cbe)],
                  );
                  printHtml(html);
                },
                icon: const Icon(Icons.picture_as_pdf_outlined, size: 15),
                label: const Text('Download / Print PDF'),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }
}
