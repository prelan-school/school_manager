import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../core/ecs/school_entity.dart';
import '../core/widgets/deferred_route_view.dart';
import '../core/widgets/lottie_loading_widgets.dart';
import '../features/admin_dashboard/presentation/admin_coverage_page.dart'
    deferred as admin_coverage_page;
import '../features/admin_dashboard/presentation/admin_parents_page.dart'
    deferred as admin_parents_page;
import '../features/admin_dashboard/presentation/classroom_analytics_page.dart'
    deferred as classroom_analytics_page;
import '../features/announcements/presentation/announcements_page.dart'
    deferred as announcements_page;
import '../features/assessment_books/presentation/assessment_books_page.dart'
    deferred as assessment_books_page;
import '../features/auth/data/firebase_auth_repository.dart';
import '../features/auth/domain/auth_user.dart';
import '../features/auth/presentation/login_page.dart';
import '../features/class_register/presentation/class_register_page.dart'
    deferred as class_register_page;
import '../features/documents/presentation/documents_page.dart'
    deferred as documents_page;
import '../features/fees/presentation/fees_page.dart' deferred as fees_page;
import '../features/home/presentation/home_dashboard_page.dart';
import '../features/learners/presentation/learner_profile_page.dart'
    deferred as learner_profile_page;
import '../features/learners/presentation/learners_directory_page.dart'
    deferred as learners_directory_page;
import '../features/lesson_plans/presentation/lesson_plans_page.dart'
    deferred as lesson_plans_page;
import '../features/schema_studio/presentation/schema_studio_page.dart'
    deferred as schema_studio_page;
import '../features/schemes/presentation/schemes_page.dart'
    deferred as schemes_page;
import '../features/school_diary/presentation/school_diary_page.dart'
    deferred as school_diary_page;
import '../features/setup/presentation/school_setup_page.dart'
    deferred as school_setup_page;
import '../features/stationery/presentation/stationery_page.dart'
    deferred as stationery_page;
import '../features/timetable/presentation/timetable_page.dart'
    deferred as timetable_page;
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

  if (location.startsWith('/fees') && user.role == PortalRole.teacher) {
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
      return DeferredRouteView(
        moduleKey: 'learners_directory',
        loadingLabel: 'Loading Learners Directory...',
        loadLibrary: learners_directory_page.loadLibrary,
        builder: (_) => learners_directory_page.LearnersDirectoryPage(),
      );
    }
    if (path.startsWith('/learners/')) {
      final learnerId = path.substring('/learners/'.length);
      return DeferredRouteView(
        moduleKey: 'learner_profile',
        loadingLabel: 'Loading Learner Profile...',
        loadLibrary: learner_profile_page.loadLibrary,
        builder: (_) => learner_profile_page.LearnerProfilePage(
          learnerId: learnerId.isEmpty ? 'lrn_01' : learnerId,
        ),
      );
    }
    if (path == '/diary') {
      return DeferredRouteView(
        moduleKey: 'school_diary',
        loadingLabel: 'Loading School Diary...',
        loadLibrary: school_diary_page.loadLibrary,
        builder: (_) => school_diary_page.SchoolDiaryPage(),
      );
    }
    if (path == '/schemes') {
      return DeferredRouteView(
        moduleKey: 'schemes',
        loadingLabel: 'Loading Schemes of Work...',
        loadLibrary: schemes_page.loadLibrary,
        builder: (_) => schemes_page.SchemesPage(),
      );
    }
    if (path == '/assessments') {
      return DeferredRouteView(
        moduleKey: 'assessment_books',
        loadingLabel: 'Loading CBE Assessment Book...',
        loadLibrary: assessment_books_page.loadLibrary,
        builder: (_) => assessment_books_page.AssessmentBooksPage(),
      );
    }
    if (path == '/stationery') {
      return DeferredRouteView(
        moduleKey: 'stationery',
        loadingLabel: 'Loading Stationery...',
        loadLibrary: stationery_page.loadLibrary,
        builder: (_) => stationery_page.StationeryPage(),
      );
    }
    if (path == '/lessons') {
      return DeferredRouteView(
        moduleKey: 'lesson_plans',
        loadingLabel: 'Loading Lesson Plans...',
        loadLibrary: lesson_plans_page.loadLibrary,
        builder: (_) => lesson_plans_page.LessonPlansPage(),
      );
    }
    if (path == '/timetable') {
      return DeferredRouteView(
        moduleKey: 'timetable',
        loadingLabel: 'Loading Timetable & Day Mapping...',
        loadLibrary: timetable_page.loadLibrary,
        builder: (_) => timetable_page.TimetablePage(),
      );
    }
    if (path == '/register') {
      return DeferredRouteView(
        moduleKey: 'class_register',
        loadingLabel: 'Loading Class Register...',
        loadLibrary: class_register_page.loadLibrary,
        builder: (_) => class_register_page.ClassRegisterPage(),
      );
    }
    if (path == '/announcements') {
      return DeferredRouteView(
        moduleKey: 'announcements',
        loadingLabel: 'Loading Announcements & Circulars...',
        loadLibrary: announcements_page.loadLibrary,
        builder: (_) => announcements_page.AnnouncementsPage(),
      );
    }
    if (path == '/fees') {
      return DeferredRouteView(
        moduleKey: 'fees',
        loadingLabel: 'Loading Fees & M-Pesa Billing...',
        loadLibrary: fees_page.loadLibrary,
        builder: (_) => fees_page.FeesPage(),
      );
    }
    if (path == '/documents') {
      return DeferredRouteView(
        moduleKey: 'documents',
        loadingLabel: 'Loading Documents & Certificates...',
        loadLibrary: documents_page.loadLibrary,
        builder: (_) => documents_page.DocumentsPage(),
      );
    }
    if (path == '/coverage') {
      return DeferredRouteView(
        moduleKey: 'admin_coverage',
        loadingLabel: 'Loading Coverage & Audits...',
        loadLibrary: admin_coverage_page.loadLibrary,
        builder: (_) => admin_coverage_page.AdminCoveragePage(),
      );
    }
    if (path == '/parents') {
      return DeferredRouteView(
        moduleKey: 'admin_parents',
        loadingLabel: 'Loading Families & Catchment Zones...',
        loadLibrary: admin_parents_page.loadLibrary,
        builder: (_) => admin_parents_page.AdminParentsPage(),
      );
    }
    if (path == '/classrooms') {
      return DeferredRouteView(
        moduleKey: 'classroom_analytics',
        loadingLabel: 'Loading Classroom Analytics...',
        loadLibrary: classroom_analytics_page.loadLibrary,
        builder: (_) => classroom_analytics_page.ClassroomAnalyticsPage(),
      );
    }
    if (path.startsWith('/classrooms/')) {
      final classroomId = path.substring('/classrooms/'.length);
      return DeferredRouteView(
        moduleKey: 'classroom_analytics',
        loadingLabel: 'Loading Classroom Analytics...',
        loadLibrary: classroom_analytics_page.loadLibrary,
        builder: (_) => classroom_analytics_page.ClassroomAnalyticsPage(
          initialClassroomId: classroomId.isEmpty ? null : classroomId,
        ),
      );
    }
    if (path == '/schema') {
      return DeferredRouteView(
        moduleKey: 'schema_studio',
        loadingLabel: 'Loading Schema Studio...',
        loadLibrary: schema_studio_page.loadLibrary,
        builder: (_) => schema_studio_page.SchemaStudioPage(),
      );
    }
    if (path == '/users') {
      return DeferredRouteView(
        moduleKey: 'schema_studio',
        loadingLabel: 'Loading Staff & Guardian Access...',
        loadLibrary: schema_studio_page.loadLibrary,
        builder: (_) => schema_studio_page.SchemaStudioPage(
          view: schema_studio_page.SchemaStudioView.users,
        ),
      );
    }
    if (path == '/setup') {
      return DeferredRouteView(
        moduleKey: 'school_setup',
        loadingLabel: 'Loading School Setup...',
        loadLibrary: school_setup_page.loadLibrary,
        builder: (_) => school_setup_page.SchoolSetupPage(),
      );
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
        MaterialPage<void>(
          key: const ValueKey<String>('/learners'),
          name: '/learners',
          child: _buildShellScreen('/learners'),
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
        MaterialPage<void>(
          key: const ValueKey<String>('/classrooms'),
          name: '/classrooms',
          child: _buildShellScreen('/classrooms'),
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
    return const Scaffold(
      body: ScholaLottiePlaceholder(
        title: 'Checking active session...',
        subtitle: 'Restoring your workspace and permissions...',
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
