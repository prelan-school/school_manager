import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schola_ecs/features/learners/domain/learner.dart';
import '../core/ecs/academic_year.dart';
import '../core/ecs/ecs_providers.dart';
import '../core/i18n/i18n.dart';
import '../core/ecs/school_entity.dart';
import '../core/ecs/teacher_scope.dart';
import '../core/platform/web_io.dart';
import '../core/ui/app_icons.dart';
import '../core/widgets/action_feedback.dart';
import '../core/widgets/data_entry_templates_dialog.dart'
    deferred as data_entry_templates;
import '../core/widgets/deferred_route_view.dart';
import '../core/widgets/user_guide_dialog.dart' deferred as user_guide_dialog;
import '../features/auth/data/firebase_auth_repository.dart';
import '../features/auth/domain/auth_user.dart';
import '../features/class_register/presentation/widgets/absence_streaks_dialog.dart'
    deferred as absence_streaks_dialog;
import '../features/home/presentation/widgets/home_dashboard_dialogs.dart'
    deferred as home_dialogs;
import 'app_theme.dart';
import 'portal_nav_models.dart';
import 'portal_shell_dialogs.dart' deferred as shell_dialogs;
import 'router.dart';

class PortalShell extends ConsumerStatefulWidget {
  const PortalShell({
    super.key,
    required this.currentPath,
    required this.child,
  });

  final String currentPath;
  final Widget child;

  @override
  ConsumerState<PortalShell> createState() => _PortalShellState();
}

class _PortalShellState extends ConsumerState<PortalShell> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  bool _sidebarCollapsed = false;

  /// Parents whose sub-menu the user has opened (they also auto-open when a
  /// child page is active).
  final Set<String> _expandedParents = {};

  bool isFullScreen = false;
  bool _pwaCanPrompt = false;
  bool _pwaIsInstalled = false;
  VoidCallback? _unsubscribePwa;

  @override
  void initState() {
    super.initState();
    _syncPwaState();
    _unsubscribePwa = subscribePwaChanges(() {
      if (!mounted) return;
      setState(_syncPwaState);
    });
  }

  @override
  void dispose() {
    _unsubscribePwa?.call();
    super.dispose();
  }

  void _syncPwaState() {
    _pwaIsInstalled = pwaIsInstalled();
    _pwaCanPrompt = pwaCanPrompt();
  }

  Future<void> _triggerPwaInstall(BuildContext context) async {
    if (pwaCanPrompt()) {
      final accepted = await pwaPromptInstall();
      if (!mounted) return;
      setState(_syncPwaState);
      if (accepted && context.mounted) {
        showActionSnackBar(
          context,
          kind: ActionFeedbackKind.success,
          message: 'App installed. Open it from your home screen or desktop.',
        );
      }
      return;
    }
    if (pwaIsIOS() && context.mounted) {
      final p = context.schola;
      await showDialog<void>(
        context: context,
        builder: (dialogCtx) => AlertDialog(
          title: Row(
            children: [
              AppIcon(AppIcons.download, size: 19, color: p.primary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text(
                  'Install on iPhone or iPad',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          content: Text(
            '1. Tap the Share button in Safari.\n2. Scroll down and tap Add to Home Screen.\n3. Tap Add to confirm.',
            style: TextStyle(fontSize: 13.5, height: 1.5, color: p.textSecondary),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogCtx),
              child: const Text('Got It'),
            ),
          ],
        ),
      );
    }
  }

  bool _isSelected(PortalNavItem item) {
    return item.path == '/'
        ? widget.currentPath == '/'
        : widget.currentPath.startsWith(item.path);
  }

  bool _isExpanded(PortalNavItem parent, List<PortalNavItem> kids) =>
      _expandedParents.contains(parent.path) || kids.any(_isSelected);

  /// Group items in display order, with sub-items directly under their parent
  /// (hidden while the parent is collapsed, except in the icon-only rail).
  List<PortalNavItem> _orderedGroupItems(
    List<PortalNavItem> items,
    PortalNavGroup grp,
    bool collapsed,
  ) {
    final inGroup = items.where((i) => i.group == grp).toList();
    final result = <PortalNavItem>[];
    for (final top in inGroup.where((i) => i.parentPath == null)) {
      result.add(top);
      final kids = inGroup.where((i) => i.parentPath == top.path).toList();
      if (kids.isEmpty) continue;
      if (collapsed || _isExpanded(top, kids)) result.addAll(kids);
    }
    return result;
  }

  String _tr(String en) => translate(ref.read(langProvider), en);

  String _initialsFor(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((part) => part.isNotEmpty)
        .toList();

    if (parts.isEmpty) return 'SC';

    if (parts.length == 1) {
      return parts.first
          .substring(0, parts.first.length >= 2 ? 2 : 1)
          .toUpperCase();
    }

    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  String _roleTitle(PortalRole role) {
    switch (role) {
      case PortalRole.admin:
        return 'Administrator';
      case PortalRole.teacher:
        return 'Educator';
      case PortalRole.parent:
        return 'Parent Portal';
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(langProvider); // rebuild shell when the language changes
    final p = context.schola;
    final user = ref.watch(currentUserProvider).value;
    final firebaseReady = ref.watch(firebaseReadyProvider);
    final ecsState = ref.watch(schoolEcsProvider);
    final selectedParentChildId = ref.watch(selectedParentLearnerIdProvider);
    final themeMode = ref.watch(themeModeProvider);
    final isDark = themeMode == ThemeMode.dark;

    final role = user?.role ?? PortalRole.admin;
    final items = kPortalNavItems.where((i) => i.roles.contains(role)).toList();
    final selectedIdx = items.indexWhere(_isSelected);
    final activeItem = selectedIdx >= 0 ? items[selectedIdx] : items.first;

    final width = MediaQuery.sizeOf(context).width;
    final showPersistentSidebar = width >= 1024;
    final isMobile = width < 920;
    final isSm = width >= 800;

    final pendingStarterPasswordUser =
        (firebaseReady && user != null && user.inviteStatus == 'pending')
        ? user
        : null;
    final unverifiedAdminUser =
        (firebaseReady &&
            user != null &&
            isDefaultAdminEmail(user.email) &&
            !user.emailVerified)
        ? user
        : null;

    final parentChildren = role == PortalRole.parent
        ? (user == null || user.linkedLearnerIds.isEmpty
              ? ecsState.activeLearners
              : [
                  for (final id in user.linkedLearnerIds)
                    if (ecsState.findAnyLearnerById(id) != null)
                      ecsState.findAnyLearnerById(id)!,
                ])
        : <LearnerEntity>[];

    final activeChildId =
        parentChildren.any((l) => l.id == selectedParentChildId)
        ? selectedParentChildId
        : (parentChildren.isNotEmpty ? parentChildren.first.id : null);

    return CallbackShortcuts(
      bindings: {
        SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            runDeferredAction(
              context,
              moduleKey: 'portal_shell_dialogs',
              loadLibrary: shell_dialogs.loadLibrary,
              loadingMessage: 'Opening Quick Jump...',
              action: (ctx) => shell_dialogs.showPortalQuickJumpDialog(
                ctx,
                ref,
                currentPath: widget.currentPath,
                tr: _tr,
              ),
            ),
        SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
            runDeferredAction(
              context,
              moduleKey: 'portal_shell_dialogs',
              loadLibrary: shell_dialogs.loadLibrary,
              loadingMessage: 'Opening Quick Jump...',
              action: (ctx) => shell_dialogs.showPortalQuickJumpDialog(
                ctx,
                ref,
                currentPath: widget.currentPath,
                tr: _tr,
              ),
            ),
      },
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: p.canvas,
        drawer: showPersistentSidebar
            ? null
            : Drawer(
                width: 310,
                backgroundColor: p.surface,
                elevation: 0,
                surfaceTintColor: Colors.transparent,
                shape: const RoundedRectangleBorder(
                  borderRadius: BorderRadius.horizontal(
                    right: Radius.circular(24),
                  ),
                ),
                child: SafeArea(
                  child: _buildSidebarContent(
                    context: context,
                    p: p,
                    user: user,
                    role: role,
                    items: items,
                    parentChildren: parentChildren,
                    activeChildId: activeChildId,
                    collapsed: false,
                    inDrawer: true,
                    isDark: isDark,
                    firebaseReady: firebaseReady,
                  ),
                ),
              ),
        body: Row(
          children: [
            if (showPersistentSidebar)
              AnimatedContainer(
                duration: Duration(milliseconds: 180),
                width: _sidebarCollapsed ? 74 : 258,
                decoration: BoxDecoration(
                  color: p.surface,
                  border: Border(right: BorderSide(color: p.border)),
                ),
                child: SafeArea(
                  right: false,
                  child: _buildSidebarContent(
                    context: context,
                    p: p,
                    user: user,
                    role: role,
                    items: items,
                    parentChildren: parentChildren,
                    activeChildId: activeChildId,
                    collapsed: _sidebarCollapsed,
                    inDrawer: false,
                    isDark: isDark,
                    firebaseReady: firebaseReady,
                  ),
                ),
              ),
            Expanded(
              child: Column(
                children: [
                  _buildTopBar(
                    context: context,
                    p: p,
                    user: user,
                    role: role,
                    ecsState: ecsState,
                    activeItem: activeItem,
                    showPersistentSidebar: showPersistentSidebar,
                    isSm: isSm,
                    isDark: isDark,
                    firebaseReady: firebaseReady,
                  ),
                  if (pendingStarterPasswordUser != null)
                    _buildPendingSetupBanner(
                      context: context,
                      p: p,
                      user: pendingStarterPasswordUser,
                      isSm: isSm,
                    ),
                  if (unverifiedAdminUser != null)
                    _buildVerificationBanner(
                      context: context,
                      p: p,
                      unverifiedUser: unverifiedAdminUser,
                      isSm: isSm,
                    ),
                  Expanded(child: widget.child),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: !isMobile
            ? null
            : Container(
                decoration: BoxDecoration(
                  border: Border(top: BorderSide(color: p.border)),
                ),
                child: _buildBottomNav(context, role, items),
              ),
      ),
    );
  }

  void _openQuickJump(BuildContext context) {
    runDeferredAction(
      context,
      moduleKey: 'portal_shell_dialogs',
      loadLibrary: shell_dialogs.loadLibrary,
      loadingMessage: 'Opening Quick Jump...',
      action: (ctx) => shell_dialogs.showPortalQuickJumpDialog(
        ctx,
        ref,
        currentPath: widget.currentPath,
        tr: _tr,
      ),
    );
  }

  void _handleQuickAction(
    BuildContext context,
    String action, {
    required PortalRole role,
    required AuthUser? user,
  }) {
    final liveEcs = ref.read(schoolEcsProvider);
    final liveScope = TeacherScope.resolve(
      liveEcs,
      role: role,
      user: user,
    );
    switch (action) {
      case 'take_register':
        PortalNavigator.go(context, '/register');
        break;
      case 'log_absence':
        runDeferredAction(
          context,
          moduleKey: 'home_dashboard_dialogs',
          loadLibrary: home_dialogs.loadLibrary,
          loadingMessage: 'Opening absence logger...',
          action: (ctx) => home_dialogs.showQuickLogAbsenceDialog(
            ctx,
            ref,
            liveEcs,
            liveScope,
            role,
            user,
          ),
        );
        break;
      case 'absence_streaks':
        runDeferredAction(
          context,
          moduleKey: 'absence_streaks_dialog',
          loadLibrary: absence_streaks_dialog.loadLibrary,
          loadingMessage: 'Checking 3+ day absences...',
          action: (ctx) => absence_streaks_dialog.showAbsenceStreaksDialog(
            ctx,
            ref,
            role: role,
            user: user,
          ),
        );
        break;
      case 'enroll_learner':
        ref.read(schoolSetupRequestedTabProvider.notifier).state = 4;
        PortalNavigator.go(context, '/setup');
        break;
    }
  }

  Widget _buildTopBar({
    required BuildContext context,
    required ScholaPalette p,
    required AuthUser? user,
    required PortalRole role,
    required SchoolEcsState ecsState,
    required PortalNavItem activeItem,
    required bool showPersistentSidebar,
    required bool isSm,
    required bool isDark,
    required bool firebaseReady,
  }) {
    final hPad = isSm ? 20.0 : 14.0;
    final canQuickAct =
        role == PortalRole.admin || role == PortalRole.teacher;
    return LayoutBuilder(
      builder: (_, constraints) {
        final isCompactBar = constraints.maxWidth < 520;
        final brandLink = InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => PortalNavigator.go(context, '/'),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: isDark ? Colors.white : const Color(0xFF09090B),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Center(
                  child: AppIcon(
                    AppIcons.school,
                    color: isDark ? const Color(0xFF09090B) : Colors.white,
                    size: 18,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: Text(
                    ecsState.displaySchoolName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                      color: p.textPrimary,
                    ),
                  ),
                ),
              ),
            ],
          ),
        );

        return Container(
          decoration: BoxDecoration(
            color: p.surface,
            border: Border(bottom: BorderSide(color: p.border)),
          ),
          child: SafeArea(
            bottom: false,
            left: !showPersistentSidebar,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 10),
              child: Row(
                spacing: 8,
                children: [
                  if (!showPersistentSidebar) ...[
                    IconButton(
                      tooltip: 'Open Navigation Menu',
                      visualDensity: VisualDensity.compact,
                      onPressed: () => _scaffoldKey.currentState?.openDrawer(),
                      icon: AppIcon(AppIcons.menu, size: 20, color: p.textPrimary),
                    ),
                    if (isSm) ...[
                      brandLink,
                      AppIcon(AppIcons.chevronRight, size: 16, color: p.textMuted),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          _tr(activeItem.labelFor(role)),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: p.textSecondary,
                          ),
                        ),
                      ),
                    ] else
                      Expanded(
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: brandLink,
                        ),
                      ),
                  ] else ...[
                    IconButton(
                      tooltip: _sidebarCollapsed
                          ? 'Expand Navigation Sidebar'
                          : 'Collapse Navigation Sidebar',
                      visualDensity: VisualDensity.compact,
                      onPressed: () =>
                          setState(() => _sidebarCollapsed = !_sidebarCollapsed),
                      icon: AppIcon(
                        _sidebarCollapsed
                            ? AppIcons.sidebarOpen
                            : AppIcons.sidebar,
                        size: 19,
                        color: p.textSecondary,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: p.surfaceMuted,
                        borderRadius: BorderRadius.circular(6),
                        border: Border.all(color: p.border),
                      ),
                      child: Text(
                        activeItem.group.label,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: p.textSecondary,
                        ),
                      ),
                    ),
                    AppIcon(AppIcons.chevronRight, size: 16, color: p.textMuted),
                    Expanded(
                      child: Text(
                        _tr(activeItem.labelFor(role)),
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                  ],
                  _buildYearSwitcherMenu(
                    context: context,
                    p: p,
                    ecsState: ecsState,
                    role: role,
                    isSm: isSm,
                  ),
                  if (!isCompactBar) ...[
                    Tooltip(
                      message: 'Quick Jump (Ctrl+K)',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(9999),
                        onTap: () => _openQuickJump(context),
                        child: Container(
                          height: 38,
                          padding: EdgeInsets.symmetric(
                            horizontal: isSm ? 14 : 10,
                          ),
                          decoration: BoxDecoration(
                            color: p.surfaceSubtle,
                            borderRadius: BorderRadius.circular(9999),
                            border: Border.all(color: p.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AppIcon(AppIcons.search, size: 16, color: p.textMuted),
                              if (isSm && showPersistentSidebar) ...[
                                const SizedBox(width: 8),
                                Text(
                                  'Quick Jump',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w500,
                                    color: p.textSecondary,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: p.surfaceMuted,
                                    borderRadius: BorderRadius.circular(4),
                                    border: Border.all(color: p.border),
                                  ),
                                  child: Text(
                                    'Ctrl K',
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 10,
                                      fontWeight: FontWeight.w700,
                                      color: p.textMuted,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    ),
                    if (canQuickAct)
                      PopupMenuButton<String>(
                        tooltip: 'Quick Actions',
                        color: p.surface,
                        elevation: 4,
                        shadowColor: const Color(0x1A0F172A),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                          side: BorderSide(color: p.border),
                        ),
                        onSelected: (action) => _handleQuickAction(
                          context,
                          action,
                          role: role,
                          user: user,
                        ),
                        itemBuilder: (_) => [
                          const PopupMenuItem(
                            value: 'take_register',
                            child: Row(
                              children: [
                                AppIcon(AppIcons.register, size: 17),
                                SizedBox(width: 8),
                                Text('Take Register'),
                              ],
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'log_absence',
                            child: Row(
                              children: [
                                AppIcon(AppIcons.userOff, size: 17),
                                SizedBox(width: 8),
                                Text('Log Absence'),
                              ],
                            ),
                          ),
                          const PopupMenuItem(
                            value: 'absence_streaks',
                            child: Row(
                              children: [
                                AppIcon(AppIcons.eventBusy, size: 17),
                                SizedBox(width: 8),
                                Text('3+ Day Absences'),
                              ],
                            ),
                          ),
                          if (role == PortalRole.admin)
                            const PopupMenuItem(
                              value: 'enroll_learner',
                              child: Row(
                                children: [
                                  AppIcon(AppIcons.userAdd, size: 17),
                                  SizedBox(width: 8),
                                  Text('Add Learner'),
                                ],
                              ),
                            ),
                        ],
                        child: Container(
                          height: 38,
                          padding: EdgeInsets.symmetric(
                            horizontal: isSm ? 12 : 10,
                          ),
                          decoration: BoxDecoration(
                            color: p.surfaceSubtle,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: p.border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              AppIcon(
                                AppIcons.bolt,
                                size: 16,
                                color: p.primary,
                              ),
                              if (isSm) ...[
                                const SizedBox(width: 6),
                                Text(
                                  'Quick Actions',
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary,
                                  ),
                                ),
                                const SizedBox(width: 2),
                                AppIcon(
                                  AppIcons.chevronDown,
                                  size: 16,
                                  color: p.textSecondary,
                                ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    if (!_pwaIsInstalled && _pwaCanPrompt)
                      Tooltip(
                        message: 'Install app on this device',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () => _triggerPwaInstall(context),
                          child: Container(
                            height: 38,
                            padding: EdgeInsets.symmetric(
                              horizontal: isSm ? 12 : 10,
                            ),
                            decoration: BoxDecoration(
                              color: p.surfaceSubtle,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: p.border),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                AppIcon(
                                  AppIcons.download,
                                  size: 16,
                                  color: p.primary,
                                ),
                                if (isSm) ...[
                                  const SizedBox(width: 6),
                                  Text(
                                    'Install App',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      fontWeight: FontWeight.w600,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                  PopupMenuButton<PortalMenuItem>(
                    tooltip: isCompactBar
                        ? 'Menu and Settings'
                        : 'Settings and Account',
                    color: p.surface,
                    elevation: 4,
                    shadowColor: const Color(0x1A0F172A),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: p.border),
                    ),
                    icon: Tooltip(
                      message: isCompactBar ? 'Menu & Settings' : 'Settings',
                      child: AppIcon(
                        isCompactBar
                            ? AppIcons.moreVertical
                            : AppIcons.settings,
                        size: 19,
                        color: p.textSecondary,
                      ),
                    ),
                    onSelected: (value) {
                      value.onSelected();
                    },
                    itemBuilder: (_) {
                      return <PopupMenuEntry<PortalMenuItem>>[
                        if (isCompactBar) ...[
                          PopupMenuItem<PortalMenuItem>(
                            value: PortalMenuItem(
                              'Quick Jump',
                              () => _openQuickJump(context),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.max,
                              spacing: 8,
                              children: [
                                AppIcon(
                                  AppIcons.search,
                                  size: 16,
                                  color: p.textSecondary,
                                ),
                                Text(
                                  'Quick Jump',
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (canQuickAct) ...[
                            const PopupMenuDivider(),
                            PopupMenuItem<PortalMenuItem>(
                              value: PortalMenuItem(
                                'Take Register',
                                () => _handleQuickAction(
                                  context,
                                  'take_register',
                                  role: role,
                                  user: user,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.max,
                                spacing: 8,
                                children: [
                                  AppIcon(
                                    AppIcons.register,
                                    size: 16,
                                    color: p.primary,
                                  ),
                                  Text(
                                    'Take Register',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            PopupMenuItem<PortalMenuItem>(
                              value: PortalMenuItem(
                                'Log Absence',
                                () => _handleQuickAction(
                                  context,
                                  'log_absence',
                                  role: role,
                                  user: user,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.max,
                                spacing: 8,
                                children: [
                                  AppIcon(
                                    AppIcons.userOff,
                                    size: 16,
                                    color: p.primary,
                                  ),
                                  Text(
                                    'Log Absence',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            PopupMenuItem<PortalMenuItem>(
                              value: PortalMenuItem(
                                '3+ Day Absences',
                                () => _handleQuickAction(
                                  context,
                                  'absence_streaks',
                                  role: role,
                                  user: user,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.max,
                                spacing: 8,
                                children: [
                                  AppIcon(
                                    AppIcons.eventBusy,
                                    size: 16,
                                    color: p.warning,
                                  ),
                                  Text(
                                    '3+ Day Absences',
                                    style: TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (role == PortalRole.admin)
                              PopupMenuItem<PortalMenuItem>(
                                value: PortalMenuItem(
                                  'Add Learner',
                                  () => _handleQuickAction(
                                    context,
                                    'enroll_learner',
                                    role: role,
                                    user: user,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.max,
                                  spacing: 8,
                                  children: [
                                    AppIcon(
                                      AppIcons.userAdd,
                                      size: 16,
                                      color: p.primary,
                                    ),
                                    Text(
                                      'Add Learner',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                        color: p.textSecondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                          const PopupMenuDivider(),
                        ],
                        PopupMenuItem<PortalMenuItem>(
                          value: PortalMenuItem(
                            'User Guide (Web & PDF)',
                            () => runDeferredAction(
                              context,
                              moduleKey: 'user_guide_dialog',
                              loadLibrary: user_guide_dialog.loadLibrary,
                              loadingMessage: 'Opening User Guide...',
                              action: (ctx) =>
                                  user_guide_dialog.showScholaUserGuideDialog(
                                    ctx,
                                  ),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.max,
                            spacing: 8,
                            children: [
                              AppIcon(
                                AppIcons.bookOpen,
                                size: 16,
                                color: p.textSecondary,
                              ),
                              Text(
                                'User Guide (Web & PDF)',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: p.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                    if (!pwaIsInstalled() && (pwaCanPrompt() || pwaIsIOS())) ...[
                      const PopupMenuDivider(),
                      PopupMenuItem<PortalMenuItem>(
                        value: PortalMenuItem(
                          'Install App',
                          () => _triggerPwaInstall(context),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.max,
                          spacing: 8,
                          children: [
                            AppIcon(
                              AppIcons.download,
                              size: 16,
                              color: p.primary,
                            ),
                            Text(
                              'Install App',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: p.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (role == PortalRole.admin ||
                        role == PortalRole.teacher) ...[
                      PopupMenuDivider(),
                      PopupMenuItem<PortalMenuItem>(
                        value: PortalMenuItem('Data Templates', () {
                          final liveEcs = ref.read(schoolEcsProvider);
                          final liveScope = TeacherScope.resolve(
                            liveEcs,
                            role: role,
                            user: user,
                          );
                          runDeferredAction(
                            context,
                            moduleKey: 'data_entry_templates',
                            loadLibrary: data_entry_templates.loadLibrary,
                            loadingMessage: 'Opening data templates...',
                            action: (ctx) => data_entry_templates
                                .showDataEntryTemplatesDialog(
                                  context: ctx,
                                  ecs: liveEcs,
                                  teacherScope: liveScope,
                                ),
                          );
                        }),
                        child: Row(
                          mainAxisSize: MainAxisSize.max,
                          spacing: 8,
                          children: [
                            AppIcon(
                              AppIcons.download,
                              size: 16,
                              color: p.textSecondary,
                            ),
                            Text(
                              'Data Templates',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    PopupMenuDivider(),
                    PopupMenuItem(
                      value: PortalMenuItem(
                        isDark ? 'Switch to Light Mode' : 'Switch to Dark Mode',
                        () {
                          final nextDark = !isDark;
                          ref.read(themeModeProvider.notifier).state = nextDark
                              ? ThemeMode.dark
                              : ThemeMode.light;
                        },
                      ),
                      child: Tooltip(
                        message: isDark
                            ? 'Switch to Light Mode'
                            : 'Switch to Dark Mode',
                        child: Row(
                          mainAxisSize: MainAxisSize.max,
                          spacing: 8,
                          children: [
                            AppIcon(
                              isDark ? AppIcons.sun : AppIcons.moon,
                              size: 17,
                              color: isDark
                                  ? const Color(0xFFF59E0B)
                                  : p.textSecondary,
                            ),

                            Text(
                              'Theme',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: p.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                    PopupMenuDivider(),
                    PopupMenuItem<PortalMenuItem>(
                      value: firebaseReady && user != null && !user.isDemoMode
                          ? PortalMenuItem('Update Password', () {
                              runDeferredAction(
                                context,
                                moduleKey: 'portal_shell_dialogs',
                                loadLibrary: shell_dialogs.loadLibrary,
                                loadingMessage: 'Opening password settings...',
                                action: (ctx) => shell_dialogs
                                    .showPortalChangePasswordDialog(ctx, ref),
                              );
                            })
                          : null,
                      child: Row(
                        mainAxisSize: MainAxisSize.max,
                        spacing: 8,
                        children: [
                          AppIcon(
                            AppIcons.key,
                            size: 15,
                            color: p.textSecondary,
                          ),
                          Text(
                            _tr('Update Password'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    PopupMenuDivider(),
                    PopupMenuItem<PortalMenuItem>(
                      value: PortalMenuItem(
                        user != null ? _tr('Sign Out') : 'Sign In',
                        () async {
                          if (user != null) {
                            bool? result = await showDialog<bool>(
                              barrierColor: Colors.black.withValues(alpha: .7),
                              context: context,
                              builder: (context) {
                                return AlertDialog(
                                  title: Row(
                                    children: [
                                      Container(
                                        width: 36,
                                        height: 36,
                                        decoration: BoxDecoration(
                                          color: p.dangerSoftBg,
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          border: Border.all(
                                            color: p.dangerBorder,
                                          ),
                                        ),
                                        child: Center(
                                          child: AppIcon(
                                            AppIcons.logout,
                                            size: 18,
                                            color: p.danger,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Text(
                                          'Sign out of your account',
                                          style: TextStyle(
                                            fontSize: 17,
                                            fontWeight: FontWeight.w700,
                                            color: p.textPrimary,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  content: Text(
                                    'You can sign back in anytime with your school credentials.',
                                    style: TextStyle(
                                      fontSize: 13.5,
                                      color: p.textSecondary,
                                    ),
                                  ),
                                  actions: [
                                    OutlinedButton(
                                      onPressed: () {
                                        Navigator.pop(context, false);
                                      },
                                      child: const Text('Cancel'),
                                    ),
                                    FilledButton(
                                      onPressed: () {
                                        Navigator.pop(context, true);
                                      },
                                      child: const Text('Sign Out'),
                                    ),
                                  ],
                                );
                              },
                            );
                            if (result == true) {
                              await _handleSignOut(
                                context,
                                user,
                                firebaseReady,
                              );
                            }
                          } else {
                            PortalNavigator.go(context, '/login');
                          }
                        },
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.max,
                        spacing: 8,
                        children: [
                          AppIcon(
                            AppIcons.logout,
                            size: 15,
                            color: p.textSecondary,
                          ),
                          Text(
                            _tr('Sign Out'),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ];
                },
              ),
            ],
          ),
        ),
      ),
    );
      },
    );
  }

  Widget _buildYearSwitcherMenu({
    required BuildContext context,
    required ScholaPalette p,
    required SchoolEcsState ecsState,
    required PortalRole role,
    required bool isSm,
  }) {
    final activeYear = ecsState.activeYearEntity;
    final years = ecsState.academicYears.isNotEmpty
        ? ecsState.academicYears
        : defaultAcademicYears;
    final statusColor = activeYear.status == AcademicYearStatus.active
        ? p.success
        : (activeYear.status == AcademicYearStatus.planned
              ? p.primary
              : p.textMuted);
    return Tooltip(
      message: 'Switch Academic Year (${activeYear.label})',
      child: PopupMenuButton<String>(
        tooltip: '',
        color: p.surface,
        elevation: 4,
        shadowColor: const Color(0x1A0F172A),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: p.border),
        ),
        initialValue: ecsState.activeAcademicYear,
        onSelected: (selected) async {
          if (selected == '__manage__') {
            PortalNavigator.go(context, '/setup');
            return;
          }
          await ref
              .read(schoolEcsProvider.notifier)
              .setActiveAcademicYear(selected);
          if (!context.mounted) return;
          showActionSnackBar(
            context,
            kind: ActionFeedbackKind.info,
            duration: Duration(seconds: 2),
            message: 'Viewing Academic Year $selected.',
          );
        },
        itemBuilder: (ctx) => [
          for (final y in years)
            PopupMenuItem<String>(
              value: y.year,
              child: Row(
                children: [
                  Icon(
                    y.year == ecsState.activeAcademicYear
                        ? Icons.radio_button_checked
                        : Icons.radio_button_off,
                    size: 16,
                    color: y.year == ecsState.activeAcademicYear
                        ? p.primary
                        : p.textMuted,
                  ),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      y.year,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: y.year == ecsState.activeAcademicYear
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: p.textPrimary,
                      ),
                    ),
                  ),
                  SizedBox(width: 10),
                  Text(
                    y.status.label,
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: y.status == AcademicYearStatus.active
                          ? p.success
                          : (y.status == AcademicYearStatus.planned
                                ? p.primary
                                : p.textMuted),
                    ),
                  ),
                ],
              ),
            ),
          if (role == PortalRole.admin) ...[
            PopupMenuDivider(),
            PopupMenuItem<String>(
              value: '__manage__',
              child: Row(
                children: [
                  AppIcon(AppIcons.settings, size: 16, color: p.textSecondary),
                  SizedBox(width: 8),
                  Text('Manage Academic Years'),
                ],
              ),
            ),
          ],
        ],
        child: Container(
          height: 38,
          padding: EdgeInsets.symmetric(horizontal: isSm ? 12 : 9),
          decoration: BoxDecoration(
            color: p.surfaceSubtle,
            borderRadius: BorderRadius.circular(9999),
            border: Border.all(color: p.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: statusColor,
                ),
              ),
              const SizedBox(width: 7),
              Text(
                activeYear.year,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              if (isSm) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1.5,
                  ),
                  decoration: BoxDecoration(
                    color: statusColor.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(9999),
                  ),
                  child: Text(
                    activeYear.status.label,
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 3),
              AppIcon(AppIcons.chevronDown, size: 16, color: p.textSecondary),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _handleSignOut(
    BuildContext context,
    AuthUser user,
    bool firebaseReady,
  ) async {
    ref.read(demoSessionProvider.notifier).state = null;
    if (firebaseReady && !user.isDemoMode) {
      await FirebaseAuthRepository(
        ref.read(activeFirebaseAuthProvider),
        ref.read(activeFirestoreProvider),
      ).signOut();
    }
    if (context.mounted) {
      PortalNavigator.go(context, '/login');
    }
  }

  Widget _buildSidebarContent({
    required BuildContext context,
    required ScholaPalette p,
    required AuthUser? user,
    required PortalRole role,
    required List<PortalNavItem> items,
    required List<LearnerEntity> parentChildren,
    required String? activeChildId,
    required bool collapsed,
    required bool inDrawer,
    required bool isDark,
    required bool firebaseReady,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Brand Header
        Container(
          height: 68,
          padding: EdgeInsets.symmetric(horizontal: collapsed ? 14 : 18),
          decoration: BoxDecoration(
            color: p.surface,
            border: Border(bottom: BorderSide(color: p.border)),
          ),
          child: Row(
            mainAxisAlignment: collapsed
                ? MainAxisAlignment.center
                : MainAxisAlignment.start,
            children: [
              if (collapsed)
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () {
                    if (inDrawer) Navigator.pop(context);
                    PortalNavigator.go(context, '/');
                  },
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: isDark ? Colors.white : const Color(0xFF09090B),
                      borderRadius: BorderRadius.circular(11),
                      boxShadow: [
                        BoxShadow(
                          color:
                              (isDark ? Colors.white : const Color(0xFF09090B))
                                  .withValues(alpha: 0.15),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Center(
                      child: AppIcon(
                        AppIcons.school,
                        color: isDark ? const Color(0xFF09090B) : Colors.white,
                        size: 20,
                      ),
                    ),
                  ),
                )
              else
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () {
                      if (inDrawer) Navigator.pop(context);
                      PortalNavigator.go(context, '/');
                    },
                    child: Row(
                      children: [
                        Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            color: isDark
                                ? Colors.white
                                : const Color(0xFF09090B),
                            borderRadius: BorderRadius.circular(11),
                            boxShadow: [
                              BoxShadow(
                                color:
                                    (isDark
                                            ? Colors.white
                                            : const Color(0xFF09090B))
                                        .withValues(alpha: 0.15),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Center(
                            child: AppIcon(
                              AppIcons.school,
                              color: isDark
                                  ? const Color(0xFF09090B)
                                  : Colors.white,
                              size: 20,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                ref.watch(schoolEcsProvider).displaySchoolName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.3,
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 1),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 1.5,
                                ),
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? const Color(0xFF1E1E22)
                                      : const Color(0xFFF1F3F5),
                                  borderRadius: BorderRadius.circular(5),
                                  border: Border.all(
                                    color: isDark
                                        ? const Color(0xFF2E2E34)
                                        : const Color(0xFFE5E7EB),
                                  ),
                                ),
                                child: Text(
                                  _roleTitle(role).toUpperCase(),
                                  style: TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: 0.5,
                                    color: isDark
                                        ? const Color(0xFFFAFAFA)
                                        : const Color(0xFF0F172A),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (inDrawer)
                IconButton(
                  tooltip: 'Close Menu',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.pop(context),
                  icon: AppIcon(
                    AppIcons.close,
                    size: 19,
                    color: p.textSecondary,
                  ),
                ),
            ],
          ),
        ),

        // Parent Child Switcher (when Parent role and expanded)
        if (!collapsed &&
            role == PortalRole.parent &&
            parentChildren.isNotEmpty) ...[
          Padding(
            padding: EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: DropdownButtonFormField<String>(
              key: ValueKey(('shell_child', activeChildId)),
              initialValue: activeChildId,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: 'Active Child Profile',
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 9,
                ),
              ),
              items: parentChildren
                  .map(
                    (l) => DropdownMenuItem<String>(
                      value: l.id,
                      child: Text(
                        '${l.name} (${l.admissionNo})',
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12),
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (nextId) {
                if (nextId == null) return;
                final picked = parentChildren
                    .where((c) => c.id == nextId)
                    .firstOrNull;
                ref.read(selectedParentLearnerIdProvider.notifier).state =
                    nextId;
                if (widget.currentPath.startsWith('/learners/')) {
                  PortalNavigator.go(context, '/learners/$nextId');
                }
                if (inDrawer) Navigator.pop(context);
                if (picked != null) {
                  showActionSnackBar(
                    context,
                    kind: ActionFeedbackKind.info,
                    duration: Duration(seconds: 2),
                    message: 'Switched to ${picked.name}.',
                  );
                }
              },
            ),
          ),
        ],

        // Scrollable Grouped Nav Links
        Expanded(
          child: ListView(
            padding: EdgeInsets.symmetric(
              horizontal: collapsed ? 10 : 12,
              vertical: 10,
            ),
            children: [
              for (final grp in PortalNavGroup.values)
                if (items.any((i) => i.group == grp)) ...[
                  if (!collapsed)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 14, 10, 6),
                      child: Text(
                        grp.label.toUpperCase(),
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.1,
                          color: p.textMuted,
                        ),
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Divider(height: 1, color: p.divider),
                    ),
                  ..._orderedGroupItems(items, grp, collapsed).map((item) {
                    final selected = _isSelected(item);
                    final isChild = item.parentPath != null;
                    final kids = items
                        .where((i) => i.parentPath == item.path)
                        .toList();
                    final hasKids = kids.isNotEmpty;
                    final expanded = hasKids && _isExpanded(item, kids);
                    final childActive = hasKids && kids.any(_isSelected);

                    final activeBg = isDark
                        ? Colors.white
                        : const Color(0xFF09090B);
                    final activeFg = isDark
                        ? const Color(0xFF09090B)
                        : Colors.white;

                    final tileContent = Material(
                      color: selected
                          ? activeBg
                          : (childActive && !collapsed
                                ? p.surfaceMuted
                                : Colors.transparent),
                      borderRadius: BorderRadius.circular(9999),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(9999),
                        hoverColor: selected ? null : p.surfaceMuted,
                        onTap: () {
                          if (hasKids) {
                            setState(() => _expandedParents.add(item.path));
                          }
                          if (inDrawer) Navigator.pop(context);
                          PortalNavigator.go(context, item.path);
                        },
                        child: Container(
                          padding: EdgeInsets.fromLTRB(
                            collapsed ? 0 : 16,
                            isChild ? 8 : 10,
                            collapsed ? 0 : 14,
                            isChild ? 8 : 10,
                          ),
                          decoration: selected
                              ? BoxDecoration(
                                  borderRadius: BorderRadius.circular(9999),
                                  boxShadow: [
                                    BoxShadow(
                                      color: activeBg.withValues(
                                        alpha: isDark ? 0.20 : 0.16,
                                      ),
                                      blurRadius: 10,
                                      offset: const Offset(0, 3),
                                    ),
                                  ],
                                )
                              : null,
                          child: Row(
                            mainAxisAlignment: collapsed
                                ? MainAxisAlignment.center
                                : MainAxisAlignment.start,
                            children: [
                              AppIcon(
                                item.appIcon,
                                size: isChild ? 16 : 18,
                                color: selected ? activeFg : p.textSecondary,
                              ),
                              if (!collapsed) ...[
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        _tr(item.labelFor(role)),
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: isChild ? 12.5 : 13,
                                          fontWeight: selected
                                              ? FontWeight.w700
                                              : FontWeight.w500,
                                          color: selected
                                              ? activeFg
                                              : p.textPrimary,
                                        ),
                                      ),
                                      if (inDrawer &&
                                          item.subtitle != null &&
                                          !isChild)
                                        Text(
                                          item.subtitle!,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: selected
                                                ? activeFg.withValues(
                                                    alpha: 0.75,
                                                  )
                                                : p.textMuted,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                                if (hasKids)
                                  InkWell(
                                    borderRadius: BorderRadius.circular(6),
                                    onTap: () => setState(() {
                                      if (_expandedParents.contains(
                                        item.path,
                                      )) {
                                        _expandedParents.remove(item.path);
                                      } else {
                                        _expandedParents.add(item.path);
                                      }
                                    }),
                                    child: Container(
                                      padding: const EdgeInsets.all(4),
                                      decoration: BoxDecoration(
                                        color: selected
                                            ? (isDark
                                                      ? Colors.black
                                                      : Colors.white)
                                                  .withValues(alpha: 0.14)
                                            : p.surfaceMuted,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: AppIcon(
                                        expanded
                                            ? AppIcons.chevronUp
                                            : AppIcons.chevronDown,
                                        size: 16,
                                        color: selected
                                            ? activeFg
                                            : p.textSecondary,
                                      ),
                                    ),
                                  ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );

                    final wrappedTile = (isChild && !collapsed)
                        ? Padding(
                            padding: const EdgeInsets.only(left: 16),
                            child: Container(
                              decoration: BoxDecoration(
                                border: Border(
                                  left: BorderSide(
                                    color: selected ? p.primary : p.border,
                                    width: selected ? 2 : 1.5,
                                  ),
                                ),
                              ),
                              padding: const EdgeInsets.only(left: 8),
                              child: tileContent,
                            ),
                          )
                        : tileContent;

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: collapsed
                          ? Tooltip(
                              message: _tr(item.labelFor(role)),
                              child: wrappedTile,
                            )
                          : wrappedTile,
                    );
                  }),
                ],
            ],
          ),
        ),

        // Sidebar Footer: User Profile Card & Mobile Utilities
        Divider(height: 1, color: p.divider),
        if (!collapsed && user != null)
          Padding(
            padding: EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.surfaceSubtle,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 38,
                        height: 38,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: isDark
                              ? const Color(0xFF26262A)
                              : const Color(0xFFF1F3F5),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: p.border),
                        ),
                        child: Text(
                          _initialsFor(user.displayName),
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                            color: isDark
                                ? const Color(0xFFFAFAFA)
                                : const Color(0xFF0F172A),
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user.displayName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                            Text(
                              '${_roleTitle(role)}${user.email.isNotEmpty ? ' · ${user.email}' : ''}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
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
                if (inDrawer) ...[
                  SizedBox(height: 8),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(context);
                        _handleSignOut(context, user, firebaseReady);
                      },
                      icon: AppIcon(
                        AppIcons.logout,
                        size: 15,
                        color: p.textSecondary,
                      ),
                      label: Text(_tr('Sign Out')),
                    ),
                  ),
                ],
              ],
            ),
          )
        else if (collapsed && user != null)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: Tooltip(
                message: '${user.displayName} (${_roleTitle(role)})',
                child: Container(
                  width: 36,
                  height: 36,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF26262A)
                        : const Color(0xFFF1F3F5),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.border),
                  ),
                  child: Text(
                    _initialsFor(user.displayName),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: isDark
                          ? const Color(0xFFFAFAFA)
                          : const Color(0xFF0F172A),
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildPendingSetupBanner({
    required BuildContext context,
    required ScholaPalette p,
    required AuthUser user,
    required bool isSm,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(isSm ? 24 : 16, 12, isSm ? 24 : 16, 0),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 1440),
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: p.primarySoftBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.primarySoftBorder),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppIcon(AppIcons.key, size: 16, color: p.primary),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Signed in with a temporary password. Set your own password inside the app or send a reset link.',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: p.textPrimary,
                        ),
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    OutlinedButton(
                      onPressed: () async {
                        try {
                          await FirebaseAuthRepository(
                            ref.read(activeFirebaseAuthProvider),
                            ref.read(activeFirestoreProvider),
                          ).sendPasswordResetEmail(user.email);
                          if (!context.mounted) return;
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.info,
                            message:
                                'Reset link requested for ${user.email}. Check Inbox or Spam.',
                          );
                        } catch (e) {
                          if (!context.mounted) return;
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.error,
                            message: 'Could not send reset email: $e',
                          );
                        }
                      },
                      child: Text(
                        'Send Reset Link',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                    FilledButton(
                      onPressed: () => runDeferredAction(
                        context,
                        moduleKey: 'portal_shell_dialogs',
                        loadLibrary: shell_dialogs.loadLibrary,
                        loadingMessage: 'Opening password setup...',
                        action: (ctx) => shell_dialogs
                            .showPortalChangePasswordDialog(ctx, ref),
                      ),
                      child: Text(
                        'Set Own Password',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildVerificationBanner({
    required BuildContext context,
    required ScholaPalette p,
    required AuthUser unverifiedUser,
    required bool isSm,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(isSm ? 24 : 16, 12, isSm ? 24 : 16, 0),
      child: Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 1440),
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: p.warningSoftBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: p.warningBorder),
            ),
            child: Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.mark_email_unread_outlined,
                      size: 16,
                      color: p.warning,
                    ),
                    SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        isDefaultAdminEmail(unverifiedUser.email)
                            ? 'Verify ${unverifiedUser.email} to activate full school administrator permissions.'
                            : 'Verify ${unverifiedUser.email} to unlock full school portal access.',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: p.warning,
                        ),
                      ),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    OutlinedButton(
                      onPressed: () async {
                        try {
                          await FirebaseAuthRepository(
                            ref.read(activeFirebaseAuthProvider),
                            ref.read(activeFirestoreProvider),
                          ).resendVerificationEmail();
                          if (!context.mounted) return;
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.info,
                            message:
                                'Verification email sent to ${unverifiedUser.email}.',
                          );
                        } catch (e) {
                          if (!context.mounted) return;
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.error,
                            message: 'Could not send verification email: $e',
                          );
                        }
                      },
                      child: Text(
                        'Resend Email',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                    FilledButton(
                      onPressed: () async {
                        final refreshed = await FirebaseAuthRepository(
                          ref.read(activeFirebaseAuthProvider),
                          ref.read(activeFirestoreProvider),
                        ).reloadCurrentUser();
                        if (!context.mounted) return;
                        if (refreshed?.emailVerified ?? false) {
                          ref
                                  .read(
                                    firebaseAuthSyncWarningProvider.notifier,
                                  )
                                  .state =
                              null;
                          ref.invalidate(currentUserProvider);
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.success,
                            message:
                                'Email verified! Account access activated.',
                          );
                        } else {
                          showActionSnackBar(
                            context,
                            kind: ActionFeedbackKind.warning,
                            message:
                                'Email is still unverified. Click the link in your inbox first.',
                          );
                        }
                      },
                      child: Text(
                        "I've Verified",
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomNav(
    BuildContext context,
    PortalRole role,
    List<PortalNavItem> items,
  ) {
    final p = context.schola;
    final isDark = p.isDark;
    final activeBg = isDark ? Colors.white : const Color(0xFF09090B);
    final activeFg = isDark ? const Color(0xFF09090B) : Colors.white;

    final List<({AppIconData icon, String label, String? path})> navEntries;
    final int selectedIndex;

    if (role == PortalRole.parent) {
      selectedIndex = widget.currentPath.startsWith('/learners') ? 1 : 0;
      navEntries = [
        (icon: AppIcons.home, label: _tr('School Events'), path: '/'),
        (
          icon: AppIcons.learners,
          label: _tr('Child Details'),
          path: '/learners',
        ),
      ];
    } else {
      const quickPaths = ['/', '/timetable', '/register', '/learners'];
      final quickIdx = quickPaths.indexWhere(
        (path) => path == '/'
            ? widget.currentPath == '/'
            : widget.currentPath.startsWith(path),
      );
      selectedIndex = quickIdx >= 0 ? quickIdx : 4;
      navEntries = const [
        (icon: AppIcons.home, label: 'Home', path: '/'),
        (icon: AppIcons.timetable, label: 'Timetable', path: '/timetable'),
        (icon: AppIcons.register, label: 'Register', path: '/register'),
        (icon: AppIcons.learners, label: 'Learners', path: '/learners'),
        (icon: AppIcons.grid, label: 'More', path: null),
      ];
    }

    return Container(
      color: p.surface,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
      child: SafeArea(
        top: false,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            for (var i = 0; i < navEntries.length; i++)
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 2),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(9999),
                    onTap: () {
                      final target = navEntries[i].path;
                      if (target != null) {
                        PortalNavigator.go(context, target);
                      } else {
                        runDeferredAction(
                          context,
                          moduleKey: 'portal_shell_dialogs',
                          loadLibrary: shell_dialogs.loadLibrary,
                          loadingMessage: 'Opening navigation menu...',
                          action: (ctx) =>
                              shell_dialogs.showPortalGroupedMenuSheet(
                                ctx,
                                role,
                                items,
                                isSelected: _isSelected,
                                tr: _tr,
                              ),
                        );
                      }
                    },
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: i == selectedIndex
                            ? activeBg
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(9999),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          AppIcon(
                            navEntries[i].icon,
                            size: 20,
                            color: i == selectedIndex
                                ? activeFg
                                : p.textSecondary,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            navEntries[i].label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: i == selectedIndex
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              color: i == selectedIndex
                                  ? activeFg
                                  : p.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
