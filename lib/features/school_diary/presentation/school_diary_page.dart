import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/router.dart';
import '../../../core/ecs/dynamic_field_factory.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../domain/cbe_curriculum_reference.dart';
import '../domain/diary_entry.dart';
import 'diary_dialogs.dart';

class SchoolDiaryPage extends ConsumerStatefulWidget {
  const SchoolDiaryPage({super.key});

  @override
  ConsumerState<SchoolDiaryPage> createState() => _SchoolDiaryPageState();
}

class _SchoolDiaryPageState extends ConsumerState<SchoolDiaryPage>
    with BusyActionMixin {
  String _selectedClassroomId = 'all';
  String _selectedCompetency = 'all';
  String _ackFilter = 'all'; // all | pending | signed

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final ecs = ref.watch(schoolEcsProvider);

    final diaryFields = ecs.dynamicFields
        .where(
          (f) =>
              f.targetEntityType == EntityType.diaryEntry &&
              f.isVisibleTo(role),
        )
        .toList();

    final scopedEntries = role == PortalRole.parent
        ? ecs.diaryEntries
              .where(
                (d) => user?.linkedLearnerIds.contains(d.learnerId) ?? false,
              )
              .toList()
        : ecs.diaryEntries;

    final filtered = scopedEntries.where((entry) {
      if (_selectedClassroomId != 'all' &&
          entry.classroomId != _selectedClassroomId) {
        return false;
      }
      if (_selectedCompetency != 'all' &&
          entry.coreCompetency != _selectedCompetency) {
        return false;
      }
      if (_ackFilter == 'pending' && entry.parentAcknowledged) {
        return false;
      }
      if (_ackFilter == 'signed' && !entry.parentAcknowledged) {
        return false;
      }
      return true;
    }).toList();

    final pendingCount = scopedEntries
        .where((e) => !e.parentAcknowledged)
        .length;

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 12,
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'CBE School Diary & Home-Link Log',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                Text(
                  role == PortalRole.parent
                      ? 'KICD CBE-aligned homework, Community Service Learning (CSL), and PE&E guardian sign-off ($pendingCount pending).'
                      : 'Aligned to KICD BECF competencies, core values, PCIs, CSL home tasks, and guardian sign-off.',
                  style: const TextStyle(
                    fontSize: 13,
                    color: Color(0xFF475569),
                  ),
                ),
              ],
            ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                OutlinedButton.icon(
                  onPressed: () => _showKicdGuideDialog(context),
                  icon: const Icon(Icons.menu_book_outlined, size: 16),
                  label: const Text('KICD CBE Guide'),
                ),
                if (role == PortalRole.admin)
                  OutlinedButton.icon(
                    onPressed: isBusy
                        ? null
                        : () => showAddDiaryFieldDialog(
                            context: context,
                            ref: ref,
                          ),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Add Custom Field'),
                  ),
                if (role != PortalRole.parent) ...[
                  OutlinedButton.icon(
                    onPressed: isBusy || ecs.teachers.isEmpty
                        ? null
                        : () => showBroadcastDiaryDialog(
                            context: context,
                            ref: ref,
                            role: role,
                            teacherId: user?.teacherId ?? ecs.teachers.first.id,
                          ),
                    icon: const Icon(Icons.campaign_outlined, size: 16),
                    label: const Text('Broadcast to Class'),
                  ),
                  FilledButton.icon(
                    onPressed: isBusy || ecs.teachers.isEmpty
                        ? null
                        : () => showDiaryEntryDialog(
                            context: context,
                            ref: ref,
                            role: role,
                            teacherId: user?.teacherId ?? ecs.teachers.first.id,
                          ),
                    icon: const Icon(Icons.edit_note, size: 16),
                    label: const Text('Log CBE Entry'),
                  ),
                ],
              ],
            ),
          ],
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFE2E8F0)),
          ),
          child: Wrap(
            spacing: 10,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 210,
                child: DropdownButtonFormField<String>(
                  key: ValueKey(('diary_cls_filter', _selectedClassroomId)),
                  initialValue: _selectedClassroomId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Classroom',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: 'all',
                      child: Text('All Classrooms'),
                    ),
                    ...ecs.classrooms.map(
                      (c) => DropdownMenuItem(
                        value: c.id,
                        child: Text(c.name, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  onChanged: (v) =>
                      setState(() => _selectedClassroomId = v ?? 'all'),
                ),
              ),
              SizedBox(
                width: 240,
                child: DropdownButtonFormField<String>(
                  key: ValueKey(('diary_comp_filter', _selectedCompetency)),
                  initialValue: _selectedCompetency,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'KICD Core Competency',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: 'all',
                      child: Text('All 7 Competencies'),
                    ),
                    ...CbeCurriculumReference.coreCompetencies.map(
                      (c) => DropdownMenuItem(
                        value: c,
                        child: Text(c, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  onChanged: (v) =>
                      setState(() => _selectedCompetency = v ?? 'all'),
                ),
              ),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(value: 'all', label: Text('All')),
                  ButtonSegment(
                    value: 'pending',
                    label: Text('Pending Sign-off'),
                  ),
                  ButtonSegment(value: 'signed', label: Text('Signed')),
                ],
                selected: {_ackFilter},
                onSelectionChanged: (s) => setState(() => _ackFilter = s.first),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (filtered.isEmpty)
          Container(
            padding: const EdgeInsets.all(24),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE2E8F0)),
            ),
            child: const Center(
              child: Text(
                'No CBE diary entries match the active filters.',
                style: TextStyle(fontSize: 13, color: Color(0xFF64748B)),
              ),
            ),
          )
        else
          ...filtered.map((entry) {
            final learner = ecs.learners
                .where((l) => l.id == entry.learnerId)
                .firstOrNull;
            final teacher = ecs.teachers
                .where((t) => t.id == entry.teacherId)
                .firstOrNull;
            final classroom = ecs.classrooms
                .where((c) => c.id == entry.classroomId)
                .firstOrNull;
            final subject = ecs.subjects
                .where((s) => s.id == entry.subjectId)
                .firstOrNull;
            final strand = ecs.strands
                .where((s) => s.id == entry.strandId)
                .firstOrNull;
            final substrand = ecs.substrands
                .where((s) => s.id == entry.substrandId)
                .firstOrNull;

            return Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: const Color(0xFFE2E8F0)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${entry.date} · ${classroom?.name ?? entry.classroomId} · ${teacher?.name ?? entry.teacherId}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            InkWell(
                              onTap: learner == null
                                  ? null
                                  : () => PortalNavigator.go(
                                      context,
                                      '/learners/${learner.id}',
                                    ),
                              child: Text(
                                learner?.name ?? entry.learnerId,
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF1D4ED8),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        flex: 0,
                        child: role == PortalRole.parent
                            ? FilledButton.tonal(
                                onPressed: isBusy
                                    ? null
                                    : () =>
                                          _handleParentSignOff(context, entry),
                                child: Text(
                                  isBusy
                                      ? 'Saving...'
                                      : (entry.parentAcknowledged
                                            ? 'Acknowledged'
                                            : 'Sign Off (PE&E)'),
                                ),
                              )
                            : Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                decoration: BoxDecoration(
                                  color: entry.parentAcknowledged
                                      ? const Color(0xFFECFDF5)
                                      : const Color(0xFFFFFBEB),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  entry.parentAcknowledged
                                      ? 'Parent Signed'
                                      : 'Awaiting Sign-off',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: entry.parentAcknowledged
                                        ? const Color(0xFF15803D)
                                        : const Color(0xFFB45309),
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (subject != null)
                        _cbeTag(
                          subject.name +
                              (strand != null ? ' · ${strand.code}' : '') +
                              (substrand != null
                                  ? ' (${substrand.title})'
                                  : ''),
                          const Color(0xFFEFF6FF),
                          const Color(0xFF1D4ED8),
                        ),
                      if (entry.coreCompetency != null &&
                          entry.coreCompetency!.isNotEmpty)
                        _cbeTag(
                          'Competency: ${entry.coreCompetency}',
                          const Color(0xFFF5F3FF),
                          const Color(0xFF6D28D9),
                        ),
                      if (entry.coreValue != null &&
                          entry.coreValue!.isNotEmpty)
                        _cbeTag(
                          'Value: ${entry.coreValue}',
                          const Color(0xFFECFDF5),
                          const Color(0xFF047857),
                        ),
                      if (entry.pciFocus != null && entry.pciFocus!.isNotEmpty)
                        _cbeTag(
                          'PCI: ${entry.pciFocus}',
                          const Color(0xFFFFFBEB),
                          const Color(0xFFB45309),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Learning Task: ${entry.homeworkSummary}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF0F172A),
                    ),
                  ),
                  if (entry.cslActivity != null &&
                      entry.cslActivity!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFF8FAFC),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFE2E8F0)),
                      ),
                      child: Text(
                        'CSL / Home Practical Activity: ${entry.cslActivity}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF334155),
                        ),
                      ),
                    ),
                  ],
                  if (entry.teacherNote.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      'Teacher Observation: ${entry.teacherNote}',
                      style: const TextStyle(
                        fontSize: 12,
                        color: Color(0xFF475569),
                      ),
                    ),
                  ],
                  if (entry.parentComment != null &&
                      entry.parentComment!.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: const Color(0xFFECFDF5),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFA7F3D0)),
                      ),
                      child: Text(
                        'Guardian PE&E Note${entry.acknowledgedAt != null ? ' (${entry.acknowledgedAt})' : ''}: ${entry.parentComment}',
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF065F46),
                        ),
                      ),
                    ),
                  ],
                  DynamicFieldReadout(
                    fields: diaryFields,
                    values: entry.customFields,
                    role: role,
                  ),
                ],
              ),
            );
          }),
      ],
    );
  }

  Widget _cbeTag(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }

  Future<void> _handleParentSignOff(
    BuildContext context,
    DiaryEntryEntity entry,
  ) async {
    if (entry.parentAcknowledged) {
      await runLockedAction(() async {
        await ref
            .read(schoolEcsProvider.notifier)
            .toggleDiaryAcknowledgment(entry.id);
        if (!context.mounted) {
          return;
        }
        showActionSnackBar(
          context,
          kind: ActionFeedbackKind.info,
          message: 'Diary sign-off reopened.',
        );
      });
      return;
    }

    final commentCtrl = TextEditingController(text: entry.parentComment ?? '');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Guardian PE&E Diary Sign-Off'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Confirm review of "${entry.homeworkSummary}"',
                style: const TextStyle(fontSize: 13, color: Color(0xFF334155)),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: commentCtrl,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Home Observation / PE&E Feedback (Optional)',
                  hintText:
                      'e.g. Completed reading aloud & kitchen measuring cleanly.',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Sign Off Diary'),
          ),
        ],
      ),
    );

    if (confirmed != true || !context.mounted) {
      return;
    }

    await runLockedAction(() async {
      await ref
          .read(schoolEcsProvider.notifier)
          .toggleDiaryAcknowledgment(entry.id, parentComment: commentCtrl.text);
      if (!context.mounted) {
        return;
      }
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.success,
        message: 'CBE diary signed off with guardian acknowledgment.',
      );
    });
  }

  void _showKicdGuideDialog(BuildContext context) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('KICD BECF Competency-Based Education Guide'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 580),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Source Framework: Kenya Institute of Curriculum Development (kicd.ac.ke) Basic Education Curriculum Framework (BECF).',
                  style: TextStyle(fontSize: 12, color: Color(0xFF475569)),
                ),
                const SizedBox(height: 12),
                const Text(
                  '7 Core Competencies',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  CbeCurriculumReference.coreCompetencies.join(' · '),
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF1E293B),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  '11 Core Values',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  CbeCurriculumReference.coreValues.join(' · '),
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF1E293B),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Pertinent & Contemporary Issues (PCIs)',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  CbeCurriculumReference.pertinentContemporaryIssues.join(
                    ' · ',
                  ),
                  style: const TextStyle(
                    fontSize: 12,
                    color: Color(0xFF1E293B),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'Learning Areas by Education Tier',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 6),
                ...CbeCurriculumReference.learningAreasByTier.entries.map(
                  (e) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          e.key,
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF1D4ED8),
                          ),
                        ),
                        Text(
                          e.value.join(', '),
                          style: const TextStyle(
                            fontSize: 12,
                            color: Color(0xFF334155),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Parental Empowerment & Engagement (PE&E) & CSL: Teachers log practical home activities connecting school strands to real family life; guardians observe and sign off.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF047857)),
                ),
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Close Guide'),
          ),
        ],
      ),
    );
  }
}
