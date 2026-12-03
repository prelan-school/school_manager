import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../domain/scheme_nodes.dart';

class SchemesPage extends ConsumerStatefulWidget {
  const SchemesPage({super.key});

  @override
  ConsumerState<SchemesPage> createState() => _SchemesPageState();
}

class _SchemesPageState extends ConsumerState<SchemesPage> {
  String _selectedClassroomId = 'ALL';
  String _selectedSubjectId = 'ALL';

  Future<void> _showStrandDialog(
    BuildContext context,
    String teacherId, {
    String? initialClassroomId,
  }) async {
    final state = ref.read(schoolEcsProvider);
    if (state.classrooms.isEmpty || state.subjects.isEmpty) {
      return;
    }

    var classroomId =
        initialClassroomId != null &&
            state.classrooms.any((c) => c.id == initialClassroomId)
        ? initialClassroomId
        : (_selectedClassroomId != 'ALL' &&
                  state.classrooms.any((c) => c.id == _selectedClassroomId)
              ? _selectedClassroomId
              : state.classrooms.first.id);
    var subjectId = state.subjects.first.id;
    var term = 'Term 1';
    final codeCtrl = TextEditingController();
    final titleCtrl = TextEditingController();
    String? error;
    var isSubmitting = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final dp = ctx.schola;
          return AlertDialog(
            title: const Text('Register Class-Connected Strand'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      key: ValueKey(('dd_43', classroomId)),
                      initialValue: classroomId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Classroom *',
                      ),
                      items: state.classrooms
                          .map(
                            (c) => DropdownMenuItem(
                              value: c.id,
                              child: Text(
                                '${c.name} (${c.gradeLevel})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: isSubmitting
                          ? null
                          : (v) {
                              if (v != null) {
                                setDialogState(() {
                                  classroomId = v;
                                });
                              }
                            },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey(('dd_44', subjectId)),
                      initialValue: subjectId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Subject *'),
                      items: state.subjects
                          .map(
                            (s) => DropdownMenuItem(
                              value: s.id,
                              child: Text(
                                s.name,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: isSubmitting
                          ? null
                          : (v) {
                              if (v != null) {
                                setDialogState(() {
                                  subjectId = v;
                                });
                              }
                            },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: codeCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Strand Code * (e.g. STR-6M2)',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: titleCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Strand Title *',
                      ),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey(('dd_45', term)),
                      initialValue: term,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Term'),
                      items: const ['Term 1', 'Term 2', 'Term 3']
                          .map(
                            (t) => DropdownMenuItem(
                              value: t,
                              child: Text(t, overflow: TextOverflow.ellipsis),
                            ),
                          )
                          .toList(),
                      onChanged: isSubmitting
                          ? null
                          : (v) {
                              if (v != null) {
                                setDialogState(() {
                                  term = v;
                                });
                              }
                            },
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: dp.dangerSoftBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: dp.dangerBorder),
                        ),
                        child: Text(
                          error!,
                          style: TextStyle(
                            color: dp.danger,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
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
                onPressed: isSubmitting
                    ? null
                    : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: isSubmitting
                    ? null
                    : () async {
                        final code = codeCtrl.text.trim();
                        final title = titleCtrl.text.trim();
                        if (code.isEmpty || title.isEmpty) {
                          setDialogState(() {
                            error =
                                'Enter both a strand code and strand title.';
                          });
                          return;
                        }
                        setDialogState(() {
                          isSubmitting = true;
                          error = null;
                        });
                        await ref
                            .read(schoolEcsProvider.notifier)
                            .addSchemeStrand(
                              SchemeStrandEntity(
                                id: 'str_${DateTime.now().millisecondsSinceEpoch}',
                                classroomId: classroomId,
                                subjectId: subjectId,
                                code: code,
                                title: title,
                                term: term,
                                createdByTeacherId: teacherId,
                              ),
                            );
                        if (dialogCtx.mounted) {
                          Navigator.of(dialogCtx).pop();
                        }
                        if (context.mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.success,
                            message: 'Registered strand "$code: $title".',
                          );
                        }
                      },
                child: Text(isSubmitting ? 'Saving...' : 'Register Strand'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showSubstrandDialog(
    BuildContext context, {
    String? initialStrandId,
    String? initialClassroomId,
  }) async {
    final state = ref.read(schoolEcsProvider);
    if (state.strands.isEmpty) {
      return;
    }

    final seedStrand = initialStrandId != null
        ? state.strands.where((s) => s.id == initialStrandId).firstOrNull
        : null;
    var classroomFilterId =
        seedStrand?.classroomId ??
        initialClassroomId ??
        (_selectedClassroomId != 'ALL'
            ? _selectedClassroomId
            : state.classrooms.first.id);
    var strandId =
        seedStrand?.id ??
        state.strands
            .where((s) => s.classroomId == classroomFilterId)
            .firstOrNull
            ?.id ??
        state.strands.first.id;
    final codeCtrl = TextEditingController();
    final titleCtrl = TextEditingController();
    final outcomeCtrl = TextEditingController();
    final lessonsCtrl = TextEditingController(text: '4');
    String? error;
    var isSubmitting = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final dp = ctx.schola;
          final matchingStrands = state.strands
              .where((s) => s.classroomId == classroomFilterId)
              .toList();
          if (!matchingStrands.any((s) => s.id == strandId)) {
            strandId = matchingStrands.firstOrNull?.id ?? '';
          }

          return AlertDialog(
            title: const Text('Add Substrand Under Class Strand'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<String>(
                      key: ValueKey(('dd_46', classroomFilterId)),
                      initialValue: classroomFilterId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Classroom'),
                      items: state.classrooms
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
                      onChanged: isSubmitting
                          ? null
                          : (v) {
                              if (v != null) {
                                setDialogState(() {
                                  classroomFilterId = v;
                                  strandId =
                                      state.strands
                                          .where((s) => s.classroomId == v)
                                          .firstOrNull
                                          ?.id ??
                                      '';
                                  error = null;
                                });
                              }
                            },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey((
                        'dd_47',
                        strandId.isEmpty ? null : strandId,
                      )),
                      initialValue: strandId.isEmpty ? null : strandId,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Parent Strand (Class-Scoped)',
                      ),
                      items: matchingStrands
                          .map(
                            (st) => DropdownMenuItem(
                              value: st.id,
                              child: Text(
                                '${st.code} — ${st.title}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: isSubmitting
                          ? null
                          : (v) {
                              if (v != null) {
                                setDialogState(() {
                                  strandId = v;
                                  error = null;
                                });
                              }
                            },
                    ),
                    if (matchingStrands.isEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Register a strand for this classroom first.',
                        style: TextStyle(fontSize: 12, color: dp.warning),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: codeCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Substrand Code *',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: titleCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Substrand Title *',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: outcomeCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Learning Outcome',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: lessonsCtrl,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Target Lessons *',
                      ),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: dp.dangerSoftBg,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: dp.dangerBorder),
                        ),
                        child: Text(
                          error!,
                          style: TextStyle(
                            color: dp.danger,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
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
                onPressed: isSubmitting
                    ? null
                    : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: strandId.isEmpty || isSubmitting
                    ? null
                    : () async {
                        final code = codeCtrl.text.trim();
                        final title = titleCtrl.text.trim();
                        final parsedLessons = int.tryParse(
                          lessonsCtrl.text.trim(),
                        );
                        if (code.isEmpty || title.isEmpty) {
                          setDialogState(() {
                            error = 'Enter both a substrand code and title.';
                          });
                          return;
                        }
                        if (parsedLessons == null || parsedLessons <= 0) {
                          setDialogState(() {
                            error = 'Target lessons must be a positive number.';
                          });
                          return;
                        }
                        setDialogState(() {
                          isSubmitting = true;
                          error = null;
                        });
                        final strand = state.strands.firstWhere(
                          (s) => s.id == strandId,
                        );
                        await ref
                            .read(schoolEcsProvider.notifier)
                            .addSchemeSubstrand(
                              SchemeSubstrandEntity(
                                id: 'sub_${DateTime.now().millisecondsSinceEpoch}',
                                strandId: strand.id,
                                subjectId: strand.subjectId,
                                code: code,
                                title: title,
                                learningOutcome: outcomeCtrl.text.trim(),
                                targetLessons: parsedLessons,
                              ),
                            );
                        if (dialogCtx.mounted) {
                          Navigator.of(dialogCtx).pop();
                        }
                        if (context.mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.success,
                            message: 'Added substrand "$code: $title".',
                          );
                        }
                      },
                child: Text(isSubmitting ? 'Saving...' : 'Add Substrand'),
              ),
            ],
          );
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final user = ref.watch(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final ecs = ref.watch(schoolEcsProvider);
    final canEdit = role == PortalRole.admin || role == PortalRole.teacher;
    final teacherId =
        user?.teacherId ?? ecs.teachers.firstOrNull?.id ?? 'tch_amara';

    final visibleClassrooms = _selectedClassroomId == 'ALL'
        ? ecs.classrooms
        : ecs.classrooms.where((c) => c.id == _selectedClassroomId).toList();

    return ScholaPageContainer(
      children: [
        ScholaSectionHeader(
          title: 'Schemes of Work Database (Class-Connected)',
          subtitle:
              'Strands and Substrands are organized under specific Classes; Lesson Plans & Assessments inherit their class scheme.',
          actions: [
            if (canEdit) ...[
              OutlinedButton.icon(
                onPressed: () => _showStrandDialog(context, teacherId),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Register Strand'),
              ),
              FilledButton.icon(
                onPressed: ecs.strands.isEmpty
                    ? null
                    : () => _showSubstrandDialog(
                        context,
                        initialClassroomId: _selectedClassroomId == 'ALL'
                            ? null
                            : _selectedClassroomId,
                      ),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('Add Substrand'),
              ),
            ],
          ],
        ),
        const SizedBox(height: 16),
        ScholaCard(
          padding: const EdgeInsets.all(14),
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ScholaSegmentedSwitch<String>(
                selected: _selectedClassroomId,
                onChanged: (v) => setState(() => _selectedClassroomId = v),
                options: [
                  ScholaSegmentOption(
                    value: 'ALL',
                    label: 'All Classes (${ecs.strands.length})',
                  ),
                  ...ecs.classrooms.map((cls) {
                    final count = ecs.strands
                        .where((st) => st.classroomId == cls.id)
                        .length;
                    return ScholaSegmentOption(
                      value: cls.id,
                      label: '${cls.name} ($count)',
                    );
                  }),
                ],
              ),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 210),
                child: DropdownButtonFormField<String>(
                  key: ValueKey(('dd_48', _selectedSubjectId)),
                  initialValue: _selectedSubjectId,
                  isExpanded: true,
                  decoration: const InputDecoration(
                    labelText: 'Subject Filter',
                  ),
                  items: [
                    const DropdownMenuItem(
                      value: 'ALL',
                      child: Text(
                        'All Subjects',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ...ecs.subjects.map(
                      (s) => DropdownMenuItem(
                        value: s.id,
                        child: Text(s.name, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      setState(() {
                        _selectedSubjectId = v;
                      });
                    }
                  },
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (visibleClassrooms.isEmpty)
          const ScholaEmptyState(
            icon: Icons.school_outlined,
            title: 'No classrooms configured',
            message:
                'Add a classroom in School Setup before organizing schemes of work.',
          )
        else
          ...visibleClassrooms.asMap().entries.map((entry) {
            final index = entry.key;
            final classroom = entry.value;
            final classTeacher = ecs.teachers
                .where((t) => t.id == classroom.classTeacherId)
                .firstOrNull;
            final classStrands = ecs.strands.where((st) {
              final matchesClass = st.classroomId == classroom.id;
              final matchesSubj =
                  _selectedSubjectId == 'ALL' ||
                  st.subjectId == _selectedSubjectId;
              return matchesClass && matchesSubj;
            }).toList();

            return Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: ScholaCollapsibleSection(
                key: ValueKey((
                  'scheme_cls',
                  classroom.id,
                  _selectedClassroomId,
                )),
                icon: Icons.menu_book_outlined,
                title:
                    '${classroom.name} (${classroom.gradeLevel} · Room ${classroom.roomCode})',
                subtitle:
                    'Class Teacher: ${classTeacher?.name ?? 'Unassigned'}',
                badgeText: '${classStrands.length} Strands',
                initiallyExpanded: _selectedClassroomId != 'ALL' || index == 0,
                trailing: canEdit
                    ? OutlinedButton.icon(
                        onPressed: () => _showStrandDialog(
                          context,
                          teacherId,
                          initialClassroomId: classroom.id,
                        ),
                        icon: const Icon(Icons.add, size: 15),
                        label: Text('Add Strand'),
                      )
                    : null,
                child: classStrands.isEmpty
                    ? ScholaEmptyState(
                        icon: Icons.library_books_outlined,
                        title: 'No strands in ${classroom.name}',
                        message: _selectedSubjectId == 'ALL'
                            ? 'No curriculum strands are registered for this classroom yet.'
                            : 'No strands match the selected subject filter in this classroom.',
                        action: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: [
                            if (_selectedSubjectId != 'ALL')
                              OutlinedButton(
                                onPressed: () =>
                                    setState(() => _selectedSubjectId = 'ALL'),
                                child: const Text('Clear Subject Filter'),
                              ),
                            if (canEdit)
                              FilledButton.icon(
                                onPressed: () => _showStrandDialog(
                                  context,
                                  teacherId,
                                  initialClassroomId: classroom.id,
                                ),
                                icon: const Icon(Icons.add, size: 16),
                                label: const Text('Register Strand'),
                              ),
                          ],
                        ),
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: classStrands.map((strand) {
                          final subj = ecs.subjects
                              .where((s) => s.id == strand.subjectId)
                              .firstOrNull;
                          final children = ecs.substrands
                              .where((sub) => sub.strandId == strand.id)
                              .toList();
                          return ScholaCard(
                            margin: const EdgeInsets.only(bottom: 12),
                            padding: const EdgeInsets.all(14),
                            color: p.surfaceSubtle,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Row(
                                            children: [
                                              ScholaBadge(
                                                label: strand.term,
                                                foreground: p.primary,
                                                background: p.primarySoftBg,
                                                borderColor:
                                                    p.primarySoftBorder,
                                              ),
                                              const SizedBox(width: 8),
                                              Flexible(
                                                child: Text(
                                                  '${classroom.gradeLevel} · ${subj?.name ?? ''}',
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: p.textMuted,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ),
                                          const SizedBox(height: 6),
                                          Text(
                                            '${strand.code}: ${strand.title}',
                                            style: TextStyle(
                                              fontSize: 15,
                                              fontWeight: FontWeight.w700,
                                              color: p.textPrimary,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    if (canEdit) ...[
                                      const SizedBox(width: 8),
                                      TextButton(
                                        onPressed: () => _showSubstrandDialog(
                                          context,
                                          initialStrandId: strand.id,
                                          initialClassroomId: classroom.id,
                                        ),
                                        child: const Text('+ Add Substrand'),
                                      ),
                                    ],
                                  ],
                                ),
                                const Divider(height: 18),
                                if (children.isEmpty)
                                  Text(
                                    'No substrands added under this strand yet.',
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: p.textMuted,
                                    ),
                                  )
                                else
                                  ...children.map((sub) {
                                    final planCount = ecs.lessonPlans
                                        .where(
                                          (lp) =>
                                              lp.substrandId == sub.id &&
                                              lp.classroomId == classroom.id,
                                        )
                                        .length;
                                    final assessCount = ecs.assessments
                                        .where((a) => a.substrandId == sub.id)
                                        .length;
                                    return Padding(
                                      padding: const EdgeInsets.only(bottom: 8),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  '${sub.code}: ${sub.title}',
                                                  style: TextStyle(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w600,
                                                    color: p.textPrimary,
                                                  ),
                                                ),
                                                Text(
                                                  sub.learningOutcome,
                                                  style: TextStyle(
                                                    fontSize: 12,
                                                    color: p.textSecondary,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          ScholaBadge(
                                            label:
                                                '${sub.targetLessons} lessons · $planCount plans · $assessCount assessments',
                                            foreground: p.textSecondary,
                                            background: p.surfaceMuted,
                                            borderColor: p.border,
                                          ),
                                        ],
                                      ),
                                    );
                                  }),
                              ],
                            ),
                          );
                        }).toList(),
                      ),
              ),
            );
          }),
      ],
    );
  }
}
