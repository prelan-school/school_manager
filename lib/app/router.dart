import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../core/ecs/school_entity.dart';
import '../features/admin_dashboard/presentation/admin_coverage_page.dart';
import '../features/admin_dashboard/presentation/admin_parents_page.dart';
import '../features/admin_dashboard/presentation/classroom_analytics_page.dart';
import '../features/assessment_books/presentation/assessment_books_page.dart';
import '../features/auth/data/firebase_auth_repository.dart';
import '../features/auth/domain/auth_user.dart';
import '../features/auth/presentation/login_page.dart';
import '../features/class_register/presentation/class_register_page.dart';
import '../features/home/presentation/home_dashboard_page.dart';
import '../features/learners/presentation/learner_profile_page.dart';
import '../features/learners/presentation/learners_directory_page.dart';
import '../features/lesson_plans/presentation/lesson_plans_page.dart';
import '../features/schema_studio/presentation/schema_studio_page.dart';
import '../features/schemes/presentation/schemes_page.dart';
import '../features/school_diary/presentation/school_diary_page.dart';
import '../features/setup/presentation/school_setup_page.dart';
import '../features/timetable/presentation/timetable_page.dart';
import 'portal_shell.dart';

String normalizePortalPath(String rawPath) {
  final trimmed = rawPath.trim();
  if (trimmed.isEmpty || trimmed == '/') {
    return '/';
  }
  final pathOnly = Uri.tryParse(trimmed)?.path ?? trimmed;
  if (pathOnly.isEmpty || pathOnly == '/') {
    return '/';
  }
  final withLeading = pathOnly.startsWith('/') ? pathOnly : '/$pathOnly';
  if (withLeading.length > 1 && withLeading.endsWith('/')) {
    return withLeading.substring(0, withLeading.length - 1);
  }
  return withLeading;
}

/// Pure redirect evaluator so route guard behavior can be unit-tested cleanly.
String? evaluatePortalRedirect({
  required String location,
  required bool firebaseReady,
  required bool authLoading,
  required AuthUser? user,
}) {
  if (authLoading) {
    return null;
  }

  if (user == null) {
    return location == '/login' ? null : '/login';
  }

  final isVerifiedOrDemo = user.emailVerified || user.isDemoMode;
  if (!isVerifiedOrDemo) {
    return location == '/login' ? null : '/login';
  }

  if (location == '/login') {
    return '/';
  }

  final isAdminOnlyRoute =
      location.startsWith('/coverage') ||
      location.startsWith('/schema') ||
      location.startsWith('/users') ||
      location.startsWith('/parents') ||
      location.startsWith('/classrooms') ||
      location.startsWith('/setup');
  if (isAdminOnlyRoute && user.role != PortalRole.admin) {
    return '/';
  }

  final isStaffOnlyRoute =
      location.startsWith('/schemes') || location.startsWith('/lessons');
  if (isStaffOnlyRoute && user.role == PortalRole.parent) {
    return '/';
  }

  if (user.role == PortalRole.parent && location.startsWith('/learners/')) {
    final targetId = location.substring('/learners/'.length).split('?').first;
    if (user.linkedLearnerIds.isNotEmpty &&
        !user.linkedLearnerIds.contains(targetId)) {
      return '/learners/${user.linkedLearnerIds.first}';
    }
  }

  return null;
}

/// Parses browser/platform route URLs into normalized portal path strings.
class PortalRouteInformationParser extends RouteInformationParser<String> {
  const PortalRouteInformationParser();

  @override
  Future<String> parseRouteInformation(RouteInformation routeInformation) {
    return SynchronousFuture<String>(
      normalizePortalPath(routeInformation.uri.path),
    );
  }

  @override
  RouteInformation? restoreRouteInformation(String configuration) {
    return RouteInformation(uri: Uri.parse(normalizePortalPath(configuration)));
  }
}

/// Built-in Flutter Navigator 2.0 router delegate.
class PortalRouterDelegate extends RouterDelegate<String>
    with ChangeNotifier, PopNavigatorRouterDelegateMixin<String> {
  PortalRouterDelegate(this._ref);

  final Ref _ref;
  final GlobalKey<NavigatorState> _rootNavigatorKey = GlobalKey<NavigatorState>(
    debugLabel: 'portalRootNavigator',
  );
  final GlobalKey<NavigatorState> _shellNavigatorKey =
      GlobalKey<NavigatorState>(debugLabel: 'portalShellNavigator');

  String _currentLocation = '/';

  @override
  GlobalKey<NavigatorState> get navigatorKey => _rootNavigatorKey;

  String get effectiveLocation {
    final firebaseReady = _ref.read(firebaseReadyProvider);
    final userAsync = _ref.read(currentUserProvider);
    final redirect = evaluatePortalRedirect(
      location: _currentLocation,
      firebaseReady: firebaseReady,
      authLoading: userAsync.isLoading,
      user: userAsync.value,
    );
    return normalizePortalPath(redirect ?? _currentLocation);
  }

  @override
  String get currentConfiguration => effectiveLocation;

  void go(String location) {
    final next = normalizePortalPath(location);
    if (next == _currentLocation) {
      return;
    }
    _currentLocation = next;
    notifyListeners();
  }

  void refresh() {
    notifyListeners();
  }

  @override
  Future<void> setNewRoutePath(String configuration) {
    _currentLocation = normalizePortalPath(configuration);
    return SynchronousFuture<void>(null);
  }

  @override
  Future<bool> popRoute() async {
    final rootState = _rootNavigatorKey.currentState;
    if (rootState != null && await rootState.maybePop()) {
      return true;
    }
    final shellState = _shellNavigatorKey.currentState;
    if (shellState != null && await shellState.maybePop()) {
      return true;
    }
    return false;
  }

  Widget _buildShellScreen(String path) {
    if (path == '/') {
      return const HomeDashboardPage();
    }
    if (path == '/learners') {
      return const LearnersDirectoryPage();
    }
    if (path.startsWith('/learners/')) {
      final learnerId = path.substring('/learners/'.length);
      return LearnerProfilePage(
        learnerId: learnerId.isEmpty ? 'lrn_01' : learnerId,
      );
    }
    if (path == '/diary') {
      return const SchoolDiaryPage();
    }
    if (path == '/schemes') {
      return const SchemesPage();
    }
    if (path == '/assessments') {
      return const AssessmentBooksPage();
    }
    if (path == '/lessons') {
      return const LessonPlansPage();
    }
    if (path == '/timetable') {
      return const TimetablePage();
    }
    if (path == '/register') {
      return const ClassRegisterPage();
    }
    if (path == '/coverage') {
      return const AdminCoveragePage();
    }
    if (path == '/parents') {
      return const AdminParentsPage();
    }
    if (path == '/classrooms') {
      return const ClassroomAnalyticsPage();
    }
    if (path.startsWith('/classrooms/')) {
      final classroomId = path.substring('/classrooms/'.length);
      return ClassroomAnalyticsPage(
        initialClassroomId: classroomId.isEmpty ? null : classroomId,
      );
    }
    if (path == '/schema') {
      return const SchemaStudioPage();
    }
    if (path == '/users') {
      return const SchemaStudioPage(view: SchemaStudioView.users);
    }
    if (path == '/setup') {
      return const SchoolSetupPage();
    }
    return const HomeDashboardPage();
  }

  List<Page<void>> _buildShellPages(String path) {
    final pages = <Page<void>>[
      const MaterialPage<void>(
        key: ValueKey<String>('/'),
        name: '/',
        child: HomeDashboardPage(),
      ),
    ];

    if (path.startsWith('/learners/') && path.length > '/learners/'.length) {
      pages.add(
        const MaterialPage<void>(
          key: ValueKey<String>('/learners'),
          name: '/learners',
          child: LearnersDirectoryPage(),
        ),
      );
      pages.add(
        MaterialPage<void>(
          key: ValueKey<String>(path),
          name: path,
          child: _buildShellScreen(path),
        ),
      );
    } else if (path.startsWith('/classrooms/') &&
        path.length > '/classrooms/'.length) {
      pages.add(
        const MaterialPage<void>(
          key: ValueKey<String>('/classrooms'),
          name: '/classrooms',
          child: ClassroomAnalyticsPage(),
        ),
      );
      pages.add(
        MaterialPage<void>(
          key: ValueKey<String>(path),
          name: path,
          child: _buildShellScreen(path),
        ),
      );
    } else if (path != '/') {
      pages.add(
        MaterialPage<void>(
          key: ValueKey<String>(path),
          name: path,
          child: _buildShellScreen(path),
        ),
      );
    }

    return pages;
  }

  void _handleShellPageRemoved(Page<Object?> page) {
    final removedPath = page.name;
    if (removedPath == null || removedPath != effectiveLocation) {
      return;
    }
    final String fallbackPath;
    if (removedPath.startsWith('/learners/')) {
      fallbackPath = '/learners';
    } else if (removedPath.startsWith('/classrooms/')) {
      fallbackPath = '/classrooms';
    } else {
      fallbackPath = '/';
    }
    _currentLocation = fallbackPath;
    notifyListeners();
  }

  @override
  Widget build(BuildContext context) {
    final userAsync = _ref.read(currentUserProvider);
    final restoringSession = userAsync.isLoading && !userAsync.hasValue;
    final path = effectiveLocation;

    final rootPages = <Page<void>>[
      if (restoringSession)
        const MaterialPage<void>(
          key: ValueKey<String>('auth_restoring'),
          name: '/restoring',
          child: _SessionRestoreSplash(),
        )
      else if (path == '/login')
        const MaterialPage<void>(
          key: ValueKey<String>('/login'),
          name: '/login',
          child: LoginPage(),
        )
      else
        MaterialPage<void>(
          key: const ValueKey<String>('portal_shell'),
          name: path,
          child: PortalShell(
            currentPath: path,
            child: Navigator(
              key: _shellNavigatorKey,
              pages: _buildShellPages(path),
              onDidRemovePage: _handleShellPageRemoved,
            ),
          ),
        ),
    ];

    return Navigator(
      key: _rootNavigatorKey,
      pages: rootPages,
      onDidRemovePage: (_) {},
    );
  }
}

class _SessionRestoreSplash extends StatelessWidget {
  const _SessionRestoreSplash();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.school_outlined, size: 36, color: cs.primary),
            const SizedBox(height: 16),
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(strokeWidth: 2.5),
            ),
            const SizedBox(height: 14),
            Text(
              'Checking active session...',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Helper for imperative navigation via Flutter's built-in RouterDelegate.
class PortalNavigator {
  const PortalNavigator._();

  static void go(BuildContext context, String location) {
    final delegate = Router.maybeOf(context)?.routerDelegate;
    if (delegate is PortalRouterDelegate) {
      delegate.go(location);
    }
  }
}

final appRouterProvider = Provider<PortalRouterDelegate>((ref) {
  final delegate = PortalRouterDelegate(ref);
  ref.onDispose(delegate.dispose);
  ref.listen(currentUserProvider, (_, __) => delegate.refresh());
  ref.listen(firebaseReadyProvider, (_, __) => delegate.refresh());
  return delegate;
});
