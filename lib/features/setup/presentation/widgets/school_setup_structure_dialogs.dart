import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/ecs/academic_year.dart';
import '../../../../core/ecs/ecs_providers.dart';
import '../../../../core/ecs/school_entity.dart';
import '../../../../core/ecs/uniqueness_engine.dart';
import '../../../../core/widgets/action_feedback.dart';
import '../../../../core/widgets/unique_conflict_banner.dart';

void showAcademicYearFormDialog(
  BuildContext context,
  SchoolEcsNotifier notifier,
  AcademicYearEntity? existing,
) {
  final yearCtrl = TextEditingController(text: existing?.year ?? '2027');
  final labelCtrl = TextEditingController(text: existing?.label ?? '');
  var selectedStatus = existing?.status ?? AcademicYearStatus.planned;
  var selectedTerm = existing?.activeTerm ?? 'Term 1';
  var switchViewing = existing == null;
  String? error;
  var isSaving = false;

  showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (modalCtx, setModalState) {
        final dp = modalCtx.schola;
        return AlertDialog(
          title: Text(
            existing == null
                ? 'Create Academic Year'
                : 'Edit Academic Year (${existing.year})',
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: yearCtrl,
                    enabled: existing == null,
                    decoration: const InputDecoration(
                      labelText: '4-Digit Academic Year * (e.g. 2027)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: labelCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Display Label (e.g. Academic Year 2027)',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<AcademicYearStatus>(
                    key: ValueKey(('yr_status', selectedStatus)),
                    initialValue: selectedStatus,
                    decoration: const InputDecoration(
                      labelText: 'Lifecycle Status',
                    ),
                    items: AcademicYearStatus.values
                        .map(
                          (s) => DropdownMenuItem<AcademicYearStatus>(
                            value: s,
                            child: Text(s.label),
                          ),
                        )
                        .toList(),
                    onChanged: isSaving
                        ? null
                        : (val) {
                            if (val != null) {
                              setModalState(() => selectedStatus = val);
                            }
                          },
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    key: ValueKey(('yr_term', selectedTerm)),
                    initialValue:
                        const [
                          'Term 1',
                          'Term 2',
                          'Term 3',
                        ].contains(selectedTerm)
                        ? selectedTerm
                        : 'Term 1',
                    decoration: const InputDecoration(
                      labelText: 'Default Term',
                    ),
                    items: const ['Term 1', 'Term 2', 'Term 3']
                        .map(
                          (t) => DropdownMenuItem<String>(
                            value: t,
                            child: Text(t),
                          ),
                        )
                        .toList(),
                    onChanged: isSaving
                        ? null
                        : (val) {
                            if (val != null) {
                              setModalState(() => selectedTerm = val);
                            }
                          },
                  ),
                  const SizedBox(height: 8),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    value: switchViewing,
                    title: const Text(
                      'Switch workspace to this year after saving',
                      style: TextStyle(fontSize: 12.5),
                    ),
                    onChanged: isSaving
                        ? null
                        : (v) =>
                              setModalState(() => switchViewing = v ?? false),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 8),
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
              onPressed: isSaving ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: isSaving
                  ? null
                  : () async {
                      final yearText = yearCtrl.text.trim();
                      if (!isValidAcademicYearId(yearText)) {
                        setModalState(() {
                          error =
                              'Enter a valid 4-digit year between 2000 and 2099.';
                        });
                        return;
                      }
                      setModalState(() {
                        isSaving = true;
                        error = null;
                      });
                      final err = await notifier.upsertAcademicYear(
                        AcademicYearEntity(
                          year: yearText,
                          label: labelCtrl.text.trim().isEmpty
                              ? 'Academic Year $yearText'
                              : labelCtrl.text.trim(),
                          status: selectedStatus,
                          activeTerm: selectedTerm,
                        ),
                        setAsActive: switchViewing,
                      );
                      if (err != null) {
                        if (ctx.mounted) {
                          setModalState(() {
                            isSaving = false;
                            error = err;
                          });
                        }
                        return;
                      }
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (context.mounted) {
                        showActionSnackBar(
                          context,
                          kind: ActionFeedbackKind.success,
                          message: 'Academic Year $yearText saved.',
                        );
                      }
                    },
              child: Text(isSaving ? 'Saving...' : 'Save Year'),
            ),
          ],
        );
      },
    ),
  );
}

void showSubjectFormDialog(
  BuildContext context,
  SchoolEcsNotifier notifier,
  SubjectEntity? existing,
) {
  final codeCtrl = TextEditingController(text: existing?.code ?? '');
  final nameCtrl = TextEditingController(text: existing?.name ?? '');
  String? error;
  UniqueConflict? serverConflict;
  var isSubmitting = false;

  showDialog<void>(
    context: context,
    builder: (ctx) => Consumer(
      builder: (_, ref, __) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
        final dp = modalCtx.schola;
        final liveEcs = ref.read(schoolEcsProvider);
        final liveConflict = UniquenessRegistry.checkSubject(
          liveEcs,
          code: codeCtrl.text,
          name: nameCtrl.text,
          ignoreSubjectId: existing?.id,
        );
        final activeConflict = serverConflict ?? liveConflict;
        final blocksSave =
            activeConflict != null && !activeConflict.isSecondaryWarning;
        return AlertDialog(
          title: Text(existing == null ? 'Add Subject' : 'Edit Subject'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: codeCtrl,
                  onChanged: (_) => setModalState(() {
                    serverConflict = null;
                    error = null;
                  }),
                  decoration: const InputDecoration(
                    labelText: 'Subject Code * (e.g. MATH, KISW)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  onChanged: (_) => setModalState(() {
                    serverConflict = null;
                    error = null;
                  }),
                  decoration: const InputDecoration(
                    labelText: 'Subject Name * (e.g. Mathematics)',
                  ),
                ),
                if (activeConflict != null) ...[
                  const SizedBox(height: 10),
                  UniqueConflictBanner(
                    conflict: activeConflict,
                    busy: isSubmitting,
                    restoreLabel: 'Restore Archived Subject',
                    onRestoreArchived: activeConflict.isArchived
                        ? () async {
                            setModalState(() => isSubmitting = true);
                            final restoreErr = await notifier.restoreSubject(
                              activeConflict.conflictingEntityId,
                            );
                            if (restoreErr != null) {
                              if (ctx.mounted) {
                                setModalState(() {
                                  isSubmitting = false;
                                  serverConflict = restoreErr;
                                });
                              }
                              return;
                            }
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (context.mounted) {
                              showActionSnackBar(
                                context,
                                kind: ActionFeedbackKind.success,
                                message:
                                    'Restored ${activeConflict.ownerLabel} from archive.',
                              );
                            }
                          }
                        : null,
                  ),
                ],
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
          actions: [
            TextButton(
              onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: isSubmitting || blocksSave
                  ? null
                  : () async {
                      final code = codeCtrl.text.trim().toUpperCase();
                      final name = nameCtrl.text.trim();
                      if (code.isEmpty || name.isEmpty) {
                        setModalState(() {
                          error =
                              'Enter both a subject code and subject name.';
                        });
                        return;
                      }
                      setModalState(() {
                        isSubmitting = true;
                        error = null;
                        serverConflict = null;
                      });
                      final subj = SubjectEntity(
                        id:
                            existing?.id ??
                            'sub_${DateTime.now().millisecondsSinceEpoch}',
                        code: code,
                        name: name,
                      );
                      final conflict = await notifier.upsertSubject(subj);
                      if (conflict != null) {
                        if (ctx.mounted) {
                          setModalState(() {
                            isSubmitting = false;
                            serverConflict = conflict;
                          });
                        }
                        return;
                      }
                      if (ctx.mounted) {
                        Navigator.pop(ctx);
                      }
                      if (context.mounted) {
                        showActionSnackBar(
                          context,
                          kind: ActionFeedbackKind.success,
                          message: 'Subject "${subj.name}" saved.',
                        );
                      }
                    },
              child: Text(isSubmitting ? 'Saving...' : 'Save Subject'),
            ),
          ],
        );
        },
      ),
    ),
  );
}

void showClassroomFormDialog(
  BuildContext context,
  SchoolEcsNotifier notifier,
  ClassroomEntity? existing, {
  String? presetGrade,
}) {
  final initialNormalized = normalizeGradeLevel(
    existing?.gradeLevel ?? presetGrade ?? 'Creche',
  );
  String selectedGrade = isValidStaticGradeLevel(initialNormalized)
      ? initialNormalized
      : 'Creche';
  final streamCtrl = TextEditingController(
    text: existing != null ? extractStreamName(existing) : '',
  );
  final roomCtrl = TextEditingController(text: existing?.roomCode ?? 'B2-01');
  String? error;
  UniqueConflict? serverConflict;
  var isSubmitting = false;

  showDialog<void>(
    context: context,
    builder: (ctx) => Consumer(
      builder: (_, ref, __) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
        final dp = modalCtx.schola;
        final streamText = streamCtrl.text.trim();
        final previewLabel = formatClassroomStreamName(
          selectedGrade,
          streamText.isEmpty ? 'Stream' : streamText,
        );
        final liveConflict = UniquenessRegistry.checkClassroom(
          ref.read(schoolEcsProvider),
          gradeLevel: selectedGrade,
          streamOrName: streamText,
          ignoreClassroomId: existing?.id,
        );
        final activeConflict = serverConflict ?? liveConflict;
        return AlertDialog(
          title: Text(
            existing == null ? 'Add Class Stream' : 'Edit Class Stream',
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    key: ValueKey(('cls_grade', selectedGrade)),
                    initialValue: selectedGrade,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Static Class / Grade Level *',
                    ),
                    items: staticGradeLevels
                        .map(
                          (g) => DropdownMenuItem<String>(
                            value: g.label,
                            child: Text(
                              '${g.label} (${g.band})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: isSubmitting
                        ? null
                        : (val) {
                            if (val != null) {
                              setModalState(() {
                                selectedGrade = val;
                                serverConflict = null;
                                error = null;
                              });
                            }
                          },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: streamCtrl,
                    onChanged: (_) => setModalState(() {
                      serverConflict = null;
                      error = null;
                    }),
                    decoration: const InputDecoration(
                      labelText:
                          'Stream Name / Label * (e.g. Lions, R, Acacia)',
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Class label preview: $previewLabel',
                    style: TextStyle(fontSize: 11.5, color: dp.textMuted),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: roomCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Home Room Code * (e.g. B2-04)',
                    ),
                  ),
                  if (activeConflict != null) ...[
                    const SizedBox(height: 10),
                    UniqueConflictBanner(
                      conflict: activeConflict,
                      busy: isSubmitting,
                      restoreLabel: 'Restore Archived Stream',
                      onRestoreArchived: activeConflict.isArchived
                          ? () async {
                              setModalState(() => isSubmitting = true);
                              final restoreErr = await notifier
                                  .restoreClassroom(
                                    activeConflict.conflictingEntityId,
                                  );
                              if (restoreErr != null) {
                                if (ctx.mounted) {
                                  setModalState(() {
                                    isSubmitting = false;
                                    serverConflict = restoreErr;
                                  });
                                }
                                return;
                              }
                              if (ctx.mounted) Navigator.pop(ctx);
                              if (context.mounted) {
                                showActionSnackBar(
                                  context,
                                  kind: ActionFeedbackKind.success,
                                  message:
                                      'Restored ${activeConflict.ownerLabel} from archive.',
                                );
                              }
                            }
                          : null,
                    ),
                  ],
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
              onPressed: isSubmitting ? null : () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: isSubmitting || liveConflict != null
                  ? null
                  : () async {
                      final stream = streamCtrl.text.trim();
                      final room = roomCtrl.text.trim();
                      if (stream.isEmpty || room.isEmpty) {
                        setModalState(() {
                          error =
                              'Enter a stream name/label (e.g. Lions, R) and room code.';
                        });
                        return;
                      }
                      setModalState(() {
                        isSubmitting = true;
                        error = null;
                        serverConflict = null;
                      });
                      final cls = ClassroomEntity(
                        id:
                            existing?.id ??
                            'cls_${DateTime.now().millisecondsSinceEpoch}',
                        name: formatClassroomStreamName(
                          selectedGrade,
                          stream,
                        ),
                        gradeLevel: selectedGrade,
                        streamName: stream,
                        roomCode: room,
                        classTeacherId: existing?.classTeacherId,
                      );
                      final err = await notifier.upsertClassroom(cls);
                      if (err != null) {
                        if (ctx.mounted) {
                          setModalState(() {
                            isSubmitting = false;
                            error = err;
                          });
                        }
                        return;
                      }
                      if (ctx.mounted) {
                        Navigator.pop(ctx);
                      }
                      if (context.mounted) {
                        showActionSnackBar(
                          context,
                          kind: ActionFeedbackKind.success,
                          message: 'Stream "${cls.name}" saved.',
                        );
                      }
                    },
              child: Text(isSubmitting ? 'Saving...' : 'Save Stream'),
            ),
          ],
        );
        },
      ),
    ),
  );
}

