import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../../../features/auth/data/firebase_auth_repository.dart';
import '../../../features/auth/domain/auth_user.dart';
import '../../../features/learners/domain/learner.dart';
import '../domain/book_tracking_models.dart';

class BookTrackingState {
  const BookTrackingState({
    this.titles = const [],
    this.assignments = const [],
    this.titlesLoaded = false,
    this.titlesLoading = false,
    this.assignmentsLoaded = false,
    this.assignmentsLoading = false,
    this.loadedScopeKey,
    this.error,
  });

  final List<BookTitleEntity> titles;
  final List<BookAssignmentEntity> assignments;
  final bool titlesLoaded;
  final bool titlesLoading;
  final bool assignmentsLoaded;
  final bool assignmentsLoading;
  final String? loadedScopeKey;
  final String? error;

  int get givenCount =>
      assignments.where((a) => a.status == BookAssignmentStatus.given).length;
  int get returnedCount => assignments
      .where((a) => a.status == BookAssignmentStatus.returned)
      .length;
  int get lostCount =>
      assignments.where((a) => a.status == BookAssignmentStatus.lost).length;

  BookTrackingState copyWith({
    List<BookTitleEntity>? titles,
    List<BookAssignmentEntity>? assignments,
    bool? titlesLoaded,
    bool? titlesLoading,
    bool? assignmentsLoaded,
    bool? assignmentsLoading,
    String? loadedScopeKey,
    bool clearScopeKey = false,
    String? error,
    bool clearError = false,
  }) {
    return BookTrackingState(
      titles: titles ?? this.titles,
      assignments: assignments ?? this.assignments,
      titlesLoaded: titlesLoaded ?? this.titlesLoaded,
      titlesLoading: titlesLoading ?? this.titlesLoading,
      assignmentsLoaded: assignmentsLoaded ?? this.assignmentsLoaded,
      assignmentsLoading: assignmentsLoading ?? this.assignmentsLoading,
      loadedScopeKey: clearScopeKey
          ? null
          : (loadedScopeKey ?? this.loadedScopeKey),
      error: clearError ? null : (error ?? this.error),
    );
  }
}

class BookTrackingException implements Exception {
  const BookTrackingException(this.message);
  final String message;

  @override
  String toString() => message;
}

class BookTrackingNotifier extends StateNotifier<BookTrackingState> {
  BookTrackingNotifier({
    required this._useFirestore,
    FirebaseFirestore? firestore,
    AuthUser? currentUser,
  }) : _db = firestore,
       _user = currentUser,
       super(const BookTrackingState());

  final bool _useFirestore;
  final FirebaseFirestore? _db;
  final AuthUser? _user;

  // Demo/offline in-memory store used only when Firestore is disabled.
  final List<BookTitleEntity> _demoTitles = [];
  final List<BookAssignmentEntity> _demoAssignments = [];
  int _demoCounter = 0;

  String get _actorLabel {
    final name = (_user?.displayName ?? '').trim();
    if (name.isNotEmpty) return name;
    final email = (_user?.email ?? '').trim();
    if (email.isNotEmpty) return email;
    return _user?.uid ?? 'staff';
  }

  List<BookAssignmentEntity> _sortAssignments(
    List<BookAssignmentEntity> items,
  ) {
    final copy = [...items];
    copy.sort((a, b) {
      final ad = a.receivedDate ?? DateTime.fromMillisecondsSinceEpoch(0);
      final bd = b.receivedDate ?? DateTime.fromMillisecondsSinceEpoch(0);
      final cmp = bd.compareTo(ad);
      if (cmp != 0) return cmp;
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    return copy;
  }

  List<BookTitleEntity> _sortTitles(List<BookTitleEntity> items) {
    final copy = [...items];
    copy.sort((a, b) => a.normalizedTitle.compareTo(b.normalizedTitle));
    return copy;
  }

  Future<void> loadBookTitles({bool force = false}) async {
    if (state.titlesLoading) return;
    if (state.titlesLoaded && !force) return;

    state = state.copyWith(titlesLoading: true, clearError: true);
    try {
      if (!_useFirestore || _db == null) {
        state = state.copyWith(
          titles: _sortTitles(_demoTitles),
          titlesLoaded: true,
          titlesLoading: false,
        );
        return;
      }

      final snap = await _db.collection('book_titles').get();
      final items = snap.docs
          .map((d) => BookTitleEntity.fromMap(d.id, d.data()))
          .toList();
      state = state.copyWith(
        titles: _sortTitles(items),
        titlesLoaded: true,
        titlesLoading: false,
      );
    } catch (e) {
      state = state.copyWith(
        titlesLoading: false,
        error: 'Could not load registered book titles: $e',
      );
    }
  }

  Future<void> loadAssignmentsForLearner(String learnerId) async {
    final cleanId = learnerId.trim();
    if (cleanId.isEmpty) return;
    final scopeKey = 'learner:$cleanId';
    await _loadAssignments(
      scopeKey: scopeKey,
      fetcher: (db) async {
        final snap = await db
            .collection('book_assignments')
            .where('learnerId', isEqualTo: cleanId)
            .get();
        return snap.docs
            .map((d) => BookAssignmentEntity.fromMap(d.id, d.data()))
            .toList();
      },
      demoFilter: (a) => a.learnerId == cleanId,
    );
  }

  Future<void> loadAssignmentsForClassroom(String classroomId) async {
    final cleanId = classroomId.trim();
    if (cleanId.isEmpty) return;
    final scopeKey = 'classroom:$cleanId';
    await _loadAssignments(
      scopeKey: scopeKey,
      fetcher: (db) async {
        final snap = await db
            .collection('book_assignments')
            .where('classroomId', isEqualTo: cleanId)
            .get();
        return snap.docs
            .map((d) => BookAssignmentEntity.fromMap(d.id, d.data()))
            .toList();
      },
      demoFilter: (a) => a.classroomId == cleanId,
    );
  }

  Future<void> loadAssignmentsByStatus(
    BookAssignmentStatus? status, {
    int limit = 250,
  }) async {
    final scopeKey = status == null ? 'all' : 'status:${status.key}';
    await _loadAssignments(
      scopeKey: scopeKey,
      fetcher: (db) async {
        final col = db.collection('book_assignments');
        final query = status == null
            ? col.limit(limit)
            : col.where('status', isEqualTo: status.key).limit(limit);
        final snap = await query.get();
        return snap.docs
            .map((d) => BookAssignmentEntity.fromMap(d.id, d.data()))
            .toList();
      },
      demoFilter: (a) => status == null || a.status == status,
    );
  }

  Future<void> _loadAssignments({
    required String scopeKey,
    required Future<List<BookAssignmentEntity>> Function(FirebaseFirestore db)
    fetcher,
    required bool Function(BookAssignmentEntity item) demoFilter,
  }) async {
    if (state.assignmentsLoading) return;
    state = state.copyWith(assignmentsLoading: true, clearError: true);
    try {
      final List<BookAssignmentEntity> items;
      if (!_useFirestore || _db == null) {
        items = _demoAssignments.where(demoFilter).toList();
      } else {
        items = await fetcher(_db);
      }
      state = state.copyWith(
        assignments: _sortAssignments(items),
        assignmentsLoaded: true,
        assignmentsLoading: false,
        loadedScopeKey: scopeKey,
      );
    } catch (e) {
      state = state.copyWith(
        assignmentsLoading: false,
        error: 'Could not load book assignments: $e',
      );
    }
  }

  Future<BookTitleEntity> registerBookTitle({
    required String rawTitle,
    required String gradeLevel,
    required String learningArea,
    String? subjectId,
  }) async {
    final title = rawTitle.trim().replaceAll(RegExp(r'\s+'), ' ');
    final normalizedTitle = normalizeBookTitleDisplay(title);
    final titleKey = buildBookTitleKey(title);
    final cleanGrade = gradeLevel.trim();
    final cleanArea = learningArea.trim();

    if (title.isEmpty || titleKey.isEmpty) {
      throw const BookTrackingException('Enter a valid book title.');
    }
    if (title.length > 160) {
      throw const BookTrackingException(
        'Book title must be 160 characters or fewer.',
      );
    }
    if (cleanGrade.isEmpty) {
      throw const BookTrackingException('Select a target grade.');
    }
    if (cleanArea.isEmpty) {
      throw const BookTrackingException('Select or enter a learning area.');
    }

    if (!_useFirestore || _db == null) {
      final exists = _demoTitles.any(
        (t) => t.id == titleKey || t.normalizedTitle == normalizedTitle,
      );
      if (exists) {
        throw BookTrackingException(
          'A book titled "$title" is already registered.',
        );
      }
      final now = DateTime.now();
      final created = BookTitleEntity(
        id: titleKey,
        title: title,
        normalizedTitle: normalizedTitle,
        gradeLevel: cleanGrade,
        learningArea: cleanArea,
        subjectId: subjectId?.trim().isNotEmpty == true
            ? subjectId!.trim()
            : null,
        createdAt: now,
        updatedAt: now,
        createdBy: _actorLabel,
      );
      _demoTitles.add(created);
      state = state.copyWith(
        titles: _sortTitles(_demoTitles),
        titlesLoaded: true,
      );
      return created;
    }

    final docRef = _db.collection('book_titles').doc(titleKey);
    await _db.runTransaction((tx) async {
      final snap = await tx.get(docRef);
      if (snap.exists) {
        final existingTitle = (snap.data()?['title'] as String?) ?? title;
        throw BookTrackingException(
          'A matching book title is already registered: "$existingTitle".',
        );
      }
      tx.set(docRef, {
        'title': title,
        'normalizedTitle': normalizedTitle,
        'gradeLevel': cleanGrade,
        'learningArea': cleanArea,
        'subjectId': subjectId?.trim().isNotEmpty == true
            ? subjectId!.trim()
            : null,
        'createdBy': _actorLabel,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });

    final fresh = await docRef.get();
    final created = BookTitleEntity.fromMap(fresh.id, fresh.data() ?? {});
    final updatedList = _sortTitles([
      ...state.titles.where((t) => t.id != created.id),
      created,
    ]);
    state = state.copyWith(titles: updatedList, titlesLoaded: true);
    return created;
  }

  Future<void> updateBookTitleMetadata({
    required BookTitleEntity existing,
    required String gradeLevel,
    required String learningArea,
    String? subjectId,
  }) async {
    final cleanGrade = gradeLevel.trim();
    final cleanArea = learningArea.trim();
    if (cleanGrade.isEmpty || cleanArea.isEmpty) {
      throw const BookTrackingException(
        'Target grade and learning area are required.',
      );
    }

    if (!_useFirestore || _db == null) {
      final idx = _demoTitles.indexWhere((t) => t.id == existing.id);
      if (idx >= 0) {
        _demoTitles[idx] = existing.copyWith(
          gradeLevel: cleanGrade,
          learningArea: cleanArea,
          subjectId: subjectId,
          clearSubjectId: subjectId == null || subjectId.trim().isEmpty,
          updatedAt: DateTime.now(),
        );
        state = state.copyWith(titles: _sortTitles(_demoTitles));
      }
      return;
    }

    final ref = _db.collection('book_titles').doc(existing.id);
    await ref.update({
      'gradeLevel': cleanGrade,
      'learningArea': cleanArea,
      'subjectId': subjectId?.trim().isNotEmpty == true
          ? subjectId!.trim()
          : null,
      'updatedAt': FieldValue.serverTimestamp(),
    });
    final updated = existing.copyWith(
      gradeLevel: cleanGrade,
      learningArea: cleanArea,
      subjectId: subjectId,
      clearSubjectId: subjectId == null || subjectId.trim().isEmpty,
      updatedAt: DateTime.now(),
    );
    state = state.copyWith(
      titles: _sortTitles([
        ...state.titles.where((t) => t.id != existing.id),
        updated,
      ]),
    );
  }

  Future<void> deleteBookTitle(String titleId) async {
    if (!_useFirestore || _db == null) {
      final inUse = _demoAssignments.any((a) => a.titleId == titleId);
      if (inUse) {
        throw const BookTrackingException(
          'Cannot delete a book title that has assignment records.',
        );
      }
      _demoTitles.removeWhere((t) => t.id == titleId);
      state = state.copyWith(titles: _sortTitles(_demoTitles));
      return;
    }

    final usedSnap = await _db
        .collection('book_assignments')
        .where('titleId', isEqualTo: titleId)
        .limit(1)
        .get();
    if (usedSnap.docs.isNotEmpty) {
      throw const BookTrackingException(
        'Cannot delete a book title that has assignment records.',
      );
    }

    await _db.collection('book_titles').doc(titleId).delete();
    state = state.copyWith(
      titles: state.titles.where((t) => t.id != titleId).toList(),
    );
  }

  Future<BookAssignmentEntity> assignBookToLearner({
    required BookTitleEntity bookTitle,
    required LearnerEntity learner,
    required String rawSku,
    String notes = '',
  }) async {
    final sku = rawSku.trim();
    final skuKey = normalizeBookSkuKey(sku);
    final cleanNotes = notes.trim();

    if (sku.isEmpty || skuKey.isEmpty) {
      throw const BookTrackingException('Enter a valid book SKU.');
    }
    if (sku.length > 80) {
      throw const BookTrackingException('SKU must be 80 characters or fewer.');
    }
    if (cleanNotes.length > 400) {
      throw const BookTrackingException(
        'Notes must be 400 characters or fewer.',
      );
    }

    if (!_useFirestore || _db == null) {
      final conflict = _demoAssignments.where(
        (a) => a.skuKey == skuKey && a.status != BookAssignmentStatus.returned,
      );
      if (conflict.isNotEmpty) {
        final held = conflict.first;
        throw BookTrackingException(
          'SKU "$sku" is currently ${held.status.label.toLowerCase()} to ${held.learnerName}.',
        );
      }
      _demoCounter++;
      final created = BookAssignmentEntity(
        id: 'bk_$_demoCounter',
        titleId: bookTitle.id,
        title: bookTitle.title,
        gradeLevel: bookTitle.gradeLevel,
        learningArea: bookTitle.learningArea,
        sku: sku,
        skuKey: skuKey,
        learnerId: learner.id,
        learnerName: learner.name,
        admissionNo: learner.admissionNo,
        classroomId: learner.classroomId,
        status: BookAssignmentStatus.given,
        receivedDate: DateTime.now(),
        notes: cleanNotes,
        issuedBy: _actorLabel,
        updatedBy: _actorLabel,
        updatedAt: DateTime.now(),
      );
      _demoAssignments.add(created);
      _upsertIntoVisibleScope(created);
      return created;
    }

    final assignmentRef = _db.collection('book_assignments').doc();
    final lockRef = _db.collection('book_sku_locks').doc(skuKey);

    await _db.runTransaction((tx) async {
      final lockSnap = await tx.get(lockRef);
      if (lockSnap.exists) {
        final lockData = lockSnap.data() ?? {};
        final lockStatus = BookAssignmentStatus.fromKey(
          lockData['status'] as String?,
        );
        throw BookTrackingException(
          'SKU "$sku" is already active with status "${lockStatus.label}". Mark it returned before reassigning.',
        );
      }

      tx.set(assignmentRef, {
        'titleId': bookTitle.id,
        'title': bookTitle.title,
        'gradeLevel': bookTitle.gradeLevel,
        'learningArea': bookTitle.learningArea,
        'sku': sku,
        'skuKey': skuKey,
        'learnerId': learner.id,
        'learnerName': learner.name,
        'admissionNo': learner.admissionNo,
        'classroomId': learner.classroomId,
        'status': BookAssignmentStatus.given.key,
        'receivedDate': FieldValue.serverTimestamp(),
        'returnedDate': null,
        'condition': null,
        'notes': cleanNotes,
        'issuedBy': _actorLabel,
        'updatedBy': _actorLabel,
        'updatedAt': FieldValue.serverTimestamp(),
      });

      tx.set(lockRef, {
        'sku': sku,
        'assignmentId': assignmentRef.id,
        'learnerId': learner.id,
        'titleId': bookTitle.id,
        'status': BookAssignmentStatus.given.key,
        'updatedAt': FieldValue.serverTimestamp(),
      });
    });

    final fresh = await assignmentRef.get();
    final created = BookAssignmentEntity.fromMap(fresh.id, fresh.data() ?? {});
    _upsertIntoVisibleScope(created);
    return created;
  }

  Future<void> updateAssignmentStatus({
    required BookAssignmentEntity assignment,
    required BookAssignmentStatus nextStatus,
    BookReturnCondition? condition,
    String? notes,
  }) async {
    final cleanNotes = (notes ?? assignment.notes).trim();
    if (cleanNotes.length > 400) {
      throw const BookTrackingException(
        'Notes must be 400 characters or fewer.',
      );
    }

    if (!_useFirestore || _db == null) {
      if (nextStatus != BookAssignmentStatus.returned) {
        final conflict = _demoAssignments.where(
          (a) =>
              a.id != assignment.id &&
              a.skuKey == assignment.skuKey &&
              a.status != BookAssignmentStatus.returned,
        );
        if (conflict.isNotEmpty) {
          final held = conflict.first;
          throw BookTrackingException(
            'SKU "${assignment.sku}" is currently ${held.status.label.toLowerCase()} to ${held.learnerName}.',
          );
        }
      }
      final idx = _demoAssignments.indexWhere((a) => a.id == assignment.id);
      if (idx >= 0) {
        final updated = assignment.copyWith(
          status: nextStatus,
          returnedDate: nextStatus == BookAssignmentStatus.returned
              ? (assignment.status == BookAssignmentStatus.returned
                    ? assignment.returnedDate
                    : DateTime.now())
              : null,
          clearReturnedDate: nextStatus != BookAssignmentStatus.returned,
          condition: nextStatus == BookAssignmentStatus.returned
              ? condition
              : null,
          clearCondition: nextStatus != BookAssignmentStatus.returned,
          notes: cleanNotes,
          updatedBy: _actorLabel,
          updatedAt: DateTime.now(),
        );
        _demoAssignments[idx] = updated;
        _replaceAssignmentInState(updated);
      }
      return;
    }

    final assignmentRef = _db.collection('book_assignments').doc(assignment.id);
    final lockRef = _db.collection('book_sku_locks').doc(assignment.skuKey);

    await _db.runTransaction((tx) async {
      final snap = await tx.get(assignmentRef);
      final lockSnap = await tx.get(lockRef);
      if (!snap.exists) {
        throw const BookTrackingException(
          'This book assignment no longer exists.',
        );
      }
      final currentData = snap.data() ?? {};
      final currentStatus = BookAssignmentStatus.fromKey(
        currentData['status'] as String?,
      );

      if (nextStatus == BookAssignmentStatus.returned) {
        tx.update(assignmentRef, {
          'status': BookAssignmentStatus.returned.key,
          'returnedDate': currentStatus == BookAssignmentStatus.returned
              ? currentData['returnedDate']
              : FieldValue.serverTimestamp(),
          'condition': condition?.key,
          'notes': cleanNotes,
          'updatedBy': _actorLabel,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        // Free SKU lock only if this assignment holds it.
        if (lockSnap.exists &&
            (lockSnap.data()?['assignmentId'] as String?) == assignment.id) {
          tx.delete(lockRef);
        }
      } else {
        if (lockSnap.exists &&
            (lockSnap.data()?['assignmentId'] as String?) != assignment.id) {
          throw BookTrackingException(
            'SKU "${assignment.sku}" is currently assigned to another learner.',
          );
        }
        tx.update(assignmentRef, {
          'status': nextStatus.key,
          'returnedDate': null,
          'condition': null,
          'notes': cleanNotes,
          'updatedBy': _actorLabel,
          'updatedAt': FieldValue.serverTimestamp(),
        });
        tx.set(lockRef, {
          'sku': assignment.sku,
          'assignmentId': assignment.id,
          'learnerId': assignment.learnerId,
          'titleId': assignment.titleId,
          'status': nextStatus.key,
          'updatedAt': FieldValue.serverTimestamp(),
        });
      }
    });

    final fresh = await assignmentRef.get();
    if (fresh.exists) {
      _replaceAssignmentInState(
        BookAssignmentEntity.fromMap(fresh.id, fresh.data() ?? {}),
      );
    }
  }

  /// Updates multiple book assignments in small parallel transaction chunks,
  /// skipping items already in [nextStatus] (unless changing condition) and
  /// preserving `book_sku_locks` uniqueness on every update.
  Future<BulkBookUpdateResult> bulkUpdateAssignmentStatus({
    required List<BookAssignmentEntity> assignments,
    required BookAssignmentStatus nextStatus,
    BookReturnCondition? condition,
    String? notes,
  }) async {
    final cleanNotes = (notes ?? '').trim();
    if (cleanNotes.length > 400) {
      throw const BookTrackingException(
        'Notes must be 400 characters or fewer.',
      );
    }

    final uniqueById = <String, BookAssignmentEntity>{
      for (final a in assignments) a.id: a,
    };
    final toUpdate = <BookAssignmentEntity>[];
    var skipped = 0;

    for (final item in uniqueById.values) {
      final sameStatus = item.status == nextStatus;
      final sameCondition =
          nextStatus != BookAssignmentStatus.returned ||
          condition == null ||
          item.condition == condition;
      final sameNotes = cleanNotes.isEmpty || item.notes == cleanNotes;
      if (sameStatus && sameCondition && sameNotes) {
        skipped++;
        continue;
      }
      toUpdate.add(item);
    }

    var updated = 0;
    final failures = <({String id, String sku, String reason})>[];
    const chunkWidth = 8;

    for (var i = 0; i < toUpdate.length; i += chunkWidth) {
      final end = (i + chunkWidth) > toUpdate.length
          ? toUpdate.length
          : (i + chunkWidth);
      final chunk = toUpdate.sublist(i, end);
      await Future.wait(
        chunk.map((item) async {
          try {
            await updateAssignmentStatus(
              assignment: item,
              nextStatus: nextStatus,
              condition: nextStatus == BookAssignmentStatus.returned
                  ? condition
                  : null,
              notes: cleanNotes.isNotEmpty ? cleanNotes : item.notes,
            );
            updated++;
          } catch (e) {
            failures.add((
              id: item.id,
              sku: item.sku,
              reason: e.toString(),
            ));
          }
        }),
      );
    }

    final statusVerb = switch (nextStatus) {
      BookAssignmentStatus.returned => 'marked returned',
      BookAssignmentStatus.lost => 'marked lost',
      BookAssignmentStatus.given => 'restored to given',
    };
    final parts = <String>[
      '$updated $statusVerb',
      if (skipped > 0) '$skipped skipped',
      if (failures.isNotEmpty)
        '${failures.length} failed (${failures.first.sku}: ${failures.first.reason})',
    ];
    return BulkBookUpdateResult(
      updatedCount: updated,
      skippedCount: skipped,
      failures: failures,
      summaryMessage: parts.join(' · '),
    );
  }

  Future<void> deleteAssignment(BookAssignmentEntity assignment) async {
    if (!_useFirestore || _db == null) {
      _demoAssignments.removeWhere((a) => a.id == assignment.id);
      state = state.copyWith(
        assignments: state.assignments
            .where((a) => a.id != assignment.id)
            .toList(),
      );
      return;
    }

    final assignmentRef = _db.collection('book_assignments').doc(assignment.id);
    final lockRef = _db.collection('book_sku_locks').doc(assignment.skuKey);

    await _db.runTransaction((tx) async {
      final lockSnap = await tx.get(lockRef);
      if (lockSnap.exists &&
          (lockSnap.data()?['assignmentId'] as String?) == assignment.id) {
        tx.delete(lockRef);
      }
      tx.delete(assignmentRef);
    });

    state = state.copyWith(
      assignments: state.assignments
          .where((a) => a.id != assignment.id)
          .toList(),
    );
  }

  void _upsertIntoVisibleScope(BookAssignmentEntity created) {
    final scope = state.loadedScopeKey;
    final matchesScope =
        scope == 'all' ||
        scope == 'status:${created.status.key}' ||
        scope == 'learner:${created.learnerId}' ||
        scope == 'classroom:${created.classroomId}';
    if (!matchesScope) return;
    state = state.copyWith(
      assignments: _sortAssignments([
        ...state.assignments.where((a) => a.id != created.id),
        created,
      ]),
      assignmentsLoaded: true,
    );
  }

  void _replaceAssignmentInState(BookAssignmentEntity updated) {
    final existsInState = state.assignments.any((a) => a.id == updated.id);
    if (!existsInState) return;
    state = state.copyWith(
      assignments: _sortAssignments([
        for (final a in state.assignments)
          if (a.id == updated.id) updated else a,
      ]),
    );
  }
}

final bookTrackingProvider =
    StateNotifierProvider<BookTrackingNotifier, BookTrackingState>((ref) {
      final firebaseReady = ref.watch(firebaseReadyProvider);
      final currentUser = ref.watch(currentUserProvider).value;
      final shouldSyncFirestore =
          firebaseReady && currentUser != null && !currentUser.isDemoMode;
      final firestore = shouldSyncFirestore
          ? ref.watch(activeFirestoreProvider)
          : null;
      return BookTrackingNotifier(
        useFirestore: shouldSyncFirestore,
        firestore: firestore,
        currentUser: currentUser,
      );
    });

class BulkBookUpdateResult {
  const BulkBookUpdateResult({
    required this.updatedCount,
    required this.skippedCount,
    required this.failures,
    required this.summaryMessage,
  });

  final int updatedCount;
  final int skippedCount;
  final List<({String id, String sku, String reason})> failures;
  final String summaryMessage;
}
