import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../../auth/domain/auth_user.dart';
import '../domain/term_report_models.dart';

class TermReportState {
  const TermReportState({
    this.reportsById = const {},
    this.loading = false,
    this.error,
    this.loadedKey,
  });

  final Map<String, TermReportRecord> reportsById;
  final bool loading;
  final String? error;
  final String? loadedKey;

  TermReportState copyWith({
    Map<String, TermReportRecord>? reportsById,
    bool? loading,
    String? error,
    bool clearError = false,
    String? loadedKey,
  }) {
    return TermReportState(
      reportsById: reportsById ?? this.reportsById,
      loading: loading ?? this.loading,
      error: clearError ? null : (error ?? this.error),
      loadedKey: loadedKey ?? this.loadedKey,
    );
  }
}

class TermReportRepository extends StateNotifier<TermReportState> {
  TermReportRepository({
    required FirebaseFirestore? db,
    required AuthUser? currentUser,
    required bool firebaseReady,
  })  : _db = db,
        _currentUser = currentUser,
        _firebaseReady = firebaseReady,
        super(const TermReportState());

  final FirebaseFirestore? _db;
  final AuthUser? _currentUser;
  final bool _firebaseReady;

  bool get isLive => _firebaseReady && _db != null;
  String get _actorName => _currentUser?.displayName.trim().isNotEmpty == true
      ? _currentUser!.displayName.trim()
      : 'Staff';

  Future<void> loadReportsForClassroom({
    required String classroomId,
    required String academicYear,
    required String term,
    bool forceRefresh = false,
  }) async {
    final cleanClass = classroomId.trim();
    final cleanYear = academicYear.trim();
    final cleanTerm = term.trim();
    if (cleanClass.isEmpty || cleanYear.isEmpty || cleanTerm.isEmpty) return;

    final scopeKey = '$cleanClass|$cleanYear|$cleanTerm';
    if (!forceRefresh && state.loadedKey == scopeKey) return;
    if (!isLive) {
      state = state.copyWith(loadedKey: scopeKey, loading: false, clearError: true);
      return;
    }

    state = state.copyWith(loading: true, clearError: true);
    try {
      final snap = await _db!
          .collection('term_reports')
          .where('classroomId', isEqualTo: cleanClass)
          .where('academicYear', isEqualTo: cleanYear)
          .where('term', isEqualTo: cleanTerm)
          .get();
      if (!mounted) return;
      final next = Map<String, TermReportRecord>.from(state.reportsById);
      for (final doc in snap.docs) {
        next[doc.id] = TermReportRecord.fromMap(doc.id, doc.data());
      }
      state = state.copyWith(
        reportsById: next,
        loading: false,
        loadedKey: scopeKey,
        clearError: true,
      );
    } catch (err) {
      if (!mounted) return;
      state = state.copyWith(
        loading: false,
        error: 'Could not load term reports: $err',
      );
    }
  }

  Future<void> loadPublishedReportsForLearners({
    required List<String> learnerIds,
    required String academicYear,
  }) async {
    final cleanIds = learnerIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (cleanIds.isEmpty || !isLive) return;

    state = state.copyWith(loading: true, clearError: true);
    try {
      final next = Map<String, TermReportRecord>.from(state.reportsById);
      for (var i = 0; i < cleanIds.length; i += 10) {
        final end = (i + 10) < cleanIds.length ? (i + 10) : cleanIds.length;
        final chunk = cleanIds.sublist(i, end);
        final snap = await _db!
            .collection('term_reports')
            .where('learnerId', whereIn: chunk)
            .where('academicYear', isEqualTo: academicYear.trim())
            .where('published', isEqualTo: true)
            .get();
        for (final doc in snap.docs) {
          next[doc.id] = TermReportRecord.fromMap(doc.id, doc.data());
        }
      }
      if (!mounted) return;
      state = state.copyWith(reportsById: next, loading: false, clearError: true);
    } catch (err) {
      if (!mounted) return;
      state = state.copyWith(
        loading: false,
        error: 'Could not load published report cards: $err',
      );
    }
  }

  Future<String?> saveReport(TermReportRecord record) async {
    final id = record.id.isNotEmpty
        ? record.id
        : TermReportRecord.buildId(
            academicYear: record.academicYear,
            term: record.term,
            learnerId: record.learnerId,
          );
    final normalized = record.copyWith(
      id: id,
      updatedBy: _actorName,
      updatedAt: DateTime.now(),
    );
    if (isLive) {
      try {
        await _db!
            .collection('term_reports')
            .doc(id)
            .set(normalized.toFirestoreWriteMap(actorName: _actorName));
      } catch (err) {
        return 'Failed to save term report: $err';
      }
    }
    if (mounted) {
      final next = Map<String, TermReportRecord>.from(state.reportsById);
      next[id] = normalized;
      state = state.copyWith(reportsById: next, clearError: true);
    }
    return null;
  }

  Future<({int updated, String? error})> bulkSetPublished(
    List<TermReportRecord> records, {
    required bool published,
  }) async {
    if (records.isEmpty) return (updated: 0, error: null);
    final next = Map<String, TermReportRecord>.from(state.reportsById);
    final now = DateTime.now();

    if (isLive) {
      try {
        const chunkSize = 350;
        for (var i = 0; i < records.length; i += chunkSize) {
          final end =
              (i + chunkSize) < records.length ? (i + chunkSize) : records.length;
          final slice = records.sublist(i, end);
          final batch = _db!.batch();
          for (final rec in slice) {
            final updated = rec.copyWith(
              published: published,
              updatedBy: _actorName,
              updatedAt: now,
            );
            batch.set(
              _db.collection('term_reports').doc(updated.id),
              updated.toFirestoreWriteMap(actorName: _actorName),
            );
            next[updated.id] = updated;
          }
          await batch.commit();
        }
      } catch (err) {
        return (updated: 0, error: 'Failed to update publish status: $err');
      }
    } else {
      for (final rec in records) {
        next[rec.id] = rec.copyWith(
          published: published,
          updatedBy: _actorName,
          updatedAt: now,
        );
      }
    }
    if (mounted) {
      state = state.copyWith(reportsById: next, clearError: true);
    }
    return (updated: records.length, error: null);
  }
}

final termReportProvider =
    StateNotifierProvider<TermReportRepository, TermReportState>((ref) {
  final ready = ref.watch(firebaseReadyProvider);
  final user = ref.watch(currentUserProvider).value;
  final db = ready ? ref.watch(activeFirestoreProvider) : null;
  return TermReportRepository(
    db: db,
    currentUser: user,
    firebaseReady: ready,
  );
});
