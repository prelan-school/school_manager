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
import '../core/widgets/action_feedback.dart';
import '../core/widgets/blocking_lottie_overlay.dart';
import '../core/widgets/user_guide_dialog.dart';
import '../features/auth/data/firebase_auth_repository.dart';
import '../features/auth/domain/auth_user.dart';
import 'app_theme.dart';
import 'router.dart';

class _MenuItem {
  _MenuItem(this.title, this.onSelected);

  final String title;
  final VoidCallback onSelected;
}

enum _NavGroup {
  today('Daily Operations'),
  learners('Learner Progress'),
  planning('Curriculum & Lessons'),
  admin('Administration & Mapping');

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
    this.subtitle,
    this.parentLabel,
    this.parentPath,
  });

  final String path;
  final String label;
  final String? subtitle;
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
  // ── DAILY OPERATIONS ───────────────────────────────────
  _NavItem(
    path: '/',
    label: 'Home & Calendar',
    subtitle: 'Daily overview and school events',
    parentLabel: 'School Events & Calendar',
    icon: Icons.home_outlined,
    group: _NavGroup.today,
    roles: [PortalRole.admin, PortalRole.teacher, PortalRole.parent],
  ),
  _NavItem(
    path: '/timetable',
    label: 'Timetable & Days',
    subtitle: 'Class schedules and day mapping',
    icon: Icons.schedule_outlined,
    group: _NavGroup.today,
    roles: [PortalRole.admin, PortalRole.teacher],
  ),
  _NavItem(
    path: '/register',
    label: 'Class Register',
    subtitle: 'Daily attendance roll call',
    icon: Icons.fact_check_outlined,
    group: _NavGroup.today,
    roles: [PortalRole.admin, PortalRole.teacher],
  ),
  // ── LEARNER PROGRESS ───────────────────────────────────
  _NavItem(
    path: '/learners',
    label: 'Learners Directory',
    subtitle: 'Profiles, growth, and records',
    parentLabel: "My Child's Details",
    icon: Icons.people_outline,
    group: _NavGroup.learners,
    roles: [PortalRole.admin, PortalRole.teacher, PortalRole.parent],
  ),
  _NavItem(
    path: '/diary',
    label: 'School Diary',
    subtitle: 'Teacher notes and guardian sign-offs',
    icon: Icons.book_outlined,
    group: _NavGroup.learners,
    roles: [PortalRole.admin, PortalRole.teacher],
  ),
  _NavItem(
    path: '/assessments',
    label: 'Assessment Books',
    subtitle: 'Competency mastery and rubrics',
    icon: Icons.grading_outlined,
    group: _NavGroup.learners,
    roles: [PortalRole.admin, PortalRole.teacher],
  ),
  // ── CURRICULUM & LESSONS ───────────────────────────────
  _NavItem(
    path: '/schemes',
    label: 'Schemes of Work',
    subtitle: 'Strands, substrands, and outcomes',
    icon: Icons.account_tree_outlined,
    group: _NavGroup.planning,
    roles: [PortalRole.admin, PortalRole.teacher],
  ),
  _NavItem(
    path: '/lessons',
    label: 'Lesson Plans',
    subtitle: 'Curriculum lesson registry and delivery',
    icon: Icons.edit_calendar_outlined,
    group: _NavGroup.planning,
    roles: [PortalRole.admin, PortalRole.teacher],
  ),
  // ── ADMINISTRATION & MAPPING ───────────────────────────
  _NavItem(
    path: '/coverage',
    label: 'Coverage & Attribution',
    subtitle: 'Pacing, staff load, and audit log',
    icon: Icons.analytics_outlined,
    group: _NavGroup.admin,
    roles: [PortalRole.admin],
  ),
  _NavItem(
    path: '/classrooms',
    label: 'Classrooms & Teachers',
    subtitle: 'Stream drill-down and homerooms',
    icon: Icons.class_outlined,
    group: _NavGroup.admin,
    roles: [PortalRole.admin],
  ),
  _NavItem(
    path: '/parents',
    label: 'Families & Bus Zones',
    subtitle: 'Guardian links and pickup routes',
    icon: Icons.family_restroom_outlined,
    group: _NavGroup.admin,
    roles: [PortalRole.admin],
  ),
  _NavItem(
    path: '/setup',
    label: 'School Setup',
    subtitle: 'Subjects, classes, staff, and archives',
    icon: Icons.handyman_outlined,
    group: _NavGroup.admin,
    roles: [PortalRole.admin],
  ),
  // School Setup sub-items
  _NavItem(
    path: '/users',
    label: 'Staff & Guardian Access',
    subtitle: 'Accounts, roles, and child linking',
    icon: Icons.manage_accounts_outlined,
    group: _NavGroup.admin,
    parentPath: '/setup',
    roles: [PortalRole.admin],
  ),
  _NavItem(
    path: '/schema',
    label: 'Custom Fields & Layout',
    subtitle: 'Extra fields and profile sections',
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

  bool isFullScreen = false;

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
            _showQuickJumpDialog(context),
        SingleActivator(LogicalKeyboardKey.keyK, meta: true): () =>
            _showQuickJumpDialog(context),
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

  Widget _buildTopBar({
    required BuildContext context,
    required ScholaPalette p,
    required AuthUser? user,
    required PortalRole role,
    required SchoolEcsState ecsState,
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
            spacing: 8,
            children: [
              if (!showPersistentSidebar) ...[
                IconButton(
                  tooltip: 'Open Navigation Menu',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => _scaffoldKey.currentState?.openDrawer(),
                  icon: Icon(Icons.menu, size: 20, color: p.textPrimary),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: () => PortalNavigator.go(context, '/'),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        decoration: BoxDecoration(
                          color: isDark
                              ? Colors.white
                              : const Color(0xFF09090B),
                          borderRadius: BorderRadius.circular(9),
                        ),
                        child: Icon(
                          Icons.school_outlined,
                          color: isDark
                              ? const Color(0xFF09090B)
                              : Colors.white,
                          size: 18,
                        ),
                      ),
                      SizedBox(width: 8),
                      Text(
                        'Schola',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: p.textPrimary,
                        ),
                      ),
                    ],
                  ),
                ),
                if (isSm) ...[
                  Icon(Icons.chevron_right, size: 16, color: p.textMuted),
                  SizedBox(width: 6),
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
                      ? 'Expand Navigation Sidebar'
                      : 'Collapse Navigation Sidebar',
                  visualDensity: VisualDensity.compact,
                  onPressed: () =>
                      setState(() => _sidebarCollapsed = !_sidebarCollapsed),
                  icon: Icon(
                    _sidebarCollapsed
                        ? Icons.menu_open
                        : Icons.view_sidebar_outlined,
                    size: 19,
                    color: p.textSecondary,
                  ),
                ),

                Container(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 3),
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

                Icon(Icons.chevron_right, size: 16, color: p.textMuted),

                Flexible(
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
              Spacer(),
              _buildYearSwitcherMenu(
                context: context,
                p: p,
                ecsState: ecsState,
                role: role,
                isSm: isSm,
              ),
              Tooltip(
                message: 'Quick Jump (Ctrl+K)',
                child: InkWell(
                  borderRadius: BorderRadius.circular(9999),
                  onTap: () => _showQuickJumpDialog(context),
                  child: Container(
                    height: 38,
                    padding: EdgeInsets.symmetric(horizontal: isSm ? 14 : 10),
                    decoration: BoxDecoration(
                      color: p.surfaceSubtle,
                      borderRadius: BorderRadius.circular(9999),
                      border: Border.all(color: p.border),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.search, size: 16, color: p.textMuted),
                        if (isSm) ...[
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

              Tooltip(
                message: 'Curriculum & User Guide (Web & PDF)',
                child: isSm
                    ? OutlinedButton.icon(
                        onPressed: () => showScholaUserGuideDialog(context),
                        style: OutlinedButton.styleFrom(
                          visualDensity: VisualDensity.compact,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                        ),
                        icon: Icon(
                          Icons.menu_book_outlined,
                          size: 16,
                          color: p.primary,
                        ),
                        label: Text(
                          'Guide',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: p.textPrimary,
                          ),
                        ),
                      )
                    : IconButton(
                        tooltip: 'Curriculum & User Guide (Web & PDF)',
                        visualDensity: VisualDensity.compact,
                        onPressed: () => showScholaUserGuideDialog(context),
                        icon: Icon(
                          Icons.menu_book_outlined,
                          size: 19,
                          color: p.primary,
                        ),
                      ),
              ),

              PopupMenuButton<_MenuItem>(
                tooltip: 'Settings and Account',
                color: p.surface,
                elevation: 4,
                shadowColor: const Color(0x1A0F172A),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                  side: BorderSide(color: p.border),
                ),
                icon: Tooltip(
                  message: 'Settings',
                  child: Icon(Icons.settings_outlined),
                ),
                onSelected: (value) {
                  value.onSelected();
                },
                itemBuilder: (context) {
                  return <PopupMenuEntry<_MenuItem>>[
                    PopupMenuItem<_MenuItem>(
                      value: _MenuItem(
                        'User Guide (Web & PDF)',
                        () => showScholaUserGuideDialog(context),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.max,
                        spacing: 8,
                        children: [
                          Icon(
                            Icons.menu_book_outlined,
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
                    PopupMenuDivider(),
                    PopupMenuItem(
                      value: _MenuItem(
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
                            Icon(
                              isDark
                                  ? Icons.light_mode_outlined
                                  : Icons.dark_mode_outlined,
                              size: 17,
                              color: isDark
                                  ? Color(0xFFF59E0B)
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
                    PopupMenuItem<_MenuItem>(
                      value: firebaseReady && user != null && !user.isDemoMode
                          ? _MenuItem('Update Password', () {
                              _showChangePasswordDialog(context);
                            })
                          : null,
                      child: Row(
                        mainAxisSize: MainAxisSize.max,
                        spacing: 8,
                        children: [
                          Icon(
                            Icons.key_outlined,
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
                    PopupMenuItem<_MenuItem>(
                      value: _MenuItem(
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
                                        child: Icon(
                                          Icons.logout_outlined,
                                          size: 18,
                                          color: p.danger,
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
                          Icon(Icons.logout, size: 15, color: p.textSecondary),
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
                  Icon(Icons.settings_outlined, size: 16),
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
              Icon(Icons.keyboard_arrow_down, size: 16, color: p.textSecondary),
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
    required List<_NavItem> items,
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
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () {
                  if (inDrawer) Navigator.pop(context);
                  PortalNavigator.go(context, '/');
                },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: isDark ? Colors.white : const Color(0xFF09090B),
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
                      child: Icon(
                        Icons.school_outlined,
                        color: isDark ? const Color(0xFF09090B) : Colors.white,
                        size: 20,
                      ),
                    ),
                    if (!collapsed) ...[
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            'Schola',
                            style: TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.4,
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
                    ],
                  ],
                ),
              ),
              if (!collapsed) const Spacer(),
              if (inDrawer)
                IconButton(
                  tooltip: 'Close Menu',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(Icons.close, size: 19, color: p.textSecondary),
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
              for (final grp in _NavGroup.values)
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
                              Icon(
                                item.icon,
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
                                      child: Icon(
                                        expanded
                                            ? Icons.keyboard_arrow_up
                                            : Icons.keyboard_arrow_down,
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
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            ref.read(themeModeProvider.notifier).state = isDark
                                ? ThemeMode.light
                                : ThemeMode.dark;
                          },
                          icon: Icon(
                            isDark
                                ? Icons.light_mode_outlined
                                : Icons.dark_mode_outlined,
                            size: 15,
                          ),
                          label: Text(isDark ? 'Light' : 'Dark'),
                        ),
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () {
                            Navigator.pop(context);
                            _handleSignOut(context, user, firebaseReady);
                          },
                          icon: Icon(Icons.logout, size: 15),
                          label: Text(_tr('Sign Out')),
                        ),
                      ),
                    ],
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
                    Icon(Icons.key_outlined, size: 16, color: p.primary),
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
                      onPressed: () => _showChangePasswordDialog(context),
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
                        onPressed: () =>
                            setModalState(() => obscure = !obscure),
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
                child: Text('Cancel'),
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
    List<_NavItem> items,
  ) {
    final p = context.schola;
    final isDark = p.isDark;
    final activeBg = isDark ? Colors.white : const Color(0xFF09090B);
    final activeFg = isDark ? const Color(0xFF09090B) : Colors.white;

    final List<({IconData icon, String label, String? path})> navEntries;
    final int selectedIndex;

    if (role == PortalRole.parent) {
      selectedIndex = widget.currentPath.startsWith('/learners') ? 1 : 0;
      navEntries = [
        (icon: Icons.home_outlined, label: _tr('School Events'), path: '/'),
        (
          icon: Icons.people_outline,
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
        (icon: Icons.home_outlined, label: 'Home', path: '/'),
        (icon: Icons.schedule_outlined, label: 'Timetable', path: '/timetable'),
        (icon: Icons.fact_check_outlined, label: 'Register', path: '/register'),
        (icon: Icons.people_outline, label: 'Learners', path: '/learners'),
        (icon: Icons.grid_view_outlined, label: 'More', path: null),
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
                        _showGroupedMenuSheet(context, role, items);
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
                          Icon(
                            navEntries[i].icon,
                            size: 19,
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
                        icon: Icon(
                          Icons.close,
                          size: 20,
                          color: p.textSecondary,
                        ),
                        onPressed: () => Navigator.pop(sheetCtx),
                      ),
                    ],
                  ),
                  SizedBox(height: 6),
                  for (final grp in _NavGroup.values) ...[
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
                              final isSelected = _isSelected(item);
                              return SizedBox(
                                width: tileWidth,
                                child: Material(
                                  color: isSelected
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
                                          color: isSelected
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
                                              color: isSelected
                                                  ? p.surface
                                                  : p.surfaceMuted,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: Border.all(
                                                color: p.border,
                                              ),
                                            ),
                                            child: Icon(
                                              item.icon,
                                              size: 16,
                                              color: isSelected
                                                  ? p.primary
                                                  : p.textSecondary,
                                            ),
                                          ),
                                          SizedBox(width: 10),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  _tr(item.labelFor(role)),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    fontWeight: FontWeight.w700,
                                                    color: isSelected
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

  void _showQuickJumpDialog(BuildContext context) {
    final user = ref.read(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final searchCtrl = TextEditingController();
    final items = _navItems.where((i) => i.roles.contains(role)).toList();
    Timer? debounce;
    var query = '';
    var dialogOpen = true;

    if (role != PortalRole.parent &&
        !ref.read(schoolEcsProvider).isScopeLoaded('learners:ALL')) {
      unawaited(ref.read(schoolEcsProvider.notifier).ensureLearnersLoaded());
    }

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

              final scope = TeacherScope.resolve(ecsState, role: role, user: user);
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
                    final streamName =
                        (classNameById[l.classroomId] ?? '').toLowerCase();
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

              return AlertDialog(
                title: Row(
                  children: [
                    Icon(Icons.bolt, color: p.primary, size: 20),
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
                          hintText: 'Search pages, learner ID/name, or stream...',
                          prefixIcon: Icon(Icons.search, size: 18),
                          suffixIcon: searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  tooltip: 'Clear search',
                                  icon: Icon(Icons.close, size: 16),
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
                          debounce = Timer(
                            const Duration(milliseconds: 280),
                            () {
                              if (!dialogOpen) return;
                              setDialogState(() => query = trimmed);
                            },
                          );
                        },
                      ),
                      SizedBox(height: 12),
                      ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: 340),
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
                                  padding: EdgeInsets.symmetric(vertical: 16),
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
}
