import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../core/ecs/ecs_providers.dart';
import '../core/ecs/school_entity.dart';
import '../core/ecs/teacher_scope.dart';
import '../core/ui/app_icons.dart';
import '../core/widgets/action_feedback.dart';
import '../core/widgets/blocking_lottie_overlay.dart';
import '../features/auth/data/firebase_auth_repository.dart';
import 'app_theme.dart';
import 'portal_nav_models.dart';
import 'router.dart';

Future<void> showPortalChangePasswordDialog(
  BuildContext context,
  WidgetRef ref,
) async {
  final newPassCtrl = TextEditingController();
  final confirmCtrl = TextEditingController();
  var obscure = true;
  var saving = false;
  String? error;

  await showDialog<void>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final p = ctx.schola;
        return AlertDialog(
          title: Text('Update Account Password'),
          content: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Set your own password right here without waiting for an email link.',
                  style: TextStyle(fontSize: 12, color: p.textSecondary),
                ),
                SizedBox(height: 12),
                TextField(
                  controller: newPassCtrl,
                  obscureText: obscure,
                  decoration: InputDecoration(
                    labelText: 'New Password *',
                    hintText: 'At least 6 characters',
                    suffixIcon: IconButton(
                      icon: Icon(
                        obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined,
                        size: 18,
                      ),
                      onPressed: () => setModalState(() => obscure = !obscure),
                    ),
                  ),
                ),
                SizedBox(height: 12),
                TextField(
                  controller: confirmCtrl,
                  obscureText: obscure,
                  decoration: InputDecoration(
                    labelText: 'Confirm New Password *',
                  ),
                ),
                if (error != null) ...[
                  SizedBox(height: 8),
                  Text(error!, style: TextStyle(fontSize: 12, color: p.danger)),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.of(dialogCtx).pop(),
              child: Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      final nextPass = newPassCtrl.text.trim();
                      if (nextPass.length < 6) {
                        setModalState(
                          () =>
                              error = 'Password must be at least 6 characters.',
                        );
                        return;
                      }
                      if (newPassCtrl.text != confirmCtrl.text) {
                        setModalState(() => error = 'Passwords do not match.');
                        return;
                      }
                      setModalState(() {
                        saving = true;
                        error = null;
                      });
                      try {
                        await UiBlockingController.instance.run(
                          () => FirebaseAuthRepository(
                            ref.read(activeFirebaseAuthProvider),
                            ref.read(activeFirestoreProvider),
                          ).changeCurrentUserPassword(nextPass),
                          message: 'Updating password...',
                        );
                        ref.invalidate(currentUserProvider);
                        if (dialogCtx.mounted) {
                          Navigator.of(dialogCtx).pop();
                        }
                        if (context.mounted) {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.success,
                            message: 'Your new password has been saved.',
                          );
                        }
                      } catch (e) {
                        final msg = e.toString();
                        setModalState(() {
                          saving = false;
                          error = msg.contains('requires-recent-login')
                              ? 'For security, sign out and sign back in with your current password first, then update it.'
                              : msg;
                        });
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save New Password'),
            ),
          ],
        );
      },
    ),
  );
  newPassCtrl.dispose();
  confirmCtrl.dispose();
}

void showPortalGroupedMenuSheet(
  BuildContext context,
  PortalRole role,
  List<PortalNavItem> items, {
  required bool Function(PortalNavItem item) isSelected,
  required String Function(String en) tr,
}) {
  final p = context.schola;
  showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: p.surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
    ),
    builder: (sheetCtx) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetCtx).height * 0.82,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 14, 16, 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Portal Directory',
                          style: TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        Text(
                          'Jump directly to any workspace or mapping tool.',
                          style: TextStyle(fontSize: 12, color: p.textMuted),
                        ),
                      ],
                    ),
                    IconButton(
                      icon: AppIcon(
                        AppIcons.close,
                        size: 20,
                        color: p.textSecondary,
                      ),
                      onPressed: () => Navigator.pop(sheetCtx),
                    ),
                  ],
                ),
                SizedBox(height: 6),
                for (final grp in PortalNavGroup.values) ...[
                  if (items.any((i) => i.group == grp)) ...[
                    Padding(
                      padding: EdgeInsets.only(top: 14, bottom: 8),
                      child: Text(
                        grp.label.toUpperCase(),
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                          color: p.textMuted,
                        ),
                      ),
                    ),
                    LayoutBuilder(
                      builder: (ctx, constraints) {
                        final twoCols = constraints.maxWidth >= 460;
                        final tileWidth = twoCols
                            ? (constraints.maxWidth - 8) / 2
                            : constraints.maxWidth;
                        return Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: items.where((i) => i.group == grp).map((
                            item,
                          ) {
                            final itemSelected = isSelected(item);
                            return SizedBox(
                              width: tileWidth,
                              child: Material(
                                color: itemSelected
                                    ? p.primarySoftBg
                                    : p.surfaceSubtle,
                                borderRadius: BorderRadius.circular(10),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () {
                                    Navigator.pop(sheetCtx);
                                    PortalNavigator.go(context, item.path);
                                  },
                                  child: Container(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(10),
                                      border: Border.all(
                                        color: itemSelected
                                            ? p.primarySoftBorder
                                            : p.border,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 32,
                                          height: 32,
                                          decoration: BoxDecoration(
                                            color: itemSelected
                                                ? p.surface
                                                : p.surfaceMuted,
                                            borderRadius: BorderRadius.circular(
                                              8,
                                            ),
                                            border: Border.all(color: p.border),
                                          ),
                                          child: Center(
                                            child: AppIcon(
                                              item.appIcon,
                                              size: 16,
                                              color: itemSelected
                                                  ? p.primary
                                                  : p.textSecondary,
                                            ),
                                          ),
                                        ),
                                        SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                tr(item.labelFor(role)),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w700,
                                                  color: itemSelected
                                                      ? p.primary
                                                      : p.textPrimary,
                                                ),
                                              ),
                                              if (item.subtitle != null)
                                                Text(
                                                  item.subtitle!,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: p.textMuted,
                                                  ),
                                                ),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        );
                      },
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

void showPortalQuickJumpDialog(
  BuildContext context,
  WidgetRef ref, {
  required String currentPath,
  required String Function(String en) tr,
}) {
  final user = ref.read(currentUserProvider).value;
  final role = user?.role ?? PortalRole.admin;
  final searchCtrl = TextEditingController();
  final items = kPortalNavItems.where((i) => i.roles.contains(role)).toList();
  Timer? debounce;
  var query = '';
  var dialogOpen = true;
  var loadingLearners = false;

  showDialog<void>(
    context: context,
    builder: (dialogCtx) => Consumer(
      builder: (consumerCtx, modalRef, _) {
        final ecsState = modalRef.watch(schoolEcsProvider);
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            final p = ctx.schola;
            final classNameById = {
              for (final c in ecsState.classrooms) c.id: c.name,
            };
            final matchingPages = items
                .where(
                  (i) =>
                      query.isEmpty ||
                      i.labelFor(role).toLowerCase().contains(query) ||
                      (i.subtitle?.toLowerCase().contains(query) ?? false) ||
                      i.group.label.toLowerCase().contains(query),
                )
                .take(6)
                .toList();

            final scope = TeacherScope.resolve(
              ecsState,
              role: role,
              user: user,
            );
            final searchableLearners = [
              ...ecsState.activeLearners,
              ...ecsState.graduatedLearners.map((g) => g.learner),
              ...ecsState.transferredLearners.map((t) => t.learner),
            ];
            final matchingLearners = searchableLearners
                .where((l) {
                  if (role == PortalRole.parent) {
                    return user?.linkedLearnerIds.contains(l.id) ?? false;
                  }
                  if (role == PortalRole.teacher) {
                    return scope.canViewLearner(l);
                  }
                  return true;
                })
                .where((l) {
                  if (query.isEmpty) return true;
                  final streamName = (classNameById[l.classroomId] ?? '')
                      .toLowerCase();
                  return l.name.toLowerCase().contains(query) ||
                      l.admissionNo.toLowerCase().contains(query) ||
                      streamName.contains(query);
                })
                .take(6)
                .toList();

            final matchingClassrooms = (role == PortalRole.admin)
                ? ecsState.classrooms
                      .where(
                        (c) =>
                            query.isEmpty ||
                            c.name.toLowerCase().contains(query) ||
                            c.roomCode.toLowerCase().contains(query),
                      )
                      .take(4)
                      .toList()
                : <ClassroomEntity>[];

            final quickActions =
                <
                      ({
                        String title,
                        String subtitle,
                        IconData icon,
                        VoidCallback onTap,
                      })
                    >[
                      if (role == PortalRole.admin ||
                          role == PortalRole.teacher) ...[
                        (
                          title: 'Take Attendance Register',
                          subtitle: 'Open today\'s register sheet',
                          icon: Icons.fact_check_outlined,
                          onTap: () => PortalNavigator.go(context, '/register'),
                        ),
                        (
                          title: 'Open Weekly Timetable',
                          subtitle: 'View schedule grids & period slots',
                          icon: Icons.calendar_view_week_outlined,
                          onTap: () =>
                              PortalNavigator.go(context, '/timetable'),
                        ),
                      ],
                      if (role == PortalRole.admin) ...[
                        (
                          title: 'Enroll / Manage Learners',
                          subtitle: 'Jump to Setup · Learners tab',
                          icon: Icons.person_add_outlined,
                          onTap: () {
                            ref
                                    .read(
                                      schoolSetupRequestedTabProvider.notifier,
                                    )
                                    .state =
                                4;
                            PortalNavigator.go(context, '/setup');
                          },
                        ),
                        (
                          title: 'Manage Teachers',
                          subtitle: 'Jump to Setup · Teachers tab',
                          icon: Icons.badge_outlined,
                          onTap: () {
                            ref
                                    .read(
                                      schoolSetupRequestedTabProvider.notifier,
                                    )
                                    .state =
                                3;
                            PortalNavigator.go(context, '/setup');
                          },
                        ),
                        (
                          title: 'Manage Classrooms',
                          subtitle: 'Jump to Setup · Classrooms tab',
                          icon: Icons.meeting_room_outlined,
                          onTap: () {
                            ref
                                    .read(
                                      schoolSetupRequestedTabProvider.notifier,
                                    )
                                    .state =
                                2;
                            PortalNavigator.go(context, '/setup');
                          },
                        ),
                        (
                          title: 'School Years & Rollover',
                          subtitle: 'Jump to Setup · School Years tab',
                          icon: Icons.upgrade_outlined,
                          onTap: () {
                            ref
                                    .read(
                                      schoolSetupRequestedTabProvider.notifier,
                                    )
                                    .state =
                                6;
                            PortalNavigator.go(context, '/setup');
                          },
                        ),
                      ],
                    ]
                    .where(
                      (a) =>
                          query.isEmpty ||
                          a.title.toLowerCase().contains(query) ||
                          a.subtitle.toLowerCase().contains(query),
                    )
                    .take(5)
                    .toList();

            return AlertDialog(
              title: Row(
                children: [
                  AppIcon(AppIcons.bolt, color: p.primary, size: 20),
                  SizedBox(width: 8),
                  Text('Quick Jump', style: TextStyle(fontSize: 16)),
                ],
              ),
              content: SizedBox(
                width: 460,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    TextField(
                      controller: searchCtrl,
                      autofocus: true,
                      decoration: InputDecoration(
                        hintText:
                            'Search actions, pages, learner, or stream...',
                        prefixIcon: Padding(
                          padding: const EdgeInsets.all(12),
                          child: AppIcon(
                            AppIcons.search,
                            size: 18,
                            color: p.textMuted,
                          ),
                        ),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 42,
                          minHeight: 42,
                        ),
                        suffixIcon: searchCtrl.text.isNotEmpty
                            ? IconButton(
                                tooltip: 'Clear search',
                                icon: AppIcon(
                                  AppIcons.close,
                                  size: 16,
                                  color: p.textSecondary,
                                ),
                                onPressed: () {
                                  debounce?.cancel();
                                  searchCtrl.clear();
                                  setDialogState(() => query = '');
                                },
                              )
                            : null,
                      ),
                      onChanged: (value) {
                        debounce?.cancel();
                        final trimmed = value.trim().toLowerCase();
                        if (trimmed.isEmpty) {
                          setDialogState(() => query = '');
                          return;
                        }
                        debounce = Timer(const Duration(milliseconds: 280), () {
                          if (!dialogOpen) return;
                          setDialogState(() => query = trimmed);
                        });
                      },
                    ),
                    SizedBox(height: 12),
                    ConstrainedBox(
                      constraints: BoxConstraints(maxHeight: 340),
                      child: SingleChildScrollView(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (quickActions.isNotEmpty) ...[
                              Text(
                                'ACTIONS',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.6,
                                  color: p.textMuted,
                                ),
                              ),
                              SizedBox(height: 4),
                              ...quickActions.map(
                                (act) => ListTile(
                                  dense: true,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  leading: Icon(
                                    act.icon,
                                    size: 18,
                                    color: p.primary,
                                  ),
                                  title: Text(
                                    act.title,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  subtitle: Text(
                                    act.subtitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: p.textMuted,
                                    ),
                                  ),
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    act.onTap();
                                  },
                                ),
                              ),
                              Divider(height: 16, color: p.divider),
                            ],
                            if (matchingPages.isNotEmpty) ...[
                              Text(
                                'SECTIONS',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.6,
                                  color: p.textMuted,
                                ),
                              ),
                              SizedBox(height: 4),
                              ...matchingPages.map(
                                (item) => ListTile(
                                  dense: true,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  leading: AppIcon(
                                    item.appIcon,
                                    size: 18,
                                    color: p.primary,
                                  ),
                                  title: Text(
                                    item.labelFor(role),
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  subtitle: Text(
                                    item.subtitle != null
                                        ? '${item.group.label} · ${item.subtitle}'
                                        : item.group.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: p.textMuted,
                                    ),
                                  ),
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    PortalNavigator.go(context, item.path);
                                  },
                                ),
                              ),
                              Divider(height: 16, color: p.divider),
                            ],
                            if (role != PortalRole.parent &&
                                !ecsState.isScopeLoaded('learners:ALL')) ...[
                              Padding(
                                padding: const EdgeInsets.only(bottom: 6),
                                child: Wrap(
                                  spacing: 8,
                                  runSpacing: 4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  alignment: WrapAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      query.isEmpty
                                          ? 'Showing already-loaded learners only.'
                                          : 'Load all learners to search the whole school.',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: p.textMuted,
                                      ),
                                    ),
                                    TextButton.icon(
                                      onPressed: loadingLearners
                                          ? null
                                          : () async {
                                              setDialogState(
                                                () => loadingLearners = true,
                                              );
                                              await ref
                                                  .read(
                                                    schoolEcsProvider.notifier,
                                                  )
                                                  .ensureLearnersLoaded();
                                              if (dialogOpen) {
                                                setDialogState(
                                                  () => loadingLearners = false,
                                                );
                                              }
                                            },
                                      icon: const Icon(
                                        Icons.download_for_offline_outlined,
                                        size: 15,
                                      ),
                                      label: Text(
                                        loadingLearners
                                            ? 'Loading...'
                                            : 'Load All Learners',
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            if (matchingLearners.isNotEmpty) ...[
                              Text(
                                'LEARNERS',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.6,
                                  color: p.textMuted,
                                ),
                              ),
                              SizedBox(height: 4),
                              ...matchingLearners.map((l) {
                                final stream =
                                    classNameById[l.classroomId] ?? '';
                                return ListTile(
                                  dense: true,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  leading: Icon(
                                    Icons.person_outline,
                                    size: 18,
                                    color: p.textSecondary,
                                  ),
                                  title: Text(
                                    l.name,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  subtitle: Text(
                                    l.isExited
                                        ? '${l.admissionNo} · ${l.enrollmentStatus}'
                                        : (stream.isNotEmpty
                                              ? '${l.admissionNo} · $stream'
                                              : l.admissionNo),
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: p.textMuted,
                                    ),
                                  ),
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    PortalNavigator.go(
                                      context,
                                      '/learners/${l.id}',
                                    );
                                  },
                                );
                              }),
                            ],
                            if (matchingClassrooms.isNotEmpty) ...[
                              Divider(height: 16, color: p.divider),
                              Text(
                                'CLASSROOMS',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.6,
                                  color: p.textMuted,
                                ),
                              ),
                              SizedBox(height: 4),
                              ...matchingClassrooms.map(
                                (c) => ListTile(
                                  dense: true,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  contentPadding: EdgeInsets.symmetric(
                                    horizontal: 8,
                                  ),
                                  leading: AppIcon(
                                    AppIcons.classrooms,
                                    size: 18,
                                    color: p.textSecondary,
                                  ),
                                  title: Text(
                                    c.name,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  subtitle: Text(
                                    'Room ${c.roomCode}',
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: p.textMuted,
                                    ),
                                  ),
                                  onTap: () {
                                    Navigator.pop(ctx);
                                    PortalNavigator.go(
                                      context,
                                      '/classrooms/${c.id}',
                                    );
                                  },
                                ),
                              ),
                            ],
                            if (quickActions.isEmpty &&
                                matchingPages.isEmpty &&
                                matchingLearners.isEmpty &&
                                matchingClassrooms.isEmpty)
                              Padding(
                                padding: EdgeInsets.symmetric(vertical: 16),
                                child: Text(
                                  'No actions, modules, learners, or classrooms match "$query".',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: p.textMuted,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: Text('Close'),
                ),
              ],
            );
          },
        );
      },
    ),
  ).whenComplete(() {
    dialogOpen = false;
    debounce?.cancel();
    searchCtrl.dispose();
  });
}
