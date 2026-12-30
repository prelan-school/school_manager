import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/app_theme.dart';
import '../../../core/ecs/ecs_providers.dart';
import '../../../core/ecs/school_entity.dart';
import '../../../core/ecs/teacher_scope.dart';
import '../../../core/widgets/action_feedback.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../data/announcement_repository.dart';
import '../domain/announcement_models.dart';

bool announcementVisibleToUser({
  required AnnouncementEntity item,
  required PortalRole role,
  required SchoolEcsState ecs,
  required TeacherScope scope,
  required List<String> linkedLearnerIds,
}) {
  if (role == PortalRole.admin) return true;
  if (role == PortalRole.teacher) {
    if (item.audience == AnnouncementAudience.all ||
        item.audience == AnnouncementAudience.staff) {
      return true;
    }
    final teachingClasses = scope.visibleTeachingClassrooms(ecs);
    final teachingClassIds = teachingClasses.map((c) => c.id).toSet();
    final teachingGrades = teachingClasses
        .map((c) => normalizeGradeLevel(c.gradeLevel))
        .where((g) => g.isNotEmpty)
        .toSet();
    if (item.audience == AnnouncementAudience.classroom) {
      return item.targetClassroomId == null ||
          teachingClassIds.contains(item.targetClassroomId);
    }
    if (item.audience == AnnouncementAudience.grade) {
      final target = normalizeGradeLevel(item.targetGrade ?? '');
      return target.isEmpty || teachingGrades.contains(target);
    }
    return true;
  }

  // Parent portal
  if (item.audience == AnnouncementAudience.staff) return false;
  if (item.audience == AnnouncementAudience.all) return true;

  final linkedClassIds = <String>{};
  final linkedGrades = <String>{};
  for (final learnerId in linkedLearnerIds) {
    final learner = ecs.findAnyLearnerById(learnerId);
    if (learner == null) continue;
    linkedClassIds.add(learner.classroomId);
    final cls = ecs.classrooms
        .where((c) => c.id == learner.classroomId)
        .firstOrNull;
    if (cls != null) {
      final g = normalizeGradeLevel(cls.gradeLevel);
      if (g.isNotEmpty) linkedGrades.add(g);
    }
  }
  if (item.audience == AnnouncementAudience.classroom) {
    return item.targetClassroomId != null &&
        linkedClassIds.contains(item.targetClassroomId);
  }
  if (item.audience == AnnouncementAudience.grade) {
    final target = normalizeGradeLevel(item.targetGrade ?? '');
    return target.isNotEmpty && linkedGrades.contains(target);
  }
  return false;
}

class AnnouncementsPage extends ConsumerStatefulWidget {
  const AnnouncementsPage({super.key});

  @override
  ConsumerState<AnnouncementsPage> createState() => _AnnouncementsPageState();
}

class _AnnouncementsPageState extends ConsumerState<AnnouncementsPage> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  String _audienceFilter = 'all';
  bool _pinnedOnly = false;
  bool _unackedOnly = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(schoolEcsProvider.notifier).ensureCatalogLoaded();
      ref.read(announcementProvider.notifier).loadAnnouncements();
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _audienceLabel(
    AnnouncementEntity item,
    SchoolEcsState ecs,
  ) {
    if (item.audience == AnnouncementAudience.classroom &&
        item.targetClassroomId != null) {
      final clsName = ecs.classrooms
              .where((c) => c.id == item.targetClassroomId)
              .firstOrNull
              ?.name ??
          item.targetClassroomId!;
      return 'Class: $clsName';
    }
    if (item.audience == AnnouncementAudience.grade &&
        item.targetGrade != null) {
      return 'Grade: ${item.targetGrade!}';
    }
    return item.audience.label;
  }

  Future<void> _openComposerDialog({
    required BuildContext context,
    required PortalRole role,
    required List<ClassroomEntity> visibleClassrooms,
    required List<String> availableGrades,
    AnnouncementEntity? existing,
  }) async {
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final bodyCtrl = TextEditingController(text: existing?.body ?? '');
    final isTeacher = role == PortalRole.teacher;
    var audience = existing?.audience ??
        (isTeacher
            ? AnnouncementAudience.classroom
            : AnnouncementAudience.all);
    var selectedClassId = existing?.targetClassroomId ??
        visibleClassrooms.firstOrNull?.id ??
        '';
    var selectedGrade =
        existing?.targetGrade ?? availableGrades.firstOrNull ?? '';
    var pinned = existing?.pinned ?? false;
    var requiresAck = existing?.requiresAck ?? false;
    var saving = false;
    String? errMsg;

    final allowedAudiences = isTeacher
        ? const [AnnouncementAudience.classroom]
        : AnnouncementAudience.values;

    try {
      await showDialog<void>(
        context: context,
        builder: (dialogCtx) => StatefulBuilder(
          builder: (ctx, setModalState) {
            final dp = ctx.schola;
            return AlertDialog(
              title: Text(
                existing == null ? 'New Announcement' : 'Edit Announcement',
              ),
              content: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      TextField(
                        controller: titleCtrl,
                        maxLength: 160,
                        decoration: const InputDecoration(
                          labelText: 'Title',
                          hintText: 'e.g. Term 1 Closing Assembly Schedule',
                        ),
                      ),
                      const SizedBox(height: 10),
                      DropdownButtonFormField<AnnouncementAudience>(
                        key: ValueKey(('ann_aud', audience.key)),
                        initialValue: audience,
                        isExpanded: true,
                        decoration: const InputDecoration(
                          labelText: 'Target Audience',
                        ),
                        items: allowedAudiences
                            .map(
                              (a) => DropdownMenuItem(
                                value: a,
                                child: Text(a.label),
                              ),
                            )
                            .toList(),
                        onChanged: saving || isTeacher
                            ? null
                            : (v) {
                                if (v != null) {
                                  setModalState(() => audience = v);
                                }
                              },
                      ),
                      if (audience == AnnouncementAudience.classroom) ...[
                        const SizedBox(height: 10),
                        DropdownButtonFormField<String>(
                          key: ValueKey(('ann_cls', selectedClassId)),
                          initialValue: visibleClassrooms
                                  .any((c) => c.id == selectedClassId)
                              ? selectedClassId
                              : null,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Target Classroom',
                          ),
                          items: visibleClassrooms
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
                          onChanged: saving
                              ? null
                              : (v) {
                                  if (v != null) {
                                    setModalState(() => selectedClassId = v);
                                  }
                                },
                        ),
                      ],
                      if (audience == AnnouncementAudience.grade) ...[
                        const SizedBox(height: 10),
                        DropdownButtonFormField<String>(
                          key: ValueKey(('ann_grd', selectedGrade)),
                          initialValue: availableGrades.contains(selectedGrade)
                              ? selectedGrade
                              : null,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Target Grade Level',
                          ),
                          items: availableGrades
                              .map(
                                (g) => DropdownMenuItem(
                                  value: g,
                                  child: Text(g),
                                ),
                              )
                              .toList(),
                          onChanged: saving
                              ? null
                              : (v) {
                                  if (v != null) {
                                    setModalState(() => selectedGrade = v);
                                  }
                                },
                        ),
                      ],
                      const SizedBox(height: 10),
                      TextField(
                        controller: bodyCtrl,
                        maxLines: 5,
                        maxLength: 4000,
                        decoration: const InputDecoration(
                          labelText: 'Message / Circular Details',
                          hintText:
                              'Write the full notice clearly for parents and staff...',
                          alignLabelWithHint: true,
                        ),
                      ),
                      const SizedBox(height: 6),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: pinned,
                        onChanged: saving
                            ? null
                            : (v) => setModalState(() => pinned = v),
                        title: const Text(
                          'Pin to top & Home banner',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        value: requiresAck,
                        onChanged: saving
                            ? null
                            : (v) => setModalState(() => requiresAck = v),
                        title: const Text(
                          'Require acknowledgement',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        subtitle: const Text(
                          'Tracks who taps Acknowledge on this circular.',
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
                  onPressed: saving ? null : () => Navigator.of(dialogCtx).pop(),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: saving
                      ? null
                      : () async {
                          final title = titleCtrl.text.trim();
                          final body = bodyCtrl.text.trim();
                          if (title.isEmpty || body.isEmpty) {
                            setModalState(() {
                              errMsg = 'Please enter both title and message.';
                            });
                            return;
                          }
                          if (audience == AnnouncementAudience.classroom &&
                              selectedClassId.isEmpty) {
                            setModalState(() {
                              errMsg = 'Please select a target classroom.';
                            });
                            return;
                          }
                          if (audience == AnnouncementAudience.grade &&
                              selectedGrade.isEmpty) {
                            setModalState(() {
                              errMsg = 'Please select a target grade level.';
                            });
                            return;
                          }
                          setModalState(() {
                            saving = true;
                            errMsg = null;
                          });
                          final repo = ref.read(announcementProvider.notifier);
                          final err = existing == null
                              ? await repo.createAnnouncement(
                                  title: title,
                                  body: body,
                                  audience: audience,
                                  targetGrade:
                                      audience == AnnouncementAudience.grade
                                          ? selectedGrade
                                          : null,
                                  targetClassroomId:
                                      audience == AnnouncementAudience.classroom
                                          ? selectedClassId
                                          : null,
                                  pinned: pinned,
                                  requiresAck: requiresAck,
                                )
                              : await repo.updateAnnouncement(
                                  existing.copyWith(
                                    title: title,
                                    body: body,
                                    audience: audience,
                                    targetGrade:
                                        audience == AnnouncementAudience.grade
                                            ? selectedGrade
                                            : null,
                                    clearTargetGrade:
                                        audience != AnnouncementAudience.grade,
                                    targetClassroomId: audience ==
                                            AnnouncementAudience.classroom
                                        ? selectedClassId
                                        : null,
                                    clearTargetClassroomId: audience !=
                                        AnnouncementAudience.classroom,
                                    pinned: pinned,
                                    requiresAck: requiresAck,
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
                          if (context.mounted) {
                            showActionSnackBar(
                              context,
                              kind: ActionFeedbackKind.success,
                              message: existing == null
                                  ? 'Announcement published.'
                                  : 'Announcement updated.',
                            );
                          }
                        },
                  child: Text(
                    saving
                        ? 'Saving...'
                        : (existing == null ? 'Publish' : 'Save Changes'),
                  ),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      titleCtrl.dispose();
      bodyCtrl.dispose();
    }
  }

  Future<void> _openAcksDialog(
    BuildContext context,
    AnnouncementEntity item,
  ) async {
    final result = await ref
        .read(announcementProvider.notifier)
        .loadAcksForAnnouncement(item.id);
    if (!context.mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        final dp = dialogCtx.schola;
        return AlertDialog(
          title: Text('Acknowledgements · ${item.title}'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460, maxHeight: 420),
            child: result.error != null
                ? Text(
                    result.error!,
                    style: TextStyle(fontSize: 13, color: dp.danger),
                  )
                : result.acks.isEmpty
                    ? Text(
                        'No acknowledgements recorded yet.',
                        style: TextStyle(fontSize: 13, color: dp.textSecondary),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: result.acks.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, idx) {
                          final ack = result.acks[idx];
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              Icons.check_circle_outline,
                              color: dp.success,
                              size: 18,
                            ),
                            title: Text(
                              ack.userName,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                color: dp.textPrimary,
                              ),
                            ),
                            subtitle: Text(
                              '${ack.userRole.toUpperCase()} · ${formatAnnouncementDate(ack.acknowledgedAt)}',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: dp.textSecondary,
                              ),
                            ),
                          );
                        },
                      ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    AnnouncementEntity item,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('Delete Announcement?'),
        content: Text(
          'Remove "${item.title}"? This action cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogCtx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final err = await ref
        .read(announcementProvider.notifier)
        .deleteAnnouncement(item);
    if (!context.mounted) return;
    if (err != null) {
      showActionSnackBar(
        context,
        kind: ActionFeedbackKind.error,
        message: err,
      );
      return;
    }
    showActionSnackBar(
      context,
      kind: ActionFeedbackKind.success,
      message: 'Announcement deleted.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final user = ref.watch(currentUserProvider).value;
    final role = user?.role ?? PortalRole.parent;
    final isAdmin = role == PortalRole.admin;
    final isTeacher = role == PortalRole.teacher;
    final isParent = role == PortalRole.parent;
    final ecs = ref.watch(schoolEcsProvider);
    final annState = ref.watch(announcementProvider);
    final scope = TeacherScope.resolve(ecs, role: role, user: user);
    final visibleClassrooms = scope.visibleTeachingClassrooms(ecs);
    final availableGrades = ecs.classrooms
        .map((c) => c.gradeLevel.trim())
        .where((g) => g.isNotEmpty)
        .toSet()
        .toList()
      ..sort();

    final visibleItems = annState.items.where((item) {
      if (!announcementVisibleToUser(
        item: item,
        role: role,
        ecs: ecs,
        scope: scope,
        linkedLearnerIds: user?.linkedLearnerIds ?? const [],
      )) {
        return false;
      }
      if (_audienceFilter != 'all') {
        final expected =
            _audienceFilter == 'school' ? 'all' : _audienceFilter;
        if (item.audience.key != expected) {
          return false;
        }
      }
      if (_pinnedOnly && !item.pinned) return false;
      if (_unackedOnly &&
          (!item.requiresAck || annState.myAckedIds.contains(item.id))) {
        return false;
      }
      final q = _searchQuery.trim().toLowerCase();
      if (q.isNotEmpty) {
        final match = item.title.toLowerCase().contains(q) ||
            item.body.toLowerCase().contains(q) ||
            item.authorName.toLowerCase().contains(q);
        if (!match) return false;
      }
      return true;
    }).toList();

    final canPost = isAdmin || (isTeacher && visibleClassrooms.isNotEmpty);

    return ScholaPageContainer(
      children: [
        ScholaSectionHeader(
          title: 'Announcements & Circulars',
          subtitle: isParent
              ? 'Official school notices and classroom circulars for your family.'
              : 'Broadcast school-wide, staff, grade, or classroom circulars with acknowledgement tracking.',
          actions: [
            OutlinedButton.icon(
              onPressed: annState.loading
                  ? null
                  : () => ref
                      .read(announcementProvider.notifier)
                      .loadAnnouncements(forceRefresh: true),
              icon: const Icon(Icons.refresh, size: 16),
              label: const Text('Refresh'),
            ),
            if (!isParent)
              FilledButton.icon(
                onPressed: !canPost
                    ? null
                    : () => _openComposerDialog(
                          context: context,
                          role: role,
                          visibleClassrooms: visibleClassrooms,
                          availableGrades: availableGrades,
                        ),
                icon: const Icon(Icons.add, size: 16),
                label: Text(isTeacher ? 'Post Class Notice' : 'New Announcement'),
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
                    hintText: 'Search notices...',
                    prefixIcon: Icon(Icons.search, size: 18),
                  ),
                ),
              ),
              SizedBox(
                width: 170,
                child: DropdownButtonFormField<String>(
                  key: ValueKey(('ann_flt', _audienceFilter)),
                  initialValue: _audienceFilter,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Audience'),
                  items: [
                    const DropdownMenuItem(
                      value: 'all',
                      child: Text('All Visible'),
                    ),
                    const DropdownMenuItem(
                      value: 'school',
                      child: Text('All School'),
                    ),
                    if (!isParent)
                      const DropdownMenuItem(
                        value: 'staff',
                        child: Text('Staff Only'),
                      ),
                    const DropdownMenuItem(
                      value: 'grade',
                      child: Text('Grade Level'),
                    ),
                    const DropdownMenuItem(
                      value: 'classroom',
                      child: Text('Classroom'),
                    ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _audienceFilter = v);
                  },
                ),
              ),
              FilterChip(
                label: const Text('Pinned'),
                selected: _pinnedOnly,
                onSelected: (v) => setState(() => _pinnedOnly = v),
              ),
              FilterChip(
                label: const Text('Needs Ack'),
                selected: _unackedOnly,
                onSelected: (v) => setState(() => _unackedOnly = v),
              ),
            ],
          ),
        ),
        if (annState.error != null) ...[
          const SizedBox(height: 12),
          ScholaCard(
            color: p.dangerSoftBg,
            borderColor: p.dangerBorder,
            padding: const EdgeInsets.all(12),
            child: Text(
              annState.error!,
              style: TextStyle(fontSize: 12.5, color: p.danger),
            ),
          ),
        ],
        const SizedBox(height: 14),
        if (annState.loading && annState.items.isEmpty)
          const ScholaCard(
            padding: EdgeInsets.all(24),
            child: Center(child: CircularProgressIndicator()),
          )
        else if (visibleItems.isEmpty)
          ScholaEmptyState(
            icon: Icons.campaign_outlined,
            title: 'No announcements yet',
            message: isParent
                ? 'School circulars and classroom updates will appear here when posted.'
                : 'Publish a circular to notify parents, staff, or a specific class stream.',
            action: canPost
                ? FilledButton.icon(
                    onPressed: () => _openComposerDialog(
                      context: context,
                      role: role,
                      visibleClassrooms: visibleClassrooms,
                      availableGrades: availableGrades,
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Post Announcement'),
                  )
                : null,
          )
        else
          ...visibleItems.map((item) {
            final isAcked = annState.myAckedIds.contains(item.id);
            final canEdit =
                isAdmin || (isTeacher && item.authorUid == user?.uid);
            return ScholaCard(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(16),
              borderColor: item.pinned ? p.primarySoftBorder : null,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (item.pinned)
                            ScholaBadge(
                              label: 'Pinned',
                              foreground: p.primary,
                              background: p.primarySoftBg,
                              borderColor: p.primarySoftBorder,
                              icon: Icons.push_pin_outlined,
                            ),
                          ScholaBadge(
                            label: _audienceLabel(item, ecs),
                            foreground: p.textSecondary,
                            background: p.surfaceMuted,
                          ),
                          if (item.requiresAck)
                            ScholaBadge(
                              label: isAcked ? 'Acknowledged' : 'Ack Required',
                              foreground: isAcked ? p.success : p.warning,
                              background:
                                  isAcked ? p.successSoftBg : p.warningSoftBg,
                              borderColor:
                                  isAcked ? p.successBorder : p.warningBorder,
                            ),
                        ],
                      ),
                      Text(
                        formatAnnouncementDate(item.createdAt),
                        style: TextStyle(
                          fontSize: 11.5,
                          color: p.textMuted,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    item.title,
                    style: TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 6),
                  SelectableText(
                    item.body,
                    style: TextStyle(
                      fontSize: 13.5,
                      height: 1.45,
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'Posted by ${item.authorName} (${item.authorRole})',
                        style: TextStyle(fontSize: 11.5, color: p.textMuted),
                      ),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          if (item.requiresAck && !isAcked)
                            FilledButton.icon(
                              onPressed: () async {
                                final err = await ref
                                    .read(announcementProvider.notifier)
                                    .acknowledgeAnnouncement(item);
                                if (!context.mounted) return;
                                showActionSnackBar(
                                  context,
                                  kind: err == null
                                      ? ActionFeedbackKind.success
                                      : ActionFeedbackKind.error,
                                  message:
                                      err ?? 'Circular acknowledged.',
                                );
                              },
                              icon: const Icon(Icons.check, size: 15),
                              label: const Text('Acknowledge'),
                            ),
                          OutlinedButton.icon(
                            onPressed: () async {
                              await Clipboard.setData(
                                ClipboardData(
                                  text:
                                      item.toWhatsAppText(ecs.displaySchoolName),
                                ),
                              );
                              if (!context.mounted) return;
                              showActionSnackBar(
                                context,
                                kind: ActionFeedbackKind.success,
                                message: 'Copied notice for WhatsApp.',
                              );
                            },
                            icon: const Icon(Icons.content_copy_outlined, size: 15),
                            label: const Text('Copy Text'),
                          ),
                          if (!isParent && item.requiresAck)
                            OutlinedButton.icon(
                              onPressed: () => _openAcksDialog(context, item),
                              icon: const Icon(Icons.visibility_outlined, size: 15),
                              label: const Text('View Acks'),
                            ),
                          if (canEdit) ...[
                            IconButton(
                              tooltip: item.pinned ? 'Unpin' : 'Pin notice',
                              onPressed: () async {
                                final err = await ref
                                    .read(announcementProvider.notifier)
                                    .togglePin(item);
                                if (!context.mounted) return;
                                if (err != null) {
                                  showActionSnackBar(
                                    context,
                                    kind: ActionFeedbackKind.error,
                                    message: err,
                                  );
                                }
                              },
                              icon: Icon(
                                item.pinned
                                    ? Icons.push_pin
                                    : Icons.push_pin_outlined,
                                size: 18,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Edit announcement',
                              onPressed: () => _openComposerDialog(
                                context: context,
                                role: role,
                                visibleClassrooms: visibleClassrooms,
                                availableGrades: availableGrades,
                                existing: item,
                              ),
                              icon: const Icon(Icons.edit_outlined, size: 18),
                            ),
                            IconButton(
                              tooltip: 'Delete announcement',
                              onPressed: () => _confirmDelete(context, item),
                              icon: Icon(
                                Icons.delete_outline,
                                size: 18,
                                color: p.danger,
                              ),
                            ),
                          ],
                        ],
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
}
