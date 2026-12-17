import 'dart:async';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/legacy.dart';
import '../../features/assessment_books/domain/assessment_entry.dart';
import '../../features/auth/domain/auth_user.dart';
import '../../features/class_register/domain/attendance_record.dart';
import '../../features/home/domain/school_event.dart';
import '../../features/learners/domain/learner.dart';
import '../../features/lesson_plans/domain/lesson_plan.dart';
import '../../features/schemes/domain/scheme_nodes.dart';
import '../../features/school_diary/domain/diary_entry.dart';
import '../../features/timetable/domain/timetable_slot.dart';
import '../widgets/blocking_lottie_overlay.dart';
import 'academic_year.dart';
import 'annual_rollover.dart';
import 'archived_record.dart';
import 'audit_log.dart';
import 'ecs_seed_data.dart';
import 'offline_sync_queue.dart';
import 'school_entity.dart';
import 'uniqueness_engine.dart';

/// Optional history window for staff sessions: pass
/// `--dart-define=HISTORY_DAYS=180` to load only recent attendance/diary live.
/// Default 0 = load everything (needed for "since registration" reports).
const int _historyDays = int.fromEnvironment('HISTORY_DAYS', defaultValue: 0);

Query<Map<String, dynamic>> _applyHistoryCutoff(
  Query<Map<String, dynamic>> base,
) {
  if (_historyDays <= 0) return base;
  final cutoff = DateTime.now()
      .subtract(const Duration(days: _historyDays))
      .toIso8601String()
      .substring(0, 10);
  return base.where('date', isGreaterThanOrEqualTo: cutoff);
}

Query<Map<String, dynamic>> _historyQuery(
  FirebaseFirestore db,
  String collection,
) {
  return _applyHistoryCutoff(db.collection(collection));
}

class SchoolEcsNotifier extends StateNotifier<SchoolEcsState> {
  SchoolEcsNotifier({
    required this.useFirestore,
    FirebaseFirestore? firestore,
    AuthUser? currentUser,
  })  : _db = firestore,
        _currentUser = currentUser,
        super(
          useFirestore
              ? emptySchoolEcsState.copyWith(
                  pageWidgets: initialSchoolEcsState.pageWidgets,
                  learningResources: initialSchoolEcsState.learningResources,
                  assessmentMethods: initialSchoolEcsState.assessmentMethods,
                  curriculumTags: initialSchoolEcsState.curriculumTags,
                  rubricDescriptors: initialSchoolEcsState.rubricDescriptors,
                  isLiveSynced: true,
                )
              : initialSchoolEcsState,
        ) {
    _offlineQueue = OfflineWriteQueueStore(
      userKey: currentUser?.uid ?? 'local',
    );
    if (_offlineQueue.isNotEmpty) {
      state = state.copyWith(
        pendingSyncCount: _offlineQueue.length,
        syncError:
            '${_offlineQueue.length} offline change(s) queued and awaiting cloud sync.',
      );
    }
    if (useFirestore && _db != null && currentUser != null) {
      unawaited(_bootstrapCoreCatalog(currentUser));
    }
  }

  final bool useFirestore;
  final FirebaseFirestore? _db;
  final AuthUser? _currentUser;
  late final OfflineWriteQueueStore _offlineQueue;
  bool _isFlushingQueue = false;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final Map<String, String> _streamErrors = {};
  final Map<String, Future<void>> _inFlightLoads = {};

  String get _actorId => _currentUser?.uid ?? 'system_admin';
  String get _actorName => _currentUser?.displayName ?? 'Administrator';
  String get _actorRole => _currentUser?.role.key ?? PortalRole.admin.key;
  String _nowIso() => DateTime.now().toIso8601String().substring(0, 19);

  String _friendlyFirestoreError(Object err, {String? contextLabel}) {
    final dbId = _db?.databaseId ?? 'default';
    final projectId = _db?.app.options.projectId ?? 'schola-for-schools';
    final prefix = contextLabel != null ? '$contextLabel: ' : '';
    if (err is FirebaseException) {
      final lower = (err.message ?? '').toLowerCase();
      if (err.code == 'not-found' ||
          lower.contains('does not exist') ||
          (lower.contains('database') && lower.contains('not found'))) {
        return '${prefix}School database "$dbId" could not be found. Please contact your administrator.';
      }
      if (err.code == 'permission-denied') {
        if (_currentUser != null && !_currentUser.emailVerified) {
          return '${prefix}Email "${_currentUser.email}" is not verified yet (sending a password reset link does not verify it until completed). Click "Resend Email" in the verification banner, open the link in your inbox, then click "I\'ve Verified" (or sign in with Google).';
        }
        return '${prefix}Firestore rules denied access on "$projectId" ("$dbId"). Deploy the latest firestore.rules (firebase deploy --only firestore:rules) and confirm your /users role document exists.';
      }
      if (err.code == 'unavailable' || lower.contains('offline')) {
        return '${prefix}School cloud service is temporarily unreachable (offline or network blocked).';
      }
      return '$prefix${err.message ?? err.code}';
    }
    return '$prefix$err';
  }

  void _recordStreamError(String key, Object err) {
    if (!mounted) return;
    _streamErrors[key] = _friendlyFirestoreError(err, contextLabel: key);
    state = state.copyWith(
      syncError: _streamErrors.values.first,
    );
  }

  bool _isOfflineException(Object err) {
    if (err is FirebaseException) {
      final lower = (err.message ?? '').toLowerCase();
      if (err.code == 'unavailable' ||
          err.code == 'deadline-exceeded' ||
          err.code == 'aborted' ||
          lower.contains('offline') ||
          lower.contains('network') ||
          lower.contains(
            'failed to get document because the client is offline',
          )) {
        return true;
      }
    }
    final msg = err.toString().toLowerCase();
    return msg.contains('client is offline') ||
        msg.contains('network error') ||
        msg.contains('unavailable');
  }

  void _clearStreamError(String key) {
    if (!mounted) return;
    final removed = _streamErrors.remove(key);
    if (removed != null) {
      if (_streamErrors.isEmpty) {
        if (_offlineQueue.isEmpty) {
          state = state.copyWith(clearSyncError: true, pendingSyncCount: 0);
        } else {
          state = state.copyWith(
            pendingSyncCount: _offlineQueue.length,
            syncError:
                '${_offlineQueue.length} offline change(s) queued and awaiting cloud sync.',
          );
        }
      } else {
        state = state.copyWith(syncError: _streamErrors.values.first);
      }
    }
    if (_offlineQueue.isNotEmpty) {
      unawaited(flushOfflineQueue());
    }
  }

  Future<int> flushOfflineQueue() async {
    final db = _db;
    if (!useFirestore ||
        db == null ||
        _offlineQueue.isEmpty ||
        _isFlushingQueue) {
      return 0;
    }
    _isFlushingQueue = true;
    var flushedCount = 0;
    try {
      final pending = [..._offlineQueue.items];
      const batchLimit = 150;
      for (var i = 0; i < pending.length; i += batchLimit) {
        final slice = pending.sublist(
          i,
          (i + batchLimit) > pending.length ? pending.length : (i + batchLimit),
        );
        final batch = db.batch();
        final touchedYears = <String>{};
        for (final op in slice) {
          if (op.yearRootCollection != null && op.yearId != null) {
            final yearKey = '${op.yearRootCollection}::${op.yearId}';
            if (touchedYears.add(yearKey)) {
              _touchYearDoc(batch, db, op.yearRootCollection!, op.yearId!);
            }
          }
          final docRef = db.collection(op.collectionPath).doc(op.docId);
          if (op.merge) {
            batch.set(docRef, op.payload, SetOptions(merge: true));
          } else {
            batch.set(docRef, op.payload);
          }
        }
        await batch.commit();
        _offlineQueue.removeIds(slice.map((op) => op.id).toSet());
        flushedCount += slice.length;
      }
      if (mounted) {
        if (_offlineQueue.isEmpty) {
          state = state.copyWith(
            pendingSyncCount: 0,
            clearSyncError: _streamErrors.isEmpty,
            syncError:
                _streamErrors.isNotEmpty ? _streamErrors.values.first : null,
          );
        } else {
          state = state.copyWith(
            pendingSyncCount: _offlineQueue.length,
            syncError:
                '${_offlineQueue.length} offline change(s) still awaiting cloud sync.',
          );
        }
      }
    } catch (err) {
      if (!_isOfflineException(err) && mounted) {
        final msg =
            _friendlyFirestoreError(err, contextLabel: 'Offline queue');
        state = state.copyWith(
          pendingSyncCount: _offlineQueue.length,
          syncError: msg,
        );
      }
    } finally {
      _isFlushingQueue = false;
    }
    return flushedCount;
  }

  Future<void> _writeFirestore(
    Future<void> Function(FirebaseFirestore db) writeOp, {
    String blockingMessage = 'Saving changes...',
    List<OfflineWriteOp> Function()? offlineFallbackOps,
  }) async {
    final db = _db;
    if (!useFirestore || db == null) {
      return;
    }
    try {
      await UiBlockingController.instance.run(
        () => writeOp(db),
        message: blockingMessage,
      );
      if (_offlineQueue.isNotEmpty) {
        unawaited(flushOfflineQueue());
      } else if (mounted && _streamErrors.isEmpty && state.syncError != null) {
        state = state.copyWith(clearSyncError: true);
      }
    } on DuplicateRecordException {
      rethrow;
    } catch (err) {
      if (offlineFallbackOps != null && _isOfflineException(err)) {
        final ops = offlineFallbackOps();
        if (ops.isNotEmpty) {
          _offlineQueue.enqueueAll(ops);
          if (mounted) {
            state = state.copyWith(
              pendingSyncCount: _offlineQueue.length,
              syncError:
                  '${_offlineQueue.length} change(s) saved locally offline and will sync automatically when connected.',
            );
          }
          return;
        }
      }
      final msg = _friendlyFirestoreError(err);
      if (mounted) {
        state = state.copyWith(syncError: msg);
      }
      throw StateError(msg);
    }
  }

  /// Atomically verifies and claims [nextLock] in Firestore `unique_keys/{keyId}`
  /// inside the same transaction as [writeEntities], releasing [previousLock]
  /// when a record's unique identifier was edited. Returns a [UniqueConflict]
  /// instead of writing if another device claimed the key concurrently.
  Future<UniqueConflict?> _runWithUniqueLock({
    required UniqueKeyLockSpec? nextLock,
    required UniqueKeyLockSpec? previousLock,
    required void Function(Transaction tx, FirebaseFirestore db) writeEntities,
    String blockingMessage = 'Verifying and saving record...',
  }) async {
    final db = _db;
    if (!useFirestore || db == null) {
      return null;
    }
    try {
      await UiBlockingController.instance.run(
        () => db.runTransaction((tx) async {
        DocumentSnapshot<Map<String, dynamic>>? nextSnap;
        DocumentSnapshot<Map<String, dynamic>>? prevSnap;

        if (nextLock != null) {
          nextSnap = await tx.get(
            db.collection('unique_keys').doc(nextLock.keyId),
          );
        }
        if (previousLock != null &&
            previousLock.keyId != nextLock?.keyId) {
          prevSnap = await tx.get(
            db.collection('unique_keys').doc(previousLock.keyId),
          );
        }

        if (nextLock != null && nextSnap != null && nextSnap.exists) {
          final data = nextSnap.data() ?? const <String, dynamic>{};
          final ownerId = data['entityId'] as String?;
          if (ownerId != null && ownerId != nextLock.entityId) {
            final isArch = data['archived'] as bool? ?? false;
            final ownerLabel =
                (data['ownerLabel'] as String?) ?? ownerId;
            final display =
                (data['displayValue'] as String?) ?? nextLock.displayValue;
            throw DuplicateRecordException(
              UniqueConflict(
                keyId: nextLock.keyId,
                entityType: nextLock.entityType,
                conflictingEntityId: ownerId,
                ownerLabel: ownerLabel,
                displayValue: display,
                isArchived: isArch,
                message: isArch
                    ? '"$display" is held in the archive by $ownerLabel. Restore the archived record instead.'
                    : '"$display" is already registered to $ownerLabel on another session.',
              ),
            );
          }
        }

        final ts = _nowIso();
        if (prevSnap != null &&
            prevSnap.exists &&
            prevSnap.data()?['entityId'] == previousLock!.entityId) {
          tx.delete(prevSnap.reference);
        }
        if (nextLock != null) {
          tx.set(
            db.collection('unique_keys').doc(nextLock.keyId),
            nextLock.toFirestoreMap(updatedAt: ts, updatedBy: _actorName),
          );
        }
        writeEntities(tx, db);
      }),
        message: blockingMessage,
      );
      if (mounted && _streamErrors.isEmpty && state.syncError != null) {
        state = state.copyWith(clearSyncError: true);
      }
      return null;
    } on DuplicateRecordException catch (dup) {
      return dup.conflict;
    } catch (err) {
      final msg = _friendlyFirestoreError(err);
      if (mounted) {
        state = state.copyWith(syncError: msg);
      }
      throw StateError(msg);
    }
  }

  /// Queries remote `unique_keys` in chunks of 30 document IDs before bulk
  /// batch commits so cross-device conflicts abort cleanly without partial writes.
  Future<void> _verifyBatchUniqueLocks(
    FirebaseFirestore db,
    List<UniqueKeyLockSpec> specs,
  ) async {
    if (specs.isEmpty) return;
    final byKey = {for (final s in specs) s.keyId: s};
    final keyIds = byKey.keys.toList();
    for (var i = 0; i < keyIds.length; i += 30) {
      final end = (i + 30) > keyIds.length ? keyIds.length : i + 30;
      final chunk = keyIds.sublist(i, end);
      final snap = await db
          .collection('unique_keys')
          .where(FieldPath.documentId, whereIn: chunk)
          .get();
      for (final doc in snap.docs) {
        final spec = byKey[doc.id];
        if (spec == null) continue;
        final data = doc.data();
        final ownerId = data['entityId'] as String?;
        if (ownerId != null && ownerId != spec.entityId) {
          final isArch = data['archived'] as bool? ?? false;
          final ownerLabel = (data['ownerLabel'] as String?) ?? ownerId;
          final display = (data['displayValue'] as String?) ?? spec.displayValue;
          throw DuplicateRecordException(
            UniqueConflict(
              keyId: spec.keyId,
              entityType: spec.entityType,
              conflictingEntityId: ownerId,
              ownerLabel: ownerLabel,
              displayValue: display,
              isArchived: isArch,
              message: isArch
                  ? 'Import blocked: "$display" is held in the archive by $ownerLabel.'
                  : 'Import blocked: "$display" already belongs to $ownerLabel.',
            ),
          );
        }
      }
    }
  }

  /// Scans all loaded records, audits legacy duplicates, and backfills
  /// canonical `unique_keys` entries in Firestore in chunked batches.
  Future<SchoolIntegrityReport> syncWorkspaceUniquenessLocks({
    bool writeLocksToFirestore = true,
  }) async {
    final report = UniquenessRegistry.auditWorkspace(state);
    if (writeLocksToFirestore &&
        useFirestore &&
        _db != null &&
        report.expectedLocks.isNotEmpty) {
      final ts = _nowIso();
      await _writeFirestore((db) async {
        const chunkSize = 350;
        for (var i = 0; i < report.expectedLocks.length; i += chunkSize) {
          final end = (i + chunkSize) > report.expectedLocks.length
              ? report.expectedLocks.length
              : i + chunkSize;
          final batch = db.batch();
          for (var j = i; j < end; j++) {
            final spec = report.expectedLocks[j];
            batch.set(
              db.collection('unique_keys').doc(spec.keyId),
              spec.toFirestoreMap(updatedAt: ts, updatedBy: _actorName),
            );
          }
          await batch.commit();
        }
      });
      await _recordAudit(
        action: 'audited',
        entityType: 'unique_keys',
        entityId: 'workspace_integrity',
        targetLabel: 'School uniqueness lock index',
        detail:
            'Indexed ${report.expectedLocks.length} unique keys across ${report.checkedRecordsCount} records (${report.duplicateGroups.length} duplicate group(s) flagged)',
      );
    }
    return report;
  }

  void _enqueueFirestoreWrite(
    Future<void> Function(FirebaseFirestore db) writeOp,
  ) {
    final db = _db;
    if (!useFirestore || db == null) {
      return;
    }
    final pending = writeOp(db);
    unawaited(
      pending.catchError((Object err) {
        if (mounted) {
          if (_isOfflineException(err) && _offlineQueue.isNotEmpty) {
            return;
          }
          state = state.copyWith(syncError: _friendlyFirestoreError(err));
        }
      }),
    );
  }

  String _resolveYear({String? explicitYear, String? isoDate}) {
    if (explicitYear != null && isValidAcademicYearId(explicitYear)) {
      return normalizeAcademicYear(explicitYear);
    }
    if (isoDate != null && isoDate.trim().length >= 4) {
      final prefix = isoDate.trim().substring(0, 4);
      if (isValidAcademicYearId(prefix)) {
        return prefix;
      }
    }
    return normalizeAcademicYear(state.activeAcademicYear);
  }

  String? _gradeForClassroom(String? classroomId) {
    if (classroomId == null || classroomId.trim().isEmpty) return null;
    final cls =
        state.classrooms.where((c) => c.id == classroomId.trim()).firstOrNull;
    if (cls == null || cls.gradeLevel.trim().isEmpty) return null;
    return normalizeGradeLevel(cls.gradeLevel);
  }

  String? _gradeForLearner(String? learnerId) {
    if (learnerId == null || learnerId.trim().isEmpty) return null;
    final lrn = state.findAnyLearnerById(learnerId.trim());
    if (lrn == null) return null;
    return _gradeForClassroom(lrn.classroomId);
  }

  Map<String, dynamic> _yearDocPayload(String year) => {
        'year': year,
        'updatedAt': _nowIso(),
        'updatedBy': _actorName,
      };

  void _touchYearDoc(
    WriteBatch batch,
    FirebaseFirestore db,
    String rootCollection,
    String year,
  ) {
    batch.set(
      db.collection(rootCollection).doc(year),
      _yearDocPayload(year),
      SetOptions(merge: true),
    );
  }

  Future<void> _recordAudit({
    required String action,
    required String entityType,
    required String entityId,
    required String targetLabel,
    required String detail,
    String? academicYear,
    String? gradeLevel,
    String? actorId,
    String? actorName,
    String? actorRole,
    String? classroomId,
    String? teacherId,
    String? learnerId,
  }) async {
    final ts = _nowIso();
    final targetYear = _resolveYear(
      explicitYear: academicYear ?? state.activeAcademicYear,
      isoDate: ts,
    );
    final resolvedGrade = gradeLevel ??
        _gradeForClassroom(classroomId) ??
        _gradeForLearner(learnerId);
    final entry = AuditLogEntry(
      id: 'aud_${DateTime.now().microsecondsSinceEpoch}',
      timestamp: ts,
      actorId: actorId ?? _actorId,
      actorName: actorName ?? _actorName,
      actorRole: actorRole ?? _actorRole,
      action: action,
      entityType: entityType,
      entityId: entityId,
      targetLabel: targetLabel,
      detail: detail,
      academicYear: targetYear,
      gradeLevel: resolvedGrade,
      classroomId: classroomId,
      teacherId: teacherId,
      learnerId: learnerId,
      updatedAt: ts,
      updatedBy: actorName ?? _actorName,
    );
    state = state.copyWith(auditLogs: [entry, ...state.auditLogs]);
    _enqueueFirestoreWrite((db) {
      final batch = db.batch();
      _touchYearDoc(batch, db, 'audits', targetYear);
      batch.set(
        db
            .collection('audits')
            .doc(targetYear)
            .collection('entries')
            .doc(entry.id),
        entry.toMap(),
      );
      return batch.commit();
    });
  }

  Future<AuditLogEntry> addManualAuditEntry({
    required String targetLabel,
    required String detail,
    String? academicYear,
    String? gradeLevel,
    String? classroomId,
    String action = 'manual_note',
    String entityType = 'manual_audit',
  }) async {
    final role = _currentUser?.role ?? PortalRole.admin;
    if (role == PortalRole.parent) {
      throw StateError('Parents cannot create audit trail entries.');
    }
    final ts = _nowIso();
    final targetYear = _resolveYear(
      explicitYear: academicYear ?? state.activeAcademicYear,
      isoDate: ts,
    );
    final cleanClass =
        (classroomId?.trim().isNotEmpty ?? false) ? classroomId!.trim() : null;
    final resolvedGrade = (gradeLevel?.trim().isNotEmpty ?? false)
        ? normalizeGradeLevel(gradeLevel!)
        : _gradeForClassroom(cleanClass);
    final entry = AuditLogEntry(
      id: 'aud_${DateTime.now().microsecondsSinceEpoch}',
      timestamp: ts,
      actorId: _actorId,
      actorName: _actorName,
      actorRole: _actorRole,
      action: action,
      entityType: entityType,
      entityId: 'manual_${DateTime.now().millisecondsSinceEpoch}',
      targetLabel: targetLabel.trim(),
      detail: detail.trim(),
      academicYear: targetYear,
      gradeLevel: resolvedGrade,
      classroomId: cleanClass,
      updatedAt: ts,
      updatedBy: _actorName,
    );
    state = state.copyWith(auditLogs: [entry, ...state.auditLogs]);
    await _writeFirestore((db) {
      final batch = db.batch();
      _touchYearDoc(batch, db, 'audits', targetYear);
      batch.set(
        db
            .collection('audits')
            .doc(targetYear)
            .collection('entries')
            .doc(entry.id),
        entry.toMap(),
      );
      return batch.commit();
    });
    return entry;
  }

  Future<void> updateAuditEntry(AuditLogEntry updated) async {
    final role = _currentUser?.role ?? PortalRole.admin;
    if (role == PortalRole.parent) {
      throw StateError('Parents cannot modify audit records.');
    }
    final existing =
        state.auditLogs.where((a) => a.id == updated.id).firstOrNull;
    final oldYear = existing?.effectiveAcademicYear ??
        _resolveYear(explicitYear: updated.academicYear, isoDate: updated.timestamp);
    final newYear = _resolveYear(
      explicitYear: updated.academicYear ?? oldYear,
      isoDate: updated.timestamp,
    );
    final cleanClass = (updated.classroomId?.trim().isNotEmpty ?? false)
        ? updated.classroomId!.trim()
        : null;
    final resolvedGrade = (updated.gradeLevel?.trim().isNotEmpty ?? false)
        ? normalizeGradeLevel(updated.gradeLevel!)
        : _gradeForClassroom(cleanClass);

    final enriched = updated.copyWith(
      academicYear: newYear,
      gradeLevel: resolvedGrade,
      clearGradeLevel: resolvedGrade == null,
      classroomId: cleanClass,
      clearClassroomId: cleanClass == null,
      updatedAt: _nowIso(),
      updatedBy: _actorName,
    );

    final nextLogs = existing != null
        ? state.auditLogs
            .map((a) => a.id == enriched.id ? enriched : a)
            .toList()
        : [enriched, ...state.auditLogs];
    nextLogs.sort((a, b) => b.timestamp.compareTo(a.timestamp));
    state = state.copyWith(auditLogs: nextLogs);

    await _writeFirestore((db) async {
      final batch = db.batch();
      _touchYearDoc(batch, db, 'audits', newYear);
      batch.set(
        db
            .collection('audits')
            .doc(newYear)
            .collection('entries')
            .doc(enriched.id),
        enriched.toMap(),
      );
      if (oldYear != newYear) {
        batch.delete(
          db
              .collection('audits')
              .doc(oldYear)
              .collection('entries')
              .doc(enriched.id),
        );
      }
      await batch.commit();
    });
  }

  Future<void> deleteAuditEntry(String entryId, {String? academicYear}) async {
    final role = _currentUser?.role ?? PortalRole.admin;
    if (role == PortalRole.parent) {
      throw StateError('Parents cannot delete audit records.');
    }
    final existing =
        state.auditLogs.where((a) => a.id == entryId).firstOrNull;
    if (role == PortalRole.teacher &&
        existing != null &&
        existing.actorId != _actorId &&
        existing.entityType != 'manual_audit') {
      throw StateError('Teachers can only delete manual notes they authored.');
    }
    final targetYear = normalizeAcademicYear(
      academicYear ?? existing?.effectiveAcademicYear ?? state.activeAcademicYear,
    );
    state = state.copyWith(
      auditLogs: state.auditLogs.where((a) => a.id != entryId).toList(),
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.delete(
        db.collection('audits').doc(targetYear).collection('entries').doc(entryId),
      );
      batch.delete(db.collection('audit_logs').doc(entryId));
      return batch.commit();
    });
  }

  String _scopeKey(
    String module, [
    String? classroomId,
    String? academicYear,
  ]) {
    final clean = classroomId?.trim();
    if (module == 'learners') {
      if (clean == null || clean.isEmpty || clean == 'ALL') {
        return 'learners:ALL';
      }
      return 'learners:$clean';
    }
    final yearPart = normalizeAcademicYear(
      academicYear ?? state.activeAcademicYear,
    );
    if (clean == null || clean.isEmpty || clean == 'ALL') {
      return '$module:$yearPart:ALL';
    }
    return '$module:$yearPart:$clean';
  }

  List<T> _mergeById<T>(
    List<T> existing,
    List<T> incoming,
    String Function(T) idOf, {
    bool prependFresh = false,
  }) {
    if (incoming.isEmpty) return existing;
    final incomingById = {for (final item in incoming) idOf(item): item};
    final updated = existing.map((item) => incomingById[idOf(item)] ?? item).toList();
    final existingIds = existing.map(idOf).toSet();
    final fresh = incoming.where((item) => !existingIds.contains(idOf(item))).toList();
    return prependFresh ? [...fresh, ...updated] : [...updated, ...fresh];
  }

  List<T> _dedupeByKey<T>(
    Iterable<T> primary,
    Iterable<T> secondary,
    String Function(T) keyOf,
  ) {
    final map = <String, T>{};
    for (final item in secondary) {
      map[keyOf(item)] = item;
    }
    for (final item in primary) {
      map[keyOf(item)] = item;
    }
    return map.values.toList();
  }

  List<T> _replaceYearSlice<T>(
    List<T> existing,
    List<T> incoming,
    String targetYear,
    String Function(T) yearOf,
    String Function(T) idOf, {
    bool Function(T)? removeFromExistingWhere,
  }) {
    final keep = existing.where((item) {
      if (yearOf(item) == targetYear) {
        if (removeFromExistingWhere == null) return false;
        return !removeFromExistingWhere(item);
      }
      return true;
    }).toList();
    return _mergeById(keep, incoming, idOf, prependFresh: true);
  }

  Future<void> setActiveAcademicYear(
    String year, {
    bool refreshData = true,
  }) async {
    final normalized = normalizeAcademicYear(year);
    final hasYear = state.academicYears.any((y) => y.year == normalized);
    final updatedYears = hasYear
        ? state.academicYears
        : sortAcademicYearsDescending([
            ...state.academicYears,
            AcademicYearEntity(
              year: normalized,
              label: 'Academic Year $normalized',
              status: AcademicYearStatus.planned,
              createdAt: _nowIso(),
              updatedAt: _nowIso(),
              updatedBy: _actorName,
            ),
          ]);
    state = state.copyWith(
      activeAcademicYear: normalized,
      academicYears: updatedYears,
    );
    if (useFirestore && refreshData) {
      if (!hasYear) {
        final created = updatedYears.firstWhere((y) => y.year == normalized);
        _enqueueFirestoreWrite(
          (db) => db
              .collection('academic_years')
              .doc(normalized)
              .set(created.toMap(), SetOptions(merge: true)),
        );
      }
      await ensureYearWorkspaceLoaded(normalized);
      _attachRealtimeOperationalListeners(academicYear: normalized);
    }
  }

  Future<String?> upsertAcademicYear(
    AcademicYearEntity entity, {
    bool setAsActive = false,
  }) async {
    final year = entity.year.trim();
    if (!isValidAcademicYearId(year)) {
      return 'Enter a valid 4-digit year (2000 to 2099).';
    }
    final existing = state.academicYears.where((y) => y.year == year).firstOrNull;
    final now = _nowIso();
    final enriched = entity.copyWith(
      year: year,
      label: entity.label.trim().isEmpty
          ? 'Academic Year $year'
          : entity.label.trim(),
      activeTerm: entity.activeTerm.trim().isEmpty
          ? 'Term 1'
          : entity.activeTerm.trim(),
      createdAt: existing?.createdAt ?? now,
      updatedAt: now,
      updatedBy: _actorName,
    );

    final demoted = <AcademicYearEntity>[];
    final nextYears = <AcademicYearEntity>[];
    for (final item in state.academicYears) {
      if (item.year == year) continue;
      if (enriched.status == AcademicYearStatus.active &&
          item.status == AcademicYearStatus.active) {
        final demotedStatus = item.year.compareTo(year) < 0
            ? AcademicYearStatus.archived
            : AcademicYearStatus.planned;
        final updatedItem = item.copyWith(
          status: demotedStatus,
          updatedAt: now,
          updatedBy: _actorName,
        );
        demoted.add(updatedItem);
        nextYears.add(updatedItem);
      } else {
        nextYears.add(item);
      }
    }
    nextYears.add(enriched);
    final sortedYears = sortAcademicYearsDescending(nextYears);

    state = state.copyWith(
      academicYears: sortedYears,
      activeAcademicYear: setAsActive ? year : state.activeAcademicYear,
    );

    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(
        db.collection('academic_years').doc(year),
        enriched.toMap(),
        SetOptions(merge: true),
      );
      for (final d in demoted) {
        batch.set(
          db.collection('academic_years').doc(d.year),
          d.toMap(),
          SetOptions(merge: true),
        );
      }
      return batch.commit();
    });

    await _recordAudit(
      action: existing != null ? 'updated' : 'created',
      entityType: 'academic_year',
      entityId: year,
      targetLabel: enriched.label,
      detail: 'Status: ${enriched.status.label} · Active term: ${enriched.activeTerm}',
      academicYear: year,
    );
    if (setAsActive && useFirestore) {
      await ensureYearWorkspaceLoaded(year);
    }
    return null;
  }

  Future<void> ensureAnnualRolloversLoaded({bool forceRefresh = false}) {
    if (!useFirestore || _currentUser?.role != PortalRole.admin) {
      return Future.value();
    }
    return _loadScope(
      scope: 'annual_rollovers',
      forceRefresh: forceRefresh,
      loader: (db) async {
        try {
          final snap = await db.collection('annual_rollovers').get();
          if (!mounted) return;
          final records = snap.docs
              .map((d) => AnnualRolloverRecord.fromMap(d.id, d.data()))
              .toList()
            ..sort((a, b) => b.executedAt.compareTo(a.executedAt));
          state = state.copyWith(annualRollovers: records);
        } on FirebaseException catch (err) {
          if (err.code == 'permission-denied') {
            return;
          }
          rethrow;
        }
      },
    );
  }

  Future<({AnnualRolloverRecord? record, String? error})> executeAnnualRollover({
    required String fromYear,
    required String toYear,
  }) async {
    final cleanFrom = fromYear.trim();
    final cleanTo = toYear.trim();
    if (!isValidAcademicYearId(cleanFrom) || !isValidAcademicYearId(cleanTo)) {
      return (
        record: null,
        error: 'Enter valid 4-digit academic years (2000 to 2099).',
      );
    }
    final fromNum = int.parse(cleanFrom);
    final toNum = int.parse(cleanTo);
    if (toNum <= fromNum) {
      return (
        record: null,
        error:
            'Target academic year ($cleanTo) must be later than source year ($cleanFrom).',
      );
    }

    if (useFirestore) {
      await Future.wait([
        ensureCatalogLoaded(forceRefresh: true),
        ensureLearnersLoaded(forceRefresh: true),
        ensureExitedLearnersLoaded(year: cleanFrom, forceRefresh: true),
        ensureAnnualRolloversLoaded(forceRefresh: true),
      ]);
    }

    final plan = AnnualRolloverPlanner.buildPlan(
      state: state,
      fromYear: cleanFrom,
      toYear: cleanTo,
    );
    if (plan.totalAffected == 0) {
      return (
        record: null,
        error:
            'No active learners with recognized grade classrooms were found to promote or graduate.',
      );
    }

    final now = _nowIso();
    final previousYearStatuses = <String, String>{
      for (final y in state.academicYears) y.year: y.status.key,
    };
    final createdClassrooms = plan.autoCreatedClassrooms
        .map((c) => c.copyWith(updatedBy: _actorName, updatedAt: now))
        .toList();

    final record = AnnualRolloverRecord(
      id: 'roll_${cleanFrom}_${cleanTo}_${DateTime.now().millisecondsSinceEpoch}',
      fromYear: cleanFrom,
      toYear: cleanTo,
      status: AnnualRolloverStatus.applied,
      executedAt: now,
      executedBy: _actorName,
      executedByUid: _actorId,
      learnerSnapshots: plan.snapshots,
      createdClassroomIds: createdClassrooms.map((c) => c.id).toList(),
      previousYearStatuses: previousYearStatuses,
      promotedCount: plan.promotedCount,
      graduatedCount: plan.graduatedCount,
    );

    final snapByLearnerId = {
      for (final s in plan.snapshots) s.learnerId: s,
    };
    final graduatedIds = <String>{
      for (final s in plan.snapshots)
        if (s.graduated) s.learnerId,
    };

    final classById = {for (final c in state.classrooms) c.id: c};
    final promotedLearnersToWrite = <LearnerEntity>[];
    final newlyGraduatedRecords = <ExitedLearnerRecord>[];
    final updatedLearners = <LearnerEntity>[];

    for (final l in state.learners) {
      final snap = snapByLearnerId[l.id];
      if (snap == null) {
        updatedLearners.add(l);
        continue;
      }
      if (snap.graduated) {
        final graduatedEntity = l.copyWith(enrollmentStatus: 'Graduated');
        newlyGraduatedRecords.add(
          ExitedLearnerRecord(
            id: l.id,
            learner: graduatedEntity,
            exitType: 'graduated',
            exitYear: cleanFrom,
            exitedAt: now,
            exitedBy: _actorName,
            exitedByUid: _actorId,
            exitReason:
                'Graduated from ${snap.fromGrade} during $cleanFrom -> $cleanTo annual rollover',
            fromGrade: snap.fromGrade,
            previousClassroomName: classById[snap.previousClassroomId]?.name,
          ),
        );
        // Removed from active learners collection so active roster stays clean.
        continue;
      }
      final promoted = l.copyWith(
        classroomId: snap.newClassroomId,
        enrollmentStatus: snap.newEnrollmentStatus,
      );
      promotedLearnersToWrite.add(promoted);
      updatedLearners.add(promoted);
    }

    final updatedClassrooms = sortClassroomsByGrade([
      ...state.classrooms,
      ...createdClassrooms,
    ]);
    final updatedGraduated = [
      ...newlyGraduatedRecords,
      ...state.graduatedLearners.where((g) => !graduatedIds.contains(g.id)),
    ];

    final existingFrom =
        state.academicYears.where((y) => y.year == cleanFrom).firstOrNull;
    final existingTo =
        state.academicYears.where((y) => y.year == cleanTo).firstOrNull;
    final updatedYears = <AcademicYearEntity>[];
    for (final y in state.academicYears) {
      if (y.year == cleanFrom) {
        updatedYears.add(
          y.copyWith(
            status: AcademicYearStatus.archived,
            updatedAt: now,
            updatedBy: _actorName,
          ),
        );
      } else if (y.year == cleanTo) {
        updatedYears.add(
          y.copyWith(
            status: AcademicYearStatus.active,
            activeTerm: 'Term 1',
            updatedAt: now,
            updatedBy: _actorName,
          ),
        );
      } else if (y.status == AcademicYearStatus.active) {
        updatedYears.add(
          y.copyWith(
            status: y.year.compareTo(cleanTo) < 0
                ? AcademicYearStatus.archived
                : AcademicYearStatus.planned,
            updatedAt: now,
            updatedBy: _actorName,
          ),
        );
      } else {
        updatedYears.add(y);
      }
    }
    if (existingFrom == null) {
      updatedYears.add(
        AcademicYearEntity(
          year: cleanFrom,
          label: 'Academic Year $cleanFrom',
          status: AcademicYearStatus.archived,
          createdAt: now,
          updatedAt: now,
          updatedBy: _actorName,
        ),
      );
    }
    if (existingTo == null) {
      updatedYears.add(
        AcademicYearEntity(
          year: cleanTo,
          label: 'Academic Year $cleanTo',
          status: AcademicYearStatus.active,
          activeTerm: 'Term 1',
          createdAt: now,
          updatedAt: now,
          updatedBy: _actorName,
        ),
      );
    }
    final sortedYears = sortAcademicYearsDescending(updatedYears);

    await _writeFirestore((db) async {
      final ops =
          <({DocumentReference<Map<String, dynamic>> ref, Map<String, dynamic> data, bool merge})>[];
      final deletes = <DocumentReference<Map<String, dynamic>>>[];

      for (final cls in createdClassrooms) {
        ops.add((
          ref: db.collection('classrooms').doc(cls.id),
          data: cls.toMap(),
          merge: false,
        ));
        final lock = UniquenessRegistry.classroomSpec(cls);
        if (lock != null) {
          ops.add((
            ref: db.collection('unique_keys').doc(lock.keyId),
            data: lock.toFirestoreMap(updatedAt: now, updatedBy: _actorName),
            merge: false,
          ));
        }
      }
      for (final learner in promotedLearnersToWrite) {
        ops.add((
          ref: db.collection('learners').doc(learner.id),
          data: learner.toMap(),
          merge: true,
        ));
      }
      if (newlyGraduatedRecords.isNotEmpty) {
        ops.add((
          ref: db.collection('graduated').doc(cleanFrom),
          data: _yearDocPayload(cleanFrom),
          merge: true,
        ));
        for (final grad in newlyGraduatedRecords) {
          ops.add((
            ref: db
                .collection('graduated')
                .doc(cleanFrom)
                .collection('students')
                .doc(grad.id),
            data: grad.toMap(),
            merge: false,
          ));
          final lock = UniquenessRegistry.learnerAdmSpec(
            grad.learner,
            archived: true,
            classrooms: updatedClassrooms,
          );
          if (lock != null) {
            ops.add((
              ref: db.collection('unique_keys').doc(lock.keyId),
              data: lock.toFirestoreMap(updatedAt: now, updatedBy: _actorName),
              merge: true,
            ));
          }
          deletes.add(db.collection('learners').doc(grad.id));
        }
      }
      for (final yr in sortedYears) {
        ops.add((
          ref: db.collection('academic_years').doc(yr.year),
          data: yr.toMap(),
          merge: true,
        ));
      }
      ops.add((
        ref: db.collection('annual_rollovers').doc(record.id),
        data: record.toMap(),
        merge: false,
      ));

      const chunkSize = 320;
      for (var i = 0; i < ops.length; i += chunkSize) {
        final batch = db.batch();
        final end = (i + chunkSize) > ops.length ? ops.length : i + chunkSize;
        for (var j = i; j < end; j++) {
          final op = ops[j];
          if (op.merge) {
            batch.set(op.ref, op.data, SetOptions(merge: true));
          } else {
            batch.set(op.ref, op.data);
          }
        }
        await batch.commit();
      }
      for (var i = 0; i < deletes.length; i += chunkSize) {
        final batch = db.batch();
        final end =
            (i + chunkSize) > deletes.length ? deletes.length : i + chunkSize;
        for (var j = i; j < end; j++) {
          batch.delete(deletes[j]);
        }
        await batch.commit();
      }
    });

    state = state.copyWith(
      classrooms: updatedClassrooms,
      learners: updatedLearners,
      graduatedLearners: updatedGraduated,
      academicYears: sortedYears,
      activeAcademicYear: cleanTo,
      annualRollovers: [record, ...state.annualRollovers],
    );

    await _recordAudit(
      action: 'rolled_over',
      entityType: 'annual_rollover',
      entityId: record.id,
      targetLabel: 'Annual School Rollover ($cleanFrom -> $cleanTo)',
      detail:
          'Promoted ${plan.promotedCount} learner(s), moved ${plan.graduatedCount} graduate(s) to graduated/$cleanFrom/students, auto-created ${createdClassrooms.length} classroom stream(s)',
      academicYear: cleanTo,
    );

    if (useFirestore) {
      await ensureYearWorkspaceLoaded(cleanTo);
    }

    return (record: record, error: null);
  }

  Future<({AnnualRolloverRecord? record, String? error})>
      rollBackAnnualProceedings({
    String? rolloverId,
  }) async {
    if (useFirestore) {
      await Future.wait([
        ensureCatalogLoaded(forceRefresh: true),
        ensureLearnersLoaded(forceRefresh: true),
        ensureExitedLearnersLoaded(forceRefresh: true),
        ensureAnnualRolloversLoaded(forceRefresh: true),
      ]);
    }

    final target = rolloverId != null
        ? state.annualRollovers
            .where((r) => r.id == rolloverId && r.isApplied)
            .firstOrNull
        : state.annualRollovers.where((r) => r.isApplied).firstOrNull;
    if (target == null) {
      return (
        record: null,
        error: 'No applied annual rollover record was found to roll back.',
      );
    }

    final now = _nowIso();
    final snapByLearnerId = {
      for (final s in target.learnerSnapshots) s.learnerId: s,
    };

    final revertedActiveLearners = <LearnerEntity>[];
    final learnersToRestore = <LearnerEntity>[];
    final removedGradIds = <String>{};
    final gradRecordsToDelete = <({String year, String learnerId})>[];

    // Revert learners still in active collection (promoted learners or legacy rollovers)
    for (final l in state.learners) {
      final snap = snapByLearnerId[l.id];
      if (snap == null) {
        revertedActiveLearners.add(l);
        continue;
      }
      final restored = l.copyWith(
        classroomId: snap.previousClassroomId,
        enrollmentStatus: snap.previousEnrollmentStatus,
      );
      revertedActiveLearners.add(restored);
      learnersToRestore.add(restored);
    }

    // Restore graduated learners from graduated/{year}/students
    final existingActiveIds = revertedActiveLearners.map((l) => l.id).toSet();
    final graduatedById = {for (final g in state.graduatedLearners) g.id: g};
    for (final snap in target.learnerSnapshots) {
      if (!snap.graduated) continue;
      final gradRec = graduatedById[snap.learnerId];
      if (gradRec != null) {
        removedGradIds.add(gradRec.id);
        gradRecordsToDelete.add((
          year: gradRec.exitYear,
          learnerId: gradRec.id,
        ));
        if (!existingActiveIds.contains(gradRec.id)) {
          final restored = gradRec.learner.copyWith(
            classroomId: snap.previousClassroomId,
            enrollmentStatus: snap.previousEnrollmentStatus,
          );
          revertedActiveLearners.add(restored);
          learnersToRestore.add(restored);
          existingActiveIds.add(restored.id);
        }
      } else {
        // Ensure any graduated/{year}/students doc gets cleaned up even if not in memory
        final fallbackYear = snap.graduatedYear ?? target.fromYear;
        if (isValidAcademicYearId(fallbackYear)) {
          gradRecordsToDelete.add((
            year: fallbackYear,
            learnerId: snap.learnerId,
          ));
        }
      }
    }

    final occupiedClassroomIds =
        revertedActiveLearners.map((l) => l.classroomId).toSet();
    final createdSet = target.createdClassroomIds.toSet();
    final removedClassrooms = <ClassroomEntity>[];
    final keptClassrooms = <ClassroomEntity>[];
    for (final cls in state.classrooms) {
      if (createdSet.contains(cls.id) && !occupiedClassroomIds.contains(cls.id)) {
        removedClassrooms.add(cls);
      } else {
        keptClassrooms.add(cls);
      }
    }

    final restoredYears = <AcademicYearEntity>[];
    for (final y in state.academicYears) {
      if (y.year == target.fromYear) {
        restoredYears.add(
          y.copyWith(
            status: AcademicYearStatus.active,
            updatedAt: now,
            updatedBy: _actorName,
          ),
        );
      } else if (target.previousYearStatuses.containsKey(y.year)) {
        final prevStatus = AcademicYearStatus.fromKey(
          target.previousYearStatuses[y.year],
        );
        restoredYears.add(
          y.copyWith(
            status: prevStatus,
            updatedAt: now,
            updatedBy: _actorName,
          ),
        );
      } else if (y.year == target.toYear) {
        restoredYears.add(
          y.copyWith(
            status: AcademicYearStatus.planned,
            updatedAt: now,
            updatedBy: _actorName,
          ),
        );
      } else {
        restoredYears.add(y);
      }
    }
    final sortedYears = sortAcademicYearsDescending(restoredYears);

    final updatedRecord = target.copyWith(
      status: AnnualRolloverStatus.rolledBack,
      rolledBackAt: now,
      rolledBackBy: _actorName,
      rolledBackByUid: _actorId,
    );

    await _writeFirestore((db) async {
      final writes =
          <({DocumentReference<Map<String, dynamic>> ref, Map<String, dynamic> data, bool merge})>[];
      final deletes = <DocumentReference<Map<String, dynamic>>>[];

      for (final learner in learnersToRestore) {
        writes.add((
          ref: db.collection('learners').doc(learner.id),
          data: learner.toMap(),
          merge: true,
        ));
        final lock = UniquenessRegistry.learnerAdmSpec(
          learner,
          archived: false,
          classrooms: keptClassrooms,
        );
        if (lock != null) {
          writes.add((
            ref: db.collection('unique_keys').doc(lock.keyId),
            data: lock.toFirestoreMap(updatedAt: now, updatedBy: _actorName),
            merge: true,
          ));
        }
      }
      for (final yr in sortedYears) {
        writes.add((
          ref: db.collection('academic_years').doc(yr.year),
          data: yr.toMap(),
          merge: true,
        ));
      }
      writes.add((
        ref: db.collection('annual_rollovers').doc(updatedRecord.id),
        data: updatedRecord.toMap(),
        merge: true,
      ));

      for (final gradDel in gradRecordsToDelete) {
        deletes.add(
          db
              .collection('graduated')
              .doc(gradDel.year)
              .collection('students')
              .doc(gradDel.learnerId),
        );
      }
      for (final cls in removedClassrooms) {
        deletes.add(db.collection('classrooms').doc(cls.id));
        final lock = UniquenessRegistry.classroomSpec(cls);
        if (lock != null) {
          deletes.add(db.collection('unique_keys').doc(lock.keyId));
        }
      }

      const chunkSize = 320;
      for (var i = 0; i < writes.length; i += chunkSize) {
        final batch = db.batch();
        final end =
            (i + chunkSize) > writes.length ? writes.length : i + chunkSize;
        for (var j = i; j < end; j++) {
          final w = writes[j];
          if (w.merge) {
            batch.set(w.ref, w.data, SetOptions(merge: true));
          } else {
            batch.set(w.ref, w.data);
          }
        }
        await batch.commit();
      }
      for (var i = 0; i < deletes.length; i += chunkSize) {
        final batch = db.batch();
        final end =
            (i + chunkSize) > deletes.length ? deletes.length : i + chunkSize;
        for (var j = i; j < end; j++) {
          batch.delete(deletes[j]);
        }
        await batch.commit();
      }
    });

    final updatedRollovers = state.annualRollovers
        .map((r) => r.id == updatedRecord.id ? updatedRecord : r)
        .toList();

    state = state.copyWith(
      classrooms: sortClassroomsByGrade(keptClassrooms),
      learners: revertedActiveLearners,
      graduatedLearners: state.graduatedLearners
          .where((g) => !removedGradIds.contains(g.id))
          .toList(),
      academicYears: sortedYears,
      activeAcademicYear: target.fromYear,
      annualRollovers: updatedRollovers,
    );

    await _recordAudit(
      action: 'rolled_back',
      entityType: 'annual_rollover',
      entityId: updatedRecord.id,
      targetLabel:
          'Rolled Back Annual Proceedings (${target.fromYear} <- ${target.toYear})',
      detail:
          'Restored ${learnersToRestore.length} learner grade assignment(s) and removed ${removedClassrooms.length} auto-created classroom(s)',
      academicYear: target.fromYear,
    );

    if (useFirestore) {
      await ensureYearWorkspaceLoaded(target.fromYear);
    }

    return (record: updatedRecord, error: null);
  }

  List<List<String>> _chunksOf10(Iterable<String> ids) {
    final list = ids.where((id) => id.trim().isNotEmpty).toSet().toList();
    final chunks = <List<String>>[];
    for (var i = 0; i < list.length; i += 10) {
      final end = (i + 10) > list.length ? list.length : i + 10;
      chunks.add(list.sublist(i, end));
    }
    return chunks;
  }

  Future<void> _loadScope({
    required String scope,
    String? allScope,
    required bool forceRefresh,
    required Future<void> Function(FirebaseFirestore db) loader,
  }) {
    final db = _db;
    if (!useFirestore || db == null) {
      if (!state.loadedScopes.contains(scope)) {
        state = state.copyWith(
          loadedScopes: {...state.loadedScopes, scope},
          lastSyncByScope: {...state.lastSyncByScope, scope: DateTime.now()},
        );
      }
      return Future.value();
    }

    if (!forceRefresh) {
      if (state.loadedScopes.contains(scope) ||
          (allScope != null && state.loadedScopes.contains(allScope))) {
        return Future.value();
      }
      final activeScoped = _inFlightLoads[scope];
      if (activeScoped != null) {
        return activeScoped;
      }
      if (allScope != null && _inFlightLoads[allScope] != null) {
        return _inFlightLoads[allScope]!;
      }
    }

    final future = () async {
      if (mounted) {
        state = state.copyWith(
          loadingScopes: {...state.loadingScopes, scope},
          isLoading: true,
        );
      }
      try {
        await loader(db);
        if (!mounted) return;
        _clearStreamError(scope);
        final nextLoading =
            state.loadingScopes.where((s) => s != scope).toSet();
        state = state.copyWith(
          loadedScopes: {...state.loadedScopes, scope},
          loadingScopes: nextLoading,
          lastSyncByScope: {...state.lastSyncByScope, scope: DateTime.now()},
          isLoading: nextLoading.isNotEmpty,
          isLiveSynced: true,
        );
      } catch (err) {
        _recordStreamError(scope, err);
        if (mounted) {
          final nextLoading =
              state.loadingScopes.where((s) => s != scope).toSet();
          state = state.copyWith(
            loadingScopes: nextLoading,
            isLoading: nextLoading.isNotEmpty,
          );
        }
      } finally {
        _inFlightLoads.remove(scope);
      }
    }();

    _inFlightLoads[scope] = future;
    return future;
  }

  Future<void> _bootstrapCoreCatalog(AuthUser user) async {
    await ensureCatalogLoaded(forceRefresh: true);
    if (!mounted) return;

    if (user.role == PortalRole.parent) {
      await _loadParentScopedData(user);
      if (!mounted) return;
    }
    _attachRealtimeOperationalListeners(academicYear: state.activeAcademicYear);
    if (_offlineQueue.isNotEmpty) {
      unawaited(flushOfflineQueue());
    }
  }

  List<T> _applySnapshotDocChanges<T>(
    List<T> current,
    List<DocumentChange<Map<String, dynamic>>> changes,
    T Function(String id, Map<String, dynamic> data) fromDoc,
    String Function(T item) idOf, {
    int Function(T a, T b)? sortBy,
  }) {
    if (changes.isEmpty) return current;
    final byId = <String, T>{
      for (final item in current) idOf(item): item,
    };
    for (final change in changes) {
      final doc = change.doc;
      if (change.type == DocumentChangeType.removed) {
        byId.remove(doc.id);
      } else {
        final data = doc.data();
        if (data != null) {
          final parsed = fromDoc(doc.id, data);
          byId[idOf(parsed)] = parsed;
        }
      }
    }
    final next = byId.values.toList();
    if (sortBy != null) {
      next.sort(sortBy);
    }
    return next;
  }

  void _attachRealtimeOperationalListeners({String? academicYear}) {
    _cancelSubscriptions();
    final db = _db;
    final user = _currentUser;
    if (!useFirestore || db == null || user == null || !mounted) return;

    final targetYear =
        normalizeAcademicYear(academicYear ?? state.activeAcademicYear);

    // 1. Live school & class calendar events for active year
    _subscriptions.add(
      db
          .collection('events_by_year')
          .doc(targetYear)
          .collection('entries')
          .snapshots()
          .listen(
            (snap) {
              if (!mounted) return;
              _clearStreamError('Events live sync');
              if (snap.docChanges.isEmpty) return;
              final nextEvents = _applySnapshotDocChanges(
                state.schoolEvents,
                snap.docChanges,
                (id, data) {
                  final evt = SchoolEventEntity.fromMap(id, data);
                  return evt.academicYear == null
                      ? evt.copyWith(academicYear: targetYear)
                      : evt;
                },
                (e) => e.id,
                sortBy: (a, b) => a.date.compareTo(b.date),
              );
              state = state.copyWith(schoolEvents: nextEvents);
            },
            onError: (err) => _recordStreamError('Events live sync', err),
          ),
    );

    if (user.role == PortalRole.parent) {
      final linkedIds = user.linkedLearnerIds
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toSet()
          .toList();
      if (linkedIds.isEmpty) return;
      final chunks = _chunksOf10(linkedIds);
      for (final chunk in chunks) {
        _subscriptions.add(
          db
              .collection('diary_by_year')
              .doc(targetYear)
              .collection('entries')
              .where('learnerId', whereIn: chunk)
              .snapshots()
              .listen(
                (snap) {
                  if (!mounted) return;
                  _clearStreamError('Diary live sync');
                  if (snap.docChanges.isEmpty) return;
                  final nextDiary = _applySnapshotDocChanges(
                    state.diaryEntries,
                    snap.docChanges,
                    (id, data) {
                      final e = DiaryEntryEntity.fromMap(id, data);
                      return e.academicYear == null
                          ? e.copyWith(academicYear: targetYear)
                          : e;
                    },
                    (e) => '${e.effectiveAcademicYear}::${e.id}',
                    sortBy: (a, b) => b.date.compareTo(a.date),
                  );
                  state = state.copyWith(diaryEntries: nextDiary);
                },
                onError: (err) => _recordStreamError('Diary live sync', err),
              ),
        );
        _subscriptions.add(
          db
              .collection('attendance_by_year')
              .doc(targetYear)
              .collection('entries')
              .where('learnerId', whereIn: chunk)
              .snapshots()
              .listen(
                (snap) {
                  if (!mounted) return;
                  _clearStreamError('Attendance live sync');
                  if (snap.docChanges.isEmpty) return;
                  final nextAtt = _applySnapshotDocChanges(
                    state.attendanceRecords,
                    snap.docChanges,
                    (id, data) {
                      final r = AttendanceRecordEntity.fromMap(id, data);
                      return r.academicYear == null
                          ? r.copyWith(academicYear: targetYear)
                          : r;
                    },
                    (r) =>
                        '${r.effectiveAcademicYear}::${r.learnerId}_${r.date}',
                    sortBy: (a, b) => b.date.compareTo(a.date),
                  );
                  state = state.copyWith(attendanceRecords: nextAtt);
                },
                onError: (err) =>
                    _recordStreamError('Attendance live sync', err),
              ),
        );
      }
      return;
    }

    // Staff live operational sync: recent 14 days of attendance + active-year diary
    final recentAttCutoff = DateTime.now()
        .subtract(const Duration(days: 14))
        .toIso8601String()
        .substring(0, 10);
    _subscriptions.add(
      db
          .collection('diary_by_year')
          .doc(targetYear)
          .collection('entries')
          .snapshots()
          .listen(
            (snap) {
              if (!mounted) return;
              _clearStreamError('Diary live sync');
              if (snap.docChanges.isEmpty) return;
              final nextDiary = _applySnapshotDocChanges(
                state.diaryEntries,
                snap.docChanges,
                (id, data) {
                  final e = DiaryEntryEntity.fromMap(id, data);
                  return e.academicYear == null
                      ? e.copyWith(academicYear: targetYear)
                      : e;
                },
                (e) => '${e.effectiveAcademicYear}::${e.id}',
                sortBy: (a, b) => b.date.compareTo(a.date),
              );
              state = state.copyWith(diaryEntries: nextDiary);
            },
            onError: (err) => _recordStreamError('Diary live sync', err),
          ),
    );
    _subscriptions.add(
      db
          .collection('attendance_by_year')
          .doc(targetYear)
          .collection('entries')
          .where('date', isGreaterThanOrEqualTo: recentAttCutoff)
          .snapshots()
          .listen(
            (snap) {
              if (!mounted) return;
              _clearStreamError('Attendance live sync');
              if (snap.docChanges.isEmpty) return;
              final nextAtt = _applySnapshotDocChanges(
                state.attendanceRecords,
                snap.docChanges,
                (id, data) {
                  final r = AttendanceRecordEntity.fromMap(id, data);
                  return r.academicYear == null
                      ? r.copyWith(academicYear: targetYear)
                      : r;
                },
                (r) => '${r.effectiveAcademicYear}::${r.learnerId}_${r.date}',
                sortBy: (a, b) => b.date.compareTo(a.date),
              );
              state = state.copyWith(attendanceRecords: nextAtt);
            },
            onError: (err) => _recordStreamError('Attendance live sync', err),
          ),
    );
  }

  Future<void> _loadParentScopedData(AuthUser user) async {
    final db = _db;
    if (!useFirestore || db == null) return;
    final scopedIds = user.linkedLearnerIds
        .map((id) => id.trim())
        .where((id) => id.isNotEmpty)
        .toSet()
        .toList();
    if (scopedIds.isEmpty) {
      state = state.copyWith(
        learners: const [],
        diaryEntries: const [],
        assessments: const [],
        attendanceRecords: const [],
        lessonPlans: const [],
        loadedScopes: {
          ...state.loadedScopes,
          'learners:ALL',
          'diary:ALL',
          'assessments:ALL',
          'attendance:ALL',
          'lessons:ALL',
        },
        isLiveSynced: true,
      );
      return;
    }

    await _loadScope(
      scope: 'parent_bundle',
      forceRefresh: true,
      loader: (db) async {
        final years = {
          ...state.academicYears.map((y) => y.year),
          state.activeAcademicYear,
        }.toList();
        final chunks = _chunksOf10(scopedIds);

        final learnerSnapsFuture = Future.wait([
          for (final chunk in chunks)
            db
                .collection('learners')
                .where(FieldPath.documentId, whereIn: chunk)
                .get(),
        ]);
        final legacyDiaryFuture = Future.wait([
          for (final chunk in chunks)
            db
                .collection('diary_entries')
                .where('learnerId', whereIn: chunk)
                .get(),
        ]);
        final legacyAssessFuture = Future.wait([
          for (final chunk in chunks)
            db
                .collection('assessment_entries')
                .where('learnerId', whereIn: chunk)
                .get(),
        ]);
        final legacyAttFuture = Future.wait([
          for (final chunk in chunks)
            db
                .collection('attendance_records')
                .where('learnerId', whereIn: chunk)
                .get(),
        ]);
        final yearFutures = Future.wait([
          for (final y in years)
            Future.wait([
              Future.wait([
                for (final chunk in chunks)
                  db
                      .collection('diary_by_year')
                      .doc(y)
                      .collection('entries')
                      .where('learnerId', whereIn: chunk)
                      .get(),
              ]),
              Future.wait([
                for (final chunk in chunks)
                  db
                      .collection('assessments_by_year')
                      .doc(y)
                      .collection('entries')
                      .where('learnerId', whereIn: chunk)
                      .get(),
              ]),
              Future.wait([
                for (final chunk in chunks)
                  db
                      .collection('attendance_by_year')
                      .doc(y)
                      .collection('entries')
                      .where('learnerId', whereIn: chunk)
                      .get(),
              ]),
            ]),
        ]);

        final learnerSnaps = await learnerSnapsFuture;
        final legacyDiarySnaps = await legacyDiaryFuture;
        final legacyAssessSnaps = await legacyAssessFuture;
        final legacyAttSnaps = await legacyAttFuture;
        final yearSnaps = await yearFutures;

        final learners = learnerSnaps
            .expand((s) => s.docs)
            .map((d) => LearnerEntity.fromMap(d.id, d.data()))
            .toList();

        // Also resolve any linked children who have already moved to graduated/{y}/students
        // or transferred/{y}/students.
        final activeIds = learners.map((l) => l.id).toSet();
        final missingIds =
            scopedIds.where((id) => !activeIds.contains(id)).toList();
        final parentGraduated = <ExitedLearnerRecord>[];
        final parentTransferred = <ExitedLearnerRecord>[];
        if (missingIds.isNotEmpty) {
          for (final y in years) {
            for (final id in missingIds) {
              if (parentGraduated.any((g) => g.id == id) ||
                  parentTransferred.any((t) => t.id == id)) {
                continue;
              }
              try {
                final gDoc = await db
                    .collection('graduated')
                    .doc(y)
                    .collection('students')
                    .doc(id)
                    .get();
                if (gDoc.exists && gDoc.data() != null) {
                  parentGraduated.add(
                    ExitedLearnerRecord.fromMap(
                      gDoc.id,
                      gDoc.data()!,
                      defaultExitType: 'graduated',
                      defaultYear: y,
                    ),
                  );
                  continue;
                }
              } on FirebaseException catch (err) {
                if (err.code != 'permission-denied') rethrow;
              }
              try {
                final tDoc = await db
                    .collection('transferred')
                    .doc(y)
                    .collection('students')
                    .doc(id)
                    .get();
                if (tDoc.exists && tDoc.data() != null) {
                  parentTransferred.add(
                    ExitedLearnerRecord.fromMap(
                      tDoc.id,
                      tDoc.data()!,
                      defaultExitType: 'transferred',
                      defaultYear: y,
                    ),
                  );
                }
              } on FirebaseException catch (err) {
                if (err.code != 'permission-denied') rethrow;
              }
            }
          }
        }

        final yearDiary = <DiaryEntryEntity>[];
        final yearAssessments = <AssessmentEntryEntity>[];
        final yearAttendance = <AttendanceRecordEntity>[];
        for (var i = 0; i < years.length; i++) {
          final y = years[i];
          final yearBuckets = yearSnaps[i];
          yearDiary.addAll(
            yearBuckets[0].expand((s) => s.docs).map((d) {
              final e = DiaryEntryEntity.fromMap(d.id, d.data());
              return e.academicYear == null ? e.copyWith(academicYear: y) : e;
            }),
          );
          yearAssessments.addAll(
            yearBuckets[1].expand((s) => s.docs).map((d) {
              final a = AssessmentEntryEntity.fromMap(d.id, d.data());
              return a.academicYear == null ? a.copyWith(academicYear: y) : a;
            }),
          );
          yearAttendance.addAll(
            yearBuckets[2].expand((s) => s.docs).map((d) {
              final r = AttendanceRecordEntity.fromMap(d.id, d.data());
              return r.academicYear == null ? r.copyWith(academicYear: y) : r;
            }),
          );
        }

        final legacyDiary = legacyDiarySnaps
            .expand((s) => s.docs)
            .map((d) => DiaryEntryEntity.fromMap(d.id, d.data()))
            .toList();
        final legacyAssessments = legacyAssessSnaps
            .expand((s) => s.docs)
            .map((d) => AssessmentEntryEntity.fromMap(d.id, d.data()))
            .toList();
        final legacyAttendance = legacyAttSnaps
            .expand((s) => s.docs)
            .map((d) => AttendanceRecordEntity.fromMap(d.id, d.data()))
            .toList();

        final diary = _dedupeByKey(
          yearDiary,
          legacyDiary,
          (e) => '${e.effectiveAcademicYear}::${e.id}',
        )..sort((a, b) => b.date.compareTo(a.date));
        final assessments = _dedupeByKey(
          yearAssessments,
          legacyAssessments,
          (a) => '${a.effectiveAcademicYear}::${a.id}',
        )..sort((a, b) => b.date.compareTo(a.date));
        final attendance = _dedupeByKey(
          yearAttendance,
          legacyAttendance,
          (r) => '${r.effectiveAcademicYear}::${r.learnerId}_${r.date}',
        )..sort((a, b) => b.date.compareTo(a.date));

        if (!mounted) return;
        final now = DateTime.now();
        final nextScopes = {
          ...state.loadedScopes,
          'learners:ALL',
          'exited_learners:ALL',
          for (final y in years) ...[
            'diary:$y:ALL',
            'assessments:$y:ALL',
            'attendance:$y:ALL',
            'lessons:$y:ALL',
          ],
        };
        state = state.copyWith(
          learners: learners,
          graduatedLearners: parentGraduated,
          transferredLearners: parentTransferred,
          diaryEntries: diary,
          assessments: assessments,
          attendanceRecords: attendance,
          lessonPlans: const [],
          loadedScopes: nextScopes,
          lastSyncByScope: {
            ...state.lastSyncByScope,
            for (final s in nextScopes) s: now,
          },
        );
      },
    );
  }

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>> _optionalCatalogDocs(
    Query<Map<String, dynamic>> query,
    String collectionLabel,
    List<String> permissionWarnings,
  ) async {
    try {
      final snap = await query.get();
      return snap.docs;
    } on FirebaseException catch (err) {
      if (err.code == 'permission-denied') {
        permissionWarnings.add(collectionLabel);
        return const [];
      }
      rethrow;
    }
  }

  /// Loads only shared lightweight catalogs once per session (unless [forceRefresh]).
  Future<void> ensureCatalogLoaded({bool forceRefresh = false}) {
    return _loadScope(
      scope: 'catalog',
      forceRefresh: forceRefresh,
      loader: (db) async {
        final targetYear = normalizeAcademicYear(state.activeAcademicYear);
        final deniedOptional = <String>[];
        final coreFuture = Future.wait([
          db.collection('subjects').get(),
          db.collection('classrooms').get(),
          db.collection('teachers').get(),
          db.collection('locations').get(),
          db.collection('component_schemas').get(),
          db.collection('page_widgets').get(),
          db.collection('schedule_days').get(),
          db.collection('school_events').get(),
        ]);
        final optionalFutures = await Future.wait([
          _optionalCatalogDocs(
            db.collection('academic_years'),
            'academic_years',
            deniedOptional,
          ),
          _optionalCatalogDocs(
            db.collection('events_by_year').doc(targetYear).collection('entries'),
            'events_by_year/$targetYear/entries',
            deniedOptional,
          ),
          _optionalCatalogDocs(
            db.collection('learning_resources'),
            'learning_resources',
            deniedOptional,
          ),
          _optionalCatalogDocs(
            db.collection('assessment_methods'),
            'assessment_methods',
            deniedOptional,
          ),
          _optionalCatalogDocs(
            db.collection('curriculum_tags'),
            'curriculum_tags',
            deniedOptional,
          ),
          _optionalCatalogDocs(
            db.collection('rubric_descriptors'),
            'rubric_descriptors',
            deniedOptional,
          ),
        ]);
        final snaps = await coreFuture;
        if (!mounted) return;

        final subjects = snaps[0]
            .docs
            .map((d) => SubjectEntity.fromMap(d.id, d.data()))
            .toList();
        final classrooms = sortClassroomsByGrade(
          snaps[1]
              .docs
              .map((d) => ClassroomEntity.fromMap(d.id, d.data()))
              .toList(),
        );
        final teachers = snaps[2]
            .docs
            .map((d) => TeacherEntity.fromMap(d.id, d.data()))
            .toList();
        final locations = snaps[3]
            .docs
            .map((d) => LocationEntity.fromMap(d.id, d.data()))
            .toList();
        final schemas = snaps[4]
            .docs
            .map((d) => DynamicFieldDefinition.fromMap(d.id, d.data()))
            .toList();
        final widgets = snaps[5]
            .docs
            .map((d) => PageWidgetDefinition.fromMap(d.id, d.data()))
            .toList()
          ..sort((a, b) => a.order.compareTo(b.order));
        final days = snaps[6]
            .docs
            .map((d) => ScheduleDayEntity.fromMap(d.id, d.data()))
            .toList()
          ..sort((a, b) => a.order.compareTo(b.order));
        final legacyEvents = snaps[7]
            .docs
            .map((d) => SchoolEventEntity.fromMap(d.id, d.data()))
            .toList();
        final fetchedYears = optionalFutures[0]
            .map((d) => AcademicYearEntity.fromMap(d.id, d.data()))
            .toList();
        final yearEvents = optionalFutures[1].map((d) {
          final e = SchoolEventEntity.fromMap(d.id, d.data());
          return e.academicYear == null ? e.copyWith(academicYear: targetYear) : e;
        }).toList();
        final resources = optionalFutures[2]
            .map((d) => LearningResourceEntity.fromMap(d.id, d.data()))
            .toList()
          ..sort((a, b) => a.code.compareTo(b.code));
        final methods = optionalFutures[3]
            .map((d) => AssessmentMethodEntity.fromMap(d.id, d.data()))
            .toList()
          ..sort((a, b) => a.code.compareTo(b.code));
        final storedTags = optionalFutures[4]
            .map((d) => CurriculumTagEntity.fromMap(d.id, d.data()))
            .toList();
        final storedRubrics = optionalFutures[5]
            .map((d) => RubricDescriptorEntity.fromMap(d.id, d.data()))
            .toList();

        final resolvedYears = fetchedYears.isEmpty
            ? (state.academicYears.isEmpty
                ? defaultAcademicYears
                : state.academicYears)
            : sortAcademicYearsDescending(fetchedYears);
        final activeDoc = resolvedYears
            .where((y) => y.status == AcademicYearStatus.active)
            .firstOrNull;
        final nextActiveYear =
            resolvedYears.any((y) => y.year == state.activeAcademicYear)
                ? state.activeAcademicYear
                : (activeDoc?.year ?? resolvedYears.first.year);

        final mergedEvents = _dedupeByKey(
          yearEvents,
          _mergeById(state.schoolEvents, legacyEvents, (e) => e.id),
          (e) => '${e.effectiveAcademicYear}::${e.id}',
        )..sort((a, b) => a.date.compareTo(b.date));

        state = state.copyWith(
          subjects: subjects,
          classrooms: classrooms,
          teachers: teachers,
          locations: locations,
          dynamicFields: schemas,
          pageWidgets:
              widgets.isEmpty ? initialSchoolEcsState.pageWidgets : widgets,
          scheduleDays: days,
          schoolEvents: mergedEvents,
          academicYears: resolvedYears,
          activeAcademicYear: nextActiveYear,
          learningResources: resources.isEmpty
              ? initialSchoolEcsState.learningResources
              : resources,
          assessmentMethods: methods.isEmpty
              ? initialSchoolEcsState.assessmentMethods
              : methods,
          curriculumTags: mergeCurriculumTagsWithDefaults(storedTags),
          rubricDescriptors: mergeRubricDescriptorsWithDefaults(storedRubrics),
        );
        if (deniedOptional.isNotEmpty) {
          final projectId = db.app.options.projectId;
          throw FirebaseException(
            plugin: 'cloud_firestore',
            code: 'permission-denied',
            message:
                'Missing live Firestore rules for ${deniedOptional.join(', ')} on project "$projectId". Run firebase deploy --only firestore:rules.',
          );
        }
      },
    );
  }

  Future<void> ensureEventsForYearLoaded({
    String? academicYear,
    bool forceRefresh = false,
  }) {
    final targetYear =
        normalizeAcademicYear(academicYear ?? state.activeAcademicYear);
    return _loadScope(
      scope: 'events:$targetYear',
      forceRefresh: forceRefresh,
      loader: (db) async {
        final snaps = await Future.wait([
          db.collection('events_by_year').doc(targetYear).collection('entries').get(),
          db.collection('school_events').get(),
        ]);
        if (!mounted) return;
        final yearItems = snaps[0].docs.map((d) {
          final e = SchoolEventEntity.fromMap(d.id, d.data());
          return e.academicYear == null ? e.copyWith(academicYear: targetYear) : e;
        }).toList();
        final legacyItems = snaps[1]
            .docs
            .map((d) => SchoolEventEntity.fromMap(d.id, d.data()))
            .where((e) => e.effectiveAcademicYear == targetYear)
            .toList();
        final combined = _dedupeByKey(yearItems, legacyItems, (e) => e.id);
        final nextEvents = _replaceYearSlice(
          state.schoolEvents,
          combined,
          targetYear,
          (e) => e.effectiveAcademicYear,
          (e) => e.id,
        )..sort((a, b) => a.date.compareTo(b.date));
        state = state.copyWith(schoolEvents: nextEvents);
      },
    );
  }

  /// Lazily loads all grade-shared Schemes of Work strands & substrands for [academicYear].
  Future<void> ensureSchemesLoaded({
    String? classroomId,
    String? academicYear,
    bool forceRefresh = false,
  }) {
    final targetYear =
        normalizeAcademicYear(academicYear ?? state.activeAcademicYear);
    final allScope = _scopeKey('schemes', null, targetYear);
    return _loadScope(
      scope: allScope,
      allScope: allScope,
      forceRefresh: forceRefresh,
      loader: (db) async {
        final snaps = await Future.wait([
          db.collection('schemes_by_year').doc(targetYear).collection('strands').get(),
          db
              .collection('schemes_by_year')
              .doc(targetYear)
              .collection('substrands')
              .get(),
          db.collection('scheme_strands').get(),
          db.collection('scheme_substrands').get(),
        ]);
        if (!mounted) return;

        final yearStrands = snaps[0].docs.map((d) {
          final s = SchemeStrandEntity.fromMap(d.id, d.data());
          return s.academicYear == null ? s.copyWith(academicYear: targetYear) : s;
        }).toList();
        final legacyStrands = snaps[2]
            .docs
            .map((d) => SchemeStrandEntity.fromMap(d.id, d.data()))
            .where((s) => s.effectiveAcademicYear == targetYear)
            .toList();
        final mergedStrands = _dedupeByKey(yearStrands, legacyStrands, (s) => s.id);
        final yearStrandIds = mergedStrands.map((s) => s.id).toSet();

        final yearSubs = snaps[1].docs.map((d) {
          final sub = SchemeSubstrandEntity.fromMap(d.id, d.data());
          return sub.academicYear == null
              ? sub.copyWith(academicYear: targetYear)
              : sub;
        }).toList();
        final legacySubs = snaps[3]
            .docs
            .map((d) => SchemeSubstrandEntity.fromMap(d.id, d.data()))
            .where((sub) =>
                sub.effectiveAcademicYear == targetYear ||
                yearStrandIds.contains(sub.strandId))
            .toList();
        final mergedSubs = _dedupeByKey(yearSubs, legacySubs, (s) => s.id);

        state = state.copyWith(
          strands: _replaceYearSlice(
            state.strands,
            mergedStrands,
            targetYear,
            (s) => s.effectiveAcademicYear,
            (s) => s.id,
          ),
          substrands: _replaceYearSlice(
            state.substrands,
            mergedSubs,
            targetYear,
            (s) => s.effectiveAcademicYear,
            (s) => s.id,
            removeFromExistingWhere: (sub) =>
                yearStrandIds.contains(sub.strandId),
          ),
        );
      },
    );
  }

  Future<void> ensureLearnersLoaded({
    String? classroomId,
    bool forceRefresh = false,
  }) {
    if (_currentUser?.role == PortalRole.parent) {
      return Future.value();
    }
    final cleanClass =
        (classroomId != null && classroomId.isNotEmpty && classroomId != 'ALL')
            ? classroomId
            : null;
    final scope = _scopeKey('learners', cleanClass);
    return _loadScope(
      scope: scope,
      allScope: 'learners:ALL',
      forceRefresh: forceRefresh,
      loader: (db) async {
        if (cleanClass == null) {
          final snap = await db.collection('learners').get();
          if (!mounted) return;
          state = state.copyWith(
            learners: snap.docs
                .map((d) => LearnerEntity.fromMap(d.id, d.data()))
                .toList(),
          );
          return;
        }
        final snap = await db
            .collection('learners')
            .where('classroomId', isEqualTo: cleanClass)
            .get();
        if (!mounted) return;
        final fetched = snap.docs
            .map((d) => LearnerEntity.fromMap(d.id, d.data()))
            .toList();
        final remaining =
            state.learners.where((l) => l.classroomId != cleanClass).toList();
        state = state.copyWith(learners: [...remaining, ...fetched]);
      },
    );
  }

  /// Loads year-partitioned exited student cohorts from:
  /// - `graduated/{year}/students/{learnerId}`
  /// - `transferred/{year}/students/{learnerId}`
  Future<void> ensureExitedLearnersLoaded({
    String? year,
    bool forceRefresh = false,
  }) {
    if (_currentUser?.role == PortalRole.parent) {
      return Future.value();
    }
    final cleanYear =
        year != null && isValidAcademicYearId(year.trim()) ? year.trim() : null;
    final scope = cleanYear != null
        ? 'exited_learners:$cleanYear'
        : 'exited_learners:ALL';
    return _loadScope(
      scope: scope,
      allScope: 'exited_learners:ALL',
      forceRefresh: forceRefresh,
      loader: (db) async {
        final targetYears = <String>{
          if (cleanYear != null) cleanYear,
          if (cleanYear == null) ...[
            for (final y in state.academicYears) y.year,
            state.activeAcademicYear,
          ],
        };

        final warnings = <String>[];
        if (cleanYear == null) {
          final gradYearsSnap = await _optionalCatalogDocs(
            db.collection('graduated'),
            'graduated',
            warnings,
          );
          final transYearsSnap = await _optionalCatalogDocs(
            db.collection('transferred'),
            'transferred',
            warnings,
          );
          for (final d in gradYearsSnap) {
            if (isValidAcademicYearId(d.id)) targetYears.add(d.id);
          }
          for (final d in transYearsSnap) {
            if (isValidAcademicYearId(d.id)) targetYears.add(d.id);
          }
        }

        final yearsList = targetYears.where(isValidAcademicYearId).toList()
          ..sort((a, b) => b.compareTo(a));
        if (yearsList.isEmpty) return;

        final gradFetched = <ExitedLearnerRecord>[];
        final transFetched = <ExitedLearnerRecord>[];

        final results = await Future.wait([
          for (final y in yearsList) ...[
            _optionalCatalogDocs(
              db.collection('graduated').doc(y).collection('students'),
              'graduated/$y/students',
              warnings,
            ),
            _optionalCatalogDocs(
              db.collection('transferred').doc(y).collection('students'),
              'transferred/$y/students',
              warnings,
            ),
          ],
        ]);

        if (!mounted) return;
        for (var i = 0; i < yearsList.length; i++) {
          final y = yearsList[i];
          final gDocs = results[i * 2];
          final tDocs = results[i * 2 + 1];
          for (final d in gDocs) {
            gradFetched.add(
              ExitedLearnerRecord.fromMap(
                d.id,
                d.data(),
                defaultExitType: 'graduated',
                defaultYear: y,
              ),
            );
          }
          for (final d in tDocs) {
            transFetched.add(
              ExitedLearnerRecord.fromMap(
                d.id,
                d.data(),
                defaultExitType: 'transferred',
                defaultYear: y,
              ),
            );
          }
        }

        List<ExitedLearnerRecord> nextGrad;
        List<ExitedLearnerRecord> nextTrans;
        if (cleanYear == null) {
          nextGrad = gradFetched;
          nextTrans = transFetched;
        } else {
          nextGrad = [
            ...state.graduatedLearners.where((g) => g.exitYear != cleanYear),
            ...gradFetched,
          ];
          nextTrans = [
            ...state.transferredLearners.where((t) => t.exitYear != cleanYear),
            ...transFetched,
          ];
        }
        nextGrad.sort((a, b) => b.exitedAt.compareTo(a.exitedAt));
        nextTrans.sort((a, b) => b.exitedAt.compareTo(a.exitedAt));

        state = state.copyWith(
          graduatedLearners: nextGrad,
          transferredLearners: nextTrans,
        );
      },
    );
  }

  Future<void> ensureLessonPlansLoaded({
    String? classroomId,
    String? academicYear,
    bool forceRefresh = false,
  }) {
    if (_currentUser?.role == PortalRole.parent) {
      return Future.value();
    }
    final targetYear =
        normalizeAcademicYear(academicYear ?? state.activeAcademicYear);
    final cleanClass =
        (classroomId != null && classroomId.isNotEmpty && classroomId != 'ALL')
            ? classroomId
            : null;
    final scope = _scopeKey('lessons', cleanClass, targetYear);
    final allScope = _scopeKey('lessons', null, targetYear);
    return _loadScope(
      scope: scope,
      allScope: allScope,
      forceRefresh: forceRefresh,
      loader: (db) async {
        if (cleanClass == null) {
          final snaps = await Future.wait([
            db.collection('lessons_by_year').doc(targetYear).collection('entries').get(),
            db.collection('lesson_plans').get(),
          ]);
          if (!mounted) return;
          final yearPlans = snaps[0].docs.map((d) {
            final lp = LessonPlanEntity.fromMap(d.id, d.data());
            return lp.academicYear == null
                ? lp.copyWith(academicYear: targetYear)
                : lp;
          }).toList();
          final legacyPlans = snaps[1]
              .docs
              .map((d) => LessonPlanEntity.fromMap(d.id, d.data()))
              .where((lp) => lp.effectiveAcademicYear == targetYear)
              .toList();
          final combined = _dedupeByKey(yearPlans, legacyPlans, (lp) => lp.id);
          final nextPlans = _replaceYearSlice(
            state.lessonPlans,
            combined,
            targetYear,
            (lp) => lp.effectiveAcademicYear,
            (lp) => lp.id,
          )..sort((a, b) => b.scheduledDate.compareTo(a.scheduledDate));
          state = state.copyWith(lessonPlans: nextPlans);
          return;
        }
        final snaps = await Future.wait([
          db
              .collection('lessons_by_year')
              .doc(targetYear)
              .collection('entries')
              .where('classroomId', isEqualTo: cleanClass)
              .get(),
          db
              .collection('lesson_plans')
              .where('classroomId', isEqualTo: cleanClass)
              .get(),
        ]);
        if (!mounted) return;
        final yearFetched = snaps[0].docs.map((d) {
          final lp = LessonPlanEntity.fromMap(d.id, d.data());
          return lp.academicYear == null
              ? lp.copyWith(academicYear: targetYear)
              : lp;
        }).toList();
        final legacyFetched = snaps[1]
            .docs
            .map((d) => LessonPlanEntity.fromMap(d.id, d.data()))
            .where((lp) => lp.effectiveAcademicYear == targetYear)
            .toList();
        final fetched = _dedupeByKey(yearFetched, legacyFetched, (lp) => lp.id);
        final nextPlans = _replaceYearSlice(
          state.lessonPlans,
          fetched,
          targetYear,
          (lp) => lp.effectiveAcademicYear,
          (lp) => lp.id,
          removeFromExistingWhere: (lp) => lp.classroomId == cleanClass,
        )..sort((a, b) => b.scheduledDate.compareTo(a.scheduledDate));
        state = state.copyWith(lessonPlans: nextPlans);
      },
    );
  }

  Future<void> ensureAssessmentsLoaded({
    String? classroomId,
    List<String>? learnerIds,
    String? academicYear,
    bool forceRefresh = false,
  }) {
    if (_currentUser?.role == PortalRole.parent) {
      return Future.value();
    }
    final targetYear =
        normalizeAcademicYear(academicYear ?? state.activeAcademicYear);
    final allScope = _scopeKey('assessments', null, targetYear);
    final explicitIds = learnerIds
        ?.where((id) => id.trim().isNotEmpty)
        .toSet()
        .toList();
    if (explicitIds != null && explicitIds.isNotEmpty) {
      final scope = explicitIds.length == 1
          ? 'assessments:$targetYear:learner:${explicitIds.first}'
          : 'assessments:$targetYear:learners';
      return _loadScope(
        scope: scope,
        allScope: allScope,
        forceRefresh: forceRefresh,
        loader: (db) async {
          final chunks = _chunksOf10(explicitIds);
          final yearSnaps = await Future.wait(
            chunks.map(
              (chunk) => db
                  .collection('assessments_by_year')
                  .doc(targetYear)
                  .collection('entries')
                  .where('learnerId', whereIn: chunk)
                  .get(),
            ),
          );
          final legacySnaps = await Future.wait(
            chunks.map(
              (chunk) => db
                  .collection('assessment_entries')
                  .where('learnerId', whereIn: chunk)
                  .get(),
            ),
          );
          if (!mounted) return;
          final yearFetched = yearSnaps.expand((s) => s.docs).map((d) {
            final a = AssessmentEntryEntity.fromMap(d.id, d.data());
            return a.academicYear == null
                ? a.copyWith(academicYear: targetYear)
                : a;
          }).toList();
          final legacyFetched = legacySnaps
              .expand((s) => s.docs)
              .map((d) => AssessmentEntryEntity.fromMap(d.id, d.data()))
              .where((a) => a.effectiveAcademicYear == targetYear)
              .toList();
          final fetched = _dedupeByKey(yearFetched, legacyFetched, (a) => a.id);
          final nextAssessments = _replaceYearSlice(
            state.assessments,
            fetched,
            targetYear,
            (a) => a.effectiveAcademicYear,
            (a) => a.id,
            removeFromExistingWhere: (a) => explicitIds.contains(a.learnerId),
          )..sort((a, b) => b.date.compareTo(a.date));
          state = state.copyWith(assessments: nextAssessments);
        },
      );
    }

    final cleanClass =
        (classroomId != null && classroomId.isNotEmpty && classroomId != 'ALL')
            ? classroomId
            : null;
    final scope = _scopeKey('assessments', cleanClass, targetYear);
    return _loadScope(
      scope: scope,
      allScope: allScope,
      forceRefresh: forceRefresh,
      loader: (db) async {
        if (cleanClass == null) {
          final snaps = await Future.wait([
            db
                .collection('assessments_by_year')
                .doc(targetYear)
                .collection('entries')
                .get(),
            db.collection('assessment_entries').get(),
          ]);
          if (!mounted) return;
          final yearItems = snaps[0].docs.map((d) {
            final a = AssessmentEntryEntity.fromMap(d.id, d.data());
            return a.academicYear == null
                ? a.copyWith(academicYear: targetYear)
                : a;
          }).toList();
          final legacyItems = snaps[1]
              .docs
              .map((d) => AssessmentEntryEntity.fromMap(d.id, d.data()))
              .where((a) => a.effectiveAcademicYear == targetYear)
              .toList();
          final combined = _dedupeByKey(yearItems, legacyItems, (a) => a.id);
          final nextAssessments = _replaceYearSlice(
            state.assessments,
            combined,
            targetYear,
            (a) => a.effectiveAcademicYear,
            (a) => a.id,
          )..sort((a, b) => b.date.compareTo(a.date));
          state = state.copyWith(assessments: nextAssessments);
          return;
        }

        await ensureLearnersLoaded(classroomId: cleanClass);
        final classLearnerIds = state.learners
            .where((l) => l.classroomId == cleanClass)
            .map((l) => l.id)
            .toList();
        if (classLearnerIds.isEmpty) {
          return;
        }

        if (classLearnerIds.length <= 30) {
          final chunks = _chunksOf10(classLearnerIds);
          final yearSnaps = await Future.wait(
            chunks.map(
              (chunk) => db
                  .collection('assessments_by_year')
                  .doc(targetYear)
                  .collection('entries')
                  .where('learnerId', whereIn: chunk)
                  .get(),
            ),
          );
          final legacySnaps = await Future.wait(
            chunks.map(
              (chunk) => db
                  .collection('assessment_entries')
                  .where('learnerId', whereIn: chunk)
                  .get(),
            ),
          );
          if (!mounted) return;
          final idSet = classLearnerIds.toSet();
          final yearFetched = yearSnaps.expand((s) => s.docs).map((d) {
            final a = AssessmentEntryEntity.fromMap(d.id, d.data());
            return a.academicYear == null
                ? a.copyWith(academicYear: targetYear)
                : a;
          }).toList();
          final legacyFetched = legacySnaps
              .expand((s) => s.docs)
              .map((d) => AssessmentEntryEntity.fromMap(d.id, d.data()))
              .where((a) => a.effectiveAcademicYear == targetYear)
              .toList();
          final fetched = _dedupeByKey(yearFetched, legacyFetched, (a) => a.id);
          final nextAssessments = _replaceYearSlice(
            state.assessments,
            fetched,
            targetYear,
            (a) => a.effectiveAcademicYear,
            (a) => a.id,
            removeFromExistingWhere: (a) => idSet.contains(a.learnerId),
          )..sort((a, b) => b.date.compareTo(a.date));
          state = state.copyWith(assessments: nextAssessments);
        } else {
          final snaps = await Future.wait([
            db
                .collection('assessments_by_year')
                .doc(targetYear)
                .collection('entries')
                .get(),
            db.collection('assessment_entries').get(),
          ]);
          if (!mounted) return;
          final yearItems = snaps[0].docs.map((d) {
            final a = AssessmentEntryEntity.fromMap(d.id, d.data());
            return a.academicYear == null
                ? a.copyWith(academicYear: targetYear)
                : a;
          }).toList();
          final legacyItems = snaps[1]
              .docs
              .map((d) => AssessmentEntryEntity.fromMap(d.id, d.data()))
              .where((a) => a.effectiveAcademicYear == targetYear)
              .toList();
          final combined = _dedupeByKey(yearItems, legacyItems, (a) => a.id);
          final nextAssessments = _replaceYearSlice(
            state.assessments,
            combined,
            targetYear,
            (a) => a.effectiveAcademicYear,
            (a) => a.id,
          )..sort((a, b) => b.date.compareTo(a.date));
          state = state.copyWith(
            assessments: nextAssessments,
            loadedScopes: {...state.loadedScopes, allScope},
            lastSyncByScope: {
              ...state.lastSyncByScope,
              allScope: DateTime.now(),
            },
          );
        }
      },
    );
  }

  Future<void> ensureTimetableLoaded({
    String? classroomId,
    String? academicYear,
    bool forceRefresh = false,
  }) {
    final targetYear =
        normalizeAcademicYear(academicYear ?? state.activeAcademicYear);
    final cleanClass =
        (classroomId != null && classroomId.isNotEmpty && classroomId != 'ALL')
            ? classroomId
            : null;
    final scope = _scopeKey('timetable', cleanClass, targetYear);
    final allScope = _scopeKey('timetable', null, targetYear);
    return _loadScope(
      scope: scope,
      allScope: allScope,
      forceRefresh: forceRefresh,
      loader: (db) async {
        if (cleanClass == null) {
          final snaps = await Future.wait([
            db
                .collection('timetable_by_year')
                .doc(targetYear)
                .collection('entries')
                .get(),
            db.collection('timetable_slots').get(),
          ]);
          if (!mounted) return;
          final yearSlots = snaps[0].docs.map((d) {
            final s = TimetableSlotEntity.fromMap(d.id, d.data());
            return s.academicYear == null ? s.copyWith(academicYear: targetYear) : s;
          }).toList();
          final legacySlots = snaps[1]
              .docs
              .map((d) => TimetableSlotEntity.fromMap(d.id, d.data()))
              .where((s) => s.effectiveAcademicYear == targetYear)
              .toList();
          final combined = _dedupeByKey(yearSlots, legacySlots, (s) => s.id);
          state = state.copyWith(
            timetableSlots: _replaceYearSlice(
              state.timetableSlots,
              combined,
              targetYear,
              (s) => s.effectiveAcademicYear,
              (s) => s.id,
            ),
          );
          return;
        }
        final snaps = await Future.wait([
          db
              .collection('timetable_by_year')
              .doc(targetYear)
              .collection('entries')
              .where('classroomId', isEqualTo: cleanClass)
              .get(),
          db
              .collection('timetable_slots')
              .where('classroomId', isEqualTo: cleanClass)
              .get(),
        ]);
        if (!mounted) return;
        final yearFetched = snaps[0].docs.map((d) {
          final s = TimetableSlotEntity.fromMap(d.id, d.data());
          return s.academicYear == null ? s.copyWith(academicYear: targetYear) : s;
        }).toList();
        final legacyFetched = snaps[1]
            .docs
            .map((d) => TimetableSlotEntity.fromMap(d.id, d.data()))
            .where((s) => s.effectiveAcademicYear == targetYear)
            .toList();
        final fetched = _dedupeByKey(yearFetched, legacyFetched, (s) => s.id);
        state = state.copyWith(
          timetableSlots: _replaceYearSlice(
            state.timetableSlots,
            fetched,
            targetYear,
            (s) => s.effectiveAcademicYear,
            (s) => s.id,
            removeFromExistingWhere: (s) => s.classroomId == cleanClass,
          ),
        );
      },
    );
  }

  Future<void> ensureDiaryLoaded({
    String? classroomId,
    String? academicYear,
    bool forceRefresh = false,
  }) {
    if (_currentUser?.role == PortalRole.parent) {
      return Future.value();
    }
    final targetYear =
        normalizeAcademicYear(academicYear ?? state.activeAcademicYear);
    final cleanClass =
        (classroomId != null && classroomId.isNotEmpty && classroomId != 'ALL')
            ? classroomId
            : null;
    final scope = _scopeKey('diary', cleanClass, targetYear);
    final allScope = _scopeKey('diary', null, targetYear);
    return _loadScope(
      scope: scope,
      allScope: allScope,
      forceRefresh: forceRefresh,
      loader: (db) async {
        if (cleanClass == null) {
          final snaps = await Future.wait([
            _applyHistoryCutoff(
              db.collection('diary_by_year').doc(targetYear).collection('entries'),
            ).get(),
            _historyQuery(db, 'diary_entries').get(),
          ]);
          if (!mounted) return;
          final yearEntries = snaps[0].docs.map((d) {
            final e = DiaryEntryEntity.fromMap(d.id, d.data());
            return e.academicYear == null ? e.copyWith(academicYear: targetYear) : e;
          }).toList();
          final legacyEntries = snaps[1]
              .docs
              .map((d) => DiaryEntryEntity.fromMap(d.id, d.data()))
              .where((e) => e.effectiveAcademicYear == targetYear)
              .toList();
          final combined = _dedupeByKey(yearEntries, legacyEntries, (e) => e.id);
          final nextEntries = _replaceYearSlice(
            state.diaryEntries,
            combined,
            targetYear,
            (e) => e.effectiveAcademicYear,
            (e) => e.id,
          )..sort((a, b) => b.date.compareTo(a.date));
          state = state.copyWith(diaryEntries: nextEntries);
          return;
        }
        final snaps = await Future.wait([
          db
              .collection('diary_by_year')
              .doc(targetYear)
              .collection('entries')
              .where('classroomId', isEqualTo: cleanClass)
              .get(),
          db
              .collection('diary_entries')
              .where('classroomId', isEqualTo: cleanClass)
              .get(),
        ]);
        if (!mounted) return;
        final cutoff = _historyDays > 0
            ? DateTime.now()
                .subtract(const Duration(days: _historyDays))
                .toIso8601String()
                .substring(0, 10)
            : null;
        final yearFetched = snaps[0].docs.map((d) {
          final e = DiaryEntryEntity.fromMap(d.id, d.data());
          return e.academicYear == null ? e.copyWith(academicYear: targetYear) : e;
        }).where((e) => cutoff == null || e.date.compareTo(cutoff) >= 0).toList();
        final legacyFetched = snaps[1]
            .docs
            .map((d) => DiaryEntryEntity.fromMap(d.id, d.data()))
            .where((e) =>
                e.effectiveAcademicYear == targetYear &&
                (cutoff == null || e.date.compareTo(cutoff) >= 0))
            .toList();
        final fetched = _dedupeByKey(yearFetched, legacyFetched, (e) => e.id);
        final nextEntries = _replaceYearSlice(
          state.diaryEntries,
          fetched,
          targetYear,
          (e) => e.effectiveAcademicYear,
          (e) => e.id,
          removeFromExistingWhere: (e) => e.classroomId == cleanClass,
        )..sort((a, b) => b.date.compareTo(a.date));
        state = state.copyWith(diaryEntries: nextEntries);
      },
    );
  }

  Future<void> ensureAttendanceLoaded({
    String? classroomId,
    String? academicYear,
    bool forceRefresh = false,
  }) {
    if (_currentUser?.role == PortalRole.parent) {
      return Future.value();
    }
    final targetYear =
        normalizeAcademicYear(academicYear ?? state.activeAcademicYear);
    final cleanClass =
        (classroomId != null && classroomId.isNotEmpty && classroomId != 'ALL')
            ? classroomId
            : null;
    final scope = _scopeKey('attendance', cleanClass, targetYear);
    final allScope = _scopeKey('attendance', null, targetYear);
    return _loadScope(
      scope: scope,
      allScope: allScope,
      forceRefresh: forceRefresh,
      loader: (db) async {
        if (cleanClass == null) {
          final snaps = await Future.wait([
            _applyHistoryCutoff(
              db
                  .collection('attendance_by_year')
                  .doc(targetYear)
                  .collection('entries'),
            ).get(),
            _historyQuery(db, 'attendance_records').get(),
          ]);
          if (!mounted) return;
          final yearItems = snaps[0].docs.map((d) {
            final r = AttendanceRecordEntity.fromMap(d.id, d.data());
            return r.academicYear == null ? r.copyWith(academicYear: targetYear) : r;
          }).toList();
          final legacyItems = snaps[1]
              .docs
              .map((d) => AttendanceRecordEntity.fromMap(d.id, d.data()))
              .where((r) => r.effectiveAcademicYear == targetYear)
              .toList();
          final combined = _dedupeByKey(
            yearItems,
            legacyItems,
            (r) => '${r.learnerId}_${r.date}',
          );
          final nextRecords = _replaceYearSlice(
            state.attendanceRecords,
            combined,
            targetYear,
            (r) => r.effectiveAcademicYear,
            (r) => '${r.learnerId}_${r.date}',
          )..sort((a, b) => b.date.compareTo(a.date));
          state = state.copyWith(attendanceRecords: nextRecords);
          return;
        }
        final snaps = await Future.wait([
          db
              .collection('attendance_by_year')
              .doc(targetYear)
              .collection('entries')
              .where('classroomId', isEqualTo: cleanClass)
              .get(),
          db
              .collection('attendance_records')
              .where('classroomId', isEqualTo: cleanClass)
              .get(),
        ]);
        if (!mounted) return;
        final cutoff = _historyDays > 0
            ? DateTime.now()
                .subtract(const Duration(days: _historyDays))
                .toIso8601String()
                .substring(0, 10)
            : null;
        final yearFetched = snaps[0].docs.map((d) {
          final r = AttendanceRecordEntity.fromMap(d.id, d.data());
          return r.academicYear == null ? r.copyWith(academicYear: targetYear) : r;
        }).where((e) => cutoff == null || e.date.compareTo(cutoff) >= 0).toList();
        final legacyFetched = snaps[1]
            .docs
            .map((d) => AttendanceRecordEntity.fromMap(d.id, d.data()))
            .where((e) =>
                e.effectiveAcademicYear == targetYear &&
                (cutoff == null || e.date.compareTo(cutoff) >= 0))
            .toList();
        final fetched = _dedupeByKey(
          yearFetched,
          legacyFetched,
          (r) => '${r.learnerId}_${r.date}',
        );
        final nextRecords = _replaceYearSlice(
          state.attendanceRecords,
          fetched,
          targetYear,
          (r) => r.effectiveAcademicYear,
          (r) => '${r.learnerId}_${r.date}',
          removeFromExistingWhere: (e) => e.classroomId == cleanClass,
        )..sort((a, b) => b.date.compareTo(a.date));
        state = state.copyWith(attendanceRecords: nextRecords);
      },
    );
  }

  Future<void> ensureAuditLogsLoaded({
    String? academicYear,
    bool forceRefresh = false,
  }) {
    if (_currentUser?.role == PortalRole.parent) {
      return Future.value();
    }
    final targetYear =
        normalizeAcademicYear(academicYear ?? state.activeAcademicYear);
    return _loadScope(
      scope: 'audit_logs:$targetYear',
      forceRefresh: forceRefresh,
      loader: (db) async {
        final snaps = await Future.wait([
          db
              .collection('audits')
              .doc(targetYear)
              .collection('entries')
              .orderBy('timestamp', descending: true)
              .limit(200)
              .get(),
          db
              .collection('audit_logs')
              .orderBy('timestamp', descending: true)
              .limit(120)
              .get(),
        ]);
        if (!mounted) return;
        final yearLogs = snaps[0].docs.map((d) {
          final log = AuditLogEntry.fromMap(d.id, d.data());
          return log.academicYear == null
              ? log.copyWith(academicYear: targetYear)
              : log;
        }).toList();
        final legacyLogs = snaps[1]
            .docs
            .map((d) => AuditLogEntry.fromMap(d.id, d.data()))
            .where((log) => log.effectiveAcademicYear == targetYear)
            .toList();
        final combined = _dedupeByKey(yearLogs, legacyLogs, (l) => l.id);
        final nextLogs = _replaceYearSlice(
          state.auditLogs,
          combined,
          targetYear,
          (l) => l.effectiveAcademicYear,
          (l) => l.id,
        )..sort((a, b) => b.timestamp.compareTo(a.timestamp));
        state = state.copyWith(auditLogs: nextLogs);
      },
    );
  }

  Future<void> ensureArchivesLoaded({bool forceRefresh = false}) {
    if (_currentUser?.role != PortalRole.admin) {
      return Future.value();
    }
    return _loadScope(
      scope: 'archives',
      forceRefresh: forceRefresh,
      loader: (db) async {
        final snaps = await Future.wait([
          db.collection('archived_subjects').get(),
          db.collection('archived_classrooms').get(),
          db.collection('archived_teachers').get(),
          db.collection('archived_learners').get(),
          db.collection('archived_locations').get(),
        ]);
        if (!mounted) return;

        final subj = snaps[0]
            .docs
            .map(
              (d) => ArchivedRecord.fromArchiveMap<SubjectEntity>(
                d.id,
                d.data(),
                defaultSourceCollection: 'subjects',
                entityFromMap: SubjectEntity.fromMap,
              ),
            )
            .toList()
          ..sort((a, b) => b.archivedAt.compareTo(a.archivedAt));
        final cls = snaps[1]
            .docs
            .map(
              (d) => ArchivedRecord.fromArchiveMap<ClassroomEntity>(
                d.id,
                d.data(),
                defaultSourceCollection: 'classrooms',
                entityFromMap: ClassroomEntity.fromMap,
              ),
            )
            .toList()
          ..sort((a, b) => b.archivedAt.compareTo(a.archivedAt));
        final tch = snaps[2]
            .docs
            .map(
              (d) => ArchivedRecord.fromArchiveMap<TeacherEntity>(
                d.id,
                d.data(),
                defaultSourceCollection: 'teachers',
                entityFromMap: TeacherEntity.fromMap,
              ),
            )
            .toList()
          ..sort((a, b) => b.archivedAt.compareTo(a.archivedAt));
        final lrn = snaps[3]
            .docs
            .map(
              (d) => ArchivedRecord.fromArchiveMap<LearnerEntity>(
                d.id,
                d.data(),
                defaultSourceCollection: 'learners',
                entityFromMap: LearnerEntity.fromMap,
              ),
            )
            .toList()
          ..sort((a, b) => b.archivedAt.compareTo(a.archivedAt));
        final loc = snaps[4]
            .docs
            .map(
              (d) => ArchivedRecord.fromArchiveMap<LocationEntity>(
                d.id,
                d.data(),
                defaultSourceCollection: 'locations',
                entityFromMap: LocationEntity.fromMap,
              ),
            )
            .toList()
          ..sort((a, b) => b.archivedAt.compareTo(a.archivedAt));

        state = state.copyWith(
          archivedSubjects: subj,
          archivedClassrooms: cls,
          archivedTeachers: tch,
          archivedLearners: lrn,
          archivedLocations: loc,
        );
      },
    );
  }

  /// Loads all chronological modules for a specific academic year once on demand.
  Future<void> ensureYearWorkspaceLoaded(
    String academicYear, {
    bool forceRefresh = false,
  }) {
    final targetYear = normalizeAcademicYear(academicYear);
    if (_currentUser?.role == PortalRole.parent) {
      return Future.wait([
        ensureSchemesLoaded(academicYear: targetYear, forceRefresh: forceRefresh),
        ensureTimetableLoaded(academicYear: targetYear, forceRefresh: forceRefresh),
        ensureEventsForYearLoaded(
          academicYear: targetYear,
          forceRefresh: forceRefresh,
        ),
      ]);
    }
    return _loadScope(
      scope: 'workspace:$targetYear:ALL',
      forceRefresh: forceRefresh,
      loader: (_) async {
        await Future.wait([
          ensureEventsForYearLoaded(
            academicYear: targetYear,
            forceRefresh: forceRefresh,
          ),
          ensureSchemesLoaded(
            academicYear: targetYear,
            forceRefresh: forceRefresh,
          ),
          ensureLessonPlansLoaded(
            academicYear: targetYear,
            forceRefresh: forceRefresh,
          ),
          ensureAssessmentsLoaded(
            academicYear: targetYear,
            forceRefresh: forceRefresh,
          ),
          ensureTimetableLoaded(
            academicYear: targetYear,
            forceRefresh: forceRefresh,
          ),
          ensureDiaryLoaded(
            academicYear: targetYear,
            forceRefresh: forceRefresh,
          ),
          ensureAttendanceLoaded(
            academicYear: targetYear,
            forceRefresh: forceRefresh,
          ),
          ensureAuditLogsLoaded(
            academicYear: targetYear,
            forceRefresh: forceRefresh,
          ),
        ]);
      },
    );
  }

  /// Loads school-wide operational data once on demand for dashboards & analytics.
  Future<void> ensureWorkspaceAllLoaded({bool forceRefresh = false}) {
    final targetYear = normalizeAcademicYear(state.activeAcademicYear);
    if (_currentUser?.role == PortalRole.parent) {
      return Future.wait([
        ensureCatalogLoaded(forceRefresh: forceRefresh),
        ensureSchemesLoaded(academicYear: targetYear, forceRefresh: forceRefresh),
        ensureTimetableLoaded(academicYear: targetYear, forceRefresh: forceRefresh),
        ensureEventsForYearLoaded(
          academicYear: targetYear,
          forceRefresh: forceRefresh,
        ),
      ]);
    }
    return _loadScope(
      scope: 'workspace:$targetYear:ALL',
      forceRefresh: forceRefresh,
      loader: (_) async {
        await Future.wait([
          ensureCatalogLoaded(forceRefresh: forceRefresh),
          ensureLearnersLoaded(forceRefresh: forceRefresh),
          ensureYearWorkspaceLoaded(
            targetYear,
            forceRefresh: forceRefresh,
          ),
        ]);
      },
    );
  }

  void _cancelSubscriptions() {
    for (final sub in _subscriptions) {
      sub.cancel();
    }
    _subscriptions.clear();
  }

  @override
  void dispose() {
    _cancelSubscriptions();
    super.dispose();
  }

  /// Idempotent one-click Admin seed script writing initial demo data to Firestore.
  Future<int> seedFirestoreDemoData() async {
    final seed = initialSchoolEcsState;
    if (!useFirestore || _db == null) {
      state = seed;
      return 0;
    }

    final ops = <({DocumentReference<Map<String, dynamic>> ref, Map<String, dynamic> data, bool merge})>[];
    final touchedYearRoots = <String, Set<String>>{};

    void pushCatalog<T>(
      String col,
      Iterable<T> items,
      String Function(T) idOf,
      Map<String, dynamic> Function(T) mapOf,
    ) {
      for (final item in items) {
        ops.add((
          ref: _db.collection(col).doc(idOf(item)),
          data: mapOf(item),
          merge: false,
        ));
      }
    }

    void pushByYear<T>(
      String rootCol,
      String subCol,
      Iterable<T> items,
      String Function(T) yearOf,
      String Function(T) idOf,
      Map<String, dynamic> Function(T) mapOf,
    ) {
      for (final item in items) {
        final yr = yearOf(item);
        touchedYearRoots.putIfAbsent(rootCol, () => {}).add(yr);
        ops.add((
          ref: _db.collection(rootCol).doc(yr).collection(subCol).doc(idOf(item)),
          data: mapOf(item),
          merge: false,
        ));
      }
    }

    pushCatalog('academic_years', seed.academicYears, (x) => x.year, (x) => x.toMap());
    pushCatalog('subjects', seed.subjects, (x) => x.id, (x) => x.toMap());
    pushCatalog('classrooms', seed.classrooms, (x) => x.id, (x) => x.toMap());
    pushCatalog('locations', seed.locations, (x) => x.id, (x) => x.toMap());
    pushCatalog('teachers', seed.teachers, (x) => x.id, (x) => x.toMap());
    pushCatalog('learners', seed.learners, (x) => x.id, (x) => x.toMap());
    pushCatalog('component_schemas', seed.dynamicFields, (x) => x.id, (x) => x.toMap());
    pushCatalog('page_widgets', seed.pageWidgets, (x) => x.id.key, (x) => x.toMap());
    pushCatalog('schedule_days', seed.scheduleDays, (x) => x.id, (x) => x.toMap());

    pushByYear('schemes_by_year', 'strands', seed.strands, (x) => x.effectiveAcademicYear, (x) => x.id, (x) => x.toMap());
    pushByYear('schemes_by_year', 'substrands', seed.substrands, (x) => x.effectiveAcademicYear, (x) => x.id, (x) => x.toMap());
    pushByYear('diary_by_year', 'entries', seed.diaryEntries, (x) => x.effectiveAcademicYear, (x) => x.id, (x) => x.toMap());
    pushByYear('assessments_by_year', 'entries', seed.assessments, (x) => x.effectiveAcademicYear, (x) => x.id, (x) => x.toMap());
    pushByYear('lessons_by_year', 'entries', seed.lessonPlans, (x) => x.effectiveAcademicYear, (x) => x.id, (x) => x.toMap());
    pushByYear('timetable_by_year', 'entries', seed.timetableSlots, (x) => x.effectiveAcademicYear, (x) => x.id, (x) => x.toMap());
    pushByYear(
      'attendance_by_year',
      'entries',
      seed.attendanceRecords,
      (x) => x.effectiveAcademicYear,
      (x) => '${x.learnerId}_${x.date}',
      (x) => x.toMap(),
    );
    pushByYear('events_by_year', 'entries', seed.schoolEvents, (x) => x.effectiveAcademicYear, (x) => x.id, (x) => x.toMap());
    pushByYear('audits', 'entries', seed.auditLogs, (x) => x.effectiveAcademicYear, (x) => x.id, (x) => x.toMap());

    for (final root in touchedYearRoots.entries) {
      for (final yr in root.value) {
        ops.add((
          ref: _db.collection(root.key).doc(yr),
          data: _yearDocPayload(yr),
          merge: true,
        ));
      }
    }

    await _writeFirestore((db) async {
      const chunkSize = 350;
      for (var i = 0; i < ops.length; i += chunkSize) {
        final batch = db.batch();
        final end = (i + chunkSize) > ops.length ? ops.length : i + chunkSize;
        for (var j = i; j < end; j++) {
          final op = ops[j];
          if (op.merge) {
            batch.set(op.ref, op.data, SetOptions(merge: true));
          } else {
            batch.set(op.ref, op.data);
          }
        }
        await batch.commit();
      }
    });

    final now = DateTime.now();
    final seededYears = seed.academicYears.map((y) => y.year).toSet();
    final allScopes = {
      'catalog',
      'learners:ALL',
      for (final y in seededYears) ...[
        'schemes:$y:ALL',
        'lessons:$y:ALL',
        'assessments:$y:ALL',
        'timetable:$y:ALL',
        'diary:$y:ALL',
        'attendance:$y:ALL',
        'events:$y',
        'audit_logs:$y',
        'workspace:$y:ALL',
      ],
    };
    state = seed.copyWith(
      isLiveSynced: true,
      loadedScopes: {...state.loadedScopes, ...allScopes},
      lastSyncByScope: {
        ...state.lastSyncByScope,
        for (final s in allScopes) s: now,
      },
    );
    return ops.length;
  }

  Future<void> upsertSchoolEvent(SchoolEventEntity event) async {
    final role = _currentUser?.role ?? PortalRole.admin;
    if (role == PortalRole.parent) {
      throw StateError('Parents have read-only calendar access.');
    }
    final cleanClassroomId =
        (event.classroomId?.trim().isNotEmpty ?? false)
            ? event.classroomId!.trim()
            : null;
    final existingEvent =
        state.schoolEvents.where((e) => e.id == event.id).firstOrNull;
    if (role == PortalRole.teacher) {
      if (cleanClassroomId == null) {
        throw StateError('Teachers can only add or edit class-scoped events.');
      }
      if (existingEvent != null &&
          (existingEvent.classroomId?.trim().isEmpty ?? true)) {
        throw StateError('Only admins can edit school-wide events.');
      }
    }

    final targetYear = _resolveYear(
      explicitYear: event.academicYear,
      isoDate: event.date,
    );
    final resolvedGrade = event.gradeLevel ?? _gradeForClassroom(cleanClassroomId);
    final normalizedEvent = event.copyWith(
      classroomId: cleanClassroomId,
      clearClassroom: cleanClassroomId == null,
      academicYear: targetYear,
      gradeLevel: resolvedGrade,
    );
    final oldYear = existingEvent?.effectiveAcademicYear;
    final exists = existingEvent != null;
    final nextList = exists
        ? state.schoolEvents
            .map((e) => e.id == normalizedEvent.id ? normalizedEvent : e)
            .toList()
        : [...state.schoolEvents, normalizedEvent];
    nextList.sort((a, b) => a.date.compareTo(b.date));
    state = state.copyWith(schoolEvents: nextList);
    await _writeFirestore((db) {
      final batch = db.batch();
      _touchYearDoc(batch, db, 'events_by_year', targetYear);
      batch.set(
        db
            .collection('events_by_year')
            .doc(targetYear)
            .collection('entries')
            .doc(normalizedEvent.id),
        normalizedEvent.toMap(),
      );
      if (oldYear != null && oldYear != targetYear) {
        batch.delete(
          db
              .collection('events_by_year')
              .doc(oldYear)
              .collection('entries')
              .doc(normalizedEvent.id),
        );
      }
      return batch.commit();
    });
    await _recordAudit(
      action: exists ? 'updated' : 'created',
      entityType: 'school_event',
      entityId: normalizedEvent.id,
      targetLabel: normalizedEvent.title,
      detail:
          '${normalizedEvent.kind.toUpperCase()} on ${normalizedEvent.date}: ${normalizedEvent.description}',
      academicYear: targetYear,
      gradeLevel: resolvedGrade,
      classroomId: normalizedEvent.classroomId,
    );
  }

  Future<void> deleteSchoolEvent(String eventId) async {
    final role = _currentUser?.role ?? PortalRole.admin;
    if (role == PortalRole.parent) {
      throw StateError('Parents have read-only calendar access.');
    }
    final target =
        state.schoolEvents.where((e) => e.id == eventId).firstOrNull;
    if (role == PortalRole.teacher &&
        (target == null || (target.classroomId?.trim().isEmpty ?? true))) {
      throw StateError('Only admins can delete school-wide events.');
    }
    final targetYear = target?.effectiveAcademicYear ??
        normalizeAcademicYear(state.activeAcademicYear);
    state = state.copyWith(
      schoolEvents: state.schoolEvents.where((e) => e.id != eventId).toList(),
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.delete(
        db
            .collection('events_by_year')
            .doc(targetYear)
            .collection('entries')
            .doc(eventId),
      );
      batch.delete(db.collection('school_events').doc(eventId));
      return batch.commit();
    });
    await _recordAudit(
      action: 'deleted',
      entityType: 'school_event',
      entityId: eventId,
      targetLabel: target?.title ?? eventId,
      detail: 'Removed event scheduled on ${target?.date ?? ''}',
      academicYear: targetYear,
      gradeLevel: target?.gradeLevel,
      classroomId: target?.classroomId,
    );
  }

  Future<void> toggleDiaryAcknowledgment(
    String entryId, {
    String? parentComment,
  }) async {
    final current = state.diaryEntries.where((e) => e.id == entryId).firstOrNull;
    if (current == null) {
      return;
    }
    final nextAck = !current.parentAcknowledged;
    final ackStamp = nextAck ? _nowIso() : null;
    final trimmedComment = parentComment?.trim();
    final targetYear = current.effectiveAcademicYear;
    final updatedEntry = current.copyWith(
      parentAcknowledged: nextAck,
      parentComment: nextAck && trimmedComment != null && trimmedComment.isNotEmpty
          ? trimmedComment
          : current.parentComment,
      acknowledgedAt: ackStamp,
      clearAcknowledgedAt: !nextAck,
      academicYear: targetYear,
      gradeLevel: current.gradeLevel ?? _gradeForClassroom(current.classroomId),
    );

    state = state.copyWith(
      diaryEntries: state.diaryEntries
          .map((e) => e.id == entryId ? updatedEntry : e)
          .toList(),
    );
    await _writeFirestore((db) async {
      final payload = {
        'parentAcknowledged': updatedEntry.parentAcknowledged,
        'parentComment': updatedEntry.parentComment,
        'acknowledgedAt': updatedEntry.acknowledgedAt,
        'updatedAt': _nowIso(),
      };
      final yearDoc = db
          .collection('diary_by_year')
          .doc(targetYear)
          .collection('entries')
          .doc(entryId);
      final snap = await yearDoc.get();
      if (snap.exists) {
        await yearDoc.update(payload);
      } else {
        await db.collection('diary_entries').doc(entryId).update(payload);
      }
    });
    final learner = state.findAnyLearnerById(updatedEntry.learnerId);
    final commentSuffix =
        updatedEntry.parentComment != null && updatedEntry.parentComment!.isNotEmpty
            ? ' · Home observation: ${updatedEntry.parentComment}'
            : '';
    await _recordAudit(
      action: updatedEntry.parentAcknowledged ? 'signed' : 'updated',
      entityType: 'diary_entry',
      entityId: entryId,
      targetLabel: '${learner?.name ?? updatedEntry.learnerId} · Diary ${updatedEntry.date}',
      detail: updatedEntry.parentAcknowledged
          ? 'Guardian acknowledged homework: ${updatedEntry.homeworkSummary}$commentSuffix'
          : 'Reopened diary sign-off status',
      academicYear: targetYear,
      gradeLevel: updatedEntry.gradeLevel,
      classroomId: updatedEntry.classroomId,
      learnerId: updatedEntry.learnerId,
    );
  }

  Future<void> addDiaryEntry(DiaryEntryEntity entry) async {
    final targetYear = _resolveYear(
      explicitYear: entry.academicYear,
      isoDate: entry.date,
    );
    final enriched = entry.copyWith(
      academicYear: targetYear,
      gradeLevel: entry.gradeLevel ?? _gradeForClassroom(entry.classroomId),
    );
    state = state.copyWith(diaryEntries: [enriched, ...state.diaryEntries]);
    await _writeFirestore(
      (db) {
        final batch = db.batch();
        _touchYearDoc(batch, db, 'diary_by_year', targetYear);
        batch.set(
          db
              .collection('diary_by_year')
              .doc(targetYear)
              .collection('entries')
              .doc(enriched.id),
          enriched.toMap(),
        );
        return batch.commit();
      },
      offlineFallbackOps: () => [
        OfflineWriteOp(
          id: 'diary_${targetYear}_${enriched.id}',
          collectionPath: 'diary_by_year/$targetYear/entries',
          docId: enriched.id,
          payload: enriched.toMap(),
          yearRootCollection: 'diary_by_year',
          yearId: targetYear,
          label: 'Diary ${enriched.date}',
          queuedAt: _nowIso(),
        ),
      ],
    );
    final learner = state.findAnyLearnerById(enriched.learnerId);
    final teacher =
        state.teachers.where((t) => t.id == enriched.teacherId).firstOrNull;
    await _recordAudit(
      action: 'recorded',
      entityType: 'diary_entry',
      entityId: enriched.id,
      targetLabel: '${learner?.name ?? enriched.learnerId} · Diary ${enriched.date}',
      detail: 'Logged CBE diary by ${teacher?.name ?? enriched.teacherId}: ${enriched.homeworkSummary}',
      academicYear: targetYear,
      gradeLevel: enriched.gradeLevel,
      classroomId: enriched.classroomId,
      teacherId: enriched.teacherId,
      learnerId: enriched.learnerId,
    );
  }

  Future<void> deleteDiaryEntry(String entryId, {String? academicYear}) async {
    final target = state.diaryEntries.where((e) => e.id == entryId).firstOrNull;
    final targetYear = normalizeAcademicYear(
      academicYear ?? target?.effectiveAcademicYear ?? state.activeAcademicYear,
    );
    state = state.copyWith(
      diaryEntries: state.diaryEntries.where((e) => e.id != entryId).toList(),
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.delete(
        db
            .collection('diary_by_year')
            .doc(targetYear)
            .collection('entries')
            .doc(entryId),
      );
      batch.delete(db.collection('diary_entries').doc(entryId));
      return batch.commit();
    });
    if (target != null) {
      final learner = state.findAnyLearnerById(target.learnerId);
      await _recordAudit(
        action: 'deleted',
        entityType: 'diary_entry',
        entityId: entryId,
        targetLabel: '${learner?.name ?? target.learnerId} · Diary ${target.date}',
        detail: 'Removed diary entry: ${target.homeworkSummary}',
        academicYear: targetYear,
        gradeLevel: target.gradeLevel,
        classroomId: target.classroomId,
        teacherId: target.teacherId,
        learnerId: target.learnerId,
      );
    }
  }

  /// Broadcasts one homework/note payload across every learner in a classroom.
  Future<int> broadcastClassroomDiary({
    required String classroomId,
    required String teacherId,
    required String date,
    required String homeworkSummary,
    required String teacherNote,
    required Map<String, dynamic> customFields,
    String? subjectId,
    String? strandId,
    String? substrandId,
    String? coreCompetency,
    String? coreValue,
    String? pciFocus,
    String? cslActivity,
    String? academicYear,
  }) async {
    final learners = state.activeLearners
        .where((l) => l.classroomId == classroomId)
        .toList();
    if (learners.isEmpty) {
      return 0;
    }

    final targetYear = _resolveYear(
      explicitYear: academicYear,
      isoDate: date,
    );
    final gradeLevel = _gradeForClassroom(classroomId);
    final stamp = DateTime.now().millisecondsSinceEpoch;
    final cleanCsl = cslActivity?.trim();
    final generated = [
      for (var i = 0; i < learners.length; i++)
        DiaryEntryEntity(
          id: 'dry_${stamp}_$i',
          learnerId: learners[i].id,
          classroomId: learners[i].classroomId,
          teacherId: teacherId,
          date: date,
          academicYear: targetYear,
          gradeLevel: gradeLevel,
          subjectId: subjectId,
          strandId: strandId,
          substrandId: substrandId,
          coreCompetency: coreCompetency,
          coreValue: coreValue,
          pciFocus: pciFocus,
          homeworkSummary: homeworkSummary.trim(),
          cslActivity: cleanCsl != null && cleanCsl.isNotEmpty ? cleanCsl : null,
          teacherNote: teacherNote.trim(),
          parentAcknowledged: false,
          customFields: Map<String, dynamic>.from(customFields),
        ),
    ];

    state = state.copyWith(diaryEntries: [...generated, ...state.diaryEntries]);
    await _writeFirestore((db) {
      final batch = db.batch();
      _touchYearDoc(batch, db, 'diary_by_year', targetYear);
      for (final entry in generated) {
        batch.set(
          db
              .collection('diary_by_year')
              .doc(targetYear)
              .collection('entries')
              .doc(entry.id),
          entry.toMap(),
        );
      }
      return batch.commit();
    });
    final cls = state.classrooms.where((c) => c.id == classroomId).firstOrNull;
    await _recordAudit(
      action: 'broadcast',
      entityType: 'diary_entry',
      entityId: classroomId,
      targetLabel: '${cls?.name ?? classroomId} · $date',
      detail: 'Broadcast CBE diary (${coreCompetency ?? 'General'}) to ${generated.length} learners: ${homeworkSummary.trim()}',
      academicYear: targetYear,
      gradeLevel: gradeLevel,
      classroomId: classroomId,
      teacherId: teacherId,
    );
    return generated.length;
  }

  Future<UniqueConflict?> addSchemeStrand(SchemeStrandEntity strand) async {
    final targetYear = _resolveYear(explicitYear: strand.academicYear);
    final rawGrade = (strand.gradeLevel ?? '').trim().isNotEmpty
        ? normalizeGradeLevel(strand.gradeLevel!)
        : _gradeForClassroom(strand.classroomId);
    final resolvedGrade =
        (rawGrade != null && rawGrade.isNotEmpty) ? rawGrade : null;
    final enriched = strand.copyWith(
      classroomId: resolvedGrade != null ? '' : strand.classroomId,
      academicYear: targetYear,
      gradeLevel: resolvedGrade,
    );
    final localConflict = UniquenessRegistry.checkSchemeStrand(
      state,
      academicYear: targetYear,
      classroomId: enriched.classroomId,
      subjectId: enriched.subjectId,
      code: enriched.code,
      gradeLevel: resolvedGrade,
      ignoreStrandId: enriched.id,
    );
    if (localConflict != null) {
      return localConflict;
    }
    final lockSpec = UniquenessRegistry.schemeStrandSpec(
      enriched,
      classrooms: state.classrooms,
    );
    final remoteConflict = await _runWithUniqueLock(
      nextLock: lockSpec,
      previousLock: null,
      writeEntities: (tx, db) {
        tx.set(
          db.collection('schemes_by_year').doc(targetYear),
          _yearDocPayload(targetYear),
          SetOptions(merge: true),
        );
        tx.set(
          db
              .collection('schemes_by_year')
              .doc(targetYear)
              .collection('strands')
              .doc(enriched.id),
          enriched.toMap(),
        );
      },
    );
    if (remoteConflict != null) {
      return remoteConflict;
    }
    state = state.copyWith(strands: [...state.strands, enriched]);
    await _recordAudit(
      action: 'created',
      entityType: 'scheme_strand',
      entityId: enriched.id,
      targetLabel: '${enriched.code}: ${enriched.title}',
      detail:
          'Registered grade-shared scheme strand under ${resolvedGrade ?? 'School'} (${enriched.term})',
      academicYear: targetYear,
      gradeLevel: resolvedGrade,
      teacherId: enriched.createdByTeacherId,
    );
    return null;
  }

  Future<UniqueConflict?> updateSchemeStrand(SchemeStrandEntity updated) async {
    final existing =
        state.strands.where((s) => s.id == updated.id).firstOrNull;
    final oldYear = existing?.effectiveAcademicYear ??
        _resolveYear(explicitYear: updated.academicYear);
    final targetYear = _resolveYear(
      explicitYear: updated.academicYear ?? oldYear,
    );
    final rawGrade = (updated.gradeLevel ?? '').trim().isNotEmpty
        ? normalizeGradeLevel(updated.gradeLevel!)
        : (_gradeForClassroom(updated.classroomId) ??
            existing?.resolvedGradeLevel(state.classrooms));
    final resolvedGrade =
        (rawGrade != null && rawGrade.isNotEmpty) ? rawGrade : null;
    final enriched = updated.copyWith(
      classroomId: resolvedGrade != null ? '' : updated.classroomId,
      academicYear: targetYear,
      gradeLevel: resolvedGrade,
    );
    final localConflict = UniquenessRegistry.checkSchemeStrand(
      state,
      academicYear: targetYear,
      classroomId: enriched.classroomId,
      subjectId: enriched.subjectId,
      code: enriched.code,
      gradeLevel: resolvedGrade,
      ignoreStrandId: enriched.id,
    );
    if (localConflict != null) {
      return localConflict;
    }
    final childSubs = state.substrands
        .where((sub) => sub.strandId == enriched.id)
        .map((sub) => sub.copyWith(
              academicYear: targetYear,
              gradeLevel: resolvedGrade,
            ))
        .toList();

    final prevLock = existing == null
        ? null
        : UniquenessRegistry.schemeStrandSpec(
            existing,
            classrooms: state.classrooms,
          );
    final nextLock = UniquenessRegistry.schemeStrandSpec(
      enriched,
      classrooms: state.classrooms,
    );
    final ts = _nowIso();

    final remoteConflict = await _runWithUniqueLock(
      nextLock: nextLock,
      previousLock: prevLock,
      writeEntities: (tx, db) {
        tx.set(
          db.collection('schemes_by_year').doc(targetYear),
          _yearDocPayload(targetYear),
          SetOptions(merge: true),
        );
        tx.set(
          db
              .collection('schemes_by_year')
              .doc(targetYear)
              .collection('strands')
              .doc(enriched.id),
          enriched.toMap(),
        );
        for (final sub in childSubs) {
          tx.set(
            db
                .collection('schemes_by_year')
                .doc(targetYear)
                .collection('substrands')
                .doc(sub.id),
            sub.toMap(),
          );
          final subLock = UniquenessRegistry.schemeSubstrandSpec(
            sub,
            parentStrand: enriched,
            classrooms: state.classrooms,
          );
          if (subLock != null) {
            tx.set(
              db.collection('unique_keys').doc(subLock.keyId),
              subLock.toFirestoreMap(updatedAt: ts, updatedBy: _actorName),
            );
          }
          if (oldYear != targetYear) {
            tx.delete(
              db
                  .collection('schemes_by_year')
                  .doc(oldYear)
                  .collection('substrands')
                  .doc(sub.id),
            );
          }
        }
        if (oldYear != targetYear) {
          tx.delete(
            db
                .collection('schemes_by_year')
                .doc(oldYear)
                .collection('strands')
                .doc(enriched.id),
          );
        }
      },
    );
    if (remoteConflict != null) {
      return remoteConflict;
    }

    final nextStrands = existing != null
        ? state.strands.map((s) => s.id == enriched.id ? enriched : s).toList()
        : [...state.strands, enriched];
    final childById = {for (final sub in childSubs) sub.id: sub};
    final nextSubs = state.substrands
        .map((sub) => childById[sub.id] ?? sub)
        .toList();

    state = state.copyWith(strands: nextStrands, substrands: nextSubs);
    await _recordAudit(
      action: 'updated',
      entityType: 'scheme_strand',
      entityId: enriched.id,
      targetLabel: '${enriched.code}: ${enriched.title}',
      detail:
          'Updated grade-shared scheme strand for ${resolvedGrade ?? 'School'} (${enriched.term})',
      academicYear: targetYear,
      gradeLevel: resolvedGrade,
      teacherId: enriched.createdByTeacherId,
    );
    return null;
  }

  Future<void> deleteSchemeStrand(
    String strandId, {
    String? academicYear,
  }) async {
    final target = state.strands.where((s) => s.id == strandId).firstOrNull;
    final targetYear = normalizeAcademicYear(
      academicYear ?? target?.effectiveAcademicYear ?? state.activeAcademicYear,
    );
    final childSubs =
        state.substrands.where((sub) => sub.strandId == strandId).toList();
    final childIds = childSubs.map((sub) => sub.id).toList();
    final strandLock = target == null
        ? null
        : UniquenessRegistry.schemeStrandSpec(
            target,
            classrooms: state.classrooms,
          );
    final childLocks = childSubs
        .map(
          (sub) => UniquenessRegistry.schemeSubstrandSpec(
            sub,
            parentStrand: target,
            classrooms: state.classrooms,
          ),
        )
        .whereType<UniqueKeyLockSpec>()
        .toList();

    state = state.copyWith(
      strands: state.strands.where((s) => s.id != strandId).toList(),
      substrands: state.substrands.where((sub) => sub.strandId != strandId).toList(),
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.delete(
        db
            .collection('schemes_by_year')
            .doc(targetYear)
            .collection('strands')
            .doc(strandId),
      );
      batch.delete(db.collection('scheme_strands').doc(strandId));
      if (strandLock != null) {
        batch.delete(db.collection('unique_keys').doc(strandLock.keyId));
      }
      for (final subId in childIds) {
        batch.delete(
          db
              .collection('schemes_by_year')
              .doc(targetYear)
              .collection('substrands')
              .doc(subId),
        );
        batch.delete(db.collection('scheme_substrands').doc(subId));
      }
      for (final lock in childLocks) {
        batch.delete(db.collection('unique_keys').doc(lock.keyId));
      }
      return batch.commit();
    });
    await _recordAudit(
      action: 'deleted',
      entityType: 'scheme_strand',
      entityId: strandId,
      targetLabel: target != null ? '${target.code}: ${target.title}' : strandId,
      detail: 'Deleted strand and ${childIds.length} child substrand${childIds.length == 1 ? '' : 's'}',
      academicYear: targetYear,
      gradeLevel: target?.gradeLevel,
      classroomId:
          (target != null && target.classroomId.isNotEmpty) ? target.classroomId : null,
    );
  }

  Future<UniqueConflict?> addSchemeSubstrand(
    SchemeSubstrandEntity substrand,
  ) async {
    final strand =
        state.strands.where((s) => s.id == substrand.strandId).firstOrNull;
    final targetYear = _resolveYear(
      explicitYear: substrand.academicYear ?? strand?.academicYear,
    );
    final resolvedGrade = substrand.gradeLevel ??
        strand?.gradeLevel ??
        _gradeForClassroom(strand?.classroomId);
    final enriched = substrand.copyWith(
      academicYear: targetYear,
      gradeLevel: resolvedGrade,
    );
    final localConflict = UniquenessRegistry.checkSchemeSubstrand(
      state,
      academicYear: targetYear,
      strandId: enriched.strandId,
      subjectId: enriched.subjectId,
      code: enriched.code,
      gradeLevel: resolvedGrade,
      ignoreSubstrandId: enriched.id,
    );
    if (localConflict != null) {
      return localConflict;
    }
    final lockSpec = UniquenessRegistry.schemeSubstrandSpec(
      enriched,
      parentStrand: strand,
      classrooms: state.classrooms,
    );
    final remoteConflict = await _runWithUniqueLock(
      nextLock: lockSpec,
      previousLock: null,
      writeEntities: (tx, db) {
        tx.set(
          db.collection('schemes_by_year').doc(targetYear),
          _yearDocPayload(targetYear),
          SetOptions(merge: true),
        );
        tx.set(
          db
              .collection('schemes_by_year')
              .doc(targetYear)
              .collection('substrands')
              .doc(enriched.id),
          enriched.toMap(),
        );
      },
    );
    if (remoteConflict != null) {
      return remoteConflict;
    }
    state = state.copyWith(substrands: [...state.substrands, enriched]);
    final gradeLabel = resolvedGrade ?? '';
    await _recordAudit(
      action: 'created',
      entityType: 'scheme_substrand',
      entityId: enriched.id,
      targetLabel: '${enriched.code}: ${enriched.title}',
      detail:
          'Added substrand under ${strand?.code ?? enriched.strandId}${gradeLabel.isNotEmpty ? ' ($gradeLabel)' : ''}',
      academicYear: targetYear,
      gradeLevel: resolvedGrade,
      classroomId:
          (strand != null && strand.classroomId.isNotEmpty) ? strand.classroomId : null,
    );
    return null;
  }

  Future<UniqueConflict?> updateSchemeSubstrand(
    SchemeSubstrandEntity updated,
  ) async {
    final existing =
        state.substrands.where((s) => s.id == updated.id).firstOrNull;
    final strand =
        state.strands.where((s) => s.id == updated.strandId).firstOrNull;
    final oldStrand = existing == null
        ? null
        : state.strands.where((s) => s.id == existing.strandId).firstOrNull;
    final oldYear = existing?.effectiveAcademicYear ??
        strand?.effectiveAcademicYear ??
        state.activeAcademicYear;
    final targetYear = _resolveYear(
      explicitYear: updated.academicYear ?? strand?.academicYear ?? oldYear,
    );
    final resolvedGrade = updated.gradeLevel ??
        strand?.gradeLevel ??
        _gradeForClassroom(strand?.classroomId);
    final enriched = updated.copyWith(
      academicYear: targetYear,
      gradeLevel: resolvedGrade,
    );
    final localConflict = UniquenessRegistry.checkSchemeSubstrand(
      state,
      academicYear: targetYear,
      strandId: enriched.strandId,
      subjectId: enriched.subjectId,
      code: enriched.code,
      gradeLevel: resolvedGrade,
      ignoreSubstrandId: enriched.id,
    );
    if (localConflict != null) {
      return localConflict;
    }
    final prevLock = existing == null
        ? null
        : UniquenessRegistry.schemeSubstrandSpec(
            existing,
            parentStrand: oldStrand ?? strand,
            classrooms: state.classrooms,
          );
    final nextLock = UniquenessRegistry.schemeSubstrandSpec(
      enriched,
      parentStrand: strand,
      classrooms: state.classrooms,
    );
    final remoteConflict = await _runWithUniqueLock(
      nextLock: nextLock,
      previousLock: prevLock,
      writeEntities: (tx, db) {
        tx.set(
          db.collection('schemes_by_year').doc(targetYear),
          _yearDocPayload(targetYear),
          SetOptions(merge: true),
        );
        tx.set(
          db
              .collection('schemes_by_year')
              .doc(targetYear)
              .collection('substrands')
              .doc(enriched.id),
          enriched.toMap(),
        );
        if (oldYear != targetYear) {
          tx.delete(
            db
                .collection('schemes_by_year')
                .doc(oldYear)
                .collection('substrands')
                .doc(enriched.id),
          );
        }
      },
    );
    if (remoteConflict != null) {
      return remoteConflict;
    }
    final nextSubs = existing != null
        ? state.substrands
            .map((s) => s.id == enriched.id ? enriched : s)
            .toList()
        : [...state.substrands, enriched];
    state = state.copyWith(substrands: nextSubs);
    await _recordAudit(
      action: 'updated',
      entityType: 'scheme_substrand',
      entityId: enriched.id,
      targetLabel: '${enriched.code}: ${enriched.title}',
      detail: 'Updated substrand (${enriched.targetLessons} target lessons)',
      academicYear: targetYear,
      gradeLevel: resolvedGrade,
      classroomId:
          (strand != null && strand.classroomId.isNotEmpty) ? strand.classroomId : null,
    );
    return null;
  }

  Future<void> updateSubstrandResourcesAndMethods({
    required String substrandId,
    List<String>? learningResources,
    List<String>? assessmentMethods,
  }) async {
    final existing =
        state.substrands.where((s) => s.id == substrandId).firstOrNull;
    if (existing == null) return;
    final nextResources = learningResources != null
        ? canonicalizeLearningResourceTokens(
            state.learningResources,
            learningResources,
          ).canonical
        : existing.learningResources;
    final nextMethods = assessmentMethods != null
        ? canonicalizeAssessmentMethodTokens(
            state.assessmentMethods,
            assessmentMethods,
          ).canonical
        : existing.assessmentMethods;
    await updateSchemeSubstrand(
      existing.copyWith(
        learningResources: nextResources,
        assessmentMethods: nextMethods,
      ),
    );
  }

  Future<void> updateLessonPlanResourcesAndMethods({
    required String lessonPlanId,
    List<String>? learningResources,
    List<String>? assessmentMethods,
  }) async {
    final existing =
        state.lessonPlans.where((lp) => lp.id == lessonPlanId).firstOrNull;
    if (existing == null) return;
    final nextResources = learningResources != null
        ? canonicalizeLearningResourceTokens(
            state.learningResources,
            learningResources,
          ).canonical
        : existing.learningResources;
    final nextMethods = assessmentMethods != null
        ? canonicalizeAssessmentMethodTokens(
            state.assessmentMethods,
            assessmentMethods,
          ).canonical
        : existing.assessmentMethods;
    await updateLessonPlan(
      existing.copyWith(
        learningResources: nextResources,
        assessmentMethods: nextMethods,
      ),
    );
  }

  Future<UniqueConflict?> upsertLearningResource(
    LearningResourceEntity resource,
  ) async {
    final now = _nowIso();
    final normalizedCode = normalizeCatalogCode(resource.code);
    final enriched = resource.copyWith(
      code: normalizedCode.isEmpty
          ? normalizeCatalogCode(resource.id)
          : normalizedCode,
      updatedBy: _actorName,
      updatedAt: now,
    );
    final localConflict = UniquenessRegistry.checkLearningResource(
      state,
      enriched.code,
      ignoreId: enriched.id,
    );
    if (localConflict != null) {
      return localConflict;
    }
    final existing = state.learningResources
        .where((r) => r.id == enriched.id)
        .firstOrNull;
    final prevLock = existing == null
        ? null
        : UniquenessRegistry.learningResourceSpec(existing);
    final nextLock = UniquenessRegistry.learningResourceSpec(enriched);
    final remoteConflict = await _runWithUniqueLock(
      nextLock: nextLock,
      previousLock: prevLock,
      writeEntities: (tx, db) {
        tx.set(
          db.collection('learning_resources').doc(enriched.id),
          enriched.toMap(),
        );
      },
    );
    if (remoteConflict != null) {
      return remoteConflict;
    }
    final exists = existing != null;
    final next = exists
        ? state.learningResources
            .map((r) => r.id == enriched.id ? enriched : r)
            .toList()
        : [...state.learningResources, enriched]
      ..sort((a, b) => a.code.compareTo(b.code));
    state = state.copyWith(learningResources: next);
    await _recordAudit(
      action: exists ? 'updated' : 'created',
      entityType: 'learning_resource',
      entityId: enriched.id,
      targetLabel: '${enriched.code}: ${enriched.name}',
      detail: 'Updated reusable learning resource catalog (${enriched.category})',
    );
    return null;
  }

  Future<void> deleteLearningResource(String resourceId) async {
    final target =
        state.learningResources.where((r) => r.id == resourceId).firstOrNull;
    final lock = target == null
        ? null
        : UniquenessRegistry.learningResourceSpec(target);
    state = state.copyWith(
      learningResources:
          state.learningResources.where((r) => r.id != resourceId).toList(),
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.delete(db.collection('learning_resources').doc(resourceId));
      if (lock != null) {
        batch.delete(db.collection('unique_keys').doc(lock.keyId));
      }
      return batch.commit();
    });
    await _recordAudit(
      action: 'deleted',
      entityType: 'learning_resource',
      entityId: resourceId,
      targetLabel: target != null ? '${target.code}: ${target.name}' : resourceId,
      detail: 'Removed reusable learning resource from school catalog',
    );
  }

  Future<UniqueConflict?> upsertAssessmentMethod(
    AssessmentMethodEntity method,
  ) async {
    final now = _nowIso();
    final normalizedCode = normalizeCatalogCode(method.code);
    final enriched = method.copyWith(
      code: normalizedCode.isEmpty
          ? normalizeCatalogCode(method.id)
          : normalizedCode,
      updatedBy: _actorName,
      updatedAt: now,
    );
    final localConflict = UniquenessRegistry.checkAssessmentMethod(
      state,
      enriched.code,
      ignoreId: enriched.id,
    );
    if (localConflict != null) {
      return localConflict;
    }
    final existing = state.assessmentMethods
        .where((m) => m.id == enriched.id)
        .firstOrNull;
    final prevLock = existing == null
        ? null
        : UniquenessRegistry.assessmentMethodSpec(existing);
    final nextLock = UniquenessRegistry.assessmentMethodSpec(enriched);
    final remoteConflict = await _runWithUniqueLock(
      nextLock: nextLock,
      previousLock: prevLock,
      writeEntities: (tx, db) {
        tx.set(
          db.collection('assessment_methods').doc(enriched.id),
          enriched.toMap(),
        );
      },
    );
    if (remoteConflict != null) {
      return remoteConflict;
    }
    final exists = existing != null;
    final next = exists
        ? state.assessmentMethods
            .map((m) => m.id == enriched.id ? enriched : m)
            .toList()
        : [...state.assessmentMethods, enriched]
      ..sort((a, b) => a.code.compareTo(b.code));
    state = state.copyWith(assessmentMethods: next);
    await _recordAudit(
      action: exists ? 'updated' : 'created',
      entityType: 'assessment_method',
      entityId: enriched.id,
      targetLabel: '${enriched.code}: ${enriched.name}',
      detail: 'Updated reusable assessment method catalog',
    );
    return null;
  }

  Future<void> deleteAssessmentMethod(String methodId) async {
    final target =
        state.assessmentMethods.where((m) => m.id == methodId).firstOrNull;
    final lock = target == null
        ? null
        : UniquenessRegistry.assessmentMethodSpec(target);
    state = state.copyWith(
      assessmentMethods:
          state.assessmentMethods.where((m) => m.id != methodId).toList(),
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.delete(db.collection('assessment_methods').doc(methodId));
      if (lock != null) {
        batch.delete(db.collection('unique_keys').doc(lock.keyId));
      }
      return batch.commit();
    });
    await _recordAudit(
      action: 'deleted',
      entityType: 'assessment_method',
      entityId: methodId,
      targetLabel: target != null ? '${target.code}: ${target.name}' : methodId,
      detail: 'Removed reusable assessment method from school catalog',
    );
  }

  Future<UniqueConflict?> upsertCurriculumTag(CurriculumTagEntity tag) async {
    final now = _nowIso();
    final normalizedCode = normalizeCatalogCode(tag.code);
    final enriched = tag.copyWith(
      code: normalizedCode.isEmpty
          ? normalizeCatalogCode(tag.id)
          : normalizedCode,
      updatedBy: _actorName,
      updatedAt: now,
    );
    final localConflict = UniquenessRegistry.checkCurriculumTag(
      state,
      enriched.code,
      ignoreId: enriched.id,
    );
    if (localConflict != null) {
      return localConflict;
    }
    final existing =
        state.curriculumTags.where((t) => t.id == enriched.id).firstOrNull;
    final prevLock = existing == null
        ? null
        : UniquenessRegistry.curriculumTagSpec(existing);
    final nextLock = UniquenessRegistry.curriculumTagSpec(enriched);
    final remoteConflict = await _runWithUniqueLock(
      nextLock: nextLock,
      previousLock: prevLock,
      writeEntities: (tx, db) {
        tx.set(
          db.collection('curriculum_tags').doc(enriched.id),
          enriched.toMap(),
        );
      },
    );
    if (remoteConflict != null) {
      return remoteConflict;
    }
    final exists = existing != null;
    final next = exists
        ? state.curriculumTags
            .map((t) => t.id == enriched.id ? enriched : t)
            .toList()
        : [...state.curriculumTags, enriched]
      ..sort(compareCurriculumTags);
    state = state.copyWith(curriculumTags: next);
    await _recordAudit(
      action: exists ? 'updated' : 'created',
      entityType: 'curriculum_tag',
      entityId: enriched.id,
      targetLabel: '${enriched.code}: ${enriched.name}',
      detail: 'Updated reusable ${enriched.kind.label} catalog',
    );
    return null;
  }

  /// Removes a school-added tag. Returns a message when the delete is refused
  /// (built-in tags and tags still referenced by schemes or diary entries).
  Future<String?> deleteCurriculumTag(String tagId) async {
    final target =
        state.curriculumTags.where((t) => t.id == tagId).firstOrNull;
    if (target == null) return null;
    if (isBuiltInCurriculumTagId(tagId)) {
      return '"${target.code}" is a built-in KICD ${target.kind.label}; '
          'it can be renamed but not deleted.';
    }
    final inUse = state.curriculumTagUsageCount(target);
    if (inUse > 0) {
      return '"${target.code}" is still used by $inUse scheme/diary '
          'record(s). Replace it there first, then delete it.';
    }
    final lock = UniquenessRegistry.curriculumTagSpec(target);
    state = state.copyWith(
      curriculumTags: state.curriculumTags.where((t) => t.id != tagId).toList(),
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.delete(db.collection('curriculum_tags').doc(tagId));
      if (lock != null) {
        batch.delete(db.collection('unique_keys').doc(lock.keyId));
      }
      return batch.commit();
    });
    await _recordAudit(
      action: 'deleted',
      entityType: 'curriculum_tag',
      entityId: tagId,
      targetLabel: '${target.code}: ${target.name}',
      detail: 'Removed reusable ${target.kind.label} from school catalog',
    );
    return null;
  }

  Future<UniqueConflict?> upsertRubricDescriptor(
    RubricDescriptorEntity rubric,
  ) async {
    final now = _nowIso();
    final normalizedCode = normalizeCatalogCode(rubric.code);
    final enriched = rubric.copyWith(
      code: normalizedCode.isEmpty
          ? normalizeCatalogCode(rubric.id)
          : normalizedCode,
      updatedBy: _actorName,
      updatedAt: now,
    );
    final localConflict = UniquenessRegistry.checkRubricDescriptor(
      state,
      enriched.code,
      ignoreId: enriched.id,
    );
    if (localConflict != null) {
      return localConflict;
    }
    final existing =
        state.rubricDescriptors.where((r) => r.id == enriched.id).firstOrNull;
    final prevLock = existing == null
        ? null
        : UniquenessRegistry.rubricDescriptorSpec(existing);
    final nextLock = UniquenessRegistry.rubricDescriptorSpec(enriched);
    final remoteConflict = await _runWithUniqueLock(
      nextLock: nextLock,
      previousLock: prevLock,
      writeEntities: (tx, db) {
        tx.set(
          db.collection('rubric_descriptors').doc(enriched.id),
          enriched.toMap(),
        );
      },
    );
    if (remoteConflict != null) {
      return remoteConflict;
    }
    final exists = existing != null;
    final next = exists
        ? state.rubricDescriptors
            .map((r) => r.id == enriched.id ? enriched : r)
            .toList()
        : [...state.rubricDescriptors, enriched]
      ..sort(compareRubricDescriptors);
    state = state.copyWith(rubricDescriptors: next);
    await _recordAudit(
      action: exists ? 'updated' : 'created',
      entityType: 'rubric_descriptor',
      entityId: enriched.id,
      targetLabel: '${enriched.code}: ${enriched.displayHeading}',
      detail:
          'Updated reusable ${enriched.level.shortCode} rubric descriptor catalog',
    );
    return null;
  }

  /// Removes a school-added rubric descriptor. Returns a message when delete is
  /// refused (built-in descriptors or descriptors still referenced by schemes).
  Future<String?> deleteRubricDescriptor(String rubricId) async {
    final target =
        state.rubricDescriptors.where((r) => r.id == rubricId).firstOrNull;
    if (target == null) return null;
    if (isBuiltInRubricDescriptorId(rubricId)) {
      return '"${target.code}" is a built-in ${target.level.shortCode} rubric; '
          'its wording can be refined but not deleted.';
    }
    final inUse = state.rubricDescriptorUsageCount(target);
    if (inUse > 0) {
      return '"${target.code}" is still referenced by $inUse scheme '
          'substrand(s). Replace it there first, then delete it.';
    }
    final lock = UniquenessRegistry.rubricDescriptorSpec(target);
    state = state.copyWith(
      rubricDescriptors:
          state.rubricDescriptors.where((r) => r.id != rubricId).toList(),
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.delete(db.collection('rubric_descriptors').doc(rubricId));
      if (lock != null) {
        batch.delete(db.collection('unique_keys').doc(lock.keyId));
      }
      return batch.commit();
    });
    await _recordAudit(
      action: 'deleted',
      entityType: 'rubric_descriptor',
      entityId: rubricId,
      targetLabel: '${target.code}: ${target.displayHeading}',
      detail:
          'Removed reusable ${target.level.shortCode} rubric descriptor from catalog',
    );
    return null;
  }

  Future<void> deleteSchemeSubstrand(
    String substrandId, {
    String? academicYear,
  }) async {
    final target =
        state.substrands.where((s) => s.id == substrandId).firstOrNull;
    final strand = target == null
        ? null
        : state.strands.where((s) => s.id == target.strandId).firstOrNull;
    final targetYear = normalizeAcademicYear(
      academicYear ??
          target?.effectiveAcademicYear ??
          strand?.effectiveAcademicYear ??
          state.activeAcademicYear,
    );
    final lock = target == null
        ? null
        : UniquenessRegistry.schemeSubstrandSpec(
            target,
            parentStrand: strand,
            classrooms: state.classrooms,
          );
    state = state.copyWith(
      substrands:
          state.substrands.where((s) => s.id != substrandId).toList(),
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.delete(
        db
            .collection('schemes_by_year')
            .doc(targetYear)
            .collection('substrands')
            .doc(substrandId),
      );
      batch.delete(db.collection('scheme_substrands').doc(substrandId));
      if (lock != null) {
        batch.delete(db.collection('unique_keys').doc(lock.keyId));
      }
      return batch.commit();
    });
    await _recordAudit(
      action: 'deleted',
      entityType: 'scheme_substrand',
      entityId: substrandId,
      targetLabel:
          target != null ? '${target.code}: ${target.title}' : substrandId,
      detail: 'Deleted scheme substrand under ${strand?.code ?? target?.strandId ?? ''}',
      academicYear: targetYear,
      gradeLevel: target?.gradeLevel ?? strand?.gradeLevel,
      classroomId:
          (strand != null && strand.classroomId.isNotEmpty) ? strand.classroomId : null,
    );
  }

  /// Upserts a batch of Scheme strands & substrands in one Push-CRUD operation.
  Future<({int strandsSaved, int substrandsSaved})> importSchemeBundle(
    List<SchemeStrandEntity> strands,
    List<SchemeSubstrandEntity> substrands, {
    String? academicYear,
  }) async {
    if (strands.isEmpty && substrands.isEmpty) {
      return (strandsSaved: 0, substrandsSaved: 0);
    }

    final defaultYear =
        normalizeAcademicYear(academicYear ?? state.activeAcademicYear);
    final enrichedStrands = strands.map((s) {
      final yr = _resolveYear(explicitYear: s.academicYear ?? defaultYear);
      final rawGrade = (s.gradeLevel ?? '').trim().isNotEmpty
          ? normalizeGradeLevel(s.gradeLevel!)
          : _gradeForClassroom(s.classroomId);
      final resolvedGrade =
          (rawGrade != null && rawGrade.isNotEmpty) ? rawGrade : null;
      return s.copyWith(
        classroomId: resolvedGrade != null ? '' : s.classroomId,
        academicYear: yr,
        gradeLevel: resolvedGrade,
      );
    }).toList();
    final strandById = {
      for (final s in state.strands) s.id: s,
      for (final s in enrichedStrands) s.id: s,
    };
    final enrichedSubs = substrands.map((sub) {
      final parentStrand = strandById[sub.strandId];
      final yr = _resolveYear(
        explicitYear: sub.academicYear ?? parentStrand?.academicYear ?? defaultYear,
      );
      return sub.copyWith(
        academicYear: yr,
        gradeLevel: sub.gradeLevel ??
            parentStrand?.gradeLevel ??
            _gradeForClassroom(parentStrand?.classroomId),
      );
    }).toList();

    final lockSpecs = <UniqueKeyLockSpec>[
      for (final s in enrichedStrands)
        ?UniquenessRegistry.schemeStrandSpec(s, classrooms: state.classrooms),
      for (final sub in enrichedSubs)
        ?UniquenessRegistry.schemeSubstrandSpec(
          sub,
          parentStrand: strandById[sub.strandId],
          classrooms: state.classrooms,
        ),
    ];

    final ts = _nowIso();
    await _writeFirestore((db) async {
      await _verifyBatchUniqueLocks(db, lockSpecs);
      final ops = <({DocumentReference<Map<String, dynamic>> ref, Map<String, dynamic> data, bool merge})>[];
      final yearsTouched = <String>{};
      for (final s in enrichedStrands) {
        final yr = s.effectiveAcademicYear;
        yearsTouched.add(yr);
        ops.add((
          ref: db.collection('schemes_by_year').doc(yr).collection('strands').doc(s.id),
          data: s.toMap(),
          merge: false,
        ));
      }
      for (final sub in enrichedSubs) {
        final yr = sub.effectiveAcademicYear;
        yearsTouched.add(yr);
        ops.add((
          ref: db
              .collection('schemes_by_year')
              .doc(yr)
              .collection('substrands')
              .doc(sub.id),
          data: sub.toMap(),
          merge: false,
        ));
      }
      for (final spec in lockSpecs) {
        ops.add((
          ref: db.collection('unique_keys').doc(spec.keyId),
          data: spec.toFirestoreMap(updatedAt: ts, updatedBy: _actorName),
          merge: false,
        ));
      }
      for (final yr in yearsTouched) {
        ops.add((
          ref: db.collection('schemes_by_year').doc(yr),
          data: _yearDocPayload(yr),
          merge: true,
        ));
      }
      const chunkSize = 350;
      for (var i = 0; i < ops.length; i += chunkSize) {
        final batch = db.batch();
        final end = (i + chunkSize) > ops.length ? ops.length : i + chunkSize;
        for (var j = i; j < end; j++) {
          final op = ops[j];
          if (op.merge) {
            batch.set(op.ref, op.data, SetOptions(merge: true));
          } else {
            batch.set(op.ref, op.data);
          }
        }
        await batch.commit();
      }
    });

    final nextStrands = _mergeById(state.strands, enrichedStrands, (s) => s.id);
    final nextSubstrands =
        _mergeById(state.substrands, enrichedSubs, (s) => s.id);
    final now = DateTime.now();
    final touchedScopes = {
      for (final s in enrichedStrands)
        _scopeKey('schemes', null, s.effectiveAcademicYear),
      for (final sub in enrichedSubs)
        _scopeKey('schemes', null, sub.effectiveAcademicYear),
    };

    state = state.copyWith(
      strands: nextStrands,
      substrands: nextSubstrands,
      loadedScopes: {...state.loadedScopes, ...touchedScopes},
      lastSyncByScope: {
        ...state.lastSyncByScope,
        for (final scope in touchedScopes) scope: now,
      },
    );

    final auditYear = enrichedStrands.isNotEmpty
        ? enrichedStrands.first.effectiveAcademicYear
        : (enrichedSubs.isNotEmpty
            ? enrichedSubs.first.effectiveAcademicYear
            : defaultYear);
    await _recordAudit(
      action: 'imported',
      entityType: 'scheme_of_work',
      entityId: 'bulk_scheme_import',
      targetLabel: 'Scheme spreadsheet import',
      detail:
          'Upserted ${enrichedStrands.length} grade-shared strand${enrichedStrands.length == 1 ? '' : 's'} and ${enrichedSubs.length} substrand${enrichedSubs.length == 1 ? '' : 's'}',
      academicYear: auditYear,
      gradeLevel: enrichedStrands.length == 1
          ? enrichedStrands.first.gradeLevel
          : null,
    );

    return (
      strandsSaved: enrichedStrands.length,
      substrandsSaved: enrichedSubs.length,
    );
  }

  /// Upserts a batch of Lesson Plans (with Scheme inheritance) in one Push-CRUD operation.
  Future<int> importLessonPlansBatch(List<LessonPlanEntity> plans) async {
    if (plans.isEmpty) return 0;

    final nowIso = _nowIso();
    final enriched = plans.map((p) {
      final yr = _resolveYear(explicitYear: p.academicYear, isoDate: p.scheduledDate);
      return p.copyWith(
        academicYear: yr,
        gradeLevel: p.gradeLevel ?? _gradeForClassroom(p.classroomId),
        taughtByTeacherId: p.status != LessonStatus.planned
            ? (p.taughtByTeacherId ?? p.teacherId)
            : null,
        taughtAt:
            p.status != LessonStatus.planned ? (p.taughtAt ?? nowIso) : null,
        updatedBy: _actorName,
        updatedAt: nowIso,
      );
    }).toList();

    final lockSpecs = [
      for (final lp in enriched)
        ?UniquenessRegistry.lessonPlanSpec(lp, classrooms: state.classrooms),
    ];

    await _writeFirestore((db) async {
      await _verifyBatchUniqueLocks(db, lockSpecs);
      final lockByPlanId = {for (final s in lockSpecs) s.entityId: s};
      final yearsTouched = {
        for (final p in enriched) p.effectiveAcademicYear,
      };
      const chunkSize = 160;
      for (var i = 0; i < enriched.length; i += chunkSize) {
        final chunk = enriched.skip(i).take(chunkSize);
        final batch = db.batch();
        if (i == 0) {
          for (final yr in yearsTouched) {
            _touchYearDoc(batch, db, 'lessons_by_year', yr);
          }
        }
        for (final lp in chunk) {
          batch.set(
            db
                .collection('lessons_by_year')
                .doc(lp.effectiveAcademicYear)
                .collection('entries')
                .doc(lp.id),
            lp.toMap(),
          );
          final lock = lockByPlanId[lp.id];
          if (lock != null) {
            batch.set(
              db.collection('unique_keys').doc(lock.keyId),
              lock.toFirestoreMap(updatedAt: nowIso, updatedBy: _actorName),
            );
          }
        }
        await batch.commit();
      }
    });

    final merged = _mergeById(
      state.lessonPlans,
      enriched,
      (p) => p.id,
      prependFresh: true,
    )..sort((a, b) => b.scheduledDate.compareTo(a.scheduledDate));

    final now = DateTime.now();
    final touchedScopes = {
      for (final p in enriched)
        _scopeKey('lessons', p.classroomId, p.effectiveAcademicYear),
    };

    state = state.copyWith(
      lessonPlans: merged,
      loadedScopes: {...state.loadedScopes, ...touchedScopes},
      lastSyncByScope: {
        ...state.lastSyncByScope,
        for (final scope in touchedScopes) scope: now,
      },
    );

    await _recordAudit(
      action: 'imported',
      entityType: 'lesson_plan',
      entityId: 'bulk_lesson_import',
      targetLabel: 'Lesson plans spreadsheet import',
      detail:
          'Imported ${enriched.length} lesson plan${enriched.length == 1 ? '' : 's'} linked to Schemes of Work',
      academicYear: enriched.first.effectiveAcademicYear,
      classroomId:
          enriched.map((e) => e.classroomId).toSet().length == 1
              ? enriched.first.classroomId
              : null,
    );

    return enriched.length;
  }

  /// Saves many assessment entries at once (CSV import): one state update,
  /// chunked Firestore batches, and a single audit summary entry.
  Future<int> importAssessmentEntries(List<AssessmentEntryEntity> entries) async {
    if (entries.isEmpty) return 0;
    final enriched = entries.map((e) {
      final yr = _resolveYear(explicitYear: e.academicYear, isoDate: e.date);
      final lrn = state.findAnyLearnerById(e.learnerId);
      final clsId = e.classroomId ?? lrn?.classroomId;
      return e.copyWith(
        academicYear: yr,
        classroomId: clsId,
        gradeLevel: e.gradeLevel ?? _gradeForClassroom(clsId),
      );
    }).toList();
    state = state.copyWith(assessments: [...enriched, ...state.assessments]);
    await _writeFirestore((db) async {
      final yearsTouched = {for (final e in enriched) e.effectiveAcademicYear};
      for (var i = 0; i < enriched.length; i += 350) {
        final chunk = enriched.skip(i).take(350);
        final batch = db.batch();
        if (i == 0) {
          for (final yr in yearsTouched) {
            _touchYearDoc(batch, db, 'assessments_by_year', yr);
          }
        }
        for (final e in chunk) {
          batch.set(
            db
                .collection('assessments_by_year')
                .doc(e.effectiveAcademicYear)
                .collection('entries')
                .doc(e.id),
            e.toMap(),
          );
        }
        await batch.commit();
      }
    });
    await _recordAudit(
      action: 'imported',
      entityType: 'assessment_entry',
      entityId: 'bulk_import',
      targetLabel: 'CSV import',
      detail: '${enriched.length} assessment${enriched.length == 1 ? '' : 's'} imported from CSV',
      academicYear: enriched.first.effectiveAcademicYear,
    );
    return enriched.length;
  }

  Future<void> addAssessmentEntry(AssessmentEntryEntity entry) async {
    final learner = state.findAnyLearnerById(entry.learnerId);
    final targetYear =
        _resolveYear(explicitYear: entry.academicYear, isoDate: entry.date);
    final clsId = entry.classroomId ?? learner?.classroomId;
    final enriched = entry.copyWith(
      academicYear: targetYear,
      classroomId: clsId,
      gradeLevel: entry.gradeLevel ?? _gradeForClassroom(clsId),
    );
    state = state.copyWith(assessments: [enriched, ...state.assessments]);
    await _writeFirestore(
      (db) {
        final batch = db.batch();
        _touchYearDoc(batch, db, 'assessments_by_year', targetYear);
        batch.set(
          db
              .collection('assessments_by_year')
              .doc(targetYear)
              .collection('entries')
              .doc(enriched.id),
          enriched.toMap(),
        );
        return batch.commit();
      },
      offlineFallbackOps: () => [
        OfflineWriteOp(
          id: 'asm_${targetYear}_${enriched.id}',
          collectionPath: 'assessments_by_year/$targetYear/entries',
          docId: enriched.id,
          payload: enriched.toMap(),
          yearRootCollection: 'assessments_by_year',
          yearId: targetYear,
          label: 'Assessment ${enriched.scorePercent}%',
          queuedAt: _nowIso(),
        ),
      ],
    );
    final subj =
        state.subjects.where((s) => s.id == enriched.subjectId).firstOrNull;
    final teacher =
        state.teachers.where((t) => t.id == enriched.teacherId).firstOrNull;
    await _recordAudit(
      action: 'recorded',
      entityType: 'assessment_entry',
      entityId: enriched.id,
      targetLabel: '${learner?.name ?? enriched.learnerId} · ${subj?.name ?? enriched.subjectId}',
      detail: 'Scored ${enriched.scorePercent}% (${enriched.mastery.label}) by ${teacher?.name ?? enriched.teacherId}',
      academicYear: targetYear,
      gradeLevel: enriched.gradeLevel,
      classroomId: clsId,
      teacherId: enriched.teacherId,
      learnerId: enriched.learnerId,
    );
  }

  Future<AssessmentEntryEntity?> quickRateAssessment({
    required String learnerId,
    required String substrandId,
    required String teacherId,
    required MasteryLevel mastery,
    int? scorePercent,
    String? performanceComment,
    AssessmentType assessmentType = AssessmentType.formative,
    String? date,
    String? academicYear,
  }) async {
    final learner = state.findAnyLearnerById(learnerId);
    final substrand =
        state.substrands.where((s) => s.id == substrandId).firstOrNull;
    if (learner == null || substrand == null) {
      return null;
    }

    final resolvedYear = _resolveYear(
      explicitYear: academicYear ?? state.activeAcademicYear,
      isoDate: date,
    );
    final resolvedDate =
        date ?? '$resolvedYear-${DateTime.now().toIso8601String().substring(5, 10)}';
    final resolvedScore = (scorePercent ?? mastery.defaultScore).clamp(0, 100);
    final trimmedComment = performanceComment?.trim() ?? '';
    final resolvedComment =
        trimmedComment.isNotEmpty ? trimmedComment : mastery.defaultComment;
    final gradeLevel = _gradeForClassroom(learner.classroomId);

    final existingIdx = state.assessments.indexWhere(
      (a) =>
          a.learnerId == learnerId &&
          a.substrandId == substrandId &&
          a.effectiveAcademicYear == resolvedYear,
    );

    late final AssessmentEntryEntity updatedEntry;
    late final List<AssessmentEntryEntity> nextAssessments;

    if (existingIdx >= 0) {
      updatedEntry = state.assessments[existingIdx].copyWith(
        teacherId: teacherId,
        date: resolvedDate,
        academicYear: resolvedYear,
        gradeLevel: gradeLevel,
        classroomId: learner.classroomId,
        mastery: mastery,
        scorePercent: resolvedScore,
        performanceComment: resolvedComment,
        assessmentType: assessmentType,
      );
      nextAssessments = [...state.assessments];
      nextAssessments[existingIdx] = updatedEntry;
    } else {
      updatedEntry = AssessmentEntryEntity(
        id: 'asm_${DateTime.now().microsecondsSinceEpoch}',
        learnerId: learner.id,
        subjectId: substrand.subjectId,
        strandId: substrand.strandId,
        substrandId: substrand.id,
        teacherId: teacherId,
        date: resolvedDate,
        academicYear: resolvedYear,
        gradeLevel: gradeLevel,
        classroomId: learner.classroomId,
        mastery: mastery,
        scorePercent: resolvedScore,
        performanceComment: resolvedComment,
        assessmentType: assessmentType,
      );
      nextAssessments = [updatedEntry, ...state.assessments];
    }

    state = state.copyWith(assessments: nextAssessments);
    await _writeFirestore(
      (db) {
        final batch = db.batch();
        _touchYearDoc(batch, db, 'assessments_by_year', resolvedYear);
        batch.set(
          db
              .collection('assessments_by_year')
              .doc(resolvedYear)
              .collection('entries')
              .doc(updatedEntry.id),
          updatedEntry.toMap(),
        );
        return batch.commit();
      },
      offlineFallbackOps: () => [
        OfflineWriteOp(
          id: 'asm_${resolvedYear}_${updatedEntry.id}',
          collectionPath: 'assessments_by_year/$resolvedYear/entries',
          docId: updatedEntry.id,
          payload: updatedEntry.toMap(),
          yearRootCollection: 'assessments_by_year',
          yearId: resolvedYear,
          label: 'Quick rating ${updatedEntry.mastery.label}',
          queuedAt: _nowIso(),
        ),
      ],
    );

    await _recordAudit(
      action: existingIdx >= 0 ? 'updated' : 'recorded',
      entityType: 'assessment_entry',
      entityId: updatedEntry.id,
      targetLabel: '${learner.name} · ${substrand.title}',
      detail: '${updatedEntry.mastery.label} (${updatedEntry.scorePercent}%) · ${updatedEntry.assessmentType.key}',
      academicYear: resolvedYear,
      gradeLevel: gradeLevel,
      classroomId: learner.classroomId,
      teacherId: teacherId,
      learnerId: learner.id,
    );

    return updatedEntry;
  }

  Future<int> batchRateAssessments({
    required String classroomId,
    required String substrandId,
    required String teacherId,
    required MasteryLevel mastery,
    AssessmentType assessmentType = AssessmentType.formative,
    String? date,
    String? academicYear,
  }) async {
    final classroom =
        state.classrooms.where((c) => c.id == classroomId).firstOrNull;
    final substrand =
        state.substrands.where((s) => s.id == substrandId).firstOrNull;
    if (classroom == null || substrand == null) {
      return 0;
    }

    final learners = state.activeLearners
        .where((l) => l.classroomId == classroomId)
        .toList();
    if (learners.isEmpty) {
      return 0;
    }

    final resolvedYear = _resolveYear(
      explicitYear: academicYear ?? state.activeAcademicYear,
      isoDate: date,
    );
    final resolvedDate =
        date ?? '$resolvedYear-${DateTime.now().toIso8601String().substring(5, 10)}';
    final resolvedScore = mastery.defaultScore;
    final resolvedComment = mastery.defaultComment;
    final gradeLevel = _gradeForClassroom(classroomId);
    final currentAssessments = [...state.assessments];
    final touchedEntries = <AssessmentEntryEntity>[];

    for (var i = 0; i < learners.length; i++) {
      final learner = learners[i];
      final existingIdx = currentAssessments.indexWhere(
        (a) =>
            a.learnerId == learner.id &&
            a.substrandId == substrandId &&
            a.effectiveAcademicYear == resolvedYear,
      );
      if (existingIdx >= 0) {
        final updated = currentAssessments[existingIdx].copyWith(
          teacherId: teacherId,
          date: resolvedDate,
          academicYear: resolvedYear,
          gradeLevel: gradeLevel,
          classroomId: classroomId,
          mastery: mastery,
          scorePercent: resolvedScore,
          performanceComment: resolvedComment,
          assessmentType: assessmentType,
        );
        currentAssessments[existingIdx] = updated;
        touchedEntries.add(updated);
      } else {
        final created = AssessmentEntryEntity(
          id: 'asm_${DateTime.now().microsecondsSinceEpoch}_$i',
          learnerId: learner.id,
          subjectId: substrand.subjectId,
          strandId: substrand.strandId,
          substrandId: substrand.id,
          teacherId: teacherId,
          date: resolvedDate,
          academicYear: resolvedYear,
          gradeLevel: gradeLevel,
          classroomId: classroomId,
          mastery: mastery,
          scorePercent: resolvedScore,
          performanceComment: resolvedComment,
          assessmentType: assessmentType,
        );
        currentAssessments.insert(0, created);
        touchedEntries.add(created);
      }
    }

    state = state.copyWith(assessments: currentAssessments);
    await _writeFirestore((db) {
      final batch = db.batch();
      _touchYearDoc(batch, db, 'assessments_by_year', resolvedYear);
      for (final entry in touchedEntries) {
        batch.set(
          db
              .collection('assessments_by_year')
              .doc(resolvedYear)
              .collection('entries')
              .doc(entry.id),
          entry.toMap(),
        );
      }
      return batch.commit();
    });

    await _recordAudit(
      action: 'batch_rated',
      entityType: 'assessment_entry',
      entityId: substrand.id,
      targetLabel: '${classroom.name} · ${substrand.title}',
      detail: 'Rated ${learners.length} learners as ${mastery.label} (${assessmentType.key})',
      academicYear: resolvedYear,
      gradeLevel: gradeLevel,
      classroomId: classroomId,
      teacherId: teacherId,
    );

    return learners.length;
  }

  Future<bool> deleteAssessmentEntry(String assessmentId) async {
    final target =
        state.assessments.where((a) => a.id == assessmentId).firstOrNull;
    if (target == null) {
      return false;
    }

    final learner = state.findAnyLearnerById(target.learnerId);
    final substrand =
        state.substrands.where((s) => s.id == target.substrandId).firstOrNull;
    final targetYear = target.effectiveAcademicYear;
    state = state.copyWith(
      assessments: state.assessments.where((a) => a.id != assessmentId).toList(),
    );

    await _writeFirestore((db) {
      final batch = db.batch();
      batch.delete(
        db
            .collection('assessments_by_year')
            .doc(targetYear)
            .collection('entries')
            .doc(assessmentId),
      );
      batch.delete(db.collection('assessment_entries').doc(assessmentId));
      return batch.commit();
    });

    await _recordAudit(
      action: 'deleted',
      entityType: 'assessment_entry',
      entityId: assessmentId,
      targetLabel: '${learner?.name ?? target.learnerId} · ${substrand?.title ?? target.substrandId}',
      detail: 'Removed ${target.mastery.label} (${target.scorePercent}%) assessment record',
      academicYear: targetYear,
      gradeLevel: target.gradeLevel ?? _gradeForClassroom(learner?.classroomId),
      classroomId: learner?.classroomId,
      teacherId: target.teacherId,
      learnerId: target.learnerId,
    );

    return true;
  }

  Future<UniqueConflict?> addLessonPlan(LessonPlanEntity plan) async {
    final now = _nowIso();
    final targetYear = _resolveYear(
      explicitYear: plan.academicYear,
      isoDate: plan.scheduledDate,
    );
    final resolvedGrade =
        plan.gradeLevel ?? _gradeForClassroom(plan.classroomId);
    final enriched = plan.copyWith(
      clearTimetableSlot: true,
      academicYear: targetYear,
      gradeLevel: resolvedGrade,
      taughtByTeacherId: plan.status != LessonStatus.planned
          ? (plan.taughtByTeacherId ?? plan.teacherId)
          : null,
      taughtAt: plan.status != LessonStatus.planned
          ? (plan.taughtAt ?? now)
          : null,
      updatedBy: _actorName,
      updatedAt: now,
    );
    final localConflict = UniquenessRegistry.checkLessonPlan(
      state,
      enriched,
      ignorePlanId: enriched.id,
    );
    if (localConflict != null) {
      return localConflict;
    }
    final lockSpec = UniquenessRegistry.lessonPlanSpec(
      enriched,
      classrooms: state.classrooms,
    );
    final remoteConflict = await _runWithUniqueLock(
      nextLock: lockSpec,
      previousLock: null,
      writeEntities: (tx, db) {
        tx.set(
          db.collection('lessons_by_year').doc(targetYear),
          _yearDocPayload(targetYear),
          SetOptions(merge: true),
        );
        tx.set(
          db
              .collection('lessons_by_year')
              .doc(targetYear)
              .collection('entries')
              .doc(enriched.id),
          enriched.toMap(),
        );
      },
    );
    if (remoteConflict != null) {
      return remoteConflict;
    }
    state = state.copyWith(
      lessonPlans: [enriched, ...state.lessonPlans],
    );
    final teacher =
        state.teachers.where((t) => t.id == enriched.effectiveTeacherId).firstOrNull;
    final cls =
        state.classrooms.where((c) => c.id == enriched.classroomId).firstOrNull;
    await _recordAudit(
      action: enriched.status == LessonStatus.taught ? 'taught' : 'created',
      entityType: 'lesson_plan',
      entityId: enriched.id,
      targetLabel: enriched.title,
      detail: 'Assigned to ${teacher?.name ?? enriched.teacherId} in ${cls?.name ?? enriched.classroomId} (${enriched.status.label})',
      academicYear: targetYear,
      gradeLevel: resolvedGrade,
      classroomId: enriched.classroomId,
      teacherId: enriched.effectiveTeacherId,
    );
    return null;
  }

  Future<UniqueConflict?> updateLessonPlan(LessonPlanEntity updated) async {
    final now = _nowIso();
    final existing =
        state.lessonPlans.where((lp) => lp.id == updated.id).firstOrNull;
    final oldYear = existing?.effectiveAcademicYear;
    final targetYear = _resolveYear(
      explicitYear: updated.academicYear ?? oldYear,
      isoDate: updated.scheduledDate,
    );
    final resolvedGrade =
        updated.gradeLevel ?? _gradeForClassroom(updated.classroomId);
    final enriched = updated.copyWith(
      clearTimetableSlot: true,
      academicYear: targetYear,
      gradeLevel: resolvedGrade,
      taughtByTeacherId: updated.status != LessonStatus.planned
          ? (updated.taughtByTeacherId ?? updated.teacherId)
          : null,
      taughtAt: updated.status != LessonStatus.planned
          ? (updated.taughtAt ?? now)
          : null,
      updatedBy: _actorName,
      updatedAt: now,
    );
    final localConflict = UniquenessRegistry.checkLessonPlan(
      state,
      enriched,
      ignorePlanId: enriched.id,
    );
    if (localConflict != null) {
      return localConflict;
    }
    final prevLock = existing == null
        ? null
        : UniquenessRegistry.lessonPlanSpec(
            existing,
            classrooms: state.classrooms,
          );
    final nextLock = UniquenessRegistry.lessonPlanSpec(
      enriched,
      classrooms: state.classrooms,
    );
    final remoteConflict = await _runWithUniqueLock(
      nextLock: nextLock,
      previousLock: prevLock,
      writeEntities: (tx, db) {
        tx.set(
          db.collection('lessons_by_year').doc(targetYear),
          _yearDocPayload(targetYear),
          SetOptions(merge: true),
        );
        tx.set(
          db
              .collection('lessons_by_year')
              .doc(targetYear)
              .collection('entries')
              .doc(enriched.id),
          enriched.toMap(),
        );
        if (oldYear != null && oldYear != targetYear) {
          tx.delete(
            db
                .collection('lessons_by_year')
                .doc(oldYear)
                .collection('entries')
                .doc(enriched.id),
          );
        }
      },
    );
    if (remoteConflict != null) {
      return remoteConflict;
    }
    state = state.copyWith(
      lessonPlans: state.lessonPlans
          .map((lp) => lp.id == enriched.id ? enriched : lp)
          .toList(),
    );
    final teacher =
        state.teachers.where((t) => t.id == enriched.effectiveTeacherId).firstOrNull;
    final cls =
        state.classrooms.where((c) => c.id == enriched.classroomId).firstOrNull;
    await _recordAudit(
      action: enriched.status == LessonStatus.taught ? 'taught' : 'updated',
      entityType: 'lesson_plan',
      entityId: enriched.id,
      targetLabel: enriched.title,
      detail: 'Updated for ${cls?.name ?? enriched.classroomId} · Teacher: ${teacher?.name ?? enriched.teacherId} (${enriched.lessonsDelivered} lessons)',
      academicYear: targetYear,
      gradeLevel: resolvedGrade,
      classroomId: enriched.classroomId,
      teacherId: enriched.effectiveTeacherId,
    );
    return null;
  }

  Future<void> deleteLessonPlan(String planId) async {
    final target =
        state.lessonPlans.where((lp) => lp.id == planId).firstOrNull;
    final targetYear = target?.effectiveAcademicYear ??
        normalizeAcademicYear(state.activeAcademicYear);
    final lockSpec = target == null
        ? null
        : UniquenessRegistry.lessonPlanSpec(
            target,
            classrooms: state.classrooms,
          );

    state = state.copyWith(
      lessonPlans: state.lessonPlans.where((lp) => lp.id != planId).toList(),
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.delete(
        db
            .collection('lessons_by_year')
            .doc(targetYear)
            .collection('entries')
            .doc(planId),
      );
      batch.delete(db.collection('lesson_plans').doc(planId));
      if (lockSpec != null) {
        batch.delete(db.collection('unique_keys').doc(lockSpec.keyId));
      }
      return batch.commit();
    });
    if (target != null) {
      await _recordAudit(
        action: 'deleted',
        entityType: 'lesson_plan',
        entityId: planId,
        targetLabel: target.title,
        detail: 'Removed lesson plan scheduled on ${target.scheduledDate}',
        academicYear: targetYear,
        gradeLevel: target.gradeLevel ?? _gradeForClassroom(target.classroomId),
        classroomId: target.classroomId,
        teacherId: target.effectiveTeacherId,
      );
    }
  }

  Future<void> updateLessonPlanStatus(
    String planId,
    LessonStatus nextStatus,
    int deliveredCount, {
    String? taughtByTeacherId,
  }) async {
    final now = _nowIso();
    final target = state.lessonPlans.where((lp) => lp.id == planId).firstOrNull;
    final resolvedTeacherId = taughtByTeacherId ??
        _currentUser?.teacherId ??
        target?.teacherId ??
        '';
    final targetYear = target?.effectiveAcademicYear ??
        normalizeAcademicYear(state.activeAcademicYear);
    final updatedPlan = target?.copyWith(
      status: nextStatus,
      lessonsDelivered: deliveredCount,
      academicYear: targetYear,
      gradeLevel: target.gradeLevel ?? _gradeForClassroom(target.classroomId),
      taughtByTeacherId: nextStatus != LessonStatus.planned
          ? resolvedTeacherId
          : null,
      taughtAt: nextStatus != LessonStatus.planned ? now : null,
      updatedBy: _actorName,
      updatedAt: now,
    );
    state = state.copyWith(
      lessonPlans: state.lessonPlans
          .map((lp) => lp.id == planId ? (updatedPlan ?? lp) : lp)
          .toList(),
    );
    await _writeFirestore((db) {
      if (updatedPlan != null) {
        final batch = db.batch();
        _touchYearDoc(batch, db, 'lessons_by_year', targetYear);
        batch.set(
          db
              .collection('lessons_by_year')
              .doc(targetYear)
              .collection('entries')
              .doc(planId),
          updatedPlan.toMap(),
          SetOptions(merge: true),
        );
        return batch.commit();
      }
      return db
          .collection('lessons_by_year')
          .doc(targetYear)
          .collection('entries')
          .doc(planId)
          .update({
        'status': nextStatus.key,
        'lessonsDelivered': deliveredCount,
        'taughtByTeacherId':
            nextStatus != LessonStatus.planned ? resolvedTeacherId : null,
        'taughtAt': nextStatus != LessonStatus.planned ? now : null,
        'updatedBy': _actorName,
        'updatedAt': now,
      });
    });
    if (target != null) {
      final teacher =
          state.teachers.where((t) => t.id == resolvedTeacherId).firstOrNull;
      final cls =
          state.classrooms.where((c) => c.id == target.classroomId).firstOrNull;
      await _recordAudit(
        action: nextStatus == LessonStatus.taught ? 'taught' : 'updated',
        entityType: 'lesson_plan',
        entityId: planId,
        targetLabel: target.title,
        detail: '${nextStatus.label} ($deliveredCount lessons) in ${cls?.name ?? target.classroomId} by ${teacher?.name ?? resolvedTeacherId}',
        academicYear: targetYear,
        gradeLevel: target.gradeLevel ?? _gradeForClassroom(target.classroomId),
        classroomId: target.classroomId,
        teacherId: resolvedTeacherId,
      );
    }
  }

  Future<void> upsertAttendance(AttendanceRecordEntity record) async {
    final targetYear = _resolveYear(
      explicitYear: record.academicYear,
      isoDate: record.date,
    );
    final enriched = record.copyWith(
      academicYear: targetYear,
      gradeLevel: record.gradeLevel ?? _gradeForClassroom(record.classroomId),
    );
    final exists = state.attendanceRecords.any(
      (r) =>
          r.learnerId == enriched.learnerId &&
          r.date == enriched.date &&
          r.effectiveAcademicYear == targetYear,
    );
    final nextList = exists
        ? state.attendanceRecords
            .map((r) => (r.learnerId == enriched.learnerId &&
                    r.date == enriched.date &&
                    r.effectiveAcademicYear == targetYear)
                ? enriched
                : r)
            .toList()
        : [enriched, ...state.attendanceRecords];
    state = state.copyWith(attendanceRecords: nextList);
    final attDocId = '${enriched.learnerId}_${enriched.date}';
    await _writeFirestore(
      (db) {
        final batch = db.batch();
        _touchYearDoc(batch, db, 'attendance_by_year', targetYear);
        batch.set(
          db
              .collection('attendance_by_year')
              .doc(targetYear)
              .collection('entries')
              .doc(attDocId),
          enriched.toMap(),
        );
        return batch.commit();
      },
      offlineFallbackOps: () => [
        OfflineWriteOp(
          id: 'att_${targetYear}_$attDocId',
          collectionPath: 'attendance_by_year/$targetYear/entries',
          docId: attDocId,
          payload: enriched.toMap(),
          yearRootCollection: 'attendance_by_year',
          yearId: targetYear,
          label: 'Attendance ${enriched.date}',
          queuedAt: _nowIso(),
        ),
      ],
    );
    final learner = state.findAnyLearnerById(enriched.learnerId);
    final teacher =
        state.teachers.where((t) => t.id == enriched.teacherId).firstOrNull;
    await _recordAudit(
      action: 'recorded',
      entityType: 'attendance_record',
      entityId: enriched.id,
      targetLabel: '${learner?.name ?? enriched.learnerId} · ${enriched.date}',
      detail: 'Marked ${enriched.status.label} by ${teacher?.name ?? enriched.teacherId}${enriched.remark.isNotEmpty ? ' (${enriched.remark})' : ''}',
      academicYear: targetYear,
      gradeLevel: enriched.gradeLevel,
      classroomId: enriched.classroomId,
      teacherId: enriched.teacherId,
      learnerId: enriched.learnerId,
    );
  }

  /// Marks every learner in [classroomId] present for [date] in one batch.
  Future<int> markClassroomAllPresent({
    required String classroomId,
    required String teacherId,
    required String date,
    String? academicYear,
  }) async {
    final learners = state.activeLearners
        .where((l) => l.classroomId == classroomId)
        .toList();
    if (learners.isEmpty) {
      return 0;
    }

    final targetYear = _resolveYear(
      explicitYear: academicYear,
      isoDate: date,
    );
    final gradeLevel = _gradeForClassroom(classroomId);
    final records = [...state.attendanceRecords];
    final updatedRecords = <AttendanceRecordEntity>[];
    for (final learner in learners) {
      final idx = records.indexWhere(
        (r) => r.learnerId == learner.id && r.date == date,
      );
      final existing = idx >= 0 ? records[idx] : null;
      final rec = AttendanceRecordEntity(
        id: existing?.id ?? 'att_${learner.id}_$date',
        learnerId: learner.id,
        classroomId: learner.classroomId,
        teacherId: teacherId,
        date: date,
        academicYear: targetYear,
        gradeLevel: gradeLevel,
        status: AttendanceStatus.present,
        remark: (existing?.remark.isNotEmpty ?? false)
            ? existing!.remark
            : 'Batch roll call: Present.',
        customFields: Map<String, dynamic>.from(
          existing?.customFields ?? const {'uniform_compliant': true},
        ),
      );
      if (idx >= 0) {
        records[idx] = rec;
      } else {
        records.insert(0, rec);
      }
      updatedRecords.add(rec);
    }

    state = state.copyWith(attendanceRecords: records);
    await _writeFirestore(
      (db) {
        final batch = db.batch();
        _touchYearDoc(batch, db, 'attendance_by_year', targetYear);
        for (final rec in updatedRecords) {
          batch.set(
            db
                .collection('attendance_by_year')
                .doc(targetYear)
                .collection('entries')
                .doc('${rec.learnerId}_${rec.date}'),
            rec.toMap(),
          );
        }
        return batch.commit();
      },
      offlineFallbackOps: () => [
        for (final rec in updatedRecords)
          OfflineWriteOp(
            id: 'att_${targetYear}_${rec.learnerId}_${rec.date}',
            collectionPath: 'attendance_by_year/$targetYear/entries',
            docId: '${rec.learnerId}_${rec.date}',
            payload: rec.toMap(),
            yearRootCollection: 'attendance_by_year',
            yearId: targetYear,
            label: 'Register $date',
            queuedAt: _nowIso(),
          ),
      ],
    );
    return updatedRecords.length;
  }

  /// Copies prior register statuses for [classroomId] onto [toDate] in one batch.
  Future<({int count, String? sourceDate, String? error})>
      copyClassroomAttendanceFromDate({
    required String classroomId,
    required String teacherId,
    required String toDate,
    String? fromDate,
    String? academicYear,
  }) async {
    final learners =
        state.activeLearners.where((l) => l.classroomId == classroomId).toList();
    if (learners.isEmpty) {
      return (
        count: 0,
        sourceDate: null,
        error: 'No learners enrolled in the selected classroom.',
      );
    }

    final targetYear = _resolveYear(
      explicitYear: academicYear,
      isoDate: toDate,
    );
    final gradeLevel = _gradeForClassroom(classroomId);
    var sourceDate = fromDate?.trim();
    if (sourceDate == null || sourceDate.isEmpty) {
      final priorDates = state.attendanceRecords
          .where((r) =>
              r.classroomId == classroomId &&
              r.effectiveAcademicYear == targetYear &&
              r.date.compareTo(toDate) < 0)
          .map((r) => r.date)
          .toSet()
          .toList()
        ..sort((a, b) => b.compareTo(a));
      sourceDate = priorDates.firstOrNull;
    }

    if (sourceDate == null) {
      return (
        count: 0,
        sourceDate: null,
        error: 'No earlier register exists for this classroom before $toDate.',
      );
    }

    final sourceRecords = state.attendanceRecords
        .where((r) => r.classroomId == classroomId && r.date == sourceDate)
        .toList();
    if (sourceRecords.isEmpty) {
      return (
        count: 0,
        sourceDate: sourceDate,
        error: 'No attendance records found on $sourceDate for this classroom.',
      );
    }

    final records = [...state.attendanceRecords];
    final copiedRecords = <AttendanceRecordEntity>[];
    for (final learner in learners) {
      final prev = sourceRecords.where((r) => r.learnerId == learner.id).firstOrNull;
      if (prev == null) {
        continue;
      }
      final idx = records.indexWhere(
        (r) => r.learnerId == learner.id && r.date == toDate,
      );
      final existing = idx >= 0 ? records[idx] : null;
      final rec = AttendanceRecordEntity(
        id: existing?.id ?? 'att_${learner.id}_$toDate',
        learnerId: learner.id,
        classroomId: learner.classroomId,
        teacherId: teacherId,
        date: toDate,
        academicYear: targetYear,
        gradeLevel: gradeLevel,
        status: prev.status,
        remark: prev.remark.isNotEmpty ? prev.remark : 'Copied from $sourceDate.',
        customFields: Map<String, dynamic>.from(prev.customFields),
      );
      if (idx >= 0) {
        records[idx] = rec;
      } else {
        records.insert(0, rec);
      }
      copiedRecords.add(rec);
    }

    if (copiedRecords.isEmpty) {
      return (
        count: 0,
        sourceDate: sourceDate,
        error: 'No matching learner attendance records found on $sourceDate.',
      );
    }

    state = state.copyWith(attendanceRecords: records);
    await _writeFirestore(
      (db) {
        final batch = db.batch();
        _touchYearDoc(batch, db, 'attendance_by_year', targetYear);
        for (final rec in copiedRecords) {
          batch.set(
            db
                .collection('attendance_by_year')
                .doc(targetYear)
                .collection('entries')
                .doc('${rec.learnerId}_${rec.date}'),
            rec.toMap(),
          );
        }
        return batch.commit();
      },
      offlineFallbackOps: () => [
        for (final rec in copiedRecords)
          OfflineWriteOp(
            id: 'att_${targetYear}_${rec.learnerId}_${rec.date}',
            collectionPath: 'attendance_by_year/$targetYear/entries',
            docId: '${rec.learnerId}_${rec.date}',
            payload: rec.toMap(),
            yearRootCollection: 'attendance_by_year',
            yearId: targetYear,
            label: 'Register $toDate',
            queuedAt: _nowIso(),
          ),
      ],
    );

    final cls =
        state.classrooms.where((c) => c.id == classroomId).firstOrNull;
    await _recordAudit(
      action: 'copied',
      entityType: 'attendance_record',
      entityId: '${classroomId}_$toDate',
      targetLabel: '${cls?.name ?? classroomId} · $toDate',
      detail: 'Copied ${copiedRecords.length} attendance marks from $sourceDate',
      academicYear: targetYear,
      gradeLevel: gradeLevel,
      classroomId: classroomId,
      teacherId: teacherId,
    );

    return (count: copiedRecords.length, sourceDate: sourceDate, error: null);
  }

  List<ScheduleDayEntity> scheduleDaysForClassroom(String classroomId) {
    return state.scheduleDays
        .where((d) => d.classroomIds.contains(classroomId))
        .toList()
      ..sort((a, b) => a.order.compareTo(b.order));
  }

  Future<String?> upsertScheduleDay(ScheduleDayEntity candidate) async {
    final code = candidate.code.trim();
    if (code.isEmpty) {
      return 'Day short code (e.g. Sat) is required.';
    }
    final localConflict = UniquenessRegistry.checkScheduleDay(
      state,
      code,
      ignoreDayId: candidate.id,
    );
    if (localConflict != null) {
      return localConflict.message;
    }

    final existing =
        state.scheduleDays.where((d) => d.id == candidate.id).firstOrNull;
    final normalized = candidate.copyWith(
      code: code,
      label: candidate.label.trim().isEmpty ? code : candidate.label.trim(),
      classroomIds: candidate.classroomIds.toSet().toList(),
    );

    final nextDays = existing != null
        ? state.scheduleDays
            .map((d) => d.id == normalized.id ? normalized : d)
            .toList()
        : [...state.scheduleDays, normalized];
    nextDays.sort((a, b) => a.order.compareTo(b.order));

    final updatedSlots = <TimetableSlotEntity>[];
    final nextSlots = existing != null && existing.code != normalized.code
        ? state.timetableSlots.map((s) {
            if (s.day == existing.code) {
              final moved = s.copyWith(day: normalized.code);
              updatedSlots.add(moved);
              return moved;
            }
            return s;
          }).toList()
        : state.timetableSlots;

    final prevLock = existing == null
        ? null
        : UniquenessRegistry.scheduleDaySpec(existing);
    final nextLock = UniquenessRegistry.scheduleDaySpec(normalized);
    final remoteConflict = await _runWithUniqueLock(
      nextLock: nextLock,
      previousLock: prevLock,
      writeEntities: (tx, db) {
        tx.set(db.collection('schedule_days').doc(normalized.id), normalized.toMap());
        for (final s in updatedSlots) {
          final yr = s.effectiveAcademicYear;
          tx.set(
            db.collection('timetable_by_year').doc(yr),
            _yearDocPayload(yr),
            SetOptions(merge: true),
          );
          tx.set(
            db
                .collection('timetable_by_year')
                .doc(yr)
                .collection('entries')
                .doc(s.id),
            s.toMap(),
          );
        }
      },
    );
    if (remoteConflict != null) {
      return remoteConflict.message;
    }
    state = state.copyWith(scheduleDays: nextDays, timetableSlots: nextSlots);
    return null;
  }

  Future<void> toggleDayClassroomMapping(
    String dayId,
    String classroomId,
  ) async {
    ScheduleDayEntity? updatedDay;
    state = state.copyWith(
      scheduleDays: state.scheduleDays.map((d) {
        if (d.id != dayId) {
          return d;
        }
        final mapped = d.classroomIds.contains(classroomId)
            ? d.classroomIds.where((id) => id != classroomId).toList()
            : [...d.classroomIds, classroomId];
        updatedDay = d.copyWith(classroomIds: mapped);
        return updatedDay!;
      }).toList(),
    );
    if (updatedDay != null) {
      final savedDay = updatedDay!;
      await _writeFirestore(
        (db) => db
            .collection('schedule_days')
            .doc(dayId)
            .set(savedDay.toMap()),
      );
    }
  }

  Future<void> deleteScheduleDay(String dayId) async {
    final target = state.scheduleDays.where((d) => d.id == dayId).firstOrNull;
    if (target == null) {
      return;
    }
    final lock = UniquenessRegistry.scheduleDaySpec(target);
    final removedSlots = state.timetableSlots
        .where((s) => s.day == target.code)
        .toList();
    final removedSlotIds = removedSlots.map((s) => s.id).toSet();

    state = state.copyWith(
      scheduleDays: state.scheduleDays.where((d) => d.id != dayId).toList(),
      timetableSlots: state.timetableSlots
          .where((s) => !removedSlotIds.contains(s.id))
          .toList(),
    );

    await _writeFirestore((db) {
      final batch = db.batch();
      batch.delete(db.collection('schedule_days').doc(dayId));
      if (lock != null) {
        batch.delete(db.collection('unique_keys').doc(lock.keyId));
      }
      for (final slot in removedSlots) {
        batch.delete(
          db
              .collection('timetable_by_year')
              .doc(slot.effectiveAcademicYear)
              .collection('entries')
              .doc(slot.id),
        );
        batch.delete(db.collection('timetable_slots').doc(slot.id));
      }
      return batch.commit();
    });
  }

  Future<String?> upsertClassroom(
    ClassroomEntity classroom, {
    List<String> mapDayIds = const [],
  }) async {
    final normalizedGrade = normalizeGradeLevel(classroom.gradeLevel);
    if (normalizedGrade.isEmpty || !isValidStaticGradeLevel(normalizedGrade)) {
      return 'Select a valid class / grade level (Creche through Grade 12).';
    }
    final cleanStream = classroom.streamName?.trim();
    final rawName = classroom.name.trim();
    final resolvedName = (cleanStream != null && cleanStream.isNotEmpty)
        ? formatClassroomStreamName(normalizedGrade, cleanStream)
        : (rawName.isNotEmpty
            ? rawName
            : formatClassroomStreamName(normalizedGrade));
    final cleanRoom = classroom.roomCode.trim();
    if (resolvedName.isEmpty || cleanRoom.isEmpty) {
      return 'Class grade, stream name, and home room are required.';
    }
    final resolvedStream = (cleanStream != null && cleanStream.isNotEmpty)
        ? cleanStream
        : extractStreamName(
            classroom.copyWith(name: resolvedName, gradeLevel: normalizedGrade),
          );
    final localConflict = UniquenessRegistry.checkClassroom(
      state,
      gradeLevel: normalizedGrade,
      streamOrName: resolvedStream.isNotEmpty ? resolvedStream : resolvedName,
      ignoreClassroomId: classroom.id,
    );
    if (localConflict != null) {
      return localConflict.message;
    }

    final now = _nowIso();
    final enriched = classroom.copyWith(
      name: resolvedName,
      gradeLevel: normalizedGrade,
      streamName: resolvedStream.isNotEmpty ? resolvedStream : classroom.streamName,
      roomCode: cleanRoom,
      updatedBy: _actorName,
      updatedAt: now,
    );
    final existing =
        state.classrooms.where((c) => c.id == enriched.id).firstOrNull;
    final prevLock =
        existing == null ? null : UniquenessRegistry.classroomSpec(existing);
    final nextLock = UniquenessRegistry.classroomSpec(enriched);

    final updatedDays = <ScheduleDayEntity>[];
    final nextDays = state.scheduleDays.map((d) {
      if (mapDayIds.contains(d.id) && !d.classroomIds.contains(enriched.id)) {
        final next = d.copyWith(classroomIds: [...d.classroomIds, enriched.id]);
        updatedDays.add(next);
        return next;
      }
      return d;
    }).toList();

    final remoteConflict = await _runWithUniqueLock(
      nextLock: nextLock,
      previousLock: prevLock,
      writeEntities: (tx, db) {
        tx.set(db.collection('classrooms').doc(enriched.id), enriched.toMap());
        for (final d in updatedDays) {
          tx.set(db.collection('schedule_days').doc(d.id), d.toMap());
        }
      },
    );
    if (remoteConflict != null) {
      return remoteConflict.message;
    }

    final exists = existing != null;
    final nextClasses = sortClassroomsByGrade(
      exists
          ? state.classrooms
              .map((c) => c.id == enriched.id ? enriched : c)
              .toList()
          : [...state.classrooms, enriched],
    );
    state = state.copyWith(classrooms: nextClasses, scheduleDays: nextDays);
    final classTeacher = enriched.classTeacherId == null
        ? null
        : state.teachers
            .where((t) => t.id == enriched.classTeacherId)
            .firstOrNull;
    await _recordAudit(
      action: exists ? 'updated' : 'created',
      entityType: 'classroom',
      entityId: enriched.id,
      targetLabel: enriched.name,
      detail: 'Room ${enriched.roomCode}${classTeacher != null ? ' · Class Teacher: ${classTeacher.name}' : ''}',
      classroomId: enriched.id,
      teacherId: enriched.classTeacherId,
    );
    return null;
  }

  Future<void> assignClassTeacher({
    required String classroomId,
    required String? teacherId,
    bool reassignFromOtherClassrooms = false,
  }) async {
    final now = _nowIso();
    ClassroomEntity? updated;
    final clearedClassroomIds = <String>[];
    state = state.copyWith(
      classrooms: state.classrooms.map((c) {
        if (c.id == classroomId) {
          updated = c.copyWith(
            classTeacherId: teacherId,
            clearClassTeacher: teacherId == null,
            updatedBy: _actorName,
            updatedAt: now,
          );
          return updated!;
        }
        if (reassignFromOtherClassrooms &&
            teacherId != null &&
            c.classTeacherId == teacherId) {
          clearedClassroomIds.add(c.id);
          return c.copyWith(
            clearClassTeacher: true,
            updatedBy: _actorName,
            updatedAt: now,
          );
        }
        return c;
      }).toList(),
    );
    if (updated != null) {
      await _writeFirestore((db) {
        final batch = db.batch();
        batch.update(db.collection('classrooms').doc(classroomId), {
          'classTeacherId': teacherId,
          'updatedBy': _actorName,
          'updatedAt': now,
        });
        for (final otherId in clearedClassroomIds) {
          batch.update(db.collection('classrooms').doc(otherId), {
            'classTeacherId': null,
            'updatedBy': _actorName,
            'updatedAt': now,
          });
        }
        return batch.commit();
      });
      final teacher = teacherId == null
          ? null
          : state.teachers.where((t) => t.id == teacherId).firstOrNull;
      await _recordAudit(
        action: clearedClassroomIds.isEmpty ? 'assigned' : 'reassigned',
        entityType: 'classroom',
        entityId: classroomId,
        targetLabel: updated!.name,
        detail: clearedClassroomIds.isEmpty
            ? 'Assigned ${teacher?.name ?? teacherId ?? 'Unassigned'} as Class Teacher'
            : 'Reassigned ${teacher?.name ?? teacherId} as Class Teacher (cleared from ${clearedClassroomIds.length} previous stream)',
        classroomId: classroomId,
        teacherId: teacherId,
      );
    }
  }

  /// Validates against classroom/teacher/room double-booking before saving.
  /// When [resolveConflicts] is true (explicit admin confirmation), colliding
  /// slots are removed atomically in the same batch so no double-booking exists.
  Future<String?> upsertTimetableSlot(
    TimetableSlotEntity slot, {
    String? ignoreSlotId,
    bool resolveConflicts = false,
  }) async {
    if (slot.day.trim().isEmpty ||
        slot.room.trim().isEmpty ||
        slot.timeRange.trim().isEmpty) {
      return 'Day, time range, and room code are required.';
    }
    final targetYear = _resolveYear(explicitYear: slot.academicYear);
    final clearSub = slot.substituteTeacherId == null ||
        slot.substituteTeacherId!.trim().isEmpty ||
        slot.substituteTeacherId!.trim() == slot.teacherId;
    final enriched = slot.copyWith(
      clearLessonPlan: true,
      clearSubstitute: clearSub,
      academicYear: targetYear,
      gradeLevel: slot.gradeLevel ?? _gradeForClassroom(slot.classroomId),
    );
    final yearSlots = state.timetableSlots
        .where((s) => s.effectiveAcademicYear == targetYear)
        .toList();
    final conflicts = TimetableConflictValidator.detectConflicts(
      existingSlots: yearSlots,
      candidate: enriched,
      ignoreSlotId: ignoreSlotId,
      classrooms: state.classrooms,
      teachers: state.teachers,
      subjects: state.subjects,
    );
    if (conflicts.isNotEmpty && !resolveConflicts) {
      return conflicts.map((c) => c.message).join('\n');
    }

    final removedSlotIds = resolveConflicts
        ? conflicts.map((c) => c.conflictingSlot.id).toSet()
        : <String>{};
    final removedSlots = removedSlotIds.isEmpty
        ? const <TimetableSlotEntity>[]
        : state.timetableSlots
            .where((s) => removedSlotIds.contains(s.id))
            .toList();

    final existing =
        state.timetableSlots.where((s) => s.id == enriched.id).firstOrNull;
    final oldYear = existing?.effectiveAcademicYear;
    final filteredSlots = state.timetableSlots
        .where((s) => !removedSlotIds.contains(s.id))
        .toList();
    final existsInFiltered = filteredSlots.any((s) => s.id == enriched.id);
    final baseSlots = existsInFiltered
        ? filteredSlots
            .map((s) => s.id == enriched.id ? enriched : s)
            .toList()
        : [...filteredSlots, enriched];

    state = state.copyWith(
      timetableSlots: baseSlots,
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      for (final rem in removedSlots) {
        final yr = rem.effectiveAcademicYear;
        batch.delete(
          db
              .collection('timetable_by_year')
              .doc(yr)
              .collection('entries')
              .doc(rem.id),
        );
        batch.delete(db.collection('timetable_slots').doc(rem.id));
      }
      _touchYearDoc(batch, db, 'timetable_by_year', targetYear);
      batch.set(
        db
            .collection('timetable_by_year')
            .doc(targetYear)
            .collection('entries')
            .doc(enriched.id),
        enriched.toMap(),
      );
      if (oldYear != null && oldYear != targetYear) {
        batch.delete(
          db
              .collection('timetable_by_year')
              .doc(oldYear)
              .collection('entries')
              .doc(enriched.id),
        );
      }
      return batch.commit();
    });
    if (removedSlots.isNotEmpty) {
      await _recordAudit(
        action: 'reassigned',
        entityType: 'timetable_slot',
        entityId: enriched.id,
        targetLabel: '${enriched.day} Period ${enriched.period}',
        detail:
            'Confirmed override replaced ${removedSlots.length} colliding slot(s)',
        academicYear: targetYear,
        classroomId: enriched.classroomId,
        teacherId: enriched.teacherId,
      );
    }
    return null;
  }

  Future<void> deleteTimetableSlot(String slotId) async {
    final target =
        state.timetableSlots.where((s) => s.id == slotId).firstOrNull;
    final targetYear = target?.effectiveAcademicYear ??
        normalizeAcademicYear(state.activeAcademicYear);

    state = state.copyWith(
      timetableSlots: state.timetableSlots.where((s) => s.id != slotId).toList(),
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.delete(
        db
            .collection('timetable_by_year')
            .doc(targetYear)
            .collection('entries')
            .doc(slotId),
      );
      batch.delete(db.collection('timetable_slots').doc(slotId));
      return batch.commit();
    });
  }

  Future<UniqueConflict?> registerDynamicField(
    DynamicFieldDefinition field,
  ) async {
    final localConflict = UniquenessRegistry.checkDynamicField(
      state,
      targetEntityType: field.targetEntityType,
      key: field.key,
      ignoreFieldId: field.id,
    );
    if (localConflict != null) {
      return localConflict;
    }
    final lockSpec = UniquenessRegistry.dynamicFieldSpec(field);
    final remoteConflict = await _runWithUniqueLock(
      nextLock: lockSpec,
      previousLock: null,
      writeEntities: (tx, db) {
        tx.set(db.collection('component_schemas').doc(field.id), field.toMap());
      },
    );
    if (remoteConflict != null) {
      return remoteConflict;
    }
    state = state.copyWith(dynamicFields: [...state.dynamicFields, field]);
    return null;
  }

  Future<UniqueConflict?> updateDynamicField(
    DynamicFieldDefinition updated,
  ) async {
    final ensuredVisible = updated.visibleTo.contains(PortalRole.admin)
        ? updated.visibleTo
        : [PortalRole.admin, ...updated.visibleTo];
    final ensuredEditable = updated.editableBy.contains(PortalRole.admin)
        ? updated.editableBy
        : [PortalRole.admin, ...updated.editableBy];
    final normalized = updated.copyWith(
      visibleTo: ensuredVisible,
      editableBy: ensuredEditable,
    );
    final localConflict = UniquenessRegistry.checkDynamicField(
      state,
      targetEntityType: normalized.targetEntityType,
      key: normalized.key,
      ignoreFieldId: normalized.id,
    );
    if (localConflict != null) {
      return localConflict;
    }
    final existing =
        state.dynamicFields.where((f) => f.id == normalized.id).firstOrNull;
    final prevLock = existing == null
        ? null
        : UniquenessRegistry.dynamicFieldSpec(existing);
    final nextLock = UniquenessRegistry.dynamicFieldSpec(normalized);
    final remoteConflict = await _runWithUniqueLock(
      nextLock: nextLock,
      previousLock: prevLock,
      writeEntities: (tx, db) {
        tx.set(
          db.collection('component_schemas').doc(normalized.id),
          normalized.toMap(),
        );
      },
    );
    if (remoteConflict != null) {
      return remoteConflict;
    }

    state = state.copyWith(
      dynamicFields: state.dynamicFields
          .map((f) => f.id == normalized.id ? normalized : f)
          .toList(),
    );
    return null;
  }

  /// Safe soft-archive: keeps historical records able to render old field labels.
  Future<void> archiveDynamicField(String fieldId) async {
    final existing =
        state.dynamicFields.where((f) => f.id == fieldId).firstOrNull;
    final lock = existing == null
        ? null
        : UniquenessRegistry.dynamicFieldSpec(existing.copyWith(archived: true));
    final ts = _nowIso();
    state = state.copyWith(
      dynamicFields: state.dynamicFields
          .map((f) => f.id == fieldId ? f.copyWith(archived: true) : f)
          .toList(),
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.update(
        db.collection('component_schemas').doc(fieldId),
        {'archived': true},
      );
      if (lock != null) {
        batch.set(
          db.collection('unique_keys').doc(lock.keyId),
          lock.toFirestoreMap(updatedAt: ts, updatedBy: _actorName),
        );
      }
      return batch.commit();
    });
  }

  Future<UniqueConflict?> restoreDynamicField(String fieldId) async {
    final existing =
        state.dynamicFields.where((f) => f.id == fieldId).firstOrNull;
    if (existing == null) return null;
    final localConflict = UniquenessRegistry.checkDynamicField(
      state,
      targetEntityType: existing.targetEntityType,
      key: existing.key,
      ignoreFieldId: existing.id,
    );
    if (localConflict != null) {
      return localConflict;
    }
    final lock = UniquenessRegistry.dynamicFieldSpec(
      existing.copyWith(archived: false),
    );
    final ts = _nowIso();
    state = state.copyWith(
      dynamicFields: state.dynamicFields
          .map((f) => f.id == fieldId ? f.copyWith(archived: false) : f)
          .toList(),
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.update(
        db.collection('component_schemas').doc(fieldId),
        {'archived': false},
      );
      if (lock != null) {
        batch.set(
          db.collection('unique_keys').doc(lock.keyId),
          lock.toFirestoreMap(updatedAt: ts, updatedBy: _actorName),
        );
      }
      return batch.commit();
    });
    return null;
  }

  Future<void> removeDynamicField(String fieldId) async {
    await archiveDynamicField(fieldId);
  }

  Future<String?> upsertLocation(LocationEntity location) async {
    final name = location.name.trim();
    final zone = location.zone.trim().isEmpty
        ? 'General Catchment'
        : location.zone.trim();
    if (name.isEmpty) {
      return 'Location name is required.';
    }
    final localConflict = UniquenessRegistry.checkLocation(
      state,
      name,
      ignoreLocationId: location.id,
    );
    if (localConflict != null) {
      return localConflict.message;
    }
    final now = _nowIso();
    final existing =
        state.locations.where((loc) => loc.id == location.id).firstOrNull;
    final exists = existing != null;
    final enriched = location.copyWith(
      name: name,
      zone: zone,
      notes: location.notes.trim(),
      updatedBy: _actorName,
      updatedAt: now,
    );
    final prevLock =
        existing == null ? null : UniquenessRegistry.locationSpec(existing);
    final nextLock = UniquenessRegistry.locationSpec(enriched);
    final remoteConflict = await _runWithUniqueLock(
      nextLock: nextLock,
      previousLock: prevLock,
      writeEntities: (tx, db) {
        tx.set(db.collection('locations').doc(enriched.id), enriched.toMap());
      },
    );
    if (remoteConflict != null) {
      return remoteConflict.message;
    }

    final nextLocations = exists
        ? state.locations
            .map((loc) => loc.id == enriched.id ? enriched : loc)
            .toList()
        : [...state.locations, enriched];

    state = state.copyWith(locations: nextLocations);
    await _recordAudit(
      action: exists ? 'updated' : 'created',
      entityType: 'location',
      entityId: enriched.id,
      targetLabel: enriched.name,
      detail: '${enriched.zone}${enriched.notes.isNotEmpty ? ' · ${enriched.notes}' : ''}',
    );
    return null;
  }

  Future<void> archiveLocation(
    String locationId, {
    required String reason,
  }) async {
    final existing =
        state.locations.where((loc) => loc.id == locationId).firstOrNull;
    if (existing == null) {
      return;
    }

    final cleanReason =
        reason.trim().isEmpty ? 'Archived by administrator' : reason.trim();
    final ts = _nowIso();
    final archived = ArchivedRecord<LocationEntity>(
      id: existing.id,
      entity: existing,
      archivedAt: ts,
      archivedBy: _actorName,
      archivedByUid: _actorId,
      archiveReason: cleanReason,
      sourceCollection: 'locations',
    );
    final lock = UniquenessRegistry.locationSpec(existing, archived: true);
    final affectedLearners =
        state.learners.where((l) => l.locationId == locationId).toList();
    state = state.copyWith(
      locations: state.locations.where((loc) => loc.id != locationId).toList(),
      archivedLocations: [
        archived,
        ...state.archivedLocations.where((a) => a.id != locationId),
      ],
      learners: state.learners
          .map((l) => l.locationId == locationId
              ? l.copyWith(clearLocation: true)
              : l)
          .toList(),
    );

    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(
        db.collection('archived_locations').doc(locationId),
        archived.toArchiveMap((e) => e.toMap()),
      );
      batch.delete(db.collection('locations').doc(locationId));
      if (lock != null) {
        batch.set(
          db.collection('unique_keys').doc(lock.keyId),
          lock.toFirestoreMap(updatedAt: ts, updatedBy: _actorName),
        );
      }
      for (final learner in affectedLearners) {
        batch.update(
          db.collection('learners').doc(learner.id),
          {'locationId': null},
        );
      }
      return batch.commit();
    });
    await _recordAudit(
      action: 'archived',
      entityType: 'location',
      entityId: locationId,
      targetLabel: existing.name,
      detail: 'Moved catchment zone (${existing.zone}) to archived_locations · Reason: $cleanReason',
    );
  }

  Future<UniqueConflict?> restoreLocation(String locationId) async {
    final record =
        state.archivedLocations.where((a) => a.id == locationId).firstOrNull;
    if (record == null) {
      return null;
    }
    final conflict = UniquenessRegistry.checkLocation(
      state,
      record.entity.name,
      ignoreLocationId: locationId,
    );
    if (conflict != null) {
      return conflict;
    }
    final lock =
        UniquenessRegistry.locationSpec(record.entity, archived: false);
    final ts = _nowIso();
    state = state.copyWith(
      archivedLocations:
          state.archivedLocations.where((a) => a.id != locationId).toList(),
      locations: [
        ...state.locations.where((loc) => loc.id != locationId),
        record.entity,
      ],
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(
        db.collection('locations').doc(locationId),
        record.entity.toMap(),
      );
      batch.delete(db.collection('archived_locations').doc(locationId));
      if (lock != null) {
        batch.set(
          db.collection('unique_keys').doc(lock.keyId),
          lock.toFirestoreMap(updatedAt: ts, updatedBy: _actorName),
        );
      }
      return batch.commit();
    });
    await _recordAudit(
      action: 'restored',
      entityType: 'location',
      entityId: locationId,
      targetLabel: record.entity.name,
      detail: 'Restored catchment zone from archived_locations',
    );
    return null;
  }

  Future<void> deleteLocation(String locationId) =>
      archiveLocation(locationId, reason: 'Archived by administrator');

  Future<void> updateLearnerProfile({
    required String learnerId,
    required String name,
    required String enrollmentStatus,
    required String parentName,
    required String guardianPhone,
    required String internalHealthNote,
    required Map<String, dynamic> customFields,
    String? locationId,
    bool clearLocation = false,
    String? exitYear,
    String? exitReason,
    String? destinationSchool,
  }) async {
    final activeExisting =
        state.learners.where((l) => l.id == learnerId).firstOrNull;
    final exitedExisting = state.findExitedLearnerById(learnerId);
    final baseLearner = activeExisting ?? exitedExisting?.learner;
    if (baseLearner == null) return;

    final updatedFields = baseLearner.copyWith(
      name: name.trim(),
      locationId: locationId,
      clearLocation: clearLocation,
      enrollmentStatus: enrollmentStatus,
      parentName: parentName.trim(),
      guardianPhone: guardianPhone.trim(),
      internalHealthNote: internalHealthNote.trim(),
      customFields: Map<String, dynamic>.from(customFields),
    );

    final targetYear = (exitYear != null && isValidAcademicYearId(exitYear.trim()))
        ? exitYear.trim()
        : normalizeAcademicYear(state.activeAcademicYear);

    if (LearnerEntity.isGraduatedStatus(enrollmentStatus)) {
      if (activeExisting != null) {
        await graduateLearner(
          learnerId: learnerId,
          year: targetYear,
          reason: exitReason,
          updatedFields: updatedFields.copyWith(enrollmentStatus: 'Graduated'),
        );
        return;
      }
      if (exitedExisting != null && exitedExisting.isGraduated) {
        final nextRecord = exitedExisting.copyWith(
          learner: updatedFields.copyWith(enrollmentStatus: 'Graduated'),
          exitReason: exitReason?.trim().isNotEmpty == true
              ? exitReason!.trim()
              : exitedExisting.exitReason,
          clearDestinationSchool: true,
        );
        state = state.copyWith(
          graduatedLearners: state.graduatedLearners
              .map((g) => g.id == learnerId ? nextRecord : g)
              .toList(),
        );
        await _writeFirestore((db) {
          return db
              .collection('graduated')
              .doc(exitedExisting.exitYear)
              .collection('students')
              .doc(learnerId)
              .set(nextRecord.toMap());
        });
        await _recordAudit(
          action: 'updated',
          entityType: 'learner',
          entityId: learnerId,
          targetLabel: updatedFields.name,
          detail: 'Updated graduated learner profile (${exitedExisting.exitYear})',
          classroomId: updatedFields.classroomId,
          learnerId: learnerId,
        );
        return;
      }
    }

    if (LearnerEntity.isTransferredStatus(enrollmentStatus)) {
      if (activeExisting != null) {
        await transferLearner(
          learnerId: learnerId,
          year: targetYear,
          reason: exitReason ?? 'Transferred to another school',
          destinationSchool: destinationSchool,
          updatedFields: updatedFields.copyWith(enrollmentStatus: 'Transferred'),
        );
        return;
      }
      if (exitedExisting != null && exitedExisting.isTransferred) {
        final nextRecord = exitedExisting.copyWith(
          learner: updatedFields.copyWith(enrollmentStatus: 'Transferred'),
          exitReason: exitReason?.trim().isNotEmpty == true
              ? exitReason!.trim()
              : exitedExisting.exitReason,
          destinationSchool: destinationSchool?.trim().isNotEmpty == true
              ? destinationSchool!.trim()
              : exitedExisting.destinationSchool,
        );
        state = state.copyWith(
          transferredLearners: state.transferredLearners
              .map((t) => t.id == learnerId ? nextRecord : t)
              .toList(),
        );
        await _writeFirestore((db) {
          return db
              .collection('transferred')
              .doc(exitedExisting.exitYear)
              .collection('students')
              .doc(learnerId)
              .set(nextRecord.toMap());
        });
        await _recordAudit(
          action: 'updated',
          entityType: 'learner',
          entityId: learnerId,
          targetLabel: updatedFields.name,
          detail: 'Updated transferred learner profile (${exitedExisting.exitYear})',
          classroomId: updatedFields.classroomId,
          learnerId: learnerId,
        );
        return;
      }
    }

    // Switching from exited cohort back to Active / Probation
    if (activeExisting == null && exitedExisting != null) {
      await restoreExitedLearnerToActive(
        learnerId: learnerId,
        enrollmentStatus: enrollmentStatus,
      );
    }

    state = state.copyWith(
      learners: state.learners.map((l) {
        if (l.id != learnerId) return l;
        return updatedFields;
      }).toList(),
    );
    final payload = <String, dynamic>{
      'name': name.trim(),
      'enrollmentStatus': enrollmentStatus,
      'parentName': parentName.trim(),
      'guardianPhone': guardianPhone.trim(),
      'internalHealthNote': internalHealthNote.trim(),
      'customFields': customFields,
    };
    if (clearLocation) {
      payload['locationId'] = null;
    } else if (locationId != null) {
      payload['locationId'] = locationId;
    }
    await _writeFirestore(
      (db) => db.collection('learners').doc(learnerId).update(payload),
    );
    final targetLearner =
        state.learners.where((l) => l.id == learnerId).firstOrNull;
    await _recordAudit(
      action: 'updated',
      entityType: 'learner',
      entityId: learnerId,
      targetLabel: name.trim(),
      detail: 'Updated enrollment ($enrollmentStatus) & guardian contact ($parentName)',
      classroomId: targetLearner?.classroomId,
      learnerId: learnerId,
    );
  }

  Future<void> togglePageWidgetEnabled(PageWidgetId widgetId) async {
    state = state.copyWith(
      pageWidgets: state.pageWidgets
          .map((w) => w.id == widgetId ? w.copyWith(enabled: !w.enabled) : w)
          .toList(),
    );
    final w = state.pageWidgets.firstWhere((item) => item.id == widgetId);
    await _writeFirestore(
      (db) => db.collection('page_widgets').doc(widgetId.key).set(w.toMap()),
    );
  }

  Future<void> togglePageWidgetRole(
    PageWidgetId widgetId,
    PortalRole role,
  ) async {
    if (role == PortalRole.admin) {
      return;
    }
    state = state.copyWith(
      pageWidgets: state.pageWidgets.map((w) {
        if (w.id != widgetId) {
          return w;
        }
        final roles = w.allowedRoles.contains(role)
            ? w.allowedRoles.where((r) => r != role).toList()
            : [...w.allowedRoles, role];
        return w.copyWith(allowedRoles: roles);
      }).toList(),
    );
    final w = state.pageWidgets.firstWhere((item) => item.id == widgetId);
    await _writeFirestore(
      (db) => db.collection('page_widgets').doc(widgetId.key).set(w.toMap()),
    );
  }

  Future<void> movePageWidget(PageWidgetId widgetId, int delta) async {
    final sorted = [...state.pageWidgets]
      ..sort((a, b) => a.order.compareTo(b.order));
    final idx = sorted.indexWhere((w) => w.id == widgetId);
    final swapIdx = idx + delta;
    if (idx < 0 || swapIdx < 0 || swapIdx >= sorted.length) {
      return;
    }
    final temp = sorted[idx];
    sorted[idx] = sorted[swapIdx];
    sorted[swapIdx] = temp;

    final reindexed = [
      for (var i = 0; i < sorted.length; i++) sorted[i].copyWith(order: i + 1),
    ];
    state = state.copyWith(pageWidgets: reindexed);
    await _writeFirestore((db) {
      final batch = db.batch();
      for (final w in reindexed) {
        batch.set(db.collection('page_widgets').doc(w.id.key), w.toMap());
      }
      return batch.commit();
    });
  }

  Future<UniqueConflict?> upsertTeacher(TeacherEntity teacher) async {
    final localConflict = UniquenessRegistry.checkTeacherEmail(
      state,
      teacher.email,
      ignoreTeacherId: teacher.id,
    );
    if (localConflict != null) {
      return localConflict;
    }
    final existing =
        state.teachers.where((t) => t.id == teacher.id).firstOrNull;
    final prevLock =
        existing == null ? null : UniquenessRegistry.teacherEmailSpec(existing);
    final nextLock = UniquenessRegistry.teacherEmailSpec(teacher);
    final remoteConflict = await _runWithUniqueLock(
      nextLock: nextLock,
      previousLock: prevLock,
      writeEntities: (tx, db) {
        tx.set(db.collection('teachers').doc(teacher.id), teacher.toMap());
      },
    );
    if (remoteConflict != null) {
      return remoteConflict;
    }
    final exists = existing != null;
    final next = exists
        ? state.teachers.map((t) => t.id == teacher.id ? teacher : t).toList()
        : [...state.teachers, teacher];
    state = state.copyWith(teachers: next);
    await _recordAudit(
      action: exists ? 'updated' : 'created',
      entityType: 'teacher',
      entityId: teacher.id,
      targetLabel: teacher.name,
      detail: 'Email: ${teacher.email} · Subjects: ${teacher.subjectIds.join(', ')}',
    );
    return null;
  }

  Future<void> archiveTeacher(
    String teacherId, {
    required String reason,
  }) async {
    final target = state.teachers.where((t) => t.id == teacherId).firstOrNull;
    if (target == null) {
      return;
    }
    final cleanReason =
        reason.trim().isEmpty ? 'Archived by administrator' : reason.trim();
    final ts = _nowIso();
    final archived = ArchivedRecord<TeacherEntity>(
      id: target.id,
      entity: target,
      archivedAt: ts,
      archivedBy: _actorName,
      archivedByUid: _actorId,
      archiveReason: cleanReason,
      sourceCollection: 'teachers',
    );
    final lock = UniquenessRegistry.teacherEmailSpec(target, archived: true);
    final affectedClassrooms =
        state.classrooms.where((c) => c.classTeacherId == teacherId).toList();
    final nextTeachers = state.teachers.where((t) => t.id != teacherId).toList();
    final nextClassrooms = state.classrooms
        .map((c) => c.classTeacherId == teacherId
            ? c.copyWith(clearClassTeacher: true)
            : c)
        .toList();
    state = state.copyWith(
      teachers: nextTeachers,
      archivedTeachers: [
        archived,
        ...state.archivedTeachers.where((a) => a.id != teacherId),
      ],
      classrooms: nextClassrooms,
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(
        db.collection('archived_teachers').doc(teacherId),
        archived.toArchiveMap((e) => e.toMap()),
      );
      batch.delete(db.collection('teachers').doc(teacherId));
      if (lock != null) {
        batch.set(
          db.collection('unique_keys').doc(lock.keyId),
          lock.toFirestoreMap(updatedAt: ts, updatedBy: _actorName),
        );
      }
      for (final c in affectedClassrooms) {
        batch.set(
          db.collection('classrooms').doc(c.id),
          c.copyWith(clearClassTeacher: true).toMap(),
        );
      }
      return batch.commit();
    });
    await _recordAudit(
      action: 'archived',
      entityType: 'teacher',
      entityId: teacherId,
      targetLabel: target.name,
      detail: 'Moved faculty profile to archived_teachers · Reason: $cleanReason',
      teacherId: teacherId,
    );
  }

  Future<UniqueConflict?> restoreTeacher(String teacherId) async {
    final record =
        state.archivedTeachers.where((a) => a.id == teacherId).firstOrNull;
    if (record == null) {
      return null;
    }
    final conflict = UniquenessRegistry.checkTeacherEmail(
      state,
      record.entity.email,
      ignoreTeacherId: teacherId,
    );
    if (conflict != null) {
      return conflict;
    }
    final lock =
        UniquenessRegistry.teacherEmailSpec(record.entity, archived: false);
    final ts = _nowIso();
    state = state.copyWith(
      archivedTeachers:
          state.archivedTeachers.where((a) => a.id != teacherId).toList(),
      teachers: [
        ...state.teachers.where((t) => t.id != teacherId),
        record.entity,
      ],
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(
        db.collection('teachers').doc(teacherId),
        record.entity.toMap(),
      );
      batch.delete(db.collection('archived_teachers').doc(teacherId));
      if (lock != null) {
        batch.set(
          db.collection('unique_keys').doc(lock.keyId),
          lock.toFirestoreMap(updatedAt: ts, updatedBy: _actorName),
        );
      }
      return batch.commit();
    });
    await _recordAudit(
      action: 'restored',
      entityType: 'teacher',
      entityId: teacherId,
      targetLabel: record.entity.name,
      detail: 'Restored faculty profile from archived_teachers',
      teacherId: teacherId,
    );
    return null;
  }

  Future<void> deleteTeacher(String teacherId) =>
      archiveTeacher(teacherId, reason: 'Archived by administrator');

  Future<UniqueConflict?> upsertLearner(LearnerEntity learner) async {
    final localConflict = UniquenessRegistry.checkLearnerAdm(
      state,
      learner.admissionNo,
      ignoreLearnerId: learner.id,
    );
    if (localConflict != null) {
      return localConflict;
    }
    final existing =
        state.learners.where((l) => l.id == learner.id).firstOrNull;
    final prevLock = existing == null
        ? null
        : UniquenessRegistry.learnerAdmSpec(
            existing,
            classrooms: state.classrooms,
          );
    final nextLock = UniquenessRegistry.learnerAdmSpec(
      learner,
      classrooms: state.classrooms,
    );
    final remoteConflict = await _runWithUniqueLock(
      nextLock: nextLock,
      previousLock: prevLock,
      writeEntities: (tx, db) {
        tx.set(db.collection('learners').doc(learner.id), learner.toMap());
      },
    );
    if (remoteConflict != null) {
      return remoteConflict;
    }
    final exists = existing != null;
    final next = exists
        ? state.learners.map((l) => l.id == learner.id ? learner : l).toList()
        : [learner, ...state.learners];
    state = state.copyWith(learners: next);
    await _recordAudit(
      action: exists ? 'updated' : 'created',
      entityType: 'learner',
      entityId: learner.id,
      targetLabel: learner.name,
      detail: 'Class: ${learner.classroomId} · Guardian: ${learner.parentName}',
      classroomId: learner.classroomId,
      learnerId: learner.id,
    );
    return null;
  }

  Future<int> upsertLearners(List<LearnerEntity> learners) async {
    if (learners.isEmpty) {
      return 0;
    }
    final ts = _nowIso();
    final lockSpecs = [
      for (final l in learners)
        ?UniquenessRegistry.learnerAdmSpec(
          l,
          classrooms: state.classrooms,
        ),
    ];
    final existingById = {for (final l in state.learners) l.id: l};
    final obsoleteLocks = <UniqueKeyLockSpec>[];
    for (final l in learners) {
      final old = existingById[l.id];
      if (old != null) {
        final oldSpec = UniquenessRegistry.learnerAdmSpec(
          old,
          classrooms: state.classrooms,
        );
        final newSpec = UniquenessRegistry.learnerAdmSpec(
          l,
          classrooms: state.classrooms,
        );
        if (oldSpec != null && oldSpec.keyId != newSpec?.keyId) {
          obsoleteLocks.add(oldSpec);
        }
      }
    }

    await _writeFirestore((db) async {
      await _verifyBatchUniqueLocks(db, lockSpecs);
      final lockById = {for (final s in lockSpecs) s.entityId: s};
      const chunkSize = 180;
      for (var i = 0; i < learners.length; i += chunkSize) {
        final chunk = learners.skip(i).take(chunkSize);
        final batch = db.batch();
        if (i == 0) {
          for (final oldSpec in obsoleteLocks) {
            batch.delete(db.collection('unique_keys').doc(oldSpec.keyId));
          }
        }
        for (final learner in chunk) {
          batch.set(
            db.collection('learners').doc(learner.id),
            learner.toMap(),
          );
          final lock = lockById[learner.id];
          if (lock != null) {
            batch.set(
              db.collection('unique_keys').doc(lock.keyId),
              lock.toFirestoreMap(updatedAt: ts, updatedBy: _actorName),
            );
          }
        }
        await batch.commit();
      }
    });

    final byId = {for (final l in learners) l.id: l};
    final updatedExisting =
        state.learners.map((l) => byId[l.id] ?? l).toList();
    final existingIds = state.learners.map((l) => l.id).toSet();
    final created =
        learners.where((l) => !existingIds.contains(l.id)).toList();
    state = state.copyWith(learners: [...created, ...updatedExisting]);
    await _recordAudit(
      action: 'imported',
      entityType: 'learner',
      entityId: learners.first.classroomId,
      targetLabel: '${learners.length} learners imported',
      detail: 'Batch imported ${learners.length} learners into ${learners.first.classroomId}',
      classroomId: learners.first.classroomId,
    );
    return learners.length;
  }

  Future<void> archiveLearner(
    String learnerId, {
    required String reason,
  }) async {
    final target = state.learners.where((l) => l.id == learnerId).firstOrNull;
    if (target == null) {
      return;
    }
    final cleanReason =
        reason.trim().isEmpty ? 'Archived by administrator' : reason.trim();
    final ts = _nowIso();
    final archived = ArchivedRecord<LearnerEntity>(
      id: target.id,
      entity: target,
      archivedAt: ts,
      archivedBy: _actorName,
      archivedByUid: _actorId,
      archiveReason: cleanReason,
      sourceCollection: 'learners',
    );
    final lock = UniquenessRegistry.learnerAdmSpec(
      target,
      archived: true,
      classrooms: state.classrooms,
    );
    // Preserve linked historical assessments, diary entries, and attendance records.
    state = state.copyWith(
      learners: state.learners.where((l) => l.id != learnerId).toList(),
      archivedLearners: [
        archived,
        ...state.archivedLearners.where((a) => a.id != learnerId),
      ],
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(
        db.collection('archived_learners').doc(learnerId),
        archived.toArchiveMap((e) => e.toMap()),
      );
      batch.delete(db.collection('learners').doc(learnerId));
      if (lock != null) {
        batch.set(
          db.collection('unique_keys').doc(lock.keyId),
          lock.toFirestoreMap(updatedAt: ts, updatedBy: _actorName),
        );
      }
      return batch.commit();
    });
    await _recordAudit(
      action: 'archived',
      entityType: 'learner',
      entityId: learnerId,
      targetLabel: target.name,
      detail: 'Moved learner (${target.admissionNo}) to archived_learners with historical CBE records preserved · Reason: $cleanReason',
      classroomId: target.classroomId,
      learnerId: learnerId,
    );
  }

  Future<UniqueConflict?> restoreLearner(String learnerId) async {
    final record =
        state.archivedLearners.where((a) => a.id == learnerId).firstOrNull;
    if (record == null) {
      return null;
    }
    final conflict = UniquenessRegistry.checkLearnerAdm(
      state,
      record.entity.admissionNo,
      ignoreLearnerId: learnerId,
    );
    if (conflict != null) {
      return conflict;
    }
    final lock = UniquenessRegistry.learnerAdmSpec(
      record.entity,
      archived: false,
      classrooms: state.classrooms,
    );
    final ts = _nowIso();
    state = state.copyWith(
      archivedLearners:
          state.archivedLearners.where((a) => a.id != learnerId).toList(),
      learners: [
        record.entity,
        ...state.learners.where((l) => l.id != learnerId),
      ],
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(
        db.collection('learners').doc(learnerId),
        record.entity.toMap(),
      );
      batch.delete(db.collection('archived_learners').doc(learnerId));
      if (lock != null) {
        batch.set(
          db.collection('unique_keys').doc(lock.keyId),
          lock.toFirestoreMap(updatedAt: ts, updatedBy: _actorName),
        );
      }
      return batch.commit();
    });
    await _recordAudit(
      action: 'restored',
      entityType: 'learner',
      entityId: learnerId,
      targetLabel: record.entity.name,
      detail: 'Restored learner (${record.entity.admissionNo}) from archived_learners',
      classroomId: record.entity.classroomId,
      learnerId: learnerId,
    );
    return null;
  }

  Future<void> deleteLearner(String learnerId) =>
      archiveLearner(learnerId, reason: 'Archived by administrator');

  /// Moves a learner out of active `learners` into `graduated/{year}/students/{learnerId}`.
  Future<void> graduateLearner({
    required String learnerId,
    required String year,
    String? reason,
    LearnerEntity? updatedFields,
  }) async {
    final active = state.learners.where((l) => l.id == learnerId).firstOrNull;
    final exited = state.findExitedLearnerById(learnerId);
    final source = updatedFields ?? active ?? exited?.learner;
    if (source == null) return;

    final cleanYear = isValidAcademicYearId(year.trim())
        ? year.trim()
        : normalizeAcademicYear(state.activeAcademicYear);
    final cleanReason = reason != null && reason.trim().isNotEmpty
        ? reason.trim()
        : 'Graduated from ${state.classrooms.where((c) => c.id == source.classroomId).firstOrNull?.name ?? source.classroomId}';
    final cls =
        state.classrooms.where((c) => c.id == source.classroomId).firstOrNull;
    final ts = _nowIso();
    final graduatedEntity = source.copyWith(enrollmentStatus: 'Graduated');
    final record = ExitedLearnerRecord(
      id: learnerId,
      learner: graduatedEntity,
      exitType: 'graduated',
      exitYear: cleanYear,
      exitedAt: ts,
      exitedBy: _actorName,
      exitedByUid: _actorId,
      exitReason: cleanReason,
      fromGrade: cls?.gradeLevel,
      previousClassroomName: cls?.name,
    );
    final lock = UniquenessRegistry.learnerAdmSpec(
      graduatedEntity,
      archived: true,
      classrooms: state.classrooms,
    );

    state = state.copyWith(
      learners: state.learners.where((l) => l.id != learnerId).toList(),
      graduatedLearners: [
        record,
        ...state.graduatedLearners.where((g) => g.id != learnerId),
      ],
      transferredLearners:
          state.transferredLearners.where((t) => t.id != learnerId).toList(),
    );

    await _writeFirestore((db) {
      final batch = db.batch();
      _touchYearDoc(batch, db, 'graduated', cleanYear);
      batch.set(
        db
            .collection('graduated')
            .doc(cleanYear)
            .collection('students')
            .doc(learnerId),
        record.toMap(),
      );
      if (active != null) {
        batch.delete(db.collection('learners').doc(learnerId));
      }
      if (exited != null && exited.isTransferred) {
        batch.delete(
          db
              .collection('transferred')
              .doc(exited.exitYear)
              .collection('students')
              .doc(learnerId),
        );
      } else if (exited != null &&
          exited.isGraduated &&
          exited.exitYear != cleanYear) {
        batch.delete(
          db
              .collection('graduated')
              .doc(exited.exitYear)
              .collection('students')
              .doc(learnerId),
        );
      }
      if (lock != null) {
        batch.set(
          db.collection('unique_keys').doc(lock.keyId),
          lock.toFirestoreMap(updatedAt: ts, updatedBy: _actorName),
        );
      }
      return batch.commit();
    });

    await _recordAudit(
      action: 'graduated',
      entityType: 'learner',
      entityId: learnerId,
      targetLabel: graduatedEntity.name,
      detail:
          'Moved ${graduatedEntity.admissionNo} to graduated/$cleanYear/students · $cleanReason',
      academicYear: cleanYear,
      classroomId: graduatedEntity.classroomId,
      learnerId: learnerId,
    );
  }

  /// Moves a learner out of active `learners` into `transferred/{year}/students/{learnerId}`.
  Future<void> transferLearner({
    required String learnerId,
    required String year,
    required String reason,
    String? destinationSchool,
    LearnerEntity? updatedFields,
  }) async {
    final active = state.learners.where((l) => l.id == learnerId).firstOrNull;
    final exited = state.findExitedLearnerById(learnerId);
    final source = updatedFields ?? active ?? exited?.learner;
    if (source == null) return;

    final cleanYear = isValidAcademicYearId(year.trim())
        ? year.trim()
        : normalizeAcademicYear(state.activeAcademicYear);
    final cleanReason = reason.trim().isEmpty
        ? 'Transferred to another school'
        : reason.trim();
    final cleanDest = destinationSchool?.trim();
    final cls =
        state.classrooms.where((c) => c.id == source.classroomId).firstOrNull;
    final ts = _nowIso();
    final transferredEntity = source.copyWith(enrollmentStatus: 'Transferred');
    final record = ExitedLearnerRecord(
      id: learnerId,
      learner: transferredEntity,
      exitType: 'transferred',
      exitYear: cleanYear,
      exitedAt: ts,
      exitedBy: _actorName,
      exitedByUid: _actorId,
      exitReason: cleanReason,
      destinationSchool:
          cleanDest != null && cleanDest.isNotEmpty ? cleanDest : null,
      fromGrade: cls?.gradeLevel,
      previousClassroomName: cls?.name,
    );
    final lock = UniquenessRegistry.learnerAdmSpec(
      transferredEntity,
      archived: true,
      classrooms: state.classrooms,
    );

    state = state.copyWith(
      learners: state.learners.where((l) => l.id != learnerId).toList(),
      transferredLearners: [
        record,
        ...state.transferredLearners.where((t) => t.id != learnerId),
      ],
      graduatedLearners:
          state.graduatedLearners.where((g) => g.id != learnerId).toList(),
    );

    await _writeFirestore((db) {
      final batch = db.batch();
      _touchYearDoc(batch, db, 'transferred', cleanYear);
      batch.set(
        db
            .collection('transferred')
            .doc(cleanYear)
            .collection('students')
            .doc(learnerId),
        record.toMap(),
      );
      if (active != null) {
        batch.delete(db.collection('learners').doc(learnerId));
      }
      if (exited != null && exited.isGraduated) {
        batch.delete(
          db
              .collection('graduated')
              .doc(exited.exitYear)
              .collection('students')
              .doc(learnerId),
        );
      } else if (exited != null &&
          exited.isTransferred &&
          exited.exitYear != cleanYear) {
        batch.delete(
          db
              .collection('transferred')
              .doc(exited.exitYear)
              .collection('students')
              .doc(learnerId),
        );
      }
      if (lock != null) {
        batch.set(
          db.collection('unique_keys').doc(lock.keyId),
          lock.toFirestoreMap(updatedAt: ts, updatedBy: _actorName),
        );
      }
      return batch.commit();
    });

    final destSuffix = cleanDest != null && cleanDest.isNotEmpty
        ? ' · Destination: $cleanDest'
        : '';
    await _recordAudit(
      action: 'transferred',
      entityType: 'learner',
      entityId: learnerId,
      targetLabel: transferredEntity.name,
      detail:
          'Moved ${transferredEntity.admissionNo} to transferred/$cleanYear/students$destSuffix · Reason: $cleanReason',
      academicYear: cleanYear,
      classroomId: transferredEntity.classroomId,
      learnerId: learnerId,
    );
  }

  /// Re-enrolls a graduated or transferred learner back into active `learners`.
  Future<UniqueConflict?> restoreExitedLearnerToActive({
    required String learnerId,
    String? targetClassroomId,
    String enrollmentStatus = 'Active',
  }) async {
    final record = state.findExitedLearnerById(learnerId);
    if (record == null) {
      return null;
    }

    final conflict = UniquenessRegistry.checkLearnerAdm(
      state,
      record.learner.admissionNo,
      ignoreLearnerId: learnerId,
    );
    if (conflict != null) {
      return conflict;
    }

    final resolvedClassroomId =
        (targetClassroomId != null &&
                state.classrooms.any((c) => c.id == targetClassroomId))
            ? targetClassroomId
            : (state.classrooms.any((c) => c.id == record.learner.classroomId)
                ? record.learner.classroomId
                : (state.classrooms.firstOrNull?.id ??
                    record.learner.classroomId));

    final restored = record.learner.copyWith(
      classroomId: resolvedClassroomId,
      enrollmentStatus: LearnerEntity.isTerminalStatus(enrollmentStatus)
          ? 'Active'
          : enrollmentStatus,
    );
    final lock = UniquenessRegistry.learnerAdmSpec(
      restored,
      archived: false,
      classrooms: state.classrooms,
    );
    final ts = _nowIso();

    state = state.copyWith(
      graduatedLearners:
          state.graduatedLearners.where((g) => g.id != learnerId).toList(),
      transferredLearners:
          state.transferredLearners.where((t) => t.id != learnerId).toList(),
      learners: [
        restored,
        ...state.learners.where((l) => l.id != learnerId),
      ],
    );

    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(
        db.collection('learners').doc(learnerId),
        restored.toMap(),
      );
      batch.delete(
        db
            .collection(record.isGraduated ? 'graduated' : 'transferred')
            .doc(record.exitYear)
            .collection('students')
            .doc(learnerId),
      );
      if (lock != null) {
        batch.set(
          db.collection('unique_keys').doc(lock.keyId),
          lock.toFirestoreMap(updatedAt: ts, updatedBy: _actorName),
        );
      }
      return batch.commit();
    });

    await _recordAudit(
      action: 'restored',
      entityType: 'learner',
      entityId: learnerId,
      targetLabel: restored.name,
      detail:
          'Re-enrolled ${restored.admissionNo} from ${record.exitType}/${record.exitYear}/students to active learners',
      classroomId: restored.classroomId,
      learnerId: learnerId,
    );
    return null;
  }

  Future<UniqueConflict?> upsertSubject(SubjectEntity subject) async {
    final normalized = SubjectEntity(
      id: subject.id,
      code: subject.code.trim().toUpperCase(),
      name: subject.name.trim(),
    );
    final localConflict = UniquenessRegistry.checkSubject(
      state,
      code: normalized.code,
      ignoreSubjectId: normalized.id,
    );
    if (localConflict != null && !localConflict.isSecondaryWarning) {
      return localConflict;
    }
    final existing =
        state.subjects.where((s) => s.id == normalized.id).firstOrNull;
    final prevLock =
        existing == null ? null : UniquenessRegistry.subjectCodeSpec(existing);
    final nextLock = UniquenessRegistry.subjectCodeSpec(normalized);
    final remoteConflict = await _runWithUniqueLock(
      nextLock: nextLock,
      previousLock: prevLock,
      writeEntities: (tx, db) {
        tx.set(db.collection('subjects').doc(normalized.id), normalized.toMap());
      },
    );
    if (remoteConflict != null) {
      return remoteConflict;
    }
    final exists = existing != null;
    final next = exists
        ? state.subjects.map((s) => s.id == normalized.id ? normalized : s).toList()
        : [...state.subjects, normalized];
    state = state.copyWith(subjects: next);
    await _recordAudit(
      action: exists ? 'updated' : 'created',
      entityType: 'subject',
      entityId: normalized.id,
      targetLabel: '${normalized.code}: ${normalized.name}',
      detail: 'Registered subject curriculum track',
    );
    return null;
  }

  Future<void> archiveSubject(
    String subjectId, {
    required String reason,
  }) async {
    final target = state.subjects.where((s) => s.id == subjectId).firstOrNull;
    if (target == null) {
      return;
    }
    final cleanReason =
        reason.trim().isEmpty ? 'Archived by administrator' : reason.trim();
    final ts = _nowIso();
    final archived = ArchivedRecord<SubjectEntity>(
      id: target.id,
      entity: target,
      archivedAt: ts,
      archivedBy: _actorName,
      archivedByUid: _actorId,
      archiveReason: cleanReason,
      sourceCollection: 'subjects',
    );
    final lock = UniquenessRegistry.subjectCodeSpec(target, archived: true);
    state = state.copyWith(
      subjects: state.subjects.where((s) => s.id != subjectId).toList(),
      archivedSubjects: [
        archived,
        ...state.archivedSubjects.where((a) => a.id != subjectId),
      ],
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(
        db.collection('archived_subjects').doc(subjectId),
        archived.toArchiveMap((e) => e.toMap()),
      );
      batch.delete(db.collection('subjects').doc(subjectId));
      if (lock != null) {
        batch.set(
          db.collection('unique_keys').doc(lock.keyId),
          lock.toFirestoreMap(updatedAt: ts, updatedBy: _actorName),
        );
      }
      return batch.commit();
    });
    await _recordAudit(
      action: 'archived',
      entityType: 'subject',
      entityId: subjectId,
      targetLabel: '${target.code}: ${target.name}',
      detail: 'Moved curriculum track to archived_subjects · Reason: $cleanReason',
    );
  }

  Future<UniqueConflict?> restoreSubject(String subjectId) async {
    final record =
        state.archivedSubjects.where((a) => a.id == subjectId).firstOrNull;
    if (record == null) {
      return null;
    }
    final conflict = UniquenessRegistry.checkSubject(
      state,
      code: record.entity.code,
      ignoreSubjectId: subjectId,
    );
    if (conflict != null && !conflict.isSecondaryWarning) {
      return conflict;
    }
    final lock =
        UniquenessRegistry.subjectCodeSpec(record.entity, archived: false);
    final ts = _nowIso();
    state = state.copyWith(
      archivedSubjects:
          state.archivedSubjects.where((a) => a.id != subjectId).toList(),
      subjects: [
        ...state.subjects.where((s) => s.id != subjectId),
        record.entity,
      ],
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(
        db.collection('subjects').doc(subjectId),
        record.entity.toMap(),
      );
      batch.delete(db.collection('archived_subjects').doc(subjectId));
      if (lock != null) {
        batch.set(
          db.collection('unique_keys').doc(lock.keyId),
          lock.toFirestoreMap(updatedAt: ts, updatedBy: _actorName),
        );
      }
      return batch.commit();
    });
    await _recordAudit(
      action: 'restored',
      entityType: 'subject',
      entityId: subjectId,
      targetLabel: '${record.entity.code}: ${record.entity.name}',
      detail: 'Restored curriculum track from archived_subjects',
    );
    return null;
  }

  Future<void> deleteSubject(String subjectId) =>
      archiveSubject(subjectId, reason: 'Archived by administrator');

  Future<void> archiveClassroom(
    String classroomId, {
    required String reason,
  }) async {
    final target =
        state.classrooms.where((c) => c.id == classroomId).firstOrNull;
    if (target == null) {
      return;
    }
    final cleanReason =
        reason.trim().isEmpty ? 'Archived by administrator' : reason.trim();
    final ts = _nowIso();
    final archived = ArchivedRecord<ClassroomEntity>(
      id: target.id,
      entity: target,
      archivedAt: ts,
      archivedBy: _actorName,
      archivedByUid: _actorId,
      archiveReason: cleanReason,
      sourceCollection: 'classrooms',
    );
    final lock = UniquenessRegistry.classroomSpec(target, archived: true);
    state = state.copyWith(
      classrooms: state.classrooms.where((c) => c.id != classroomId).toList(),
      archivedClassrooms: [
        archived,
        ...state.archivedClassrooms.where((a) => a.id != classroomId),
      ],
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(
        db.collection('archived_classrooms').doc(classroomId),
        archived.toArchiveMap((e) => e.toMap()),
      );
      batch.delete(db.collection('classrooms').doc(classroomId));
      if (lock != null) {
        batch.set(
          db.collection('unique_keys').doc(lock.keyId),
          lock.toFirestoreMap(updatedAt: ts, updatedBy: _actorName),
        );
      }
      return batch.commit();
    });
    await _recordAudit(
      action: 'archived',
      entityType: 'classroom',
      entityId: classroomId,
      targetLabel: target.name,
      detail: 'Moved classroom stream to archived_classrooms · Reason: $cleanReason',
      classroomId: classroomId,
    );
  }

  Future<UniqueConflict?> restoreClassroom(String classroomId) async {
    final record =
        state.archivedClassrooms.where((a) => a.id == classroomId).firstOrNull;
    if (record == null) {
      return null;
    }
    final conflict = UniquenessRegistry.checkClassroom(
      state,
      gradeLevel: record.entity.gradeLevel,
      streamOrName: extractStreamName(record.entity).isNotEmpty
          ? extractStreamName(record.entity)
          : record.entity.name,
      ignoreClassroomId: classroomId,
    );
    if (conflict != null) {
      return conflict;
    }
    final lock =
        UniquenessRegistry.classroomSpec(record.entity, archived: false);
    final ts = _nowIso();
    state = state.copyWith(
      archivedClassrooms:
          state.archivedClassrooms.where((a) => a.id != classroomId).toList(),
      classrooms: sortClassroomsByGrade([
        ...state.classrooms.where((c) => c.id != classroomId),
        record.entity,
      ]),
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(
        db.collection('classrooms').doc(classroomId),
        record.entity.toMap(),
      );
      batch.delete(db.collection('archived_classrooms').doc(classroomId));
      if (lock != null) {
        batch.set(
          db.collection('unique_keys').doc(lock.keyId),
          lock.toFirestoreMap(updatedAt: ts, updatedBy: _actorName),
        );
      }
      return batch.commit();
    });
    await _recordAudit(
      action: 'restored',
      entityType: 'classroom',
      entityId: classroomId,
      targetLabel: record.entity.name,
      detail: 'Restored classroom stream from archived_classrooms',
      classroomId: classroomId,
    );
    return null;
  }

  Future<void> deleteClassroom(String classroomId) =>
      archiveClassroom(classroomId, reason: 'Archived by administrator');

  Future<({int migratedCount, Set<String> yearsTouched})>
      migrateLegacyRecordsToYearGroups() async {
    if (!useFirestore || _db == null) {
      return (migratedCount: 0, yearsTouched: <String>{});
    }
    final role = _currentUser?.role ?? PortalRole.admin;
    if (role != PortalRole.admin) {
      throw StateError('Only school administrators can migrate year archives.');
    }

    final db = _db;
    final snaps = await Future.wait([
      db.collection('scheme_strands').get(),
      db.collection('scheme_substrands').get(),
      db.collection('diary_entries').get(),
      db.collection('assessment_entries').get(),
      db.collection('lesson_plans').get(),
      db.collection('attendance_records').get(),
      db.collection('timetable_slots').get(),
      db.collection('school_events').get(),
      db.collection('audit_logs').get(),
    ]);

    final ops = <({DocumentReference<Map<String, dynamic>> ref, Map<String, dynamic> data, bool merge})>[];
    final touchedYearRoots = <String, Set<String>>{};
    final yearsTouched = <String>{};
    var migrated = 0;

    void stageYearDoc(String root, String year) {
      yearsTouched.add(year);
      touchedYearRoots.putIfAbsent(root, () => {}).add(year);
    }

    final strandYearById = <String, String>{
      for (final s in state.strands) s.id: s.effectiveAcademicYear,
    };
    final strandGradeById = <String, String?>{
      for (final s in state.strands) s.id: s.gradeLevel ?? _gradeForClassroom(s.classroomId),
    };

    for (final doc in snaps[0].docs) {
      final s = SchemeStrandEntity.fromMap(doc.id, doc.data());
      final yr = s.effectiveAcademicYear;
      final enriched = s.copyWith(
        academicYear: yr,
        gradeLevel: s.gradeLevel ?? _gradeForClassroom(s.classroomId),
      );
      strandYearById[s.id] = yr;
      strandGradeById[s.id] = enriched.gradeLevel;
      stageYearDoc('schemes_by_year', yr);
      ops.add((
        ref: db.collection('schemes_by_year').doc(yr).collection('strands').doc(s.id),
        data: enriched.toMap(),
        merge: true,
      ));
      migrated++;
    }

    for (final doc in snaps[1].docs) {
      final sub = SchemeSubstrandEntity.fromMap(doc.id, doc.data());
      final yr = sub.academicYear ?? strandYearById[sub.strandId] ?? sub.effectiveAcademicYear;
      final enriched = sub.copyWith(
        academicYear: yr,
        gradeLevel: sub.gradeLevel ?? strandGradeById[sub.strandId],
      );
      stageYearDoc('schemes_by_year', yr);
      ops.add((
        ref: db.collection('schemes_by_year').doc(yr).collection('substrands').doc(sub.id),
        data: enriched.toMap(),
        merge: true,
      ));
      migrated++;
    }

    for (final doc in snaps[2].docs) {
      final e = DiaryEntryEntity.fromMap(doc.id, doc.data());
      final yr = e.effectiveAcademicYear;
      final enriched = e.copyWith(
        academicYear: yr,
        gradeLevel: e.gradeLevel ?? _gradeForClassroom(e.classroomId),
      );
      stageYearDoc('diary_by_year', yr);
      ops.add((
        ref: db.collection('diary_by_year').doc(yr).collection('entries').doc(e.id),
        data: enriched.toMap(),
        merge: true,
      ));
      migrated++;
    }

    for (final doc in snaps[3].docs) {
      final a = AssessmentEntryEntity.fromMap(doc.id, doc.data());
      final yr = a.effectiveAcademicYear;
      final lrn = state.findAnyLearnerById(a.learnerId);
      final clsId = a.classroomId ?? lrn?.classroomId;
      final enriched = a.copyWith(
        academicYear: yr,
        classroomId: clsId,
        gradeLevel: a.gradeLevel ?? _gradeForClassroom(clsId),
      );
      stageYearDoc('assessments_by_year', yr);
      ops.add((
        ref: db.collection('assessments_by_year').doc(yr).collection('entries').doc(a.id),
        data: enriched.toMap(),
        merge: true,
      ));
      migrated++;
    }

    for (final doc in snaps[4].docs) {
      final lp = LessonPlanEntity.fromMap(doc.id, doc.data());
      final yr = lp.effectiveAcademicYear;
      final enriched = lp.copyWith(
        academicYear: yr,
        gradeLevel: lp.gradeLevel ?? _gradeForClassroom(lp.classroomId),
      );
      stageYearDoc('lessons_by_year', yr);
      ops.add((
        ref: db.collection('lessons_by_year').doc(yr).collection('entries').doc(lp.id),
        data: enriched.toMap(),
        merge: true,
      ));
      migrated++;
    }

    for (final doc in snaps[5].docs) {
      final r = AttendanceRecordEntity.fromMap(doc.id, doc.data());
      final yr = r.effectiveAcademicYear;
      final enriched = r.copyWith(
        academicYear: yr,
        gradeLevel: r.gradeLevel ?? _gradeForClassroom(r.classroomId),
      );
      stageYearDoc('attendance_by_year', yr);
      ops.add((
        ref: db.collection('attendance_by_year').doc(yr).collection('entries').doc(doc.id),
        data: enriched.toMap(),
        merge: true,
      ));
      migrated++;
    }

    for (final doc in snaps[6].docs) {
      final s = TimetableSlotEntity.fromMap(doc.id, doc.data());
      final yr = s.effectiveAcademicYear;
      final enriched = s.copyWith(
        academicYear: yr,
        gradeLevel: s.gradeLevel ?? _gradeForClassroom(s.classroomId),
      );
      stageYearDoc('timetable_by_year', yr);
      ops.add((
        ref: db.collection('timetable_by_year').doc(yr).collection('entries').doc(s.id),
        data: enriched.toMap(),
        merge: true,
      ));
      migrated++;
    }

    for (final doc in snaps[7].docs) {
      final ev = SchoolEventEntity.fromMap(doc.id, doc.data());
      final yr = ev.effectiveAcademicYear;
      final enriched = ev.copyWith(
        academicYear: yr,
        gradeLevel: ev.gradeLevel ?? _gradeForClassroom(ev.classroomId),
      );
      stageYearDoc('events_by_year', yr);
      ops.add((
        ref: db.collection('events_by_year').doc(yr).collection('entries').doc(ev.id),
        data: enriched.toMap(),
        merge: true,
      ));
      migrated++;
    }

    for (final doc in snaps[8].docs) {
      final log = AuditLogEntry.fromMap(doc.id, doc.data());
      final yr = log.effectiveAcademicYear;
      final enriched = log.copyWith(
        academicYear: yr,
        gradeLevel: log.gradeLevel ??
            _gradeForClassroom(log.classroomId) ??
            _gradeForLearner(log.learnerId),
      );
      stageYearDoc('audits', yr);
      ops.add((
        ref: db.collection('audits').doc(yr).collection('entries').doc(log.id),
        data: enriched.toMap(),
        merge: true,
      ));
      migrated++;
    }

    for (final root in touchedYearRoots.entries) {
      for (final yr in root.value) {
        ops.add((
          ref: db.collection(root.key).doc(yr),
          data: _yearDocPayload(yr),
          merge: true,
        ));
      }
    }

    final existingYearIds = state.academicYears.map((y) => y.year).toSet();
    final updatedYearList = [...state.academicYears];
    for (final yr in yearsTouched) {
      if (!existingYearIds.contains(yr)) {
        final yearDoc = AcademicYearEntity(
          year: yr,
          label: 'Academic Year $yr',
          status: yr == state.activeAcademicYear
              ? AcademicYearStatus.active
              : (yr.compareTo(state.activeAcademicYear) > 0
                  ? AcademicYearStatus.planned
                  : AcademicYearStatus.archived),
          createdAt: _nowIso(),
          updatedAt: _nowIso(),
          updatedBy: _actorName,
        );
        updatedYearList.add(yearDoc);
        ops.add((
          ref: db.collection('academic_years').doc(yr),
          data: yearDoc.toMap(),
          merge: true,
        ));
      }
    }

    if (ops.isNotEmpty) {
      await _writeFirestore((db) async {
        const chunkSize = 350;
        for (var i = 0; i < ops.length; i += chunkSize) {
          final batch = db.batch();
          final end = (i + chunkSize) > ops.length ? ops.length : i + chunkSize;
          for (var j = i; j < end; j++) {
            final op = ops[j];
            if (op.merge) {
              batch.set(op.ref, op.data, SetOptions(merge: true));
            } else {
              batch.set(op.ref, op.data);
            }
          }
          await batch.commit();
        }
      });
    }

    state = state.copyWith(
      academicYears: sortAcademicYearsDescending(updatedYearList),
    );
    await _recordAudit(
      action: 'migrated',
      entityType: 'academic_year',
      entityId: 'legacy_year_partition',
      targetLabel: 'Chronological year partition sync',
      detail: 'Copied $migrated legacy records into ${yearsTouched.length} academic year partition${yearsTouched.length == 1 ? '' : 's'} (${(yearsTouched.toList()..sort()).join(', ')})',
      academicYear: state.activeAcademicYear,
    );

    return (migratedCount: migrated, yearsTouched: yearsTouched);
  }

  Future<void> removeSampleData() async {
    final now = _nowIso();
    final archivedDemoLearners = [
      for (final l in state.learners)
        ArchivedRecord<LearnerEntity>(
          id: l.id,
          entity: l,
          archivedAt: now,
          archivedBy: _actorName,
          archivedByUid: _actorId,
          archiveReason: 'Sample demo data cleared',
          sourceCollection: 'learners',
        ),
    ];
    final knownYears = {
      ...state.academicYears.map((y) => y.year),
      state.activeAcademicYear,
      '2025',
      '2026',
      '2027',
    };
    state = state.copyWith(
      learners: const [],
      archivedLearners: [
        ...archivedDemoLearners,
        ...state.archivedLearners,
      ],
      diaryEntries: const [],
      assessments: const [],
      attendanceRecords: const [],
      lessonPlans: const [],
      timetableSlots: const [],
    );
    await _writeFirestore((db) async {
      final refsToDelete = <DocumentReference<Map<String, dynamic>>>[];
      final ops = <({DocumentReference<Map<String, dynamic>> ref, Map<String, dynamic> data})>[];
      final learnerSnap = await db.collection('learners').get();
      for (final doc in learnerSnap.docs) {
        ops.add((
          ref: db.collection('archived_learners').doc(doc.id),
          data: {
            ...doc.data(),
            'archivedAt': now,
            'archivedBy': _actorName,
            'archivedByUid': _actorId,
            'archiveReason': 'Sample demo data cleared',
            'sourceCollection': 'learners',
          },
        ));
        refsToDelete.add(doc.reference);
      }
      for (final col in [
        'diary_entries',
        'assessment_entries',
        'attendance_records',
        'lesson_plans',
        'timetable_slots',
      ]) {
        final snap = await db.collection(col).get();
        for (final doc in snap.docs) {
          refsToDelete.add(doc.reference);
        }
      }
      for (final yr in knownYears) {
        for (final root in [
          'diary_by_year',
          'assessments_by_year',
          'attendance_by_year',
          'lessons_by_year',
          'timetable_by_year',
        ]) {
          final snap = await db.collection(root).doc(yr).collection('entries').get();
          for (final doc in snap.docs) {
            refsToDelete.add(doc.reference);
          }
        }
      }
      const chunkSize = 350;
      for (var i = 0; i < ops.length; i += chunkSize) {
        final batch = db.batch();
        final end = (i + chunkSize) > ops.length ? ops.length : i + chunkSize;
        for (var j = i; j < end; j++) {
          batch.set(ops[j].ref, ops[j].data);
        }
        await batch.commit();
      }
      for (var i = 0; i < refsToDelete.length; i += chunkSize) {
        final batch = db.batch();
        final end = (i + chunkSize) > refsToDelete.length
            ? refsToDelete.length
            : i + chunkSize;
        for (var j = i; j < end; j++) {
          batch.delete(refsToDelete[j]);
        }
        await batch.commit();
      }
    });
    await _recordAudit(
      action: 'cleared',
      entityType: 'school_data',
      entityId: 'sample_records',
      targetLabel: 'Sample / Demo School Records',
      detail: 'Archived sample learners to archived_learners and cleared sample diary, attendance, and timetable data for real setup',
    );
  }
}

