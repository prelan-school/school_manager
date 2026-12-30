import 'package:material_ui/material_ui.dart';
import '../core/ecs/school_entity.dart';

class PortalMenuItem {
  PortalMenuItem(this.title, this.onSelected);

  final String title;
  final VoidCallback onSelected;
}

enum PortalNavGroup {
  today('Daily Operations'),
  learners('Learner Progress'),
  planning('Curriculum & Lessons'),
  admin('Administration & Mapping');

  const PortalNavGroup(this.label);
  final String label;
}

class PortalNavItem {
  const PortalNavItem({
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
  final PortalNavGroup group;
  final List<PortalRole> roles;

  String labelFor(PortalRole role) =>
      role == PortalRole.parent && parentLabel != null ? parentLabel! : label;
}

const kPortalNavItems = [
  // ── DAILY OPERATIONS ───────────────────────────────────
  PortalNavItem(
    path: '/',
    label: 'Home & Calendar',
    subtitle: 'Daily overview and school events',
    parentLabel: 'School Events & Calendar',
    icon: Icons.home_outlined,
    group: PortalNavGroup.today,
    roles: [PortalRole.admin, PortalRole.teacher, PortalRole.parent],
  ),
  PortalNavItem(
    path: '/timetable',
    label: 'Timetable & Days',
    subtitle: 'Class schedules and day mapping',
    icon: Icons.schedule_outlined,
    group: PortalNavGroup.today,
    roles: [PortalRole.admin, PortalRole.teacher],
  ),
  PortalNavItem(
    path: '/register',
    label: 'Class Register',
    subtitle: 'Daily attendance roll call',
    icon: Icons.fact_check_outlined,
    group: PortalNavGroup.today,
    roles: [PortalRole.admin, PortalRole.teacher],
  ),
  PortalNavItem(
    path: '/announcements',
    label: 'Announcements',
    subtitle: 'Circulars and school notices',
    parentLabel: 'Notices & Circulars',
    icon: Icons.campaign_outlined,
    group: PortalNavGroup.today,
    roles: [PortalRole.admin, PortalRole.teacher, PortalRole.parent],
  ),
  // ── LEARNER PROGRESS ───────────────────────────────────
  PortalNavItem(
    path: '/learners',
    label: 'Learners Directory',
    subtitle: 'Profiles, growth, and records',
    parentLabel: "My Child's Details",
    icon: Icons.people_outline,
    group: PortalNavGroup.learners,
    roles: [PortalRole.admin, PortalRole.teacher, PortalRole.parent],
  ),
  PortalNavItem(
    path: '/diary',
    label: 'School Diary',
    subtitle: 'Teacher notes and guardian sign-offs',
    icon: Icons.book_outlined,
    group: PortalNavGroup.learners,
    roles: [PortalRole.admin, PortalRole.teacher],
  ),
  PortalNavItem(
    path: '/assessments',
    label: 'Assessment Books',
    subtitle: 'Competency mastery and rubrics',
    icon: Icons.grading_outlined,
    group: PortalNavGroup.learners,
    roles: [PortalRole.admin, PortalRole.teacher],
  ),
  PortalNavItem(
    path: '/stationery',
    label: 'Stationery',
    subtitle: 'Books issued, returned, and lost',
    parentLabel: 'Stationery & Books',
    icon: Icons.menu_book_outlined,
    group: PortalNavGroup.learners,
    roles: [PortalRole.admin, PortalRole.teacher, PortalRole.parent],
  ),
  PortalNavItem(
    path: '/documents',
    label: 'Documents & Certificates',
    subtitle: 'Admission letters and leaving certs',
    parentLabel: 'My Documents',
    icon: Icons.folder_shared_outlined,
    group: PortalNavGroup.learners,
    roles: [PortalRole.admin, PortalRole.teacher, PortalRole.parent],
  ),
  // ── CURRICULUM & LESSONS ───────────────────────────────
  PortalNavItem(
    path: '/schemes',
    label: 'Schemes of Work',
    subtitle: 'Strands, substrands, and outcomes',
    icon: Icons.account_tree_outlined,
    group: PortalNavGroup.planning,
    roles: [PortalRole.admin, PortalRole.teacher],
  ),
  PortalNavItem(
    path: '/lessons',
    label: 'Lesson Plans',
    subtitle: 'Curriculum lesson registry and delivery',
    icon: Icons.edit_calendar_outlined,
    group: PortalNavGroup.planning,
    roles: [PortalRole.admin, PortalRole.teacher],
  ),
  // ── ADMINISTRATION & MAPPING ───────────────────────────
  PortalNavItem(
    path: '/coverage',
    label: 'Coverage & Attribution',
    subtitle: 'Pacing, staff load, and audit log',
    icon: Icons.analytics_outlined,
    group: PortalNavGroup.admin,
    roles: [PortalRole.admin],
  ),
  PortalNavItem(
    path: '/classrooms',
    label: 'Classrooms & Teachers',
    subtitle: 'Stream drill-down and homerooms',
    icon: Icons.class_outlined,
    group: PortalNavGroup.admin,
    roles: [PortalRole.admin],
  ),
  PortalNavItem(
    path: '/parents',
    label: 'Families & Bus Zones',
    subtitle: 'Guardian links and pickup routes',
    icon: Icons.family_restroom_outlined,
    group: PortalNavGroup.admin,
    roles: [PortalRole.admin],
  ),
  PortalNavItem(
    path: '/fees',
    label: 'Fees & M-Pesa',
    subtitle: 'Structures, invoices, and receipts',
    parentLabel: 'My Fees & Receipts',
    icon: Icons.payments_outlined,
    group: PortalNavGroup.admin,
    roles: [PortalRole.admin, PortalRole.parent],
  ),
  PortalNavItem(
    path: '/setup',
    label: 'School Setup',
    subtitle: 'Subjects, classes, staff, and archives',
    icon: Icons.handyman_outlined,
    group: PortalNavGroup.admin,
    roles: [PortalRole.admin],
  ),
  // School Setup sub-items
  PortalNavItem(
    path: '/users',
    label: 'Staff & Guardian Access',
    subtitle: 'Accounts, roles, and child linking',
    icon: Icons.manage_accounts_outlined,
    group: PortalNavGroup.admin,
    parentPath: '/setup',
    roles: [PortalRole.admin],
  ),
  PortalNavItem(
    path: '/schema',
    label: 'Custom Fields & Layout',
    subtitle: 'Extra fields and profile sections',
    icon: Icons.tune_outlined,
    group: PortalNavGroup.admin,
    parentPath: '/setup',
    roles: [PortalRole.admin],
  ),
];
