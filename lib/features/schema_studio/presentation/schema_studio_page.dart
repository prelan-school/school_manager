import 'dart:math' show Random;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../app/app_theme.dart';
import '../../../core/ecs/csv_imports.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/utils/auth_errors.dart';
import '../../../core/widgets/csv_import_dialog.dart';
import '../../../core/widgets/data_entry_templates_dialog.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/uniqueness_engine.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../../core/widgets/lottie_loading_widgets.dart';
import '../../../core/widgets/unique_conflict_banner.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../../auth/domain/auth_user.dart';

/// `fields` = custom fields & learner page layout; `users` = register staff,
/// parents and admins and link guardians to learners ("Staff & Guardian Access").
enum SchemaStudioView { fields, users }

String _entityTypeLabel(EntityType type) => switch (type) {
      EntityType.learner => 'Learner Profile',
      EntityType.diaryEntry => 'Diary Entry',
      EntityType.schemeStrand => 'Scheme Strand',
      EntityType.schemeSubstrand => 'Scheme Substrand',
      EntityType.assessmentEntry => 'Assessment Entry',
      EntityType.lessonPlan => 'Lesson Plan',
      EntityType.timetableSlot => 'Timetable Slot',
      EntityType.scheduleDay => 'Schedule Day',
      EntityType.attendanceRecord => 'Attendance Record',
      EntityType.location => 'Catchment Zone',
    };

String _fieldTypeLabel(DynamicFieldType type) => switch (type) {
      DynamicFieldType.text => 'Text',
      DynamicFieldType.number => 'Number',
      DynamicFieldType.boolean => 'Yes / No',
      DynamicFieldType.select => 'Dropdown Choice',
      DynamicFieldType.date => 'Date',
    };

class SchemaStudioPage extends ConsumerStatefulWidget {
  const SchemaStudioPage({super.key, this.view = SchemaStudioView.fields});

  final SchemaStudioView view;

  @override
  ConsumerState<SchemaStudioPage> createState() => _SchemaStudioPageState();
}

class _SchemaStudioPageState extends ConsumerState<SchemaStudioPage> {
  EntityType? _filterEntityType;
  bool _showArchived = false;
  bool _initialLoading = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadSchemaStudioData();
    });
  }

  Future<void> _loadSchemaStudioData() async {
    try {
      await ref.read(schoolEcsProvider.notifier).ensureCatalogLoaded();
    } finally {
      if (mounted) {
        setState(() => _initialLoading = false);
      }
    }
  }

  Future<void> _importStaff() async {
    final firebaseReady = ref.read(firebaseReadyProvider);
    final notifier = ref.read(schoolEcsProvider.notifier);
    final initialEcs = ref.read(schoolEcsProvider);
    final prefilled = buildStaffEntryTemplateCsv(initialEcs);
    await showCsvImportDialog(
      context: context,
      title: 'Import Teachers (CSV)',
      subtitle: firebaseReady
          ? 'Columns: name, email; optional: subjects (separate several with ;). Each teacher is registered and emailed a link to set their password.'
          : 'Columns: name, email; optional: subjects (separate several with ;). Offline mode: teacher records are created without sending emails.',
      noun: 'teacher',
      templateCsv: staffCsvTemplate,
      templateFileName: 'teachers-template.csv',
      prefilledTemplateCsv: prefilled != staffCsvTemplate ? prefilled : null,
      prefilledTemplateFileName: 'teachers-school-subjects-template.csv',
      referenceState: initialEcs,
      referenceFocusTemplateId: 'staff',
      onImport: (csv) async {
        final ecs = ref.read(schoolEcsProvider);
        final existing = (ref.read(allUsersStreamProvider).value ?? const [])
            .map((u) => u.email)
            .toSet();
        final plan = planStaffImport(ecs, csv, existingEmails: existing);
        final errors = [...plan.errors];
        var imported = 0;
        final repo = firebaseReady
            ? FirebaseAuthRepository(
                ref.read(activeFirebaseAuthProvider),
                ref.read(activeFirestoreProvider),
              )
            : null;
        for (final row in plan.rows) {
          final t = row.teacher;
          try {
            if (repo != null) {
              // Creates the login, writes the user record and emails the
              // password-setup link (sendResetLink defaults to true).
              final res = await repo.registerInvitedUserByAdmin(
                email: t.email,
                displayName: t.name,
                role: PortalRole.teacher,
                teacherId: t.id,
                linkedLearnerIds: const [],
                starterPassword: _generateOneTimePassword(),
              );
              if (res.linkError != null) {
                errors.add('${t.email}: registered, but the setup email failed (${res.linkError}). Use the reset-link button on their row.');
              }
            }
            final conflict = await notifier.upsertTeacher(t);
            if (conflict != null) {
              errors.add('${t.email}: ${conflict.message}');
            } else {
              imported++;
            }
          } catch (e) {
            errors.add('${t.email}: $e');
          }
        }
        return CsvImportOutcome(imported, errors);
      },
    );
  }

  Future<void> _openUserLinkDialog({AuthUser? existing}) async {
    final ecs = ref.read(schoolEcsProvider);
    final firebaseReady = ref.read(firebaseReadyProvider);
    final emailCtrl = TextEditingController(text: existing?.email ?? '');
    final nameCtrl = TextEditingController(text: existing?.displayName ?? '');
    final starterPassCtrl = TextEditingController(text: defaultSeedPassword);
    var obscureStarterPass = false;
    var role = existing?.role ?? PortalRole.parent;
    var teacherId =
        existing?.teacherId ?? ecs.teachers.firstOrNull?.id ?? 'tch_amara';
    final linkedIds =
        Set<String>.from(existing?.linkedLearnerIds ?? const <String>[]);
    String? error;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final p = ctx.schola;
          return AlertDialog(
            title: Text(
              existing == null
                  ? 'Register Teacher or Parent'
                  : 'Edit User & Guardian Links',
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: emailCtrl,
                      enabled: existing == null,
                      decoration: const InputDecoration(
                        labelText: 'Email Address *',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Display Name *',
                      ),
                    ),
                    if (existing == null && firebaseReady) ...[
                      const SizedBox(height: 12),
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.mail_outline,
                              size: 18, color: p.textSecondary),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'No password needed. As soon as you register this account, a link is emailed to the address above (like a password-reset email) so they can set their own password and start using their role.',
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (existing == null && !firebaseReady) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: starterPassCtrl,
                        obscureText: obscureStarterPass,
                        decoration: InputDecoration(
                          labelText: 'Temporary Password *',
                          helperText:
                              'Share this temporary password for initial sign-in; the user can change it inside the app.',
                          helperMaxLines: 2,
                          suffixIcon: IconButton(
                            icon: Icon(
                              obscureStarterPass
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                              size: 18,
                            ),
                            onPressed: () => setModalState(
                              () => obscureStarterPass = !obscureStarterPass,
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    DropdownButtonFormField<PortalRole>(
                      key: ValueKey(('dd_37', role)),
                      initialValue: role,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Portal Role',
                      ),
                      items: PortalRole.values
                          .map(
                            (r) => DropdownMenuItem(
                              value: r,
                              child: Text(
                                r.label,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setModalState(() {
                            role = v;
                          });
                        }
                      },
                    ),
                    if (role != PortalRole.parent &&
                        ecs.teachers.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        key: ValueKey((
                          'dd_38',
                          ecs.teachers.any((t) => t.id == teacherId)
                              ? teacherId
                              : ecs.teachers.first.id,
                        )),
                        initialValue: ecs.teachers.any((t) => t.id == teacherId)
                            ? teacherId
                            : ecs.teachers.first.id,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Linked Teacher Profile',
                        ),
                        items: ecs.teachers
                            .map(
                              (t) => DropdownMenuItem(
                                value: t.id,
                                child: Text(
                                  t.name,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          if (v != null) {
                            setModalState(() {
                              teacherId = v;
                            });
                          }
                        },
                      ),
                    ],
                    if (role == PortalRole.parent) ...[
                      const SizedBox(height: 12),
                      Text(
                        'Linked Learners (Multi-Child Guardian Access)',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                      const SizedBox(height: 4),
                      ...[
                        ...ecs.activeLearners,
                        for (final id in linkedIds)
                          if (ecs.findExitedLearnerById(id) != null &&
                              !ecs.activeLearners.any((l) => l.id == id))
                            ecs.findExitedLearnerById(id)!.learner,
                      ].map(
                        (l) => CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: Text(
                            '${l.name} (${l.admissionNo})',
                            style: TextStyle(
                              fontSize: 13,
                              color: p.textPrimary,
                            ),
                          ),
                          value: linkedIds.contains(l.id),
                          onChanged: (checked) {
                            setModalState(() {
                              if (checked ?? false) {
                                linkedIds.add(l.id);
                              } else {
                                linkedIds.remove(l.id);
                              }
                            });
                          },
                        ),
                      ),
                    ],
                    if (!firebaseReady) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Cloud sync is currently unavailable. Try again once connected.',
                        style: TextStyle(fontSize: 11.5, color: p.textMuted),
                      ),
                    ],
                    if (error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        error!,
                        style: TextStyle(color: p.danger, fontSize: 12),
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
              FilledButton(
                onPressed: () async {
                  if (!emailCtrl.text.contains('@') ||
                      nameCtrl.text.trim().isEmpty) {
                    setModalState(
                      () => error = 'Enter a valid email and display name.',
                    );
                    return;
                  }
                  final starterPassword =
                      firebaseReady ? _generateOneTimePassword() : starterPassCtrl.text.trim();
                  if (existing == null && !firebaseReady && starterPassword.length < 6) {
                    setModalState(
                      () => error =
                          'Temporary password must be at least 6 characters.',
                    );
                    return;
                  }
                  // Lock-out guard: never demote the last administrator.
                  if (existing != null &&
                      existing.role == PortalRole.admin &&
                      role != PortalRole.admin) {
                    final users = ref.read(allUsersStreamProvider).value ??
                        const <AuthUser>[];
                    final hasOtherAdmin = users.any(
                      (u) => u.uid != existing.uid && u.role == PortalRole.admin,
                    );
                    if (!hasOtherAdmin) {
                      setModalState(
                        () => error =
                            'At least one administrator account must remain. Promote another admin first.',
                      );
                      return;
                    }
                  }
                  // Already registered: send a fresh setup email instead of a dead end.
                  if (existing == null && firebaseReady) {
                    final typed = emailCtrl.text.trim().toLowerCase();
                    final users = ref.read(allUsersStreamProvider).value ??
                        const <AuthUser>[];
                    if (users.any((u) => u.email.toLowerCase() == typed)) {
                      try {
                        await FirebaseAuthRepository(
                          ref.read(activeFirebaseAuthProvider),
                          ref.read(activeFirestoreProvider),
                        ).sendPasswordResetEmail(typed);
                        if (dialogCtx.mounted) Navigator.of(dialogCtx).pop();
                        if (mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.success,
                            message:
                                '$typed was already registered, so a fresh password setup email was sent.',
                          );
                        }
                      } catch (e) {
                        setModalState(() => error = describeAuthEmailError(e));
                      }
                      return;
                    }
                  }
                  try {
                    String feedbackMessage =
                        'Saved user & guardian links for ${emailCtrl.text.trim()}.';
                    ActionFeedbackKind feedbackKind =
                        ActionFeedbackKind.success;

                    if (firebaseReady) {
                      final repo = FirebaseAuthRepository(
                        ref.read(activeFirebaseAuthProvider),
                        ref.read(activeFirestoreProvider),
                      );
                      if (existing == null) {
                        final res = await repo.registerInvitedUserByAdmin(
                          email: emailCtrl.text,
                          displayName: nameCtrl.text,
                          role: role,
                          teacherId: role == PortalRole.parent ? null : teacherId,
                          linkedLearnerIds: role == PortalRole.parent
                              ? linkedIds.toList()
                              : const [],
                          starterPassword: starterPassword,
                        );
                        if (res.alreadyExistsInAuth) {
                          feedbackMessage = res.linkError != null
                              ? 'Updated invite for ${emailCtrl.text.trim()} (existing login); the password email could not be sent (${res.linkError}).'
                              : 'Registered role invite for ${emailCtrl.text.trim()} and emailed them a password link.';
                          if (res.linkError != null) {
                            feedbackKind = ActionFeedbackKind.warning;
                          }
                        } else if (res.linkError != null) {
                          feedbackMessage =
                              'Registered ${emailCtrl.text.trim()}, but the setup email could not be sent (${res.linkError}). Use "Reset Link" on their row to resend it.';
                          feedbackKind = ActionFeedbackKind.error;
                        } else if (res.linkSent) {
                          feedbackMessage =
                              'Registered ${emailCtrl.text.trim()} and emailed them a link to set their password and sign in.';
                        } else {
                          feedbackMessage =
                              'Registered ${emailCtrl.text.trim()} with temporary password $starterPassword.';
                        }
                      } else {
                        await repo.createOrUpdateUserRecord(
                          uid: existing.uid,
                          email: emailCtrl.text,
                          displayName: nameCtrl.text,
                          role: role,
                          teacherId: role == PortalRole.parent ? null : teacherId,
                          linkedLearnerIds: role == PortalRole.parent
                              ? linkedIds.toList()
                              : const [],
                        );
                      }
                    } else {
                      ref.read(localAuthAccountsProvider.notifier).updateUser(
                            uid: existing?.uid,
                            email: emailCtrl.text,
                            displayName: nameCtrl.text,
                            role: role,
                            teacherId:
                                role == PortalRole.parent ? null : teacherId,
                            linkedLearnerIds: role == PortalRole.parent
                                ? linkedIds.toList()
                                : const [],
                          );
                    }
                    if (dialogCtx.mounted) {
                      Navigator.of(dialogCtx).pop();
                    }
                    if (mounted) {
                      showActionSnackBar(
                        context,
                        kind: feedbackKind,
                        duration: const Duration(seconds: 6),
                        message: feedbackMessage,
                      );
                    }
                  } catch (e) {
                    setModalState(() => error = e.toString());
                  }
                },
                child: Text(existing == null ? 'Register Account' : 'Save Account'),
              ),
            ],
          );
        },
      ),
    );
    emailCtrl.dispose();
    nameCtrl.dispose();
    starterPassCtrl.dispose();
  }

  Future<void> _showFieldDialog({DynamicFieldDefinition? existing}) async {
    var target = existing?.targetEntityType ?? EntityType.diaryEntry;
    var type = existing?.fieldType ?? DynamicFieldType.text;
    var requiredField = existing?.required ?? false;
    var teacherVisible =
        existing == null ? true : existing.visibleTo.contains(PortalRole.teacher);
    var parentVisible =
        existing == null ? true : existing.visibleTo.contains(PortalRole.parent);
    var teacherEditable = existing == null
        ? true
        : existing.editableBy.contains(PortalRole.teacher);
    var parentEditable =
        existing?.editableBy.contains(PortalRole.parent) ?? false;

    final labelCtrl = TextEditingController(text: existing?.label ?? '');
    final optionsCtrl = TextEditingController(
      text: existing != null ? existing.options.join(', ') : '',
    );
    final descCtrl = TextEditingController(text: existing?.description ?? '');
    String? error;
    UniqueConflict? serverConflict;
    var isSaving = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final p = ctx.schola;
          final ecs = ref.read(schoolEcsProvider);
          final candidateKey = slugifyFieldKey(labelCtrl.text);
          final liveConflict = candidateKey.isEmpty
              ? null
              : UniquenessRegistry.checkDynamicField(
                  ecs,
                  targetEntityType: target,
                  key: candidateKey,
                  ignoreFieldId: existing?.id,
                );
          final activeConflict = serverConflict ?? liveConflict;
          return AlertDialog(
            title: Text(
              existing == null ? 'Register Custom Field' : 'Edit Custom Field',
            ),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    DropdownButtonFormField<EntityType>(
                      key: ValueKey(('dd_39', target)),
                      initialValue: target,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Target Record Type',
                      ),
                      items: EntityType.values
                          .map(
                            (e) => DropdownMenuItem(
                              value: e,
                              child: Text(
                                _entityTypeLabel(e),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setModalState(() {
                            target = v;
                            serverConflict = null;
                            error = null;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: labelCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Field Label *',
                      ),
                      onChanged: (_) {
                        setModalState(() {
                          serverConflict = null;
                          error = null;
                        });
                      },
                    ),
                    if (activeConflict != null) ...[
                      const SizedBox(height: 10),
                      UniqueConflictBanner(
                        conflict: activeConflict,
                        busy: isSaving,
                        restoreLabel: 'Restore Archived Field',
                        onRestoreArchived: activeConflict.isArchived
                            ? () async {
                                setModalState(() => isSaving = true);
                                final restoreConflict = await ref
                                    .read(schoolEcsProvider.notifier)
                                    .restoreDynamicField(
                                      activeConflict.conflictingEntityId,
                                    );
                                if (!dialogCtx.mounted) return;
                                if (restoreConflict != null) {
                                  setModalState(() {
                                    isSaving = false;
                                    serverConflict = restoreConflict;
                                  });
                                  return;
                                }
                                Navigator.of(dialogCtx).pop();
                                if (mounted) {
                                  showActionSnackBar(
                                    context,
                                    kind: ActionFeedbackKind.success,
                                    message:
                                        'Restored custom field "${activeConflict.ownerLabel}".',
                                  );
                                }
                              }
                            : null,
                      ),
                    ],
                    const SizedBox(height: 12),
                    DropdownButtonFormField<DynamicFieldType>(
                      key: ValueKey(('dd_40', type)),
                      initialValue: type,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Data Type',
                      ),
                      items: DynamicFieldType.values
                          .map(
                            (t) => DropdownMenuItem(
                              value: t,
                              child: Text(
                                _fieldTypeLabel(t),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (v) {
                        if (v != null) {
                          setModalState(() {
                            type = v;
                          });
                        }
                      },
                    ),
                    if (type == DynamicFieldType.select) ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: optionsCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Options (comma-separated) *',
                        ),
                      ),
                    ],
                    const SizedBox(height: 12),
                    TextField(
                      controller: descCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Description',
                      ),
                    ),
                    const SizedBox(height: 8),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Required field'),
                      value: requiredField,
                      onChanged: (v) =>
                          setModalState(() => requiredField = v ?? false),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Visible to Teacher'),
                      value: teacherVisible,
                      onChanged: (v) =>
                          setModalState(() => teacherVisible = v ?? true),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Visible to Parent'),
                      value: parentVisible,
                      onChanged: (v) =>
                          setModalState(() => parentVisible = v ?? true),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Editable by Teacher'),
                      value: teacherEditable,
                      onChanged: (v) =>
                          setModalState(() => teacherEditable = v ?? true),
                    ),
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: const Text('Editable by Parent'),
                      value: parentEditable,
                      onChanged: (v) =>
                          setModalState(() => parentEditable = v ?? false),
                    ),
                    if (error != null) ...[
                      const SizedBox(height: 8),
                      Text(
                        error!,
                        style: TextStyle(color: p.danger, fontSize: 12),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(
                onPressed: isSaving ? null : () => Navigator.of(dialogCtx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: (isSaving || activeConflict != null)
                    ? null
                    : () async {
                        final key = slugifyFieldKey(labelCtrl.text);
                        if (key.isEmpty) {
                          setModalState(
                            () => error = 'Enter a valid field label.',
                          );
                          return;
                        }
                        final parsedOptions = type == DynamicFieldType.select
                            ? optionsCtrl.text
                                .split(',')
                                .map((o) => o.trim())
                                .where((o) => o.isNotEmpty)
                                .toList()
                            : const <String>[];
                        if (type == DynamicFieldType.select &&
                            parsedOptions.isEmpty) {
                          setModalState(
                            () => error =
                                'Select fields require at least one option.',
                          );
                          return;
                        }

                        final currentEcs = ref.read(schoolEcsProvider);
                        final check = UniquenessRegistry.checkDynamicField(
                          currentEcs,
                          targetEntityType: target,
                          key: key,
                          ignoreFieldId: existing?.id,
                        );
                        if (check != null) {
                          setModalState(() => serverConflict = check);
                          return;
                        }

                        setModalState(() {
                          isSaving = true;
                          error = null;
                        });

                        final def = DynamicFieldDefinition(
                          id: existing?.id ??
                              'fld_${DateTime.now().millisecondsSinceEpoch}',
                          targetEntityType: target,
                          key: key,
                          label: labelCtrl.text.trim(),
                          fieldType: type,
                          options: parsedOptions,
                          required: requiredField,
                          visibleTo: [
                            PortalRole.admin,
                            if (teacherVisible) PortalRole.teacher,
                            if (parentVisible) PortalRole.parent,
                          ],
                          editableBy: [
                            PortalRole.admin,
                            if (teacherEditable) PortalRole.teacher,
                            if (parentEditable) PortalRole.parent,
                          ],
                          description: descCtrl.text.trim().isEmpty
                              ? 'Custom field'
                              : descCtrl.text.trim(),
                          archived: existing?.archived ?? false,
                        );

                        final notifier = ref.read(schoolEcsProvider.notifier);
                        final conflict = existing == null
                            ? await notifier.registerDynamicField(def)
                            : await notifier.updateDynamicField(def);
                        if (!dialogCtx.mounted) return;
                        if (conflict != null) {
                          setModalState(() {
                            isSaving = false;
                            serverConflict = conflict;
                          });
                          return;
                        }
                        Navigator.of(dialogCtx).pop();
                        if (mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.success,
                            message: existing == null
                                ? 'Registered custom field "${def.label}".'
                                : 'Updated custom field "${def.label}".',
                          );
                        }
                      },
                child: Text(
                  isSaving
                      ? 'Saving...'
                      : (existing == null ? 'Register' : 'Save Changes'),
                ),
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
    final firebaseReady = ref.watch(firebaseReadyProvider);
    final role = user?.role ?? PortalRole.admin;
    final isAdmin = role == PortalRole.admin;
    final ecs = ref.watch(schoolEcsProvider);
    final notifier = ref.read(schoolEcsProvider.notifier);
    final usersAsync = ref.watch(allUsersStreamProvider);

    final activeCount = ecs.dynamicFields.where((f) => !f.archived).length;
    final archivedCount = ecs.dynamicFields.where((f) => f.archived).length;
    final filteredFields = ecs.dynamicFields.where((f) {
      final matchesArchive = _showArchived ? f.archived : !f.archived;
      final matchesType =
          _filterEntityType == null || f.targetEntityType == _filterEntityType;
      return matchesArchive && matchesType;
    }).toList();
    final sortedWidgets = [...ecs.pageWidgets]
      ..sort((a, b) => a.order.compareTo(b.order));

    final showUsers = widget.view == SchemaStudioView.users;
    final showFields = !showUsers;
    final showPageOverlay =
        _initialLoading ||
        ecs.hasAnyLoadingScope ||
        (showUsers && usersAsync.isLoading && !usersAsync.hasValue);

    return ScholaPageContainer(
      children: [
        ScholaLoadingOverlay(
          isLoading: showPageOverlay,
          message: showUsers
              ? 'Loading staff & guardian access...'
              : 'Loading schema fields & layout...',
          subtitle: showUsers
              ? 'Syncing user accounts and guardian-to-child permissions...'
              : 'Syncing custom field definitions and widget visibility...',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (ecs.syncError != null) ...[
          ScholaCard(
            padding: const EdgeInsets.all(12),
            radius: 10,
            color: p.dangerSoftBg,
            borderColor: p.dangerBorder,
            child: Text(
              'Sync notice: ${ecs.syncError}',
              style: TextStyle(fontSize: 12, color: p.danger),
            ),
          ),
          const SizedBox(height: 12),
        ],
        ScholaSectionHeader(
          title: showUsers
              ? 'Staff & Guardian Access'
              : 'Custom Fields & Profile Layout',
          subtitle: showUsers
              ? 'Invite administrators, teachers, and parents, map guardians to linked learners, and send password setup links.'
              : (isAdmin
                  ? 'Manage custom field definitions, archived fields, and learner profile section layout.'
                  : 'Read-only directory of custom fields and learner profile sections.'),
          actions: isAdmin
              ? [
                  if (showUsers)
                  OutlinedButton.icon(
                    onPressed: () => showDataEntryTemplatesDialog(
                      context: context,
                      ecs: ecs,
                    ),
                    icon: const Icon(Icons.download_outlined, size: 16),
                    label: const Text('Templates'),
                  ),
                  if (showUsers)
                  OutlinedButton.icon(
                    onPressed: () => _importStaff(),
                    icon: const Icon(Icons.group_add_outlined, size: 16),
                    label: const Text('Import Staff CSV'),
                  ),
                  if (showFields)
                  FilledButton.icon(
                    onPressed: () => _showFieldDialog(),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Register Field'),
                  ),
                ]
              : const [],
        ),
        if (showFields) ...[
        const SizedBox(height: 16),
        ScholaCollapsibleSection(
          icon: Icons.tune_outlined,
          title: 'Custom Field Definitions',
          subtitle:
              'Configure school-specific fields across diary entries, learner profiles, assessments, and classrooms.',
          badgeText: '${filteredFields.length} shown',
          initiallyExpanded: true,
          trailing: isAdmin
              ? OutlinedButton.icon(
                  onPressed: () => _showFieldDialog(),
                  icon: const Icon(Icons.add, size: 15),
                  label: const Text('Add Field'),
                )
              : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  ScholaSegmentedSwitch<bool>(
                    compact: true,
                    selected: _showArchived,
                    onChanged: (v) => setState(() => _showArchived = v),
                    options: [
                      ScholaSegmentOption(
                        value: false,
                        label: 'Active ($activeCount)',
                      ),
                      ScholaSegmentOption(
                        value: true,
                        label: 'Archived ($archivedCount)',
                      ),
                    ],
                  ),
                  SizedBox(
                    width: 220,
                    child: DropdownButtonFormField<EntityType?>(
                      key: ValueKey(('dd_41', _filterEntityType)),
                      initialValue: _filterEntityType,
                      isExpanded: true,
                      decoration: const InputDecoration(
                        labelText: 'Filter by Record Type',
                      ),
                      items: [
                        const DropdownMenuItem<EntityType?>(
                          value: null,
                          child: Text(
                            'All Record Types',
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        ...EntityType.values.map(
                          (e) => DropdownMenuItem<EntityType?>(
                            value: e,
                            child: Text(
                              _entityTypeLabel(e),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ],
                      onChanged: (v) => setState(() => _filterEntityType = v),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              if (filteredFields.isEmpty)
                ScholaEmptyState(
                  icon: Icons.tune_outlined,
                  title: _showArchived
                      ? 'No archived custom fields'
                      : 'No active custom fields match',
                  message: _showArchived
                      ? 'No archived custom fields match the active record type filter.'
                      : 'Register a new custom field or reset the record type filter.',
                  action: Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: [
                      if (_filterEntityType != null || _showArchived)
                        OutlinedButton(
                          onPressed: () => setState(() {
                            _filterEntityType = null;
                            _showArchived = false;
                          }),
                          child: const Text('Show All Active'),
                        ),
                      if (isAdmin && !_showArchived)
                        FilledButton.icon(
                          onPressed: () => _showFieldDialog(),
                          icon: const Icon(Icons.add, size: 16),
                          label: const Text('Register Field'),
                        ),
                    ],
                  ),
                )
              else
                ...filteredFields.map(
                  (f) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: ScholaCard(
                      padding: const EdgeInsets.all(14),
                      radius: 10,
                      color: p.surfaceSubtle,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: 6,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    ScholaBadge(
                                      label:
                                          '${_entityTypeLabel(f.targetEntityType)} · ${f.key}',
                                      foreground: p.primary,
                                      background: p.primarySoftBg,
                                    ),
                                    ScholaBadge(
                                      label: _fieldTypeLabel(f.fieldType),
                                      foreground: p.textSecondary,
                                      background: p.surfaceMuted,
                                    ),
                                    if (f.required)
                                      ScholaBadge(
                                        label: 'Required',
                                        foreground: p.warning,
                                        background: p.warningSoftBg,
                                      ),
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  f.label,
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary,
                                  ),
                                ),
                                if (f.description.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    f.description,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                                const SizedBox(height: 4),
                                Text(
                                  'Visible: ${f.visibleTo.map((r) => r.key).join(', ')} · Editable: ${f.editableBy.map((r) => r.key).join(', ')}',
                                  style: TextStyle(
                                      fontSize: 11, color: p.textMuted),
                                ),
                              ],
                            ),
                          ),
                          if (isAdmin)
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  tooltip: 'Edit field ${f.label}',
                                  icon: Icon(
                                    Icons.edit_outlined,
                                    size: 18,
                                    color: p.primary,
                                  ),
                                  onPressed: () =>
                                      _showFieldDialog(existing: f),
                                ),
                                if (f.archived)
                                  IconButton(
                                    tooltip: 'Restore field ${f.label}',
                                    icon: Icon(
                                      Icons.unarchive_outlined,
                                      size: 18,
                                      color: p.success,
                                    ),
                                    onPressed: () async {
                                      final conflict = await notifier
                                          .restoreDynamicField(f.id);
                                      if (!mounted) return;
                                      if (conflict != null) {
                                        showActionSnackBar(
                                          context,
                                          kind: ActionFeedbackKind.warning,
                                          message: conflict.message,
                                        );
                                        return;
                                      }
                                      showActionSnackBar(
                                        context,
                                        kind: ActionFeedbackKind.success,
                                        message:
                                            'Restored custom field "${f.label}".',
                                      );
                                    },
                                  )
                                else
                                  IconButton(
                                    tooltip: 'Archive field ${f.label}',
                                    icon: Icon(
                                      Icons.archive_outlined,
                                      size: 18,
                                      color: p.warning,
                                    ),
                                    onPressed: () async {
                                      await notifier.archiveDynamicField(f.id);
                                      if (mounted) {
                                        showActionSnackBar(
                                          context,
                                          kind: ActionFeedbackKind.info,
                                          message:
                                              'Archived custom field "${f.label}".',
                                        );
                                      }
                                    },
                                  ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        ScholaCollapsibleSection(
          icon: Icons.view_quilt_outlined,
          title: 'Learner Profile Sections',
          subtitle:
              'Control section order, visibility, and teacher/parent access on learner profiles.',
          badgeText: '${sortedWidgets.length} sections',
          initiallyExpanded: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < sortedWidgets.length; i++)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: ScholaCard(
                    padding: const EdgeInsets.all(12),
                    radius: 10,
                    color: p.surfaceSubtle,
                    child: Row(
                      children: [
                        Checkbox(
                          value: sortedWidgets[i].enabled,
                          onChanged: isAdmin
                              ? (checked) async {
                                  await notifier.togglePageWidgetEnabled(
                                    sortedWidgets[i].id,
                                  );
                                  if (mounted) {
                                    showActionSnackBar(
                                      context,
                                      kind: ActionFeedbackKind.info,
                                      message:
                                          '${(checked ?? false) ? 'Enabled' : 'Hidden'} "${sortedWidgets[i].title}".',
                                    );
                                  }
                                }
                              : null,
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                sortedWidgets[i].title,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13.5,
                                  color: p.textPrimary,
                                ),
                              ),
                              Text(
                                sortedWidgets[i].description,
                                style: TextStyle(
                                    fontSize: 11.5, color: p.textMuted),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Wrap(
                            spacing: 6,
                            runSpacing: 6,
                            alignment: WrapAlignment.end,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              _RoleToggleButton(
                                label: 'Teacher',
                                selected: sortedWidgets[i]
                                    .allowedRoles
                                    .contains(PortalRole.teacher),
                                onTap: isAdmin
                                    ? () async {
                                        await notifier.togglePageWidgetRole(
                                          sortedWidgets[i].id,
                                          PortalRole.teacher,
                                        );
                                        if (mounted) {
                                          showActionSnackBar(
                                            context,
                                            kind: ActionFeedbackKind.info,
                                            message:
                                                'Updated Teacher visibility for "${sortedWidgets[i].title}".',
                                          );
                                        }
                                      }
                                    : null,
                              ),
                              _RoleToggleButton(
                                label: 'Parent',
                                selected: sortedWidgets[i]
                                    .allowedRoles
                                    .contains(PortalRole.parent),
                                onTap: isAdmin
                                    ? () async {
                                        await notifier.togglePageWidgetRole(
                                          sortedWidgets[i].id,
                                          PortalRole.parent,
                                        );
                                        if (mounted) {
                                          showActionSnackBar(
                                            context,
                                            kind: ActionFeedbackKind.info,
                                            message:
                                                'Updated Parent visibility for "${sortedWidgets[i].title}".',
                                          );
                                        }
                                      }
                                    : null,
                              ),
                              if (isAdmin) ...[
                                IconButton(
                                  icon: Icon(
                                    Icons.arrow_upward,
                                    size: 16,
                                    color: i == 0 ? p.textMuted : p.textSecondary,
                                  ),
                                  onPressed: i == 0
                                      ? null
                                      : () async {
                                          await notifier.movePageWidget(
                                            sortedWidgets[i].id,
                                            -1,
                                          );
                                          if (mounted) {
                                            showActionSnackBar(
                                              context,
                                              kind: ActionFeedbackKind.info,
                                              message:
                                                  'Moved "${sortedWidgets[i].title}" up.',
                                            );
                                          }
                                        },
                                ),
                                IconButton(
                                  icon: Icon(
                                    Icons.arrow_downward,
                                    size: 16,
                                    color: i == sortedWidgets.length - 1
                                        ? p.textMuted
                                        : p.textSecondary,
                                  ),
                                  onPressed: i == sortedWidgets.length - 1
                                      ? null
                                      : () async {
                                          await notifier.movePageWidget(
                                            sortedWidgets[i].id,
                                            1,
                                          );
                                          if (mounted) {
                                            showActionSnackBar(
                                              context,
                                              kind: ActionFeedbackKind.info,
                                              message:
                                                  'Moved "${sortedWidgets[i].title}" down.',
                                            );
                                          }
                                        },
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        ],
        if (isAdmin && showUsers) ...[
          const SizedBox(height: 16),
          ScholaCollapsibleSection(
            icon: Icons.manage_accounts_outlined,
            title: 'Accounts & Guardian-Child Mapping',
            subtitle:
                'Manage administrator, teacher, and parent accounts and link guardians to their children.',
            badgeText: usersAsync.value != null
                ? '${usersAsync.value!.length} accounts'
                : null,
            initiallyExpanded: true,
            trailing: FilledButton.icon(
              onPressed: () => _openUserLinkDialog(),
              icon: const Icon(Icons.person_add_alt_1, size: 15),
              label: const Text('Invite User'),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: usersAsync.when(
                loading: () => const [
                  Padding(
                    padding: EdgeInsets.all(16),
                    child: ScholaLottiePlaceholder(
                      compact: true,
                      title: 'Loading user accounts...',
                      subtitle:
                          'Fetching staff, administrator, and parent links...',
                    ),
                  ),
                ],
                error: (err, _) => [
                  Text(
                    'Unable to load users: $err',
                    style: TextStyle(fontSize: 12, color: p.danger),
                  ),
                ],
                data: (users) {
                  if (users.isEmpty) {
                    return [
                      ScholaEmptyState(
                        icon: Icons.people_outline,
                        title: 'No user accounts yet',
                        message:
                            'Invite staff or guardian accounts and link children to their profiles.',
                        action: FilledButton.icon(
                          onPressed: () => _openUserLinkDialog(),
                          icon: const Icon(Icons.person_add_alt_1, size: 16),
                          label: const Text('Invite / Link User'),
                        ),
                      ),
                    ];
                  }
                  return users.map((u) {
                    final childNames = u.linkedLearnerIds
                        .map(
                          (id) => ecs.findAnyLearnerById(id)?.name ?? id,
                        )
                        .join(', ');
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: ScholaCard(
                        padding: const EdgeInsets.all(12),
                        radius: 10,
                        color: p.surfaceSubtle,
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 4,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      Text(
                                        u.displayName,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                          fontSize: 13.5,
                                          color: p.textPrimary,
                                        ),
                                      ),
                                      ScholaBadge(
                                        label: u.role.key,
                                        foreground: p.primary,
                                        background: p.primarySoftBg,
                                      ),
                                      if (u.inviteStatus == 'pending')
                                        ScholaBadge(
                                          label: 'Pending setup',
                                          foreground: p.warning,
                                          background: p.warningSoftBg,
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${u.email}${childNames.isNotEmpty ? ' · Children: $childNames' : ''}',
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      color: p.textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            if (firebaseReady)
                              IconButton(
                                tooltip: 'Send password reset link',
                                icon: Icon(
                                  Icons.mark_email_read_outlined,
                                  size: 18,
                                  color: p.primary,
                                ),
                                onPressed: () async {
                                  try {
                                    await FirebaseAuthRepository(
                                      ref.read(activeFirebaseAuthProvider),
                                      ref.read(activeFirestoreProvider),
                                    ).sendPasswordResetEmail(u.email);
                                    if (mounted) {
                                      showActionSnackBar(
                                        context,
                                        kind: ActionFeedbackKind.success,
                                        message:
                                            'Reset link requested for ${u.email}.',
                                      );
                                    }
                                  } catch (e) {
                                    if (mounted) {
                                      showActionSnackBar(
                                        context,
                                        kind: ActionFeedbackKind.error,
                                        message: 'Unable to send link: ${describeAuthEmailError(e)}',
                                      );
                                    }
                                  }
                                },
                              ),
                            IconButton(
                              tooltip: 'Edit guardian/staff links',
                              icon: Icon(Icons.link, size: 18, color: p.primary),
                              onPressed: () =>
                                  _openUserLinkDialog(existing: u),
                            ),
                            const SizedBox(width: 4),
                            Flexible(
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 150),
                                child: DropdownButtonFormField<PortalRole>(
                                  key: ValueKey(('dd_42', u.role)),
                                  initialValue: u.role,
                                  isExpanded: true,
                                  items: PortalRole.values
                                      .map(
                                        (r) => DropdownMenuItem(
                                          value: r,
                                          child: Text(
                                            r.key,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      )
                                      .toList(),
                                  onChanged: firebaseReady
                                      ? (nextRole) async {
                                          if (nextRole == null ||
                                              nextRole == u.role) {
                                            return;
                                          }
                                          await FirebaseAuthRepository(
                                            ref.read(activeFirebaseAuthProvider),
                                            ref.read(activeFirestoreProvider),
                                          ).updateUserRole(
                                            uid: u.uid,
                                            role: nextRole,
                                          );
                                          if (mounted) {
                                            showActionSnackBar(
                                              context,
                                              kind: ActionFeedbackKind.success,
                                              message:
                                                  'Updated ${u.displayName} role to ${nextRole.label}.',
                                            );
                                          }
                                        }
                                      : null,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList();
                },
              ),
            ),
          ),
        ],
            ],
          ),
        ),
      ],
    );
  }
}

class _RoleToggleButton extends StatelessWidget {
  const _RoleToggleButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    return Material(
      color: selected ? p.primarySoftBg : p.surfaceSubtle,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: selected ? p.primarySoftBorder : p.border,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: selected ? p.primary : p.textSecondary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Random one-time password for live registrations; the user sets their own
/// password through the emailed link.
String _generateOneTimePassword() {
  const alphabet =
      'ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789';
  final rng = Random.secure();
  return List.generate(20, (_) => alphabet[rng.nextInt(alphabet.length)]).join();
}
