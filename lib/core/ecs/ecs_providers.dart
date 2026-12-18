import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../../features/admin_dashboard/domain/syllabus_coverage_system.dart';
import '../../features/auth/data/firebase_auth_repository.dart';
import 'ecs_seed_data.dart';
import 'schola_ecs_repository.dart';
export 'ecs_seed_data.dart';
export 'schola_ecs_repository.dart';

final schoolEcsProvider =
    StateNotifierProvider<SchoolEcsNotifier, SchoolEcsState>((ref) {
  final firebaseReady = ref.watch(firebaseReadyProvider);
  final currentUser = ref.watch(currentUserProvider).value;
  final shouldSyncFirestore =
      firebaseReady && currentUser != null && !currentUser.isDemoMode;
  final firestore =
      shouldSyncFirestore ? ref.watch(activeFirestoreProvider) : null;
  return SchoolEcsNotifier(
    useFirestore: shouldSyncFirestore,
    firestore: firestore,
    currentUser: currentUser,
  );
});

/// Selected child ID for multi-child guardians in the Parent Portal.
final selectedParentLearnerIdProvider = StateProvider<String?>((ref) => null);

/// Optional requested tab index when navigating to /setup (e.g. 3=Teachers, 4=Learners).
final schoolSetupRequestedTabProvider = StateProvider<int?>((ref) => null);

/// Optional classroom filter pre-applied when opening Learners Directory.
final learnersFilterClassroomProvider = StateProvider<String?>((ref) => null);

final substrandCoverageProvider =
    Provider<List<SubstrandCoverageReport>>((ref) {
  final ecsState = ref.watch(schoolEcsProvider);
  return SyllabusCoverageSystem.computeSubstrandCoverage(ecsState);
});

final teacherCoverageProvider = Provider<List<TeacherCoverageSummary>>((ref) {
  final ecsState = ref.watch(schoolEcsProvider);
  return SyllabusCoverageSystem.computeTeacherSummaries(ecsState);
});

final teacherMatrixProvider = Provider<List<TeacherMatrixSummary>>((ref) {
  final ecsState = ref.watch(schoolEcsProvider);
  return SyllabusCoverageSystem.computeTeacherMatrix(ecsState);
});

final classroomMatrixProvider = Provider<List<ClassroomTeacherCoverage>>((ref) {
  final ecsState = ref.watch(schoolEcsProvider);
  return SyllabusCoverageSystem.computeClassroomMatrix(ecsState);
});

final parentSummariesProvider = Provider<List<ParentFamilySummary>>((ref) {
  final ecsState = ref.watch(schoolEcsProvider);
  return SyllabusCoverageSystem.computeParentSummaries(ecsState);
});
