import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/legacy.dart';

import '../../../core/ecs/school_entity.dart';
import '../../auth/data/firebase_auth_repository.dart';
import '../../auth/domain/auth_user.dart';
import '../domain/document_models.dart';

class DocumentState {
  const DocumentState({
    this.documents = const [],
    this.loading = false,
    this.loadedKey,
    this.error,
  });

  final List<IssuedDocumentEntity> documents;
  final bool loading;
  final String? loadedKey;
  final String? error;

  DocumentState copyWith({
    List<IssuedDocumentEntity>? documents,
    bool? loading,
    String? loadedKey,
    String? error,
    bool clearError = false,
  }) {
    return DocumentState(
      documents: documents ?? this.documents,
      loading: loading ?? this.loading,
      loadedKey: loadedKey ?? this.loadedKey,
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class DocumentRepository extends StateNotifier<DocumentState> {
  DocumentRepository({
    required FirebaseFirestore? db,
    required AuthUser? currentUser,
    required bool firebaseReady,
  })  : _db = db,
        _currentUser = currentUser,
        _firebaseReady = firebaseReady,
        super(const DocumentState());

  final FirebaseFirestore? _db;
  final AuthUser? _currentUser;
  final bool _firebaseReady;

  bool get isLive => _firebaseReady && _db != null;

  String get _actorName {
    final clean = _currentUser?.displayName.trim() ?? '';
    return clean.isNotEmpty ? clean : 'Admin';
  }

  Future<void> loadDocuments({
    required List<String> parentLearnerIds,
    bool forceRefresh = false,
  }) async {
    final user = _currentUser;
    if (user == null) return;
    final isParent = user.role == PortalRole.parent;
    final key = isParent
        ? 'parent|${parentLearnerIds.join(',')}'
        : 'staff|all';
    if (!forceRefresh && state.loadedKey == key) return;
    if (!isLive) {
      state = state.copyWith(loading: false, loadedKey: key, clearError: true);
      return;
    }

    state = state.copyWith(loading: true, clearError: true);
    try {
      final list = <IssuedDocumentEntity>[];
      if (isParent) {
        final cleanIds = parentLearnerIds
            .map((id) => id.trim())
            .where((id) => id.isNotEmpty)
            .toSet()
            .toList();
        for (var i = 0; i < cleanIds.length; i += 10) {
          final end = (i + 10) < cleanIds.length ? (i + 10) : cleanIds.length;
          final chunk = cleanIds.sublist(i, end);
          // No orderBy with whereIn to match rules cleanly.
          final snap = await _db!
              .collection('issued_documents')
              .where('learnerId', whereIn: chunk)
              .get();
          for (final doc in snap.docs) {
            list.add(IssuedDocumentEntity.fromMap(doc.id, doc.data()));
          }
        }
      } else {
        final snap = await _db!
            .collection('issued_documents')
            .orderBy('issuedAt', descending: true)
            .limit(150)
            .get();
        for (final doc in snap.docs) {
          list.add(IssuedDocumentEntity.fromMap(doc.id, doc.data()));
        }
      }
      list.sort((a, b) => b.issueDate.compareTo(a.issueDate));

      if (!mounted) return;
      state = state.copyWith(
        documents: list,
        loading: false,
        loadedKey: key,
        clearError: true,
      );
    } catch (err) {
      if (!mounted) return;
      state = state.copyWith(
        loading: false,
        error: 'Could not load issued documents: $err',
      );
    }
  }

  Future<({IssuedDocumentEntity? doc, String? error})> issueDocument({
    required IssuedDocumentType docType,
    required String learnerId,
    required String learnerName,
    required String admissionNo,
    required String classroomName,
    required String academicYear,
    required String summary,
    required Map<String, dynamic> payload,
  }) async {
    if (_currentUser?.role != PortalRole.admin) {
      return (
        doc: null,
        error: 'Only administrators can issue official certificates.',
      );
    }
    final now = DateTime.now();
    final refNo = IssuedDocumentEntity.buildReferenceNo(
      docType: docType,
      academicYear: academicYear,
      now: now,
    );
    final issueDate = now.toIso8601String().substring(0, 10);
    final docId = isLive
        ? _db!.collection('issued_documents').doc().id
        : 'doc_${now.microsecondsSinceEpoch}';
    final entity = IssuedDocumentEntity(
      id: docId,
      docType: docType,
      referenceNo: refNo,
      title: '${docType.label} - $learnerName',
      learnerId: learnerId.trim(),
      learnerName: learnerName.trim().isNotEmpty ? learnerName.trim() : 'Learner',
      admissionNo: admissionNo.trim(),
      classroomName:
          classroomName.trim().isNotEmpty ? classroomName.trim() : 'Class',
      academicYear: academicYear.trim(),
      issueDate: issueDate,
      issuedBy: _actorName,
      summary: summary.trim(),
      payload: payload,
      issuedAt: now,
    );

    if (isLive) {
      try {
        await _db!
            .collection('issued_documents')
            .doc(docId)
            .set(entity.toCreateFirestoreMap());
      } catch (err) {
        return (doc: null, error: 'Failed to issue document: $err');
      }
    }

    if (mounted) {
      state = state.copyWith(
        documents: [entity, ...state.documents],
        clearError: true,
      );
    }
    return (doc: entity, error: null);
  }

  Future<String?> deleteDocument(String docId) async {
    if (_currentUser?.role != PortalRole.admin) {
      return 'Only administrators can delete vault records.';
    }
    if (isLive) {
      try {
        await _db!.collection('issued_documents').doc(docId).delete();
      } catch (err) {
        return 'Failed to delete document: $err';
      }
    }
    if (mounted) {
      state = state.copyWith(
        documents: state.documents.where((d) => d.id != docId).toList(),
        clearError: true,
      );
    }
    return null;
  }
}

final documentProvider =
    StateNotifierProvider<DocumentRepository, DocumentState>((ref) {
  final ready = ref.watch(firebaseReadyProvider);
  final user = ref.watch(currentUserProvider).value;
  final db = ready ? ref.watch(activeFirestoreProvider) : null;
  return DocumentRepository(
    db: db,
    currentUser: user,
    firebaseReady: ready,
  );
});
