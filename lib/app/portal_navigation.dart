import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import '../core/ecs/school_entity.dart';

/// One destination in the portal. [hint] is plain-language help shown as a
/// tooltip (sidebar) and as the subtitle in the "More" sheet (mobile).
class NavItem {
  const NavItem({
    required this.path,
    required this.label,
    required this.icon,
    required this.roles,
    required this.hint,
  });

  final String path;
  final String label;
  final IconData icon;
  final List<PortalRole> roles;
  final String hint;
}

class NavGroup {
  const NavGroup(this.title, this.items);
  final String title;
  final List<NavItem> items;
}

const _all = [PortalRole.admin, PortalRole.teacher, PortalRole.parent];
const _staff = [PortalRole.admin, PortalRole.teacher];
const _adminOnly = [PortalRole.admin];

/// Navigation grouped by job-to-be-done instead of one flat list.
const portalNavGroups = <NavGroup>[
  NavGroup('Today', [
    NavItem(
      path: '/',
      label: 'Home',
      icon: Icons.home_outlined,
      roles: _all,
      hint: 'What needs your attention today, plus the school calendar',
    ),
    NavItem(
      path: '/timetable',
      label: 'Timetable',
      icon: Icons.schedule_outlined,
      roles: _all,
      hint: 'Weekly periods. Tap a period to open its lesson plan',
    ),
    NavItem(
      path: '/register',
      label: 'Class Register',
      icon: Icons.fact_check_outlined,
      roles: _staff,
      hint: 'Daily roll call for a class',
    ),
  ]),
  NavGroup('Learners', [
    NavItem(
      path: '/learners',
      label: 'Learners',
      icon: Icons.people_outline,
      roles: _all,
      hint: 'Learner profiles, attendance, assessments and diary in one place',
    ),
    NavItem(
      path: '/diary',
      label: 'School Diary',
      icon: Icons.book_outlined,
      roles: _all,
      hint: 'Homework and teacher notes, with parent sign-off',
    ),
    NavItem(
      path: '/assessments',
      label: 'Assessment Books',
      icon: Icons.grading_outlined,
      roles: _staff,
      hint: 'Record mastery against strands and sub-strands',
    ),
  ]),
  NavGroup('Planning', [
    NavItem(
      path: '/schemes',
      label: 'Schemes of Work',
      icon: Icons.account_tree_outlined,
      roles: _staff,
      hint:
          'The curriculum strands and sub-strands that lessons and '
          'assessments link to',
    ),
    NavItem(
      path: '/lessons',
      label: 'Lesson Plans',
      icon: Icons.edit_calendar_outlined,
      roles: _staff,
      hint: 'Plan lessons and mark them taught to update syllabus coverage',
    ),
  ]),
  NavGroup('School admin', [
    NavItem(
      path: '/coverage',
      label: 'Syllabus Coverage',
      icon: Icons.analytics_outlined,
      roles: _adminOnly,
      hint: 'How much of the syllabus each class and teacher has covered',
    ),
    NavItem(
      path: '/setup',
      label: 'School Setup',
      icon: Icons.settings_outlined,
      roles: _adminOnly,
      hint: 'Add your real classrooms, teachers, learners and subjects',
    ),
    NavItem(
      path: '/classrooms',
      label: 'Classrooms',
      icon: Icons.class_outlined,
      roles: _adminOnly,
      hint: 'Class-by-class analytics',
    ),
    NavItem(
      path: '/parents',
      label: 'Parents & Families',
      icon: Icons.family_restroom_outlined,
      roles: _adminOnly,
      hint: 'Guardians and the learners linked to them',
    ),
    NavItem(
      path: '/schema',
      label: 'Custom Fields & Layout',
      icon: Icons.tune_outlined,
      roles: _adminOnly,
      hint:
          'Add your own fields to records and choose which sections show '
          'on learner pages',
    ),
  ]),
];

List<NavGroup> navGroupsForRole(PortalRole role) => portalNavGroups
    .map(
      (g) => NavGroup(
        g.title,
        g.items.where((i) => i.roles.contains(role)).toList(),
      ),
    )
    .where((g) => g.items.isNotEmpty)
    .toList();

List<NavItem> flatNavItems(PortalRole role) =>
    navGroupsForRole(role).expand((g) => g.items).toList();

bool isNavItemSelected(NavItem item, String currentPath) =>
    item.path == '/' ? currentPath == '/' : currentPath.startsWith(item.path);

/// The few destinations that earn a spot in the mobile bottom bar. Everything
/// else is reachable from the "More" sheet.
List<NavItem> mobilePrimaryItems(PortalRole role) {
  final wanted = switch (role) {
    PortalRole.teacher => ['/', '/timetable', '/register', '/diary'],
    PortalRole.admin => ['/', '/learners', '/register', '/coverage'],
    PortalRole.parent => ['/', '/learners', '/diary', '/timetable'],
  };
  final items = flatNavItems(role);
  return [
    for (final path in wanted)
      for (final i in items)
        if (i.path == path) i,
  ];
}

/// Desktop sidebar with section headings.
class PortalSideNav extends StatelessWidget {
  const PortalSideNav({
    super.key,
    required this.role,
    required this.currentPath,
  });

  final PortalRole role;
  final String currentPath;

  @override
  Widget build(BuildContext context) {
    final groups = navGroupsForRole(role);
    return Container(
      width: 232,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(right: BorderSide(color: Color(0xFFE2E8F0))),
      ),
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        children: [
          for (final g in groups) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 12, 10, 6),
              child: Text(
                g.title.toUpperCase(),
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                  color: Color(0xFF94A3B8),
                ),
              ),
            ),
            for (final item in g.items)
              _SideNavTile(
                item: item,
                selected: isNavItemSelected(item, currentPath),
              ),
          ],
        ],
      ),
    );
  }
}

class _SideNavTile extends StatelessWidget {
  const _SideNavTile({required this.item, required this.selected});

  final NavItem item;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final color = selected ? const Color(0xFF1D4ED8) : const Color(0xFF475569);
    return Tooltip(
      message: item.hint,
      waitDuration: const Duration(milliseconds: 700),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 1),
        child: Material(
          color: selected ? const Color(0xFFEFF6FF) : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () => context.go(item.path),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              child: Row(
                children: [
                  Icon(item.icon, size: 20, color: color),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      item.label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: color,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Mobile "More" sheet: every destination, grouped, with a one-line hint.
Future<void> showMoreSheet(
  BuildContext context, {
  required PortalRole role,
  required String currentPath,
}) {
  final groups = navGroupsForRole(role);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheetContext) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.8,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 12),
          children: [
            for (final g in groups) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 2),
                child: Text(
                  g.title.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: Color(0xFF94A3B8),
                  ),
                ),
              ),
              for (final item in g.items)
                ListTile(
                  leading: Icon(item.icon),
                  title: Text(item.label),
                  subtitle: Text(
                    item.hint,
                    style: const TextStyle(fontSize: 12),
                  ),
                  selected: isNavItemSelected(item, currentPath),
                  onTap: () {
                    Navigator.of(sheetContext).pop();
                    context.go(item.path);
                  },
                ),
            ],
          ],
        ),
      ),
    ),
  );
}

class QuickJumpLearner {
  const QuickJumpLearner({required this.id, required this.name});
  final String id;
  final String name;
}

/// Search box that jumps to any page or learner the current role can see.
Future<void> showQuickJump(
  BuildContext context, {
  required PortalRole role,
  required List<QuickJumpLearner> learners,
}) {
  final pages = flatNavItems(role);
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      var query = '';
      return StatefulBuilder(
        builder: (_, setState) {
          final q = query.trim().toLowerCase();
          final pageHits = pages
              .where((p) => q.isEmpty || p.label.toLowerCase().contains(q))
              .toList();
          final learnerHits = q.isEmpty
              ? <QuickJumpLearner>[]
              : learners
                    .where((l) => l.name.toLowerCase().contains(q))
                    .take(8)
                    .toList();
          void go(String path) {
            Navigator.of(dialogContext).pop();
            context.go(path);
          }

          return Dialog(
            alignment: Alignment.topCenter,
            insetPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 56,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520, maxHeight: 460),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextField(
                      autofocus: true,
                      decoration: const InputDecoration(
                        prefixIcon: Icon(Icons.search),
                        hintText: 'Jump to a page or learner…',
                        border: OutlineInputBorder(),
                        isDense: true,
                      ),
                      onChanged: (v) => setState(() => query = v),
                      onSubmitted: (_) {
                        if (pageHits.isNotEmpty && learnerHits.isEmpty) {
                          go(pageHits.first.path);
                        } else if (learnerHits.isNotEmpty) {
                          go('/learners/${learnerHits.first.id}');
                        }
                      },
                    ),
                  ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        for (final l in learnerHits)
                          ListTile(
                            dense: true,
                            leading: const Icon(Icons.person_outline),
                            title: Text(l.name),
                            subtitle: const Text('Learner profile'),
                            onTap: () => go('/learners/${l.id}'),
                          ),
                        for (final p in pageHits)
                          ListTile(
                            dense: true,
                            leading: Icon(p.icon),
                            title: Text(p.label),
                            subtitle: Text(p.hint),
                            onTap: () => go(p.path),
                          ),
                        if (pageHits.isEmpty && learnerHits.isEmpty)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(child: Text('No matches')),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );
    },
  );
}
