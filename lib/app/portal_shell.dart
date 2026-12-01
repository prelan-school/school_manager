import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../core/ecs/ecs_providers.dart';
import '../core/ecs/school_entity.dart';
import '../core/widgets/action_feedback.dart';
import '../features/auth/data/firebase_auth_repository.dart';
import '../features/auth/domain/auth_user.dart';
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
  });

  final String path;
  final String label;
  final String? parentLabel;
  final IconData icon;
  final _NavGroup group;
  final List<PortalRole> roles;

  String labelFor(PortalRole role) =>
      role == PortalRole.parent && parentLabel != null ? parentLabel! : label;
}

const _navItems = [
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
    path: '/parents',
    label: 'Parents & Zones',
    icon: Icons.family_restroom_outlined,
    group: _NavGroup.admin,
    roles: [PortalRole.admin],
  ),
  _NavItem(
    path: '/schema',
    label: 'Custom Fields & Layout',
    icon: Icons.tune_outlined,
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
];

class PortalShell extends ConsumerWidget {
  const PortalShell({
    super.key,
    required this.currentPath,
    required this.child,
  });

  final String currentPath;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider).value;
    final firebaseReady = ref.watch(firebaseReadyProvider);
    final ecsState = ref.watch(schoolEcsProvider);
    final selectedParentChildId = ref.watch(selectedParentLearnerIdProvider);
    final role = user?.role ?? PortalRole.admin;
    final items = _navItems.where((i) => i.roles.contains(role)).toList();
    final selectedIdx = items.indexWhere(
      (i) =>
          i.path == '/' ? currentPath == '/' : currentPath.startsWith(i.path),
    );
    final isWide = MediaQuery.sizeOf(context).width >= 900;
    final activeItem = selectedIdx >= 0 ? items[selectedIdx] : items.first;
    final unverifiedUser =
        (firebaseReady &&
            user != null &&
            !user.isDemoMode &&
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
        : const [];
    final activeChildId =
        parentChildren.any((l) => l.id == selectedParentChildId)
        ? selectedParentChildId
        : (parentChildren.isNotEmpty ? parentChildren.first.id : null);

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.white,
        title: const Text(
          'ScholaECS',
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
        ),
        actions: [
          IconButton(
            tooltip: 'Quick Jump (Search)',
            icon: const Icon(Icons.search, size: 20),
            onPressed: () => _showQuickJumpDialog(context, ref),
          ),
          if (role == PortalRole.parent && parentChildren.length > 1)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: activeChildId,
                    items: parentChildren
                        .map(
                          (l) => DropdownMenuItem<String>(
                            value: l.id,
                            child: Text(
                              'Child: ${l.name}',
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12),
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: (nextId) {
                      if (nextId == null) {
                        return;
                      }
                      ref.read(selectedParentLearnerIdProvider.notifier).state =
                          nextId;
                      if (currentPath.startsWith('/learners/')) {
                        PortalNavigator.go(context, '/learners/$nextId');
                      }
                    },
                  ),
                ),
              ),
            ),
          if (user?.isDemoMode ?? false)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<PortalRole>(
                  value: role,
                  items: PortalRole.values
                      .map(
                        (r) => DropdownMenuItem(
                          value: r,
                          child: Text(
                            r.label,
                            style: const TextStyle(fontSize: 13),
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: (nextRole) {
                    if (nextRole == null) {
                      return;
                    }
                    ref.read(demoSessionProvider.notifier).state = AuthUser(
                      uid: 'demo_${nextRole.key}',
                      email: nextRole == PortalRole.admin
                          ? defaultAdminEmail
                          : '${nextRole.key}@scholaecs.edu',
                      displayName: nextRole == PortalRole.admin
                          ? 'Default Admin'
                          : nextRole.label,
                      role: nextRole,
                      teacherId: 'tch_amara',
                      linkedLearnerIds: nextRole == PortalRole.parent
                          ? const ['lrn_01', 'lrn_02']
                          : const ['lrn_01'],
                      emailVerified: true,
                      isDemoMode: true,
                    );
                  },
                ),
              ),
            ),
          if (user != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  '${user.displayName} · ${user.role.label}',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF334155),
                  ),
                ),
              ),
            ),
          if (user != null)
            TextButton.icon(
              onPressed: () async {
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
              icon: const Icon(Icons.logout, size: 16),
              label: const Text('Sign Out'),
            )
          else
            TextButton.icon(
              onPressed: () => PortalNavigator.go(context, '/login'),
              icon: const Icon(Icons.login, size: 16),
              label: const Text('Sign In'),
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: Row(
        children: [
          if (isWide)
            _SegmentedSidebar(
              width: MediaQuery.sizeOf(context).width >= 1200 ? 244 : 212,
              items: items,
              role: role,
              currentPath: currentPath,
              activeGroup: activeItem.group,
              onSelect: (path) => PortalNavigator.go(context, path),
            ),
          Expanded(
            child: Column(
              children: [
                if (unverifiedUser != null)
                  Container(
                    width: double.infinity,
                    color: const Color(0xFFFEF3C7),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    child: Wrap(
                      spacing: 10,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          isDefaultAdminEmail(unverifiedUser.email)
                              ? 'Verify ${unverifiedUser.email} to activate Default Admin ("admin") permissions.'
                              : 'Verify ${unverifiedUser.email} to unlock live Firestore portal access.',
                          style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF92400E),
                          ),
                        ),
                        OutlinedButton(
                          onPressed: () async {
                            try {
                              await FirebaseAuthRepository(
                                ref.read(activeFirebaseAuthProvider),
                                ref.read(activeFirestoreProvider),
                              ).resendVerificationEmail();
                              if (!context.mounted) {
                                return;
                              }
                              showActionSnackBar(
                                context,
                                kind: ActionFeedbackKind.info,
                                message:
                                    'Verification email sent to ${unverifiedUser.email}. Check your inbox or spam folder.',
                              );
                            } catch (e) {
                              if (!context.mounted) {
                                return;
                              }
                              showActionSnackBar(
                                context,
                                kind: ActionFeedbackKind.error,
                                message:
                                    'Could not send verification email: $e',
                              );
                            }
                          },
                          child: const Text(
                            'Resend Email',
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                        FilledButton(
                          onPressed: () async {
                            final refreshed = await FirebaseAuthRepository(
                              ref.read(activeFirebaseAuthProvider),
                              ref.read(activeFirestoreProvider),
                            ).reloadCurrentUser();
                            if (!context.mounted) {
                              return;
                            }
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
                            style: TextStyle(fontSize: 12),
                          ),
                        ),
                      ],
                    ),
                  ),
                Expanded(child: child),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: isWide
          ? null
          : _buildBottomNav(context, role, items, currentPath),
    );
  }

  Widget _buildBottomNav(
    BuildContext context,
    PortalRole role,
    List<_NavItem> items,
    String currentPath,
  ) {
    if (role == PortalRole.parent) {
      final parentSelected = currentPath.startsWith('/learners') ? 1 : 0;
      return NavigationBar(
        selectedIndex: parentSelected,
        onDestinationSelected: (idx) =>
            PortalNavigator.go(context, idx == 1 ? '/learners' : '/'),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            label: 'School Events',
          ),
          NavigationDestination(
            icon: Icon(Icons.people_outline),
            label: 'Child Details',
          ),
        ],
      );
    }

    const quickPaths = ['/', '/timetable', '/register', '/learners'];
    final quickIdx = quickPaths.indexWhere(
      (p) => p == '/' ? currentPath == '/' : currentPath.startsWith(p),
    );
    return NavigationBar(
      selectedIndex: quickIdx >= 0 ? quickIdx : 4,
      onDestinationSelected: (idx) {
        if (idx < quickPaths.length) {
          PortalNavigator.go(context, quickPaths[idx]);
        } else {
          _showGroupedMenuSheet(context, role, items, currentPath);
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
    String currentPath,
  ) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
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
                    const Text(
                      'All School Pages',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close, size: 20),
                      onPressed: () => Navigator.pop(sheetCtx),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                for (final grp in _NavGroup.values) ...[
                  if (items.any((i) => i.group == grp)) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 10, bottom: 6),
                      child: Text(
                        grp.label.toUpperCase(),
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                          color: Color(0xFF64748B),
                        ),
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: items.where((i) => i.group == grp).map((item) {
                        final isSelected = item.path == '/'
                            ? currentPath == '/'
                            : currentPath.startsWith(item.path);
                        return ActionChip(
                          avatar: Icon(
                            item.icon,
                            size: 16,
                            color: isSelected
                                ? const Color(0xFF1D4ED8)
                                : const Color(0xFF475569),
                          ),
                          backgroundColor: isSelected
                              ? const Color(0xFFEFF6FF)
                              : const Color(0xFFF8FAFC),
                          side: BorderSide(
                            color: isSelected
                                ? const Color(0xFF2563EB)
                                : const Color(0xFFE2E8F0),
                          ),
                          label: Text(
                            item.labelFor(role),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: isSelected
                                  ? const Color(0xFF1D4ED8)
                                  : const Color(0xFF1E293B),
                            ),
                          ),
                          onPressed: () {
                            Navigator.pop(sheetCtx);
                            PortalNavigator.go(context, item.path);
                          },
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

  void _showQuickJumpDialog(BuildContext context, WidgetRef ref) {
    final ecsState = ref.read(schoolEcsProvider);
    final user = ref.read(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    final searchCtrl = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final query = searchCtrl.text.trim().toLowerCase();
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

          final matchingClassrooms = (role != PortalRole.parent)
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
                const Icon(Icons.bolt, color: Color(0xFF2563EB), size: 22),
                const SizedBox(width: 8),
                const Text('Quick Jump', style: TextStyle(fontSize: 16)),
              ],
            ),
            content: SizedBox(
              width: 440,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: searchCtrl,
                    autofocus: true,
                    decoration: InputDecoration(
                      hintText:
                          'Search learners, classrooms, or type to filter...',
                      prefixIcon: const Icon(Icons.search, size: 18),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(10),
                      ),
                      isDense: true,
                    ),
                    onChanged: (_) => setDialogState(() {}),
                  ),
                  const SizedBox(height: 12),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 320),
                    child: SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (matchingLearners.isNotEmpty) ...[
                            const Text(
                              'Learners',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(height: 4),
                            ...matchingLearners.map(
                              (l) => ListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                leading: const Icon(
                                  Icons.person_outline,
                                  size: 18,
                                ),
                                title: Text(
                                  l.name,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  l.admissionNo,
                                  style: const TextStyle(fontSize: 11),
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
                            const Divider(height: 16),
                          ],
                          if (matchingClassrooms.isNotEmpty) ...[
                            const Text(
                              'Classrooms',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: Color(0xFF64748B),
                              ),
                            ),
                            const SizedBox(height: 4),
                            ...matchingClassrooms.map(
                              (c) => ListTile(
                                dense: true,
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                leading: const Icon(
                                  Icons.class_outlined,
                                  size: 18,
                                ),
                                title: Text(
                                  c.name,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  'Room ${c.roomCode}',
                                  style: const TextStyle(fontSize: 11),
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
                            const Divider(height: 16),
                          ],
                          const Text(
                            'Quick Links',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: Color(0xFF64748B),
                            ),
                          ),
                          const SizedBox(height: 4),
                          ListTile(
                            dense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 8,
                            ),
                            leading: const Icon(Icons.home_outlined, size: 18),
                            title: const Text(
                              'Today at School (Calendar)',
                              style: TextStyle(fontSize: 13),
                            ),
                            onTap: () {
                              Navigator.pop(ctx);
                              PortalNavigator.go(context, '/');
                            },
                          ),
                          if (role != PortalRole.parent) ...[
                            ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              leading: const Icon(
                                Icons.fact_check_outlined,
                                size: 18,
                              ),
                              title: const Text(
                                'Class Register',
                                style: TextStyle(fontSize: 13),
                              ),
                              onTap: () {
                                Navigator.pop(ctx);
                                PortalNavigator.go(context, '/register');
                              },
                            ),
                            ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              leading: const Icon(
                                Icons.edit_calendar_outlined,
                                size: 18,
                              ),
                              title: const Text(
                                'Lesson Plans',
                                style: TextStyle(fontSize: 13),
                              ),
                              onTap: () {
                                Navigator.pop(ctx);
                                PortalNavigator.go(context, '/lessons');
                              },
                            ),
                          ],
                          if (role == PortalRole.admin) ...[
                            ListTile(
                              dense: true,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                              ),
                              leading: const Icon(
                                Icons.handyman_outlined,
                                size: 18,
                              ),
                              title: const Text(
                                'School Setup & Real Data',
                                style: TextStyle(fontSize: 13),
                              ),
                              onTap: () {
                                Navigator.pop(ctx);
                                PortalNavigator.go(context, '/setup');
                              },
                            ),
                          ],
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

class _SegmentedSidebar extends StatelessWidget {
  const _SegmentedSidebar({
    required this.width,
    required this.items,
    required this.role,
    required this.currentPath,
    required this.activeGroup,
    required this.onSelect,
  });

  final double width;
  final List<_NavItem> items;
  final PortalRole role;
  final String currentPath;
  final _NavGroup activeGroup;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    final visibleGroups = _NavGroup.values
        .where((grp) => items.any((i) => i.group == grp))
        .toList();

    return Container(
      width: width,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(right: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
        children: [
          if (role == PortalRole.parent)
            ...items.map((item) => _buildTile(item))
          else
            for (var gIdx = 0; gIdx < visibleGroups.length; gIdx++) ...[
              if (gIdx > 0)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 6, horizontal: 6),
                  child: Divider(height: 1, color: Color(0xFFF1F5F9)),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(10, 4, 10, 6),
                child: Text(
                  visibleGroups[gIdx].label.toUpperCase(),
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                    color: activeGroup == visibleGroups[gIdx]
                        ? const Color(0xFF1D4ED8)
                        : const Color(0xFF94A3B8),
                  ),
                ),
              ),
              ...items
                  .where((i) => i.group == visibleGroups[gIdx])
                  .map(_buildTile),
            ],
        ],
      ),
    );
  }

  Widget _buildTile(_NavItem item) {
    final isSelected = item.path == '/'
        ? currentPath == '/'
        : currentPath.startsWith(item.path);

    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: isSelected ? const Color(0xFFEFF6FF) : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: () => onSelect(item.path),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                Icon(
                  item.icon,
                  size: 19,
                  color: isSelected
                      ? const Color(0xFF1D4ED8)
                      : const Color(0xFF475569),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item.labelFor(role),
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isSelected
                          ? FontWeight.w700
                          : FontWeight.w500,
                      color: isSelected
                          ? const Color(0xFF1D4ED8)
                          : const Color(0xFF334155),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
