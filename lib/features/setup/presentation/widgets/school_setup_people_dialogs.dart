import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/ecs/academic_year.dart';
import '../../../../core/ecs/csv_imports.dart';
import '../../../../core/ecs/ecs_providers.dart';
import '../../../../core/ecs/school_entity.dart';
import '../../../../core/ecs/uniqueness_engine.dart';
import '../../../../core/widgets/action_feedback.dart';
import '../../../../core/widgets/blocking_lottie_overlay.dart';
import '../../../../core/widgets/collision_confirm_dialogs.dart';
import '../../../../core/widgets/csv_import_dialog.dart';
import '../../../../core/widgets/unique_conflict_banner.dart';
import '../../../learners/domain/learner.dart';

Future<void> showExitLearnerFormDialog(
  BuildContext context,
  SchoolEcsState ecs,
  SchoolEcsNotifier notifier,
  LearnerEntity learner,
) async {
  var exitType = 'graduated';
  final yearCtrl = TextEditingController(text: ecs.activeAcademicYear);
  final reasonCtrl = TextEditingController();
  final destCtrl = TextEditingController();
  String? error;
  var isSubmitting = false;

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (modalCtx, setModalState) {
        final dp = modalCtx.schola;
        return AlertDialog(
          title: Text('Graduate or Transfer · ${learner.name}'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Moves ${learner.name} (${learner.admissionNo}) out of the active school roster into the year-partitioned cohort collection while preserving full CBE history.',
                    style: TextStyle(fontSize: 12, color: dp.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  ScholaSegmentedSwitch<String>(
                    compact: true,
                    selected: exitType,
                    onChanged: (v) => setModalState(() => exitType = v),
                    options: const [
                      ScholaSegmentOption(
                        value: 'graduated',
                        label: 'Graduated',
                      ),
                      ScholaSegmentOption(
                        value: 'transferred',
                        label: 'Transferred',
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: yearCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Cohort Year *',
                      hintText: 'e.g. 2026',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: reasonCtrl,
                    decoration: InputDecoration(
                      labelText: exitType == 'transferred'
                          ? 'Transfer Reason *'
                          : 'Graduation Note / Reason',
                      hintText: exitType == 'transferred'
                          ? 'e.g. Family relocation'
                          : 'e.g. Completed terminal grade',
                    ),
                  ),
                  if (exitType == 'transferred') ...[
                    const SizedBox(height: 10),
                    TextField(
                      controller: destCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Destination School',
                        hintText: 'Optional receiving school name',
                      ),
                    ),
                  ],
                  if (error != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      error!,
                      style: TextStyle(color: dp.danger, fontSize: 12),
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
              onPressed: isSubmitting
                  ? null
                  : () async {
                      final yr = yearCtrl.text.trim();
                      if (!isValidAcademicYearId(yr)) {
                        setModalState(
                          () => error =
                              'Enter a valid 4-digit cohort year (2000 to 2099).',
                        );
                        return;
                      }
                      if (exitType == 'transferred' &&
                          reasonCtrl.text.trim().isEmpty) {
                        setModalState(
                          () => error = 'Enter a transfer reason.',
                        );
                        return;
                      }
                      setModalState(() {
                        isSubmitting = true;
                        error = null;
                      });
                      if (exitType == 'graduated') {
                        await notifier.graduateLearner(
                          learnerId: learner.id,
                          year: yr,
                          reason: reasonCtrl.text.trim(),
                        );
                      } else {
                        await notifier.transferLearner(
                          learnerId: learner.id,
                          year: yr,
                          reason: reasonCtrl.text.trim(),
                          destinationSchool: destCtrl.text.trim(),
                        );
                      }
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (context.mounted) {
                        showActionSnackBar(
                          context,
                          kind: ActionFeedbackKind.success,
                          message: exitType == 'graduated'
                              ? '${learner.name} moved to exited_learners (Graduated $yr).'
                              : '${learner.name} moved to exited_learners (Transferred $yr).',
                        );
                      }
                    },
              child: Text(
                isSubmitting
                    ? 'Moving...'
                    : (exitType == 'graduated'
                          ? 'Mark Graduated'
                          : 'Mark Transferred'),
              ),
            ),
          ],
        );
      },
    ),
  );
}

void showTeacherFormDialog(
  BuildContext context,
  SchoolEcsState ecs,
  SchoolEcsNotifier notifier,
  TeacherEntity? existing,
) {
  final nameCtrl = TextEditingController(text: existing?.name ?? '');
  final emailCtrl = TextEditingController(text: existing?.email ?? '');
  final selectedSubjects = <String>{...?existing?.subjectIds};
  final initialClassroomId = ecs.classrooms
      .where((c) => c.classTeacherId == existing?.id)
      .firstOrNull
      ?.id;
  String? assignedClassroomId = initialClassroomId;
  String? error;
  UniqueConflict? serverConflict;
  var isSubmitting = false;

  showDialog<void>(
    context: context,
    builder: (ctx) => Consumer(
      builder: (_, ref, __) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
        final p = modalCtx.schola;
        final liveConflict = UniquenessRegistry.checkTeacherEmail(
          ref.read(schoolEcsProvider),
          emailCtrl.text,
          ignoreTeacherId: existing?.id,
        );
        final activeConflict = serverConflict ?? liveConflict;
        return AlertDialog(
          title: Text(existing == null ? 'Add Teacher' : 'Edit Teacher'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Teacher Name *',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: emailCtrl,
                    onChanged: (_) => setModalState(() {
                      serverConflict = null;
                      error = null;
                    }),
                    decoration: const InputDecoration(
                      labelText: 'Staff Email *',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    key: ValueKey(('dd_52', assignedClassroomId)),
                    initialValue: assignedClassroomId,
                    decoration: const InputDecoration(
                      labelText: 'Homeroom Class Teacher',
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('No Class Teacher Role'),
                      ),
                      ...ecs.classrooms.map(
                        (c) => DropdownMenuItem<String?>(
                          value: c.id,
                          child: Text(c.name),
                        ),
                      ),
                    ],
                    onChanged: (v) =>
                        setModalState(() => assignedClassroomId = v),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Subject Specialties',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: ecs.subjects.map((s) {
                      final isSelected = selectedSubjects.contains(s.id);
                      return Material(
                        color: isSelected ? p.primarySoftBg : p.surfaceSubtle,
                        borderRadius: BorderRadius.circular(8),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () {
                            setModalState(() {
                              if (isSelected) {
                                selectedSubjects.remove(s.id);
                              } else {
                                selectedSubjects.add(s.id);
                              }
                            });
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 6,
                            ),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isSelected
                                    ? p.primarySoftBorder
                                    : p.border,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (isSelected) ...[
                                  Icon(
                                    Icons.check,
                                    size: 13,
                                    color: p.primary,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Text(
                                  s.name,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: isSelected
                                        ? p.primary
                                        : p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                  if (activeConflict != null) ...[
                    const SizedBox(height: 10),
                    UniqueConflictBanner(
                      conflict: activeConflict,
                      busy: isSubmitting,
                      restoreLabel: 'Restore Archived Teacher',
                      onRestoreArchived: activeConflict.isArchived
                          ? () async {
                              setModalState(() => isSubmitting = true);
                              final restoreErr = await notifier
                                  .restoreTeacher(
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
                        color: p.dangerSoftBg,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.dangerBorder),
                      ),
                      child: Text(
                        error!,
                        style: TextStyle(
                          color: p.danger,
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
                      final name = nameCtrl.text.trim();
                      final email = emailCtrl.text.trim();
                      if (name.isEmpty || !email.contains('@')) {
                        setModalState(() {
                          error =
                              'Enter the teacher name and a valid staff email address.';
                        });
                        return;
                      }
                      var homeroomDecision = const HomeroomCollisionDecision(
                        confirmed: true,
                        reassignFromOtherClassrooms: false,
                      );
                      final homeroomChanged =
                          assignedClassroomId != initialClassroomId;
                      if (homeroomChanged) {
                        if (assignedClassroomId != null) {
                          homeroomDecision =
                              await confirmHomeroomReassignment(
                                context: ctx,
                                ecs: ref.read(schoolEcsProvider),
                                targetClassroomId: assignedClassroomId!,
                                nextTeacherId:
                                    existing?.id ?? '__pending_teacher__',
                                nextTeacherName: name,
                              );
                          if (!homeroomDecision.confirmed) {
                            return;
                          }
                        } else if (initialClassroomId != null) {
                          homeroomDecision =
                              await confirmHomeroomReassignment(
                                context: ctx,
                                ecs: ref.read(schoolEcsProvider),
                                targetClassroomId: initialClassroomId,
                                nextTeacherId: null,
                              );
                          if (!homeroomDecision.confirmed) {
                            return;
                          }
                        }
                      }
                      if (!ctx.mounted) {
                        return;
                      }
                      setModalState(() {
                        isSubmitting = true;
                        error = null;
                        serverConflict = null;
                      });
                      final teacher = TeacherEntity(
                        id:
                            existing?.id ??
                            'tch_${DateTime.now().millisecondsSinceEpoch}',
                        name: name,
                        email: email,
                        subjectIds: selectedSubjects.toList(),
                      );
                      final conflict = await notifier.upsertTeacher(teacher);
                      if (conflict != null) {
                        if (ctx.mounted) {
                          setModalState(() {
                            isSubmitting = false;
                            serverConflict = conflict;
                          });
                        }
                        return;
                      }
                      if (homeroomChanged) {
                        if (assignedClassroomId != null) {
                          await notifier.assignClassTeacher(
                            classroomId: assignedClassroomId!,
                            teacherId: teacher.id,
                            reassignFromOtherClassrooms:
                                homeroomDecision.reassignFromOtherClassrooms,
                          );
                        } else if (initialClassroomId != null) {
                          await notifier.assignClassTeacher(
                            classroomId: initialClassroomId,
                            teacherId: null,
                          );
                        }
                      }
                      if (ctx.mounted) {
                        Navigator.pop(ctx);
                      }
                      if (context.mounted) {
                        showActionSnackBar(
                          context,
                          kind: ActionFeedbackKind.success,
                          message: 'Teacher "${teacher.name}" saved.',
                        );
                      }
                    },
              child: Text(isSubmitting ? 'Saving...' : 'Save Teacher'),
            ),
          ],
        );
        },
      ),
    ),
  );
}

void showLearnerFormDialog(
  BuildContext context,
  SchoolEcsState ecs,
  SchoolEcsNotifier notifier,
  LearnerEntity? existing,
) {
  if (ecs.classrooms.isEmpty) {
    showActionSnackBar(
      context,
      kind: ActionFeedbackKind.warning,
      message:
          'Please create at least one classroom before enrolling learners.',
    );
    return;
  }
  final nameCtrl = TextEditingController(text: existing?.name ?? '');
  final previewAutoAdm = existing == null
      ? notifier.generateNextAdmissionNo()
      : existing.admissionNo;
  final admCtrl = TextEditingController(
    text: existing?.admissionNo ?? '',
  );
  var selectedClassId = existing?.classroomId ?? ecs.classrooms.first.id;
  String? selectedLocationId = existing?.locationId;
  final parentCtrl = TextEditingController(text: existing?.parentName ?? '');
  final emailCtrl = TextEditingController(text: existing?.parentEmail ?? '');
  final phoneCtrl = TextEditingController(
    text: existing?.guardianPhone ?? '+254 7',
  );
  String? error;
  UniqueConflict? serverConflict;
  var isSubmitting = false;

  showDialog<void>(
    context: context,
    builder: (ctx) => Consumer(
      builder: (_, ref, __) => StatefulBuilder(
        builder: (modalCtx, setModalState) {
        final dp = modalCtx.schola;
        final typedAdm = normalizeAdmissionNo(admCtrl.text);
        final liveConflict = typedAdm.isEmpty
            ? null
            : UniquenessRegistry.checkLearnerAdm(
                ref.read(schoolEcsProvider),
                typedAdm,
                ignoreLearnerId: existing?.id,
              );
        final activeConflict = serverConflict ?? liveConflict;
        return AlertDialog(
          title: Text(
            existing == null ? 'Add New Learner' : 'Edit Learner',
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Full Name *',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: admCtrl,
                    onChanged: (_) => setModalState(() {
                      serverConflict = null;
                      error = null;
                    }),
                    decoration: InputDecoration(
                      labelText: 'Admission Number (Optional)',
                      hintText: existing == null
                          ? 'Leave empty to create automatically'
                          : null,
                      helperText: existing == null
                          ? 'If left empty, we will use $previewAutoAdm'
                          : 'Leave empty to keep ${existing.admissionNo}',
                    ),
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    key: ValueKey(('dd_53', selectedClassId)),
                    initialValue: selectedClassId,
                    decoration: const InputDecoration(
                      labelText: 'Class / Stream',
                    ),
                    items: ecs.classrooms
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.id,
                            child: Text(c.name),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) {
                        setModalState(() => selectedClassId = v);
                      }
                    },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String?>(
                    key: ValueKey(('dd_54', selectedLocationId)),
                    initialValue: selectedLocationId,
                    decoration: const InputDecoration(
                      labelText: 'Home Area / Bus Route',
                    ),
                    items: [
                      const DropdownMenuItem<String?>(
                        value: null,
                        child: Text('No Route Selected'),
                      ),
                      ...ecs.locations.map(
                        (loc) => DropdownMenuItem<String?>(
                          value: loc.id,
                          child: Text(loc.name),
                        ),
                      ),
                    ],
                    onChanged: (v) =>
                        setModalState(() => selectedLocationId = v),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: parentCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Parent / Guardian Name *',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: emailCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Parent Email',
                    ),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: phoneCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Parent Phone',
                    ),
                  ),
                  if (activeConflict != null) ...[
                    const SizedBox(height: 10),
                    UniqueConflictBanner(
                      conflict: activeConflict,
                      busy: isSubmitting,
                      restoreLabel:
                          ecs.findExitedLearnerById(
                                activeConflict.conflictingEntityId,
                              ) !=
                              null
                          ? 'Re-enroll Learner'
                          : 'Restore Archived Learner',
                      onRestoreArchived: activeConflict.isArchived
                          ? () async {
                              setModalState(() => isSubmitting = true);
                              final isExited =
                                  ecs.findExitedLearnerById(
                                    activeConflict.conflictingEntityId,
                                  ) !=
                                  null;
                              final restoreErr = isExited
                                  ? await notifier
                                        .restoreExitedLearnerToActive(
                                          learnerId: activeConflict
                                              .conflictingEntityId,
                                        )
                                  : await notifier.restoreLearner(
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
                                  message: isExited
                                      ? 'Re-enrolled ${activeConflict.ownerLabel} to active learners.'
                                      : 'Restored ${activeConflict.ownerLabel} from archive.',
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
                      final name = nameCtrl.text.trim();
                      final rawAdm = normalizeAdmissionNo(admCtrl.text);
                      final parent = parentCtrl.text.trim();
                      if (name.isEmpty || parent.isEmpty) {
                        setModalState(() {
                          error =
                              'Enter the learner name and parent / guardian name.';
                        });
                        return;
                      }
                      final finalAdm = rawAdm.isNotEmpty
                          ? rawAdm
                          : (existing?.admissionNo ??
                                notifier.generateNextAdmissionNo());
                      setModalState(() {
                        isSubmitting = true;
                        error = null;
                        serverConflict = null;
                      });
                      final learner = LearnerEntity(
                        id:
                            existing?.id ??
                            'lrn_${DateTime.now().millisecondsSinceEpoch}',
                        name: name,
                        admissionNo: finalAdm,
                        classroomId: selectedClassId,
                        locationId: selectedLocationId,
                        parentName: parent,
                        parentEmail: emailCtrl.text.trim().isEmpty
                            ? 'parent@school.org'
                            : emailCtrl.text.trim(),
                        guardianPhone: phoneCtrl.text.trim(),
                        registeredAt:
                            existing?.registeredAt ??
                            DateTime.now().toIso8601String().substring(0, 10),
                        enrollmentStatus:
                            existing?.enrollmentStatus ?? 'Active',
                        internalHealthNote:
                            existing?.internalHealthNote ?? '',
                        customFields: existing?.customFields ?? const {},
                      );
                      final conflict = await notifier.upsertLearner(learner);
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
                          message: existing == null
                              ? 'Added "${learner.name}" (Adm No: ${learner.admissionNo}).'
                              : 'Saved changes for "${learner.name}".',
                        );
                      }
                    },
              child: Text(
                isSubmitting
                    ? 'Saving...'
                    : (existing == null ? 'Add Learner' : 'Save Changes'),
              ),
            ),
          ],
        );
        },
      ),
    ),
  );
}

Future<void> showSetupLearnerCsvImportDialog(
  BuildContext context,
  WidgetRef ref,
  SchoolEcsState ecs,
  SchoolEcsNotifier notifier,
) async {
  if (ecs.classrooms.isEmpty) {
    showActionSnackBar(
      context,
      kind: ActionFeedbackKind.warning,
      message: 'Create classrooms first before importing learners.',
    );
    return;
  }
  await UiBlockingController.instance.run(
    () => notifier.ensureAdmissionNoSourcesLoaded(forceRefresh: true),
    message: 'Checking existing admission numbers...',
  );
  if (!context.mounted) return;
  final refreshedEcs = ref.read(schoolEcsProvider);
  final hasActiveLearners = refreshedEcs.activeLearners.isNotEmpty;
  final prefilled = hasActiveLearners
      ? buildLearnerRosterExportCsv(refreshedEcs)
      : buildLearnerEntryTemplateCsv(refreshedEcs);
  await showSpreadsheetImportDialog(
    context: context,
    title: 'Import Learners Roster (Excel / CSV / Paste)',
    subtitle:
        'Upload a CSV/TSV file or paste rows from Microsoft Excel / Google Sheets. Duplicate admission numbers and archived records are highlighted before saving. To fix existing learner names, emails, or tel/phone numbers, choose "Update Existing".',
    requiredColumns: const ['admission_no', 'name'],
    optionalColumns: const [
      'classroom',
      'parent_name (Parent/Guardian)',
      'parent_email',
      'guardian_phone (Tel / Phone / Mobile)',
      'registered_at (Registered)',
      'status',
    ],
    normalizationNote:
        'Tip: Existing learners match by admission number (ignoring spaces, dashes, and letter case). Blank or omitted optional columns keep the learner\'s existing saved value, while non-empty cells replace it. Format phone columns as Text in Excel so leading zeros are preserved.',
    noun: 'learner',
    templateCsv: learnerCsvTemplate,
    templateFileName: 'learners-roster-template.csv',
    prefilledTemplateCsv: prefilled != learnerCsvTemplate ? prefilled : null,
    prefilledTemplateFileName: hasActiveLearners
        ? 'current-learners-roster.csv'
        : 'learners-school-template.csv',
    referenceState: refreshedEcs,
    referenceFocusTemplateId: 'learners',
    supportsConflictResolution: true,
    conflictSkipHint:
        'Existing learners matched by admission number will be left unchanged. Switch to "Update Existing" above to replace their name, parent/guardian, email, tel/phone, class, date, or status.',
    conflictUpdateHint:
        'Existing learners matched by admission number will have their details replaced with every non-empty value from your spreadsheet. Omitted or blank optional columns keep their current saved values.',
    onPreviewWithMode: (rawText, mode) {
      final latestEcs = ref.read(schoolEcsProvider);
      final plan = planLearnerImport(
        latestEcs,
        rawText,
        fallbackClassroomId: latestEcs.classrooms.firstOrNull?.id,
        conflictMode: mode,
      );
      final previewWarnings = [
        ...plan.warnings,
        if (mode == ImportConflictMode.skip && plan.skippedConflictsCount > 0)
          '${plan.skippedConflictsCount} existing learner(s) are currently skipped. Switch "Existing Record Handling" above to "Update Existing" to replace their details.',
      ];
      return SpreadsheetPreviewSummary(
        validCount: plan.learners.length,
        errors: plan.errors,
        warnings: previewWarnings,
        conflicts: plan.conflicts,
        metrics: [
          SpreadsheetMetric(
            label: 'New Enrollments',
            value: '${plan.newCount}',
            tone: SpreadsheetMetricTone.success,
          ),
          SpreadsheetMetric(
            label: 'Will Update',
            value: '${plan.updatedCount}',
            tone: SpreadsheetMetricTone.primary,
          ),
          if (plan.unchangedCount > 0)
            SpreadsheetMetric(
              label: 'Unchanged',
              value: '${plan.unchangedCount}',
              tone: SpreadsheetMetricTone.neutral,
            ),
          if (plan.skippedConflictsCount > 0)
            SpreadsheetMetric(
              label: 'Skipped Existing',
              value: '${plan.skippedConflictsCount}',
              tone: SpreadsheetMetricTone.warning,
            ),
        ],
        sampleLines: [
          for (final l in plan.learners.take(4))
            '${l.admissionNo} · ${l.name} · ${l.parentName} · Tel: ${l.guardianPhone.isEmpty ? '-' : l.guardianPhone}',
        ],
      );
    },
    onImportWithMode: (rawText, mode) async {
      await notifier.ensureAdmissionNoSourcesLoaded(forceRefresh: true);
      final latestEcs = ref.read(schoolEcsProvider);
      final plan = planLearnerImport(
        latestEcs,
        rawText,
        fallbackClassroomId: latestEcs.classrooms.firstOrNull?.id,
        conflictMode: mode,
      );
      if (plan.learners.isEmpty) {
        final msg = plan.skippedConflictsCount > 0
            ? 'No learners saved: ${plan.skippedConflictsCount} existing learner(s) skipped. Switch to "Update Existing" to replace their details.'
            : 'No valid learner rows to save.';
        return CsvImportOutcome(0, plan.errors, summaryMessage: msg);
      }
      final result = await notifier.upsertLearnersGuarded(plan.learners);
      final allErrors = [...plan.errors, ...result.blockedConflicts];
      final parts = <String>[
        if (result.createdCount > 0) '${result.createdCount} added',
        if (result.updatedCount > 0) '${result.updatedCount} updated',
        if (plan.skippedConflictsCount > 0)
          '${plan.skippedConflictsCount} existing skipped',
        if (result.blockedConflicts.isNotEmpty)
          '${result.blockedConflicts.length} duplicate(s) blocked',
      ];
      final summary = parts.isEmpty
          ? 'Saved ${result.savedCount} learner(s).'
          : 'Saved ${result.savedCount} learner(s) (${parts.join(', ')}).';
      if (context.mounted) {
        final blockedCount = result.blockedConflicts.length;
        showActionSnackBar(
          context,
          kind: blockedCount > 0 || result.savedCount == 0
              ? ActionFeedbackKind.warning
              : ActionFeedbackKind.success,
          message: summary,
        );
      }
      return CsvImportOutcome(
        result.savedCount,
        allErrors,
        summaryMessage: summary,
      );
    },
  );
}
