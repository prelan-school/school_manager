import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/legacy.dart';
import 'package:http/http.dart' as http;
import '../../features/admin_dashboard/domain/syllabus_coverage_system.dart';
import '../../features/auth/data/firebase_auth_repository.dart';
import '../../features/class_register/domain/attendance_record.dart';
import '../../firebase_options.dart';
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
  final auth = shouldSyncFirestore ? ref.watch(activeFirebaseAuthProvider) : null;
  return SchoolEcsNotifier(
    useFirestore: shouldSyncFirestore,
    firestore: firestore,
    currentUser: currentUser,
    parentRollCallFetcher: (shouldSyncFirestore && auth != null)
        ? () async {
            final user = auth.currentUser;
            if (user == null) return const <AttendanceRecordEntity>[];
            final idToken = await user.getIdToken();
            if (idToken == null || idToken.trim().isEmpty) {
              return const <AttendanceRecordEntity>[];
            }
            final projectId = auth.app.options.projectId.trim().isNotEmpty
                ? auth.app.options.projectId.trim()
                : DefaultFirebaseOptions.currentPlatform.projectId;
            final uri = Uri.https(
              'us-central1-$projectId.cloudfunctions.net',
              '/getParentAttendance',
            );
            final resp = await http
                .post(
                  uri,
                  headers: {
                    'Authorization': 'Bearer $idToken',
                    'Content-Type': 'application/json',
                  },
                  body: jsonEncode(const <String, dynamic>{}),
                )
                .timeout(const Duration(seconds: 20));
            if (resp.statusCode < 200 || resp.statusCode >= 300) {
              return const <AttendanceRecordEntity>[];
            }
            final decoded = jsonDecode(resp.body);
            if (decoded is! Map<String, dynamic>) {
              return const <AttendanceRecordEntity>[];
            }
            final rawList = decoded['records'];
            if (rawList is! List) {
              return const <AttendanceRecordEntity>[];
            }
            return [
              for (final item in rawList)
                if (item is Map)
                  AttendanceRecordEntity.fromMap(
                    (item['id'] as String?) ??
                        'att_${item['learnerId']}_${item['date']}',
                    Map<String, dynamic>.from(item),
                  ),
            ];
          }
        : null,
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
