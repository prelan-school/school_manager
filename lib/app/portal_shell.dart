import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:schola_ecs/features/learners/domain/learner.dart';
import '../core/ecs/ecs_providers.dart';
import '../core/i18n/i18n.dart';
import '../core/ecs/school_entity.dart';
import '../core/widgets/action_feedback.dart';
import '../features/auth/data/firebase_auth_repository.dart';
import '../features/auth/domain/auth_user.dart';
import 'app_theme.dart';
import 'router.dart';

enum _NavGroup {
  today('Today'),
  learners('Learners'),
  planning('Planning'),
  admin('School Admin');

  const _NavGroup(this.label);
  final String label;
}

class _NavItem {
  const _NavItem({
    required this.path,
    required this.label,
    required this.icon,
    required this.group,
    required this.roles,
    this.parentLabel,
    this.parentPath,
  });

  final String path;
  final String label;
  final String? parentLabel;

  /// When set, this item is shown indented beneath the item with that path.
  final String? parentPath;
  final IconData icon;
  final _NavGroup group;
  final List<PortalRole> roles;

  String labelFor(PortalRole role) =>
      role == PortalRole.parent && parentLabel != null ? parentLabel! : label;
}

const _navItems = [
  // ── TODAY ──────────────────────────────────────────────
  _NavItem(
    path: '/',
    label: 'Home & Calendar',
    parentLabel: 'School Events & Calendar',
    icon: Icons.home_outlined,
    group: _NavGroup.today,
    roles: [PortalRole.admin, PortalRole.teacher, PortalRole.parent],
  ),
  _NavItem(
    path: '/timetable',
    label: 'Timetable',
    icon: Icons.schedule_outlined,
    group: _NavGroup.today,
    roles: [PortalRole.admin, PortalRole.teacher],
  ),
  _NavItem(
    path: '/register',
    label: 'Class Register',
    icon: Icons.fact_check_outlined,
    group: _NavGroup.today,
    roles: [PortalRole.admin, PortalRole.teacher],
  ),
  // ── LEARNERS ───────────────────────────────────────────
  _NavItem(
    path: '/learners',
    label: 'Learners',
    parentLabel: "My Child's Details",
    icon: Icons.people_outline,
    group: _NavGroup.learners,
    roles: [PortalRole.admin, PortalRole.teacher, PortalRole.parent],
  ),
  _NavItem(
    path: '/diary',
    label: 'School Diary',
    icon: Icons.book_outlined,
    group: _NavGroup.learners,
    roles: [PortalRole.admin, PortalRole.teacher],
  ),
  _NavItem(
    path: '/assessments',
    label: 'Assessments',
    icon: Icons.grading_outlined,
    group: _NavGroup.learners,
    roles: [PortalRole.admin, PortalRole.teacher],
  ),
  // ── PLANNING ───────────────────────────────────────────
  _NavItem(
    path: '/schemes',
    label: 'Schemes of Work',
    icon: Icons.account_tree_outlined,
    group: _NavGroup.planning,
    roles: [PortalRole.admin, PortalRole.teacher],
  ),
  _NavItem(
    path: '/lessons',
    label: 'Lesson Plans',
    icon: Icons.edit_calendar_outlined,
    group: _NavGroup.planning,
    roles: [PortalRole.admin, PortalRole.teacher],
  ),
  // ── SCHOOL ADMIN ───────────────────────────────────────
  _NavItem(
    path: '/coverage',
    label: 'Coverage & Audit',
    icon: Icons.analytics_outlined,
    group: _NavGroup.admin,
    roles: [PortalRole.admin],
  ),
  _NavItem(
    path: '/classrooms',
    label: 'Classrooms',
    icon: Icons.class_outlined,
    group: _NavGroup.admin,
    roles: [PortalRole.admin],
  ),
  _NavItem(
    path: '/setup',
    label: 'School Setup',
    icon: Icons.handyman_outlined,
    group: _NavGroup.admin,
    roles: [PortalRole.admin],
  ),
  // School Setup sub-items
  _NavItem(
    path: '/users',
    label: 'Users & Access',
    icon: Icons.manage_accounts_outlined,
    group: _NavGroup.admin,
    parentPath: '/setup',
    roles: [PortalRole.admin],
  ),
  _NavItem(
    path: '/parents',
    label: 'Parents & Zones',
    icon: Icons.family_restroom_outlined,
    group: _NavGroup.admin,
    parentPath: '/setup',
    roles: [PortalRole.admin],
  ),
  _NavItem(
    path: '/schema',
    label: 'Custom Fields & Terms',
    icon: Icons.tune_outlined,
    group: _NavGroup.admin,
    parentPath: '/setup',
    roles: [PortalRole.admin],
  ),
];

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

  bool _isSelected(_NavItem item) {
    return item.path == '/'
        ? widget.currentPath == '/'
        : widget.currentPath.startsWith(item.path);
  }

  bool _isExpanded(_NavItem parent, List<_NavItem> kids) =>
      _expandedParents.contains(parent.path) || kids.any(_isSelected);

  /// Group items in display order, with sub-items directly under their parent
  /// (hidden while the parent is collapsed, except in the icon-only rail).
  List<_NavItem> _orderedGroupItems(
    List<_NavItem> items,
    _NavGroup grp,
    bool collapsed,
  ) {
    final inGroup = items.where((i) => i.group == grp).toList();
    final result = <_NavItem>[];
    for (final top in inGroup.where((i) => i.parentPath == null)) {
      result.add(top);
      final kids = inGroup.where((i) => i.parentPath == top.path).toList();
      if (kids.isEmpty) continue;
      if (collapsed || _isExpanded(top, kids)) result.addAll(kids);
    }
    return result;
  }

  String _tr(String en) => translate(ref.read(langProvider), en);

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
    final items = _navItems.where((i) => i.roles.contains(role)).toList();
    final selectedIdx = items.indexWhere(_isSelected);
    final activeItem = selectedIdx >= 0 ? items[selectedIdx] : items.first;

    final width = MediaQuery.sizeOf(context).width;
    final showPersistentSidebar = width >= 1024;
    final isMobile = width < 768;
    final isSm = width >= 640;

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
        ? ecsState.learners
              .where(
                (l) =>
                    user == null ||
                    user.linkedLearnerIds.isEmpty ||
                    user.linkedLearnerIds.contains(l.id),
              )
              .toList()
        : const <LearnerEntity>[];
    final activeChildId =
        parentChildren.any((l) => l.id == selectedParentChildId)
        ? selectedParentChildId
        : (parentChildren.isNotEmpty ? parentChildren.first.id : null);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyK, control: true): () =>
            _showQuickJumpDialog(context),
        const SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
            _showQuickJumpDialog(context),
      },
      child: Scaffold(
        key: _scaffoldKey,
        backgroundColor: p.canvas,
        drawer: showPersistentSidebar
            ? null
            : Drawer(
                width: 280,
                backgroundColor: p.surface,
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
                  ),
                ),
              ),
        body: Row(
          children: [
            if (showPersistentSidebar)
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                width: _sidebarCollapsed ? 74 : 244,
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
                    activeItem: activeItem,
                    showPersistentSidebar: showPersistentSidebar,
                    isSm: isSm,
                    isDark: isDark,
                    firebaseReady: firebaseReady,
                  ),
                  if (pendingStarterPasswordUser != null)
                    _buildStarterPasswordBanner(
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

  Widget _buildTopBar({
    required BuildContext context,
    required ScholaPalette p,
    required AuthUser? user,
    required PortalRole role,
    required _NavItem activeItem,
    required bool showPersistentSidebar,
    required bool isSm,
    required bool isDark,
    required bool firebaseReady,
  }) {
    final hPad = isSm ? 20.0 : 14.0;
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
            mainAxisSize: MainAxisSize.max,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Row(
                  spacing: 8,
                  children: [
                    if (!showPersistentSidebar) ...[
                      IconButton(
                        tooltip: 'Open Navigation Menu',
                        visualDensity: VisualDensity.compact,
                        onPressed: () =>
                            _scaffoldKey.currentState?.openDrawer(),
                        icon: Icon(Icons.menu, size: 20, color: p.textPrimary),
                      ),
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => PortalNavigator.go(context, '/'),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: const Color(0xFF1D4ED8),
                                borderRadius: BorderRadius.circular(7),
                              ),
                              child: const Icon(
                                Icons.school_outlined,
                                color: Colors.white,
                                size: 15,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Schola',
                              style: TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (isSm) ...[
                        const SizedBox(width: 10),
                        Text('/', style: TextStyle(color: p.textMuted)),
                        const SizedBox(width: 10),
                        Flexible(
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
                      ],
                    ] else ...[
                      IconButton(
                        tooltip: _sidebarCollapsed
                            ? 'Expand Sidebar'
                            : 'Collapse Sidebar',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => setState(
                          () => _sidebarCollapsed = !_sidebarCollapsed,
                        ),
                        icon: Icon(
                          _sidebarCollapsed
                              ? Icons.menu_open
                              : Icons.view_sidebar_outlined,
                          size: 19,
                          color: p.textSecondary,
                        ),
                      ),
                      Text(
                        activeItem.group.label,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: p.textMuted,
                        ),
                      ),
                      Icon(Icons.chevron_right, size: 16, color: p.textMuted),
                      Flexible(
                        child: Text(
                          activeItem.labelFor(role),
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Flexible(
                child: Row(
                  spacing: 12,
                  children: [
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _showQuickJumpDialog(context),
                      child: Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: isSm ? 12 : 9,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: p.surfaceSubtle,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.max,
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          spacing: 20,
                          children: [
                            Icon(Icons.search, size: 15, color: p.textMuted),
                            if (isSm) ...[
                              Text(
                                'Quick Jump',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: p.textSecondary,
                                ),
                              ),
                              Text(
                                'Ctrl K',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                  color: p.textMuted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    Tooltip(
                      message: isDark
                          ? 'Switch to Light Mode'
                          : 'Switch to Dark Mode',
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          final nextDark = !isDark;
                          ref.read(themeModeProvider.notifier).state = nextDark
                              ? ThemeMode.dark
                              : ThemeMode.light;

                          // showActionSnackBar(
                          //   context,
                          //   kind: ActionFeedbackKind.info,
                          //   duration: const Duration(seconds: 2),
                          //   message: nextDark
                          //       ? 'Switched to Dark Mode.'
                          //       : 'Switched to Light Mode.',
                          // );
                        },
                        child: Container(
                          width: 36,
                          height: 36,
                          decoration: BoxDecoration(
                            color: p.surface,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: p.inputBorder),
                          ),
                          child: Icon(
                            isDark
                                ? Icons.light_mode_outlined
                                : Icons.dark_mode_outlined,
                            size: 17,
                            color: isDark
                                ? const Color(0xFFF59E0B)
                                : p.textSecondary,
                          ),
                        ),
                      ),
                    ),
                    // Tooltip(
                    //   message: _tr('Switch language'),
                    //   child: InkWell(
                    //     borderRadius: BorderRadius.circular(8),
                    //     onTap: () => ref.read(langProvider.notifier).toggle(),
                    //     child: Container(
                    //       height: 36,
                    //       padding: const EdgeInsets.symmetric(horizontal: 10),
                    //       alignment: Alignment.center,
                    //       decoration: BoxDecoration(
                    //         color: p.surface,
                    //         borderRadius: BorderRadius.circular(8),
                    //         border: Border.all(color: p.inputBorder),
                    //       ),
                    //       child: Text(
                    //         ref.read(langProvider) == Lang.en ? 'SW' : 'EN',
                    //         style: TextStyle(
                    //           fontSize: 12,
                    //           fontWeight: FontWeight.w700,
                    //           color: p.textSecondary,
                    //         ),
                    //       ),
                    //     ),
                    //   ),
                    // ),

                    if (firebaseReady && user != null && !user.isDemoMode) ...[
                      Tooltip(
                        message: 'Update Password',
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => _showChangePasswordDialog(context),
                          child: Container(
                            width: 36,
                            height: 36,
                            decoration: BoxDecoration(
                              color: p.surface,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(color: p.inputBorder),
                            ),
                            child: Icon(
                              Icons.key_outlined,
                              size: 17,
                              color: p.textSecondary,
                            ),
                          ),
                        ),
                      ),
                    ],
                    if (user != null)
                      InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () async {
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
                        },
                        child: Container(
                          height: 36,
                          padding: EdgeInsets.symmetric(
                            horizontal: isSm ? 12 : 10,
                          ),
                          decoration: BoxDecoration(
                            color: p.surface,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: p.inputBorder),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.logout,
                                size: 15,
                                color: p.textSecondary,
                              ),
                              if (isSm) ...[
                                const SizedBox(width: 6),
                                Text(
                                  _tr('Sign Out'),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: p.textSecondary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      )
                    else
                      FilledButton.icon(
                        onPressed: () => PortalNavigator.go(context, '/login'),
                        icon: const Icon(Icons.login, size: 15),
                        label: const Text('Sign In'),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSidebarContent({
    required BuildContext context,
    required ScholaPalette p,
    required AuthUser? user,
    required PortalRole role,
    required List<_NavItem> items,
    required List<LearnerEntity> parentChildren,
    required String? activeChildId,
    required bool collapsed,
    required bool inDrawer,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Brand Header
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: collapsed ? 14 : 16,
            vertical: 14,
          ),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () {
              if (inDrawer) Navigator.pop(context);
              PortalNavigator.go(context, '/');
            },
            child: Row(
              mainAxisAlignment: collapsed
                  ? MainAxisAlignment.center
                  : MainAxisAlignment.start,
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: const Color(0xFF1D4ED8),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.school_outlined,
                    color: Colors.white,
                    size: 16,
                  ),
                ),
                if (!collapsed) ...[
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Schola',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                            color: p.textPrimary,
                          ),
                        ),
                        Text(
                          '${role.label} Workspace',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 11, color: p.textMuted),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        Divider(height: 1, color: p.divider),

        // Parent Child Switcher (when Parent role and expanded)
        if (!collapsed &&
            role == PortalRole.parent &&
            parentChildren.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
            child: DropdownButtonFormField<String>(
              key: ValueKey(('shell_child', activeChildId)),
              initialValue: activeChildId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'Viewing Child',
                isDense: true,
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              items: parentChildren
                  .map(
                    (l) => DropdownMenuItem<String>(
                      value: l.id,
                      child: Text(
                        '${l.name} (${l.admissionNo})',
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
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
                    duration: const Duration(seconds: 2),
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
              for (final grp in _NavGroup.values)
                if (items.any((i) => i.group == grp)) ...[
                  if (!collapsed)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
                      child: Text(
                        grp.label.toUpperCase(),
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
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
                    final tile = Material(
                      color: selected ? p.primarySoftBg : Colors.transparent,
                      borderRadius: BorderRadius.circular(8),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          if (hasKids) {
                            setState(() => _expandedParents.add(item.path));
                          }
                          if (inDrawer) Navigator.pop(context);
                          PortalNavigator.go(context, item.path);
                        },
                        child: Container(
                          padding: EdgeInsets.fromLTRB(
                            collapsed ? 0 : (isChild ? 28 : 10),
                            isChild ? 7 : 9,
                            collapsed ? 0 : 10,
                            isChild ? 7 : 9,
                          ),
                          decoration: selected
                              ? BoxDecoration(
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: p.primarySoftBorder,
                                  ),
                                )
                              : null,
                          child: Row(
                            mainAxisAlignment: collapsed
                                ? MainAxisAlignment.center
                                : MainAxisAlignment.start,
                            children: [
                              Icon(
                                item.icon,
                                size: isChild ? 16 : 18,
                                color: selected ? p.primary : p.textSecondary,
                              ),
                              if (!collapsed) ...[
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _tr(item.labelFor(role)),
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: isChild ? 12.5 : 13,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                      color: selected
                                          ? p.primary
                                          : p.textPrimary,
                                    ),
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
                                    child: Padding(
                                      padding: const EdgeInsets.all(2),
                                      child: Icon(
                                        expanded
                                            ? Icons.expand_less
                                            : Icons.expand_more,
                                        size: 18,
                                        color: p.textMuted,
                                      ),
                                    ),
                                  ),
                              ],
                            ],
                          ),
                        ),
                      ),
                    );
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: collapsed
                          ? Tooltip(
                              message: _tr(item.labelFor(role)),
                              child: tile,
                            )
                          : tile,
                    );
                  }),
                ],
            ],
          ),
        ),

        // Sidebar Footer: User Profile Info
        Divider(height: 1, color: p.divider),
        if (!collapsed && user != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  user.displayName,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  role.label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: p.textMuted,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildStarterPasswordBanner({
    required BuildContext context,
    required ScholaPalette p,
    required AuthUser user,
    required bool isSm,
  }) {
    return Padding(
      padding: EdgeInsets.fromLTRB(isSm ? 24 : 16, 12, isSm ? 24 : 16, 0),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1440),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
                    Icon(Icons.key_outlined, size: 16, color: p.primary),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Signed in with a starter password. Set your own password inside the app or send a reset link.',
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
                      child: const Text(
                        'Send Reset Link',
                        style: TextStyle(fontSize: 11.5),
                      ),
                    ),
                    FilledButton(
                      onPressed: () => _showChangePasswordDialog(context),
                      child: const Text(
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

  Future<void> _showChangePasswordDialog(BuildContext context) async {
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
            title: const Text('Update Account Password'),
            content: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Set your own password right here without waiting for an email link.',
                    style: TextStyle(fontSize: 12, color: p.textSecondary),
                  ),
                  const SizedBox(height: 12),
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
                        onPressed: () =>
                            setModalState(() => obscure = !obscure),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: confirmCtrl,
                    obscureText: obscure,
                    decoration: const InputDecoration(
                      labelText: 'Confirm New Password *',
                    ),
                  ),
                  if (error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      error!,
                      style: TextStyle(fontSize: 12, color: p.danger),
                    ),
                  ],
                ],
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
                        final nextPass = newPassCtrl.text.trim();
                        if (nextPass.length < 6) {
                          setModalState(
                            () => error =
                                'Password must be at least 6 characters.',
                          );
                          return;
                        }
                        if (newPassCtrl.text != confirmCtrl.text) {
                          setModalState(
                            () => error = 'Passwords do not match.',
                          );
                          return;
                        }
                        setModalState(() {
                          saving = true;
                          error = null;
                        });
                        try {
                          await FirebaseAuthRepository(
                            ref.read(activeFirebaseAuthProvider),
                            ref.read(activeFirestoreProvider),
                          ).changeCurrentUserPassword(nextPass);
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
          constraints: const BoxConstraints(maxWidth: 1440),
          child: Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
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
                    const SizedBox(width: 8),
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
                      child: const Text(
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
                      child: const Text(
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
    List<_NavItem> items,
  ) {
    if (role == PortalRole.parent) {
      final parentSelected = widget.currentPath.startsWith('/learners') ? 1 : 0;
      return NavigationBar(
        selectedIndex: parentSelected,
        onDestinationSelected: (idx) =>
            PortalNavigator.go(context, idx == 1 ? '/learners' : '/'),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            label: _tr('School Events'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.people_outline),
            label: _tr('Child Details'),
          ),
        ],
      );
    }

    const quickPaths = ['/', '/timetable', '/register', '/learners'];
    final quickIdx = quickPaths.indexWhere(
      (p) => p == '/'
          ? widget.currentPath == '/'
          : widget.currentPath.startsWith(p),
    );
    return NavigationBar(
      selectedIndex: quickIdx >= 0 ? quickIdx : 4,
      onDestinationSelected: (idx) {
        if (idx < quickPaths.length) {
          PortalNavigator.go(context, quickPaths[idx]);
        } else {
          _showGroupedMenuSheet(context, role, items);
        }
      },
      destinations: const [
        NavigationDestination(icon: Icon(Icons.home_outlined), label: 'Home'),
        NavigationDestination(
          icon: Icon(Icons.schedule_outlined),
          label: 'Timetable',
        ),
        NavigationDestination(
          icon: Icon(Icons.fact_check_outlined),
          label: 'Register',
        ),
        NavigationDestination(
          icon: Icon(Icons.people_outline),
          label: 'Learners',
        ),
        NavigationDestination(
          icon: Icon(Icons.grid_view_outlined),
          label: 'More',
        ),
      ],
    );
  }

  void _showGroupedMenuSheet(
    BuildContext context,
    PortalRole role,
    List<_NavItem> items,
  ) {
    final p = context.schola;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(18)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'All School Pages',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        Text(
                          'Jump directly to any grouped tool.',
                          style: TextStyle(fontSize: 12, color: p.textMuted),
                        ),
                      ],
                    ),
                    IconButton(
                      icon: Icon(Icons.close, size: 20, color: p.textSecondary),
                      onPressed: () => Navigator.pop(sheetCtx),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (final grp in _NavGroup.values) ...[
                  if (items.any((i) => i.group == grp)) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 6),
                      child: Text(
                        grp.label,
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: p.textMuted,
                        ),
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: items.where((i) => i.group == grp).map((item) {
                        final isSelected = _isSelected(item);
                        return InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () {
                            Navigator.pop(sheetCtx);
                            PortalNavigator.go(context, item.path);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              color: isSelected
                                  ? p.primarySoftBg
                                  : p.surfaceSubtle,
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: isSelected ? p.primary : p.border,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  item.icon,
                                  size: 15,
                                  color: isSelected
                                      ? p.primary
                                      : p.textSecondary,
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  item.labelFor(role),
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: isSelected
                                        ? p.primary
                                        : p.textPrimary,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }).toList(),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _showQuickJumpDialog(BuildContext context) {
    final ecsState = ref.read(schoolEcsProvider);
    final user = ref.read(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final searchCtrl = TextEditingController();
    final items = _navItems.where((i) => i.roles.contains(role)).toList();

    showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final p = ctx.schola;
          final query = searchCtrl.text.trim().toLowerCase();
          final matchingPages = items
              .where(
                (i) =>
                    query.isEmpty ||
                    i.labelFor(role).toLowerCase().contains(query) ||
                    i.group.label.toLowerCase().contains(query),
              )
              .take(6)
              .toList();

          final matchingLearners = ecsState.learners
              .where(
                (l) =>
                    role != PortalRole.parent ||
                    (user?.linkedLearnerIds.contains(l.id) ?? false),
              )
              .where(
                (l) =>
                    query.isEmpty ||
                    l.name.toLowerCase().contains(query) ||
                    l.admissionNo.toLowerCase().contains(query),
              )
              .take(6)
              .toList();

          final matchingClassrooms = (role == PortalRole.admin)
              ? ecsState.classrooms
                    .where(
                      (c) =>
                          query.isEmpty || c.name.toLowerCase().contains(query),
                    )
                    .take(4)
                    .toList()
              : <ClassroomEntity>[];

          return AlertDialog(
            title: Row(
              children: [
                Icon(Icons.bolt, color: p.primary, size: 20),
                const SizedBox(width: 8),
                const Text('Quick Jump', style: TextStyle(fontSize: 16)),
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
                    decoration: const InputDecoration(
                      hintText: 'Search pages, learners, or classrooms...',
                      prefixIcon: Icon(Icons.search, size: 18),
                    ),
                    onChanged: (_) => setDialogState(() {}),
                  ),
                  const SizedBox(height: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 340),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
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
                            const SizedBox(height: 4),
                            ...matchingPages.map(
                              (item) => ListTile(
                                dense: true,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                leading: Icon(
                                  item.icon,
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
                                  item.group.label,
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
                            const SizedBox(height: 4),
                            ...matchingLearners.map(
                              (l) => ListTile(
                                dense: true,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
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
                                  l.admissionNo,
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
                              ),
                            ),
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
                            const SizedBox(height: 4),
                            ...matchingClassrooms.map(
                              (c) => ListTile(
                                dense: true,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                leading: Icon(
                                  Icons.class_outlined,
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
                          if (matchingPages.isEmpty &&
                              matchingLearners.isEmpty &&
                              matchingClassrooms.isEmpty)
                            Padding(
                              padding: const EdgeInsets.symmetric(vertical: 16),
                              child: Text(
                                'No modules, learners, or classrooms match "$query".',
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
                child: const Text('Close'),
              ),
            ],
          );
        },
      ),
    );
  }
}
