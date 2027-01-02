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
import 'reference_cache.dart';
import 'school_entity.dart';
import 'teacher_scope.dart';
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

class LearnerBatchSaveResult {
  const LearnerBatchSaveResult({
    required this.savedCount,
    this.createdCount = 0,
    this.updatedCount = 0,
    this.blockedConflicts = const [],
  });

  final int savedCount;
  final int createdCount;
  final int updatedCount;
  final List<String> blockedConflicts;
}

class SchoolEcsNotifier extends StateNotifier<SchoolEcsState> {
  SchoolEcsNotifier({
    required this.useFirestore,
    FirebaseFirestore? firestore,
    AuthUser? currentUser,
    this._parentRollCallFetcher,
  }) : _db = firestore,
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
    _refCache = ReferenceCatalogCacheStore(
      userKey: currentUser?.uid ?? 'local',
    );
    if (useFirestore && currentUser != null) {
      final cached = _refCache.load();
      if (cached != null) {
        final isParent = currentUser.role == PortalRole.parent;
        super.state = state.copyWith(
          activeAcademicYear: cached.activeAcademicYear,
          academicYears: cached.academicYears,
          subjects: cached.subjects,
          classrooms: cached.classrooms,
          teachers: cached.teachers,
          locations: cached.locations,
          scheduleDays: cached.scheduleDays,
          schoolEvents: cached.schoolEvents,
          strands: cached.strands,
          substrands: cached.substrands,
          cachedActiveLearnersCount: isParent
              ? null
              : cached.cachedActiveLearnersCount,
          schoolName: cached.schoolName,
        );
      }
    }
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
  final Future<List<AttendanceRecordEntity>> Function()? _parentRollCallFetcher;
  late final OfflineWriteQueueStore _offlineQueue;
  late final ReferenceCatalogCacheStore _refCache;
  bool _isFlushingQueue = false;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final Map<String, String> _streamErrors = {};
  final Map<String, Future<void>> _inFlightLoads = {};

  @override
  set state(SchoolEcsState value) {
    final prev = super.state;
    final resolved =
        (value.isScopeLoaded('learners:ALL') &&
            _currentUser?.role != PortalRole.parent)
        ? value.copyWith(cachedActiveLearnersCount: value.activeLearners.length)
        : value;
    super.state = resolved;
    if (useFirestore &&
        _currentUser != null &&
        _currentUser.role != PortalRole.parent &&
        (resolved.subjects.length != prev.subjects.length ||
            resolved.classrooms.length != prev.classrooms.length ||
            resolved.teachers.length != prev.teachers.length ||
            resolved.locations.length != prev.locations.length ||
            resolved.schoolEvents.length != prev.schoolEvents.length ||
            resolved.strands.length != prev.strands.length ||
            resolved.substrands.length != prev.substrands.length ||
            resolved.activeAcademicYear != prev.activeAcademicYear ||
            resolved.schoolName != prev.schoolName ||
            resolved.cachedActiveLearnersCount !=
                prev.cachedActiveLearnersCount)) {
      _refCache.saveFromState(resolved);
    }
  }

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
    state = state.copyWith(syncError: _streamErrors.values.first);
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
          if (op.yearRootCollection == 'audits' && op.yearId != null) {
            final yearKey = '${op.yearRootCollection}::${op.yearId}';
            if (touchedYears.add(yearKey)) {
              _touchYearDoc(batch, db, 'audits', op.yearId!);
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
            syncError: _streamErrors.isNotEmpty
                ? _streamErrors.values.first
                : null,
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
        final msg = _friendlyFirestoreError(err, contextLabel: 'Offline queue');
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

  /// Scans all loaded records locally for duplicate identifiers and logs an
  /// integrity audit entry without maintaining any remote lock index.
  Future<SchoolIntegrityReport> auditWorkspaceIntegrity() async {
    final report = UniquenessRegistry.auditWorkspace(state);
    await _recordAudit(
      action: 'audited',
      entityType: 'workspace_integrity',
      entityId: 'workspace_integrity',
      targetLabel: 'School data integrity audit',
      detail:
          'Audited ${report.checkedRecordsCount} records (${report.duplicateGroups.length} duplicate group(s) flagged)',
    );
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
    final cls = state.classrooms
        .where((c) => c.id == classroomId.trim())
        .firstOrNull;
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
    AuditCategory? category,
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
    final resolvedCategory =
        category ?? AuditCategory.forEntityType(entityType);
    final resolvedGrade =
        gradeLevel ??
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
      auditCategory: resolvedCategory.collectionName,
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
            .collection(resolvedCategory.collectionName)
            .doc(entry.id),
        entry.toMap(),
      );
      return batch.commit();
    });
  }

  Future<AuditLogEntry> addManualAuditEntry({
    required String targetLabel,
    required String detail,
    AuditCategory? category,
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
    final resolvedCategory =
        category ?? AuditCategory.forEntityType(entityType);
    final cleanClass = (classroomId?.trim().isNotEmpty ?? false)
        ? classroomId!.trim()
        : null;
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
      auditCategory: resolvedCategory.collectionName,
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
            .collection(resolvedCategory.collectionName)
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
    final existing = state.auditLogs
        .where((a) => a.id == updated.id)
        .firstOrNull;
    final oldYear =
        existing?.effectiveAcademicYear ??
        _resolveYear(
          explicitYear: updated.academicYear,
          isoDate: updated.timestamp,
        );
    final oldCategory = existing?.resolvedCategory ?? updated.resolvedCategory;
    final newYear = _resolveYear(
      explicitYear: updated.academicYear ?? oldYear,
      isoDate: updated.timestamp,
    );
    final newCategory = updated.resolvedCategory;
    final cleanClass = (updated.classroomId?.trim().isNotEmpty ?? false)
        ? updated.classroomId!.trim()
        : null;
    final resolvedGrade = (updated.gradeLevel?.trim().isNotEmpty ?? false)
        ? normalizeGradeLevel(updated.gradeLevel!)
        : _gradeForClassroom(cleanClass);

    final enriched = updated.copyWith(
      auditCategory: newCategory.collectionName,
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
            .collection(newCategory.collectionName)
            .doc(enriched.id),
        enriched.toMap(),
      );
      if (oldYear != newYear || oldCategory != newCategory) {
        batch.delete(
          db
              .collection('audits')
              .doc(oldYear)
              .collection(oldCategory.collectionName)
              .doc(enriched.id),
        );
      }
      await batch.commit();
    });
  }

  Future<void> deleteAuditEntry(
    String entryId, {
    String? academicYear,
    AuditCategory? category,
  }) async {
    final role = _currentUser?.role ?? PortalRole.admin;
    if (role == PortalRole.parent) {
      throw StateError('Parents cannot delete audit records.');
    }
    final existing = state.auditLogs.where((a) => a.id == entryId).firstOrNull;
    if (role == PortalRole.teacher &&
        existing != null &&
        existing.actorId != _actorId &&
        existing.entityType != 'manual_audit') {
      throw StateError('Teachers can only delete manual notes they authored.');
    }
    final targetYear = normalizeAcademicYear(
      academicYear ??
          existing?.effectiveAcademicYear ??
          state.activeAcademicYear,
    );
    final targetCategory =
        category ?? existing?.resolvedCategory ?? AuditCategory.adminAudits;
    state = state.copyWith(
      auditLogs: state.auditLogs.where((a) => a.id != entryId).toList(),
    );
    await _writeFirestore((db) {
      return db
          .collection('audits')
          .doc(targetYear)
          .collection(targetCategory.collectionName)
          .doc(entryId)
          .delete();
    });
  }

  String _scopeKey(String module, [String? classroomId, String? academicYear]) {
    final clean = classroomId?.trim();
    if (module == 'learners' ||
        module == 'schemes' ||
        module == 'events' ||
        module == 'exited_learners') {
      if (clean == null || clean.isEmpty || clean == 'ALL') {
        return '$module:ALL';
      }
      return '$module:$clean';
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
    final updated = existing
        .map((item) => incomingById[idOf(item)] ?? item)
        .toList();
    final existingIds = existing.map(idOf).toSet();
    final fresh = incoming
        .where((item) => !existingIds.contains(idOf(item)))
        .toList();
    return prependFresh ? [...fresh, ...updated] : [...updated, ...fresh];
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
    final existing = state.academicYears
        .where((y) => y.year == year)
        .firstOrNull;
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
      detail:
          'Status: ${enriched.status.label} · Active term: ${enriched.activeTerm}',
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
          final records =
              snap.docs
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

  Future<({AnnualRolloverRecord? record, String? error})>
  executeAnnualRollover({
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

    final snapByLearnerId = {for (final s in plan.snapshots) s.learnerId: s};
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

    final existingFrom = state.academicYears
        .where((y) => y.year == cleanFrom)
        .firstOrNull;
    final existingTo = state.academicYears
        .where((y) => y.year == cleanTo)
        .firstOrNull;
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
          <
            ({
              DocumentReference<Map<String, dynamic>> ref,
              Map<String, dynamic> data,
              bool merge,
            })
          >[];
      final deletes = <DocumentReference<Map<String, dynamic>>>[];

      for (final cls in createdClassrooms) {
        ops.add((
          ref: db.collection('classrooms').doc(cls.id),
          data: cls.toMap(),
          merge: false,
        ));
      }
      for (final learner in promotedLearnersToWrite) {
        ops.add((
          ref: db.collection('learners').doc(learner.id),
          data: learner.toMap(),
          merge: true,
        ));
      }
      if (newlyGraduatedRecords.isNotEmpty) {
        for (final grad in newlyGraduatedRecords) {
          ops.add((
            ref: db.collection('exited_learners').doc(grad.id),
            data: grad.toMap(),
            merge: false,
          ));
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
        final end = (i + chunkSize) > deletes.length
            ? deletes.length
            : i + chunkSize;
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
          'Promoted ${plan.promotedCount} learner(s), moved ${plan.graduatedCount} graduate(s) to exited_learners ($cleanFrom), auto-created ${createdClassrooms.length} classroom stream(s)',
      academicYear: cleanTo,
    );

    if (useFirestore) {
      await ensureYearWorkspaceLoaded(cleanTo);
    }

    return (record: record, error: null);
  }

  Future<({AnnualRolloverRecord? record, String? error})>
  rollBackAnnualProceedings({String? rolloverId}) async {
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

    final occupiedClassroomIds = revertedActiveLearners
        .map((l) => l.classroomId)
        .toSet();
    final createdSet = target.createdClassroomIds.toSet();
    final removedClassrooms = <ClassroomEntity>[];
    final keptClassrooms = <ClassroomEntity>[];
    for (final cls in state.classrooms) {
      if (createdSet.contains(cls.id) &&
          !occupiedClassroomIds.contains(cls.id)) {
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
          y.copyWith(status: prevStatus, updatedAt: now, updatedBy: _actorName),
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
          <
            ({
              DocumentReference<Map<String, dynamic>> ref,
              Map<String, dynamic> data,
              bool merge,
            })
          >[];
      final deletes = <DocumentReference<Map<String, dynamic>>>[];

      for (final learner in learnersToRestore) {
        writes.add((
          ref: db.collection('learners').doc(learner.id),
          data: learner.toMap(),
          merge: true,
        ));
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
        deletes.add(db.collection('exited_learners').doc(gradDel.learnerId));
      }
      for (final cls in removedClassrooms) {
        deletes.add(db.collection('classrooms').doc(cls.id));
      }

      const chunkSize = 320;
      for (var i = 0; i < writes.length; i += chunkSize) {
        final batch = db.batch();
        final end = (i + chunkSize) > writes.length
            ? writes.length
            : i + chunkSize;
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
        final end = (i + chunkSize) > deletes.length
            ? deletes.length
            : i + chunkSize;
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
        final nextLoading = state.loadingScopes
            .where((s) => s != scope)
            .toSet();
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
          final nextLoading = state.loadingScopes
              .where((s) => s != scope)
              .toSet();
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
    final byId = <String, T>{for (final item in current) idOf(item): item};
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

    // 1. Live school & class calendar events (flat collection)
    _subscriptions.add(
      db.collection('school_events').snapshots().listen((snap) {
        if (!mounted) return;
        _clearStreamError('Events live sync');
        if (snap.docChanges.isEmpty) return;
        final nextEvents = _applySnapshotDocChanges(
          state.schoolEvents,
          snap.docChanges,
          (id, data) => SchoolEventEntity.fromMap(id, data),
          (e) => e.id,
          sortBy: (a, b) => a.date.compareTo(b.date),
        );
        state = state.copyWith(schoolEvents: nextEvents);
      }, onError: (err) => _recordStreamError('Events live sync', err)),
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
              .collection('diary_entries')
              .where('learnerId', whereIn: chunk)
              .snapshots()
              .listen((snap) {
                if (!mounted) return;
                _clearStreamError('Diary live sync');
                if (snap.docChanges.isEmpty) return;
                final nextDiary = _applySnapshotDocChanges(
                  state.diaryEntries,
                  snap.docChanges,
                  (id, data) => DiaryEntryEntity.fromMap(id, data),
                  (e) => e.id,
                  sortBy: (a, b) => b.date.compareTo(a.date),
                );
                state = state.copyWith(diaryEntries: nextDiary);
              }, onError: (err) => _recordStreamError('Diary live sync', err)),
        );
        _subscriptions.add(
          db
              .collection('attendance_records')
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
                    (id, data) => AttendanceRecordEntity.fromMap(id, data),
                    (r) => '${r.learnerId}_${r.date}',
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

    // Staff live operational sync: recent 14 days of attendance + diary (flat collections)
    final recentAttCutoff = DateTime.now()
        .subtract(const Duration(days: 14))
        .toIso8601String()
        .substring(0, 10);
    _subscriptions.add(
      db
          .collection('diary_entries')
          .where('date', isGreaterThanOrEqualTo: recentAttCutoff)
          .snapshots()
          .listen((snap) {
            if (!mounted) return;
            _clearStreamError('Diary live sync');
            if (snap.docChanges.isEmpty) return;
            final nextDiary = _applySnapshotDocChanges(
              state.diaryEntries,
              snap.docChanges,
              (id, data) => DiaryEntryEntity.fromMap(id, data),
              (e) => e.id,
              sortBy: (a, b) => b.date.compareTo(a.date),
            );
            state = state.copyWith(diaryEntries: nextDiary);
          }, onError: (err) => _recordStreamError('Diary live sync', err)),
    );
    _subscriptions.add(
      db
          .collection('roll_calls')
          .where('date', isGreaterThanOrEqualTo: recentAttCutoff)
          .snapshots()
          .listen((snap) {
            if (!mounted) return;
            _clearStreamError('Attendance live sync');
            if (snap.docChanges.isEmpty) return;
            var nextAtt = [...state.attendanceRecords];
            for (final change in snap.docChanges) {
              final data = change.doc.data();
              if (data == null) continue;
              final rc = ClassRollCall.fromMap(change.doc.id, data);
              if (rc.classroomId.isEmpty || rc.date.isEmpty) continue;
              nextAtt.removeWhere(
                (r) => r.classroomId == rc.classroomId && r.date == rc.date,
              );
              if (change.type != DocumentChangeType.removed) {
                nextAtt.addAll(rc.expandToRecords());
              }
            }
            nextAtt.sort((a, b) => b.date.compareTo(a.date));
            state = state.copyWith(attendanceRecords: nextAtt);
          }, onError: (err) => _recordStreamError('Attendance live sync', err)),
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
        final diaryFuture = Future.wait([
          for (final chunk in chunks)
            db
                .collection('diary_entries')
                .where('learnerId', whereIn: chunk)
                .get(),
        ]);
        final assessFuture = Future.wait([
          for (final chunk in chunks)
            db
                .collection('assessment_entries')
                .where('learnerId', whereIn: chunk)
                .get(),
        ]);
        final attFuture = Future.wait([
          for (final chunk in chunks)
            db
                .collection('attendance_records')
                .where('learnerId', whereIn: chunk)
                .get(),
        ]);

        final parentRollCallFuture = _parentRollCallFetcher != null
            ? _parentRollCallFetcher().catchError(
                (_) => const <AttendanceRecordEntity>[],
              )
            : Future.value(const <AttendanceRecordEntity>[]);

        final learnerSnaps = await learnerSnapsFuture;
        final diarySnaps = await diaryFuture;
        final assessSnaps = await assessFuture;
        final attSnaps = await attFuture;
        final parentRollCallRecords = await parentRollCallFuture;

        final learners = learnerSnaps
            .expand((s) => s.docs)
            .map((d) => LearnerEntity.fromMap(d.id, d.data()))
            .toList();

        // Also resolve any linked children stored in flat exited_learners.
        final activeIds = learners.map((l) => l.id).toSet();
        final missingIds = scopedIds
            .where((id) => !activeIds.contains(id))
            .toList();
        final parentGraduated = <ExitedLearnerRecord>[];
        final parentTransferred = <ExitedLearnerRecord>[];
        if (missingIds.isNotEmpty) {
          for (final chunk in _chunksOf10(missingIds)) {
            try {
              final exitedSnap = await db
                  .collection('exited_learners')
                  .where(FieldPath.documentId, whereIn: chunk)
                  .get();
              for (final doc in exitedSnap.docs) {
                final rec = ExitedLearnerRecord.fromMap(
                  doc.id,
                  doc.data(),
                  defaultExitType: 'graduated',
                  defaultYear: state.activeAcademicYear,
                );
                if (rec.isTransferred) {
                  parentTransferred.add(rec);
                } else {
                  parentGraduated.add(rec);
                }
              }
            } on FirebaseException catch (err) {
              if (err.code != 'permission-denied') rethrow;
            }
          }
        }

        final diary =
            diarySnaps
                .expand((s) => s.docs)
                .map((d) => DiaryEntryEntity.fromMap(d.id, d.data()))
                .toList()
              ..sort((a, b) => b.date.compareTo(a.date));
        final assessments =
            assessSnaps
                .expand((s) => s.docs)
                .map((d) => AssessmentEntryEntity.fromMap(d.id, d.data()))
                .toList()
              ..sort((a, b) => b.date.compareTo(a.date));
        final legacyAttendance = attSnaps
            .expand((s) => s.docs)
            .map((d) => AttendanceRecordEntity.fromMap(d.id, d.data()))
            .toList();
        final attendance = _mergeById(
          legacyAttendance,
          parentRollCallRecords,
          (r) => '${r.learnerId}_${r.date}',
          prependFresh: true,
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

  Future<List<QueryDocumentSnapshot<Map<String, dynamic>>>>
  _optionalCatalogDocs(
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
        String? fetchedSchoolName;
        try {
          final profileDoc = await db
              .collection('school_settings')
              .doc('profile')
              .get();
          final rawName = (profileDoc.data()?['schoolName'] as String?)?.trim();
          if (rawName != null && rawName.isNotEmpty) {
            fetchedSchoolName = rawName;
          }
        } catch (_) {
          // Keep current/cached schoolName if school_settings/profile is absent.
        }
        if (!mounted) return;

        final subjects = snaps[0].docs
            .map((d) => SubjectEntity.fromMap(d.id, d.data()))
            .toList();
        final classrooms = sortClassroomsByGrade(
          snaps[1].docs
              .map((d) => ClassroomEntity.fromMap(d.id, d.data()))
              .toList(),
        );
        final teachers = snaps[2].docs
            .map((d) => TeacherEntity.fromMap(d.id, d.data()))
            .toList();
        final locations = snaps[3].docs
            .map((d) => LocationEntity.fromMap(d.id, d.data()))
            .toList();
        final schemas = snaps[4].docs
            .map((d) => DynamicFieldDefinition.fromMap(d.id, d.data()))
            .toList();
        final widgets =
            snaps[5].docs
                .map((d) => PageWidgetDefinition.fromMap(d.id, d.data()))
                .toList()
              ..sort((a, b) => a.order.compareTo(b.order));
        final days =
            snaps[6].docs
                .map((d) => ScheduleDayEntity.fromMap(d.id, d.data()))
                .toList()
              ..sort((a, b) => a.order.compareTo(b.order));
        final flatEvents =
            snaps[7].docs
                .map((d) => SchoolEventEntity.fromMap(d.id, d.data()))
                .toList()
              ..sort((a, b) => a.date.compareTo(b.date));
        final fetchedYears = optionalFutures[0]
            .map((d) => AcademicYearEntity.fromMap(d.id, d.data()))
            .toList();
        final resources =
            optionalFutures[1]
                .map((d) => LearningResourceEntity.fromMap(d.id, d.data()))
                .toList()
              ..sort((a, b) => a.code.compareTo(b.code));
        final methods =
            optionalFutures[2]
                .map((d) => AssessmentMethodEntity.fromMap(d.id, d.data()))
                .toList()
              ..sort((a, b) => a.code.compareTo(b.code));
        final storedTags = optionalFutures[3]
            .map((d) => CurriculumTagEntity.fromMap(d.id, d.data()))
            .toList();
        final storedRubrics = optionalFutures[4]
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

        state = state.copyWith(
          subjects: subjects,
          classrooms: classrooms,
          teachers: teachers,
          locations: locations,
          dynamicFields: schemas,
          pageWidgets: widgets.isEmpty
              ? initialSchoolEcsState.pageWidgets
              : widgets,
          scheduleDays: days,
          schoolEvents: flatEvents,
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
          schoolName: fetchedSchoolName ?? state.schoolName,
        );
        _refCache.saveFromState(state);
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

  /// Updates the school display name in `school_settings/profile` and caches it locally.
  Future<String?> updateSchoolName(String rawName) async {
    if (_currentUser?.role != PortalRole.admin) {
      return 'Only administrators can update the school name.';
    }
    final clean = rawName.trim();
    if (clean.isEmpty) {
      return 'Enter a school name before saving.';
    }
    if (clean.length > 120) {
      return 'School name must be 120 characters or fewer.';
    }
    state = state.copyWith(schoolName: clean);
    _refCache.saveFromState(state);
    await _writeFirestore(
      (db) => db.collection('school_settings').doc('profile').set({
        'schoolName': clean,
        'updatedAt': _nowIso(),
        'updatedBy': _actorName,
      }, SetOptions(merge: true)),
    );
    await _recordAudit(
      action: 'updated',
      entityType: 'school_settings',
      entityId: 'profile',
      targetLabel: 'School Name',
      detail: 'Updated school display name to "$clean"',
    );
    return null;
  }

  Future<void> ensureEventsForYearLoaded({
    String? academicYear,
    bool forceRefresh = false,
  }) {
    return _loadScope(
      scope: _scopeKey('events'),
      forceRefresh: forceRefresh,
      loader: (db) async {
        final snap = await db.collection('school_events').get();
        if (!mounted) return;
        final events =
            snap.docs
                .map((d) => SchoolEventEntity.fromMap(d.id, d.data()))
                .toList()
              ..sort((a, b) => a.date.compareTo(b.date));
        state = state.copyWith(schoolEvents: events);
      },
    );
  }

  /// Lazily loads Schemes of Work strands (each carrying its embedded
  /// substrands) from top-level `schemes_of_work`. When [subjectId] or
  /// [gradeLevel] is provided, queries only that slice using a single-field
  /// index and merges by ID without overwriting the full reference cache.
  Future<void> ensureSchemesLoaded({
    String? classroomId,
    String? gradeLevel,
    String? subjectId,
    bool forceRefresh = false,
  }) {
    final cleanSubject =
        (subjectId != null && subjectId.trim().isNotEmpty && subjectId != 'ALL')
        ? subjectId.trim()
        : null;
    final cleanGrade =
        (gradeLevel != null &&
            gradeLevel.trim().isNotEmpty &&
            gradeLevel != 'ALL')
        ? normalizeGradeLevel(gradeLevel.trim())
        : null;
    final allScope = _scopeKey('schemes');
    final scope = cleanSubject == null && cleanGrade == null
        ? allScope
        : 'schemes:${cleanGrade ?? 'ALL'}:${cleanSubject ?? 'ALL'}';
    return _loadScope(
      scope: scope,
      allScope: allScope,
      forceRefresh: forceRefresh,
      loader: (db) async {
        if (cleanSubject == null && cleanGrade == null) {
          final snap = await db.collection('schemes_of_work').get();
          if (!mounted) return;
          final strands = snap.docs
              .map((d) => SchemeStrandEntity.fromMap(d.id, d.data()))
              .toList();
          final substrands = [for (final st in strands) ...st.substrands];
          state = state.copyWith(strands: strands, substrands: substrands);
          _refCache.saveFromState(state);
          return;
        }
        Query<Map<String, dynamic>> query = db.collection('schemes_of_work');
        if (cleanSubject != null) {
          query = query.where('subjectId', isEqualTo: cleanSubject);
        } else if (cleanGrade != null) {
          query = query.where('gradeLevel', isEqualTo: cleanGrade);
        }
        final snap = await query.get();
        if (!mounted) return;
        final fetched = snap.docs
            .map((d) => SchemeStrandEntity.fromMap(d.id, d.data()))
            .where(
              (st) =>
                  cleanGrade == null ||
                  st.appliesToGrade(cleanGrade, classrooms: state.classrooms),
            )
            .toList();
        final fetchedIds = fetched.map((s) => s.id).toSet();
        final remaining = state.strands
            .where((s) => !fetchedIds.contains(s.id))
            .toList();
        final nextStrands = _mergeById(remaining, fetched, (s) => s.id);
        final nextSubstrands = [for (final st in nextStrands) ...st.substrands];
        state = state.copyWith(
          strands: nextStrands,
          substrands: nextSubstrands,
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
          final allLearners = snap.docs
              .map((d) => LearnerEntity.fromMap(d.id, d.data()))
              .toList();
          final activeCount = allLearners.where((l) => !l.isExited).length;
          state = state.copyWith(
            learners: allLearners,
            cachedActiveLearnersCount: activeCount,
          );
          _refCache.saveFromState(state, overrideLearnersCount: activeCount);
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
        final remaining = state.learners
            .where((l) => l.classroomId != cleanClass)
            .toList();
        state = state.copyWith(learners: [...remaining, ...fetched]);
      },
    );
  }

  static const List<String> _excludedLearnerStatuses = [
    'Transferred',
    'transferred',
    'Graduated',
    'graduated',
    'Alumni',
    'alumni',
    'Withdrawn',
    'withdrawn',
    'Archived',
    'archived',
    'Inactive',
    'inactive',
  ];

  int? _adjustedActiveLearnersCount(int delta) {
    final current = state.cachedActiveLearnersCount;
    if (current == null || state.isScopeLoaded('learners:ALL')) {
      return current;
    }
    final next = current + delta;
    return next < 0 ? 0 : next;
  }

  /// Fetches the school-wide count of enrolled learners excluding transferred,
  /// graduated, and other terminal statuses using lightweight Firestore
  /// aggregate count queries (without downloading learner documents).
  Future<void> refreshActiveLearnersCount({bool forceRefresh = false}) {
    if (_currentUser?.role == PortalRole.parent ||
        !useFirestore ||
        _db == null) {
      return Future.value();
    }
    if (state.isScopeLoaded('learners:ALL')) {
      final liveCount = state.activeLearners.length;
      if (state.cachedActiveLearnersCount != liveCount) {
        state = state.copyWith(cachedActiveLearnersCount: liveCount);
        _refCache.saveFromState(state, overrideLearnersCount: liveCount);
      }
      return Future.value();
    }
    return _loadScope(
      scope: 'learners:ACTIVE_COUNT',
      forceRefresh: forceRefresh,
      loader: (db) async {
        final totalSnap = await db.collection('learners').count().get();
        final totalCount = totalSnap.count ?? 0;
        var excludedCount = 0;
        try {
          final excludedSnap = await db
              .collection('learners')
              .where('enrollmentStatus', whereIn: _excludedLearnerStatuses)
              .count()
              .get();
          excludedCount = excludedSnap.count ?? 0;
        } catch (_) {
          // If the filtered count fails on an offline/legacy setup, fall back
          // to total active collection docs (exited learners live in exited_learners).
          excludedCount = 0;
        }
        if (!mounted) return;
        final activeCount = totalCount > excludedCount
            ? totalCount - excludedCount
            : 0;
        state = state.copyWith(cachedActiveLearnersCount: activeCount);
        _refCache.saveFromState(state, overrideLearnersCount: activeCount);
      },
    );
  }

  /// Fetches a single learner record by [learnerId] from `learners/{id}`,
  /// falling back to `exited_learners/{id}` if not active. Avoids bulk-loading
  /// the entire learner directory when opening one profile.
  Future<void> ensureLearnerByIdLoaded(
    String learnerId, {
    bool forceRefresh = false,
  }) {
    final cleanId = learnerId.trim();
    if (cleanId.isEmpty) return Future.value();
    if (!forceRefresh && state.findAnyLearnerById(cleanId) != null) {
      return Future.value();
    }
    return _loadScope(
      scope: 'learner:$cleanId',
      allScope: 'learners:ALL',
      forceRefresh: forceRefresh,
      loader: (db) async {
        final activeDoc = await db.collection('learners').doc(cleanId).get();
        if (!mounted) return;
        if (activeDoc.exists && activeDoc.data() != null) {
          final fetched = LearnerEntity.fromMap(
            activeDoc.id,
            activeDoc.data()!,
          );
          final merged = _mergeById(state.learners, [fetched], (l) => l.id);
          state = state.copyWith(learners: merged);
          return;
        }
        final exitedDoc = await db
            .collection('exited_learners')
            .doc(cleanId)
            .get();
        if (!mounted) return;
        if (exitedDoc.exists && exitedDoc.data() != null) {
          final rec = ExitedLearnerRecord.fromMap(
            exitedDoc.id,
            exitedDoc.data()!,
            defaultExitType: 'graduated',
            defaultYear: state.activeAcademicYear,
          );
          if (rec.isTransferred) {
            state = state.copyWith(
              transferredLearners: _mergeById(state.transferredLearners, [
                rec,
              ], (r) => r.id),
            );
          } else {
            state = state.copyWith(
              graduatedLearners: _mergeById(state.graduatedLearners, [
                rec,
              ], (r) => r.id),
            );
          }
        }
      },
    );
  }

  /// Loads exited student cohorts from flat `exited_learners/{learnerId}`.
  /// When [exitType] is `'graduated'` or `'transferred'`, queries only that
  /// cohort using a single-field index and filters [year] in memory.
  Future<void> ensureExitedLearnersLoaded({
    String? exitType,
    String? year,
    bool forceRefresh = false,
  }) {
    if (_currentUser?.role == PortalRole.parent) {
      return Future.value();
    }
    final cleanType = (exitType ?? '').trim().toLowerCase();
    final isScopedType = cleanType == 'graduated' || cleanType == 'transferred';
    final cleanYear =
        (year != null && year.trim().isNotEmpty && year.trim() != 'ALL')
        ? year.trim()
        : null;
    final scope = !isScopedType
        ? 'exited_learners:ALL'
        : 'exited_learners:$cleanType:${cleanYear ?? 'ALL'}';
    return _loadScope(
      scope: scope,
      allScope: 'exited_learners:ALL',
      forceRefresh: forceRefresh,
      loader: (db) async {
        Query<Map<String, dynamic>> query = db.collection('exited_learners');
        if (isScopedType) {
          query = query.where('exitType', isEqualTo: cleanType);
        }
        final snap = await query.get();
        if (!mounted) return;
        final gradFetched = <ExitedLearnerRecord>[];
        final transFetched = <ExitedLearnerRecord>[];
        for (final doc in snap.docs) {
          final rec = ExitedLearnerRecord.fromMap(
            doc.id,
            doc.data(),
            defaultExitType: isScopedType ? cleanType : 'graduated',
            defaultYear: state.activeAcademicYear,
          );
          if (cleanYear != null && rec.exitYear != cleanYear) {
            continue;
          }
          if (rec.isTransferred) {
            transFetched.add(rec);
          } else {
            gradFetched.add(rec);
          }
        }
        if (!isScopedType) {
          gradFetched.sort((a, b) => b.exitedAt.compareTo(a.exitedAt));
          transFetched.sort((a, b) => b.exitedAt.compareTo(a.exitedAt));
          state = state.copyWith(
            graduatedLearners: gradFetched,
            transferredLearners: transFetched,
          );
          return;
        }
        if (cleanType == 'transferred') {
          final merged = _mergeById(
            state.transferredLearners
                .where(
                  (r) => cleanYear == null ? false : r.exitYear != cleanYear,
                )
                .toList(),
            transFetched,
            (r) => r.id,
          )..sort((a, b) => b.exitedAt.compareTo(a.exitedAt));
          state = state.copyWith(transferredLearners: merged);
        } else {
          final merged = _mergeById(
            state.graduatedLearners
                .where(
                  (r) => cleanYear == null ? false : r.exitYear != cleanYear,
                )
                .toList(),
            gradFetched,
            (r) => r.id,
          )..sort((a, b) => b.exitedAt.compareTo(a.exitedAt));
          state = state.copyWith(graduatedLearners: merged);
        }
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
    final targetYear = normalizeAcademicYear(
      academicYear ?? state.activeAcademicYear,
    );
    final cleanClass =
        (classroomId != null && classroomId.isNotEmpty && classroomId != 'ALL')
        ? classroomId
        : null;
    final scope = cleanClass == null
        ? 'lessons:$targetYear:ALL'
        : _scopeKey('lessons', cleanClass, targetYear);
    return _loadScope(
      scope: scope,
      allScope: 'lessons:$targetYear:ALL',
      forceRefresh: forceRefresh,
      loader: (db) async {
        final snap = cleanClass == null
            ? await db
                  .collection('lesson_plans')
                  .where('academicYear', isEqualTo: targetYear)
                  .get()
            : await db
                  .collection('lesson_plans')
                  .where('classroomId', isEqualTo: cleanClass)
                  .get();
        if (!mounted) return;
        final fetched = snap.docs
            .map((d) => LessonPlanEntity.fromMap(d.id, d.data()))
            .toList();
        final remaining = cleanClass == null
            ? state.lessonPlans
                  .where((lp) => lp.effectiveAcademicYear != targetYear)
                  .toList()
            : state.lessonPlans
                  .where((lp) => lp.classroomId != cleanClass)
                  .toList();
        final nextPlans = _mergeById(
          remaining,
          fetched,
          (lp) => lp.id,
          prependFresh: true,
        );
        nextPlans.sort((a, b) => b.scheduledDate.compareTo(a.scheduledDate));
        state = state.copyWith(lessonPlans: nextPlans);
      },
    );
  }

  Future<void> ensureAssessmentsLoaded({
    String? classroomId,
    String? substrandId,
    List<String>? learnerIds,
    String? academicYear,
    bool forceRefresh = false,
  }) {
    if (_currentUser?.role == PortalRole.parent) {
      return Future.value();
    }
    final targetYear = normalizeAcademicYear(
      academicYear ?? state.activeAcademicYear,
    );
    final explicitIds = learnerIds
        ?.where((id) => id.trim().isNotEmpty)
        .toSet()
        .toList();
    final cleanSubstrand =
        (substrandId != null &&
            substrandId.trim().isNotEmpty &&
            substrandId != 'ALL')
        ? substrandId.trim()
        : null;
    final cleanClass =
        (classroomId != null && classroomId.isNotEmpty && classroomId != 'ALL')
        ? classroomId
        : null;

    if (cleanSubstrand != null &&
        (explicitIds == null || explicitIds.isEmpty)) {
      final scope = cleanClass == null
          ? 'assessments:sub:$cleanSubstrand'
          : '${_scopeKey('assessments', cleanClass, targetYear)}:sub:$cleanSubstrand';
      return _loadScope(
        scope: scope,
        allScope: 'assessments:$targetYear:ALL',
        forceRefresh: forceRefresh,
        loader: (db) async {
          Set<String>? classLearnerIdSet;
          if (cleanClass != null) {
            await ensureLearnersLoaded(classroomId: cleanClass);
            classLearnerIdSet = state.learners
                .where((l) => l.classroomId == cleanClass)
                .map((l) => l.id)
                .toSet();
          }
          final snap = await db
              .collection('assessment_entries')
              .where('substrandId', isEqualTo: cleanSubstrand)
              .get();
          if (!mounted) return;
          final fetched = snap.docs
              .map((d) => AssessmentEntryEntity.fromMap(d.id, d.data()))
              .where(
                (a) =>
                    classLearnerIdSet == null ||
                    classLearnerIdSet.contains(a.learnerId),
              )
              .toList();
          final remaining = state.assessments.where((a) {
            if (a.substrandId != cleanSubstrand) return true;
            if (classLearnerIdSet != null) {
              return !classLearnerIdSet.contains(a.learnerId);
            }
            return false;
          }).toList();
          final nextAssessments = _mergeById(
            remaining,
            fetched,
            (a) => a.id,
            prependFresh: true,
          )..sort((a, b) => b.date.compareTo(a.date));
          state = state.copyWith(assessments: nextAssessments);
        },
      );
    }

    if (explicitIds != null && explicitIds.isNotEmpty) {
      final scope = explicitIds.length == 1
          ? 'assessments:learner:${explicitIds.first}'
          : 'assessments:learners';
      return _loadScope(
        scope: scope,
        allScope: 'assessments:$targetYear:ALL',
        forceRefresh: forceRefresh,
        loader: (db) async {
          final chunks = _chunksOf10(explicitIds);
          final snaps = await Future.wait(
            chunks.map(
              (chunk) => db
                  .collection('assessment_entries')
                  .where('learnerId', whereIn: chunk)
                  .get(),
            ),
          );
          if (!mounted) return;
          final fetched = snaps
              .expand((s) => s.docs)
              .map((d) => AssessmentEntryEntity.fromMap(d.id, d.data()))
              .where(
                (a) =>
                    cleanSubstrand == null || a.substrandId == cleanSubstrand,
              )
              .toList();
          final idSet = explicitIds.toSet();
          final remaining = state.assessments.where((a) {
            if (!idSet.contains(a.learnerId)) return true;
            if (cleanSubstrand != null && a.substrandId != cleanSubstrand) {
              return true;
            }
            return false;
          }).toList();
          final nextAssessments = _mergeById(
            remaining,
            fetched,
            (a) => a.id,
            prependFresh: true,
          )..sort((a, b) => b.date.compareTo(a.date));
          state = state.copyWith(assessments: nextAssessments);
        },
      );
    }

    final scope = cleanClass == null
        ? 'assessments:$targetYear:ALL'
        : _scopeKey('assessments', cleanClass, targetYear);
    return _loadScope(
      scope: scope,
      allScope: 'assessments:$targetYear:ALL',
      forceRefresh: forceRefresh,
      loader: (db) async {
        if (cleanClass == null) {
          final snap = await db
              .collection('assessment_entries')
              .where('academicYear', isEqualTo: targetYear)
              .get();
          if (!mounted) return;
          final fetched = snap.docs
              .map((d) => AssessmentEntryEntity.fromMap(d.id, d.data()))
              .toList();
          final remaining = state.assessments
              .where((a) => a.effectiveAcademicYear != targetYear)
              .toList();
          final nextAssessments = _mergeById(
            remaining,
            fetched,
            (a) => a.id,
            prependFresh: true,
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

        final chunks = _chunksOf10(classLearnerIds);
        final snaps = await Future.wait(
          chunks.map(
            (chunk) => db
                .collection('assessment_entries')
                .where('learnerId', whereIn: chunk)
                .get(),
          ),
        );
        if (!mounted) return;
        final idSet = classLearnerIds.toSet();
        final fetched = snaps
            .expand((s) => s.docs)
            .map((d) => AssessmentEntryEntity.fromMap(d.id, d.data()))
            .toList();
        final remaining = state.assessments
            .where((a) => !idSet.contains(a.learnerId))
            .toList();
        final nextAssessments = _mergeById(
          remaining,
          fetched,
          (a) => a.id,
          prependFresh: true,
        )..sort((a, b) => b.date.compareTo(a.date));
        state = state.copyWith(assessments: nextAssessments);
      },
    );
  }

  Future<void> ensureTimetableLoaded({
    String? classroomId,
    String? academicYear,
    bool forceRefresh = false,
  }) {
    final targetYear = normalizeAcademicYear(
      academicYear ?? state.activeAcademicYear,
    );
    final cleanClass =
        (classroomId != null && classroomId.isNotEmpty && classroomId != 'ALL')
        ? classroomId
        : null;
    final scope = cleanClass == null
        ? 'timetable:ALL'
        : _scopeKey('timetable', cleanClass, targetYear);
    return _loadScope(
      scope: scope,
      allScope: 'timetable:ALL',
      forceRefresh: forceRefresh,
      loader: (db) async {
        final snap = cleanClass == null
            ? await db.collection('timetable_slots').get()
            : await db
                  .collection('timetable_slots')
                  .where('classroomId', isEqualTo: cleanClass)
                  .get();
        if (!mounted) return;
        final fetched = snap.docs
            .map((d) => TimetableSlotEntity.fromMap(d.id, d.data()))
            .toList();
        final nextSlots = cleanClass == null
            ? fetched
            : _mergeById(
                state.timetableSlots
                    .where((s) => s.classroomId != cleanClass)
                    .toList(),
                fetched,
                (s) => s.id,
              );
        state = state.copyWith(timetableSlots: nextSlots);
      },
    );
  }

  Future<void> ensureDiaryLoaded({
    String? classroomId,
    String? date,
    String? academicYear,
    bool forceRefresh = false,
  }) {
    if (_currentUser?.role == PortalRole.parent) {
      return Future.value();
    }
    final targetYear = normalizeAcademicYear(
      academicYear ?? state.activeAcademicYear,
    );
    final cleanClass =
        (classroomId != null && classroomId.isNotEmpty && classroomId != 'ALL')
        ? classroomId
        : null;
    final cleanDate = (date != null && date.trim().isNotEmpty)
        ? date.trim()
        : null;
    final scope = cleanClass == null && cleanDate == null
        ? 'diary:ALL'
        : cleanDate != null
        ? '${_scopeKey('diary', cleanClass, targetYear)}:$cleanDate'
        : _scopeKey('diary', cleanClass, targetYear);
    return _loadScope(
      scope: scope,
      allScope: 'diary:ALL',
      forceRefresh: forceRefresh,
      loader: (db) async {
        if (cleanClass == null && cleanDate == null) {
          final snap = await _historyQuery(db, 'diary_entries').get();
          if (!mounted) return;
          final entries =
              snap.docs
                  .map((d) => DiaryEntryEntity.fromMap(d.id, d.data()))
                  .toList()
                ..sort((a, b) => b.date.compareTo(a.date));
          state = state.copyWith(diaryEntries: entries);
          return;
        }
        Query<Map<String, dynamic>> query = db.collection('diary_entries');
        if (cleanClass != null) {
          query = query.where('classroomId', isEqualTo: cleanClass);
        }
        if (cleanDate != null) {
          query = query.where('date', isEqualTo: cleanDate);
        }
        final snap = await query.get();
        if (!mounted) return;
        final cutoff = (cleanDate == null && _historyDays > 0)
            ? DateTime.now()
                  .subtract(const Duration(days: _historyDays))
                  .toIso8601String()
                  .substring(0, 10)
            : null;
        final fetched = snap.docs
            .map((d) => DiaryEntryEntity.fromMap(d.id, d.data()))
            .where((e) => cutoff == null || e.date.compareTo(cutoff) >= 0)
            .toList();
        final remaining = state.diaryEntries.where((e) {
          final classMatch = cleanClass == null || e.classroomId == cleanClass;
          final dateMatch = cleanDate == null || e.date == cleanDate;
          return !(classMatch && dateMatch);
        }).toList();
        final nextEntries = _mergeById(
          remaining,
          fetched,
          (e) => e.id,
          prependFresh: true,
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
    final targetYear = normalizeAcademicYear(
      academicYear ?? state.activeAcademicYear,
    );
    final cleanClass =
        (classroomId != null && classroomId.isNotEmpty && classroomId != 'ALL')
        ? classroomId
        : null;
    final scope = cleanClass == null
        ? 'attendance:ALL'
        : _scopeKey('attendance', cleanClass, targetYear);
    return _loadScope(
      scope: scope,
      allScope: 'attendance:ALL',
      forceRefresh: forceRefresh,
      loader: (db) async {
        final cutoff = _historyDays > 0
            ? DateTime.now()
                  .subtract(const Duration(days: _historyDays))
                  .toIso8601String()
                  .substring(0, 10)
            : null;
        if (cleanClass == null) {
          final results = await Future.wait([
            _historyQuery(db, 'roll_calls').get(),
            _historyQuery(db, 'attendance_records').get(),
          ]);
          if (!mounted) return;
          final rollCallRecords = results[0].docs
              .expand(
                (d) => ClassRollCall.fromMap(d.id, d.data()).expandToRecords(),
              )
              .toList();
          final legacyRecords = results[1].docs
              .map((d) => AttendanceRecordEntity.fromMap(d.id, d.data()))
              .toList();
          final merged = _mergeById(
            legacyRecords,
            rollCallRecords,
            (r) => '${r.learnerId}_${r.date}',
            prependFresh: true,
          )..sort((a, b) => b.date.compareTo(a.date));
          state = state.copyWith(attendanceRecords: merged);
          return;
        }
        Query<Map<String, dynamic>> rcQuery = db
            .collection('roll_calls')
            .where('classroomId', isEqualTo: cleanClass);
        if (cutoff != null) {
          rcQuery = rcQuery.where('date', isGreaterThanOrEqualTo: cutoff);
        }
        final results = await Future.wait([
          rcQuery.get(),
          db
              .collection('attendance_records')
              .where('classroomId', isEqualTo: cleanClass)
              .get(),
        ]);
        if (!mounted) return;
        final rollCallRecords = results[0].docs
            .expand(
              (d) => ClassRollCall.fromMap(d.id, d.data()).expandToRecords(),
            )
            .where((e) => cutoff == null || e.date.compareTo(cutoff) >= 0)
            .toList();
        final legacyRecords = results[1].docs
            .map((d) => AttendanceRecordEntity.fromMap(d.id, d.data()))
            .where((e) => cutoff == null || e.date.compareTo(cutoff) >= 0)
            .toList();
        final fetched = _mergeById(
          legacyRecords,
          rollCallRecords,
          (r) => '${r.learnerId}_${r.date}',
          prependFresh: true,
        );
        final remaining = state.attendanceRecords
            .where((e) => e.classroomId != cleanClass)
            .toList();
        final nextRecords = _mergeById(
          remaining,
          fetched,
          (r) => '${r.learnerId}_${r.date}',
          prependFresh: true,
        )..sort((a, b) => b.date.compareTo(a.date));
        state = state.copyWith(attendanceRecords: nextRecords);
      },
    );
  }

  Future<void> ensureAuditLogsLoaded({
    String? academicYear,
    AuditCategory? category,
    bool forceRefresh = false,
  }) {
    if (_currentUser?.role == PortalRole.parent) {
      return Future.value();
    }
    final targetYear = normalizeAcademicYear(
      academicYear ?? state.activeAcademicYear,
    );
    final allScope = 'audit_logs:$targetYear:ALL';
    final scope = category == null
        ? allScope
        : 'audit_logs:$targetYear:${category.collectionName}';
    return _loadScope(
      scope: scope,
      allScope: allScope,
      forceRefresh: forceRefresh,
      loader: (db) async {
        final targetCategories = category == null
            ? AuditCategory.values
            : [category];
        final perBucketLimit = category == null ? 60 : 200;
        final bucketSnaps = await Future.wait([
          for (final cat in targetCategories)
            _optionalCatalogDocs(
              db
                  .collection('audits')
                  .doc(targetYear)
                  .collection(cat.collectionName)
                  .orderBy('timestamp', descending: true)
                  .limit(perBucketLimit),
              'audits/$targetYear/${cat.collectionName}',
              <String>[],
            ),
        ]);
        if (!mounted) return;
        final fetchedLogs = <AuditLogEntry>[];
        for (var i = 0; i < targetCategories.length; i++) {
          final cat = targetCategories[i];
          for (final d in bucketSnaps[i]) {
            final log = AuditLogEntry.fromMap(
              d.id,
              d.data(),
              defaultCategory: cat.collectionName,
            );
            fetchedLogs.add(
              log.academicYear == null
                  ? log.copyWith(academicYear: targetYear)
                  : log,
            );
          }
        }
        final nextLogs = _replaceYearSlice(
          state.auditLogs,
          fetchedLogs,
          targetYear,
          (l) => l.effectiveAcademicYear,
          (l) => l.id,
          removeFromExistingWhere: category == null
              ? null
              : (AuditLogEntry l) => l.resolvedCategory == category,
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

        final subj =
            snaps[0].docs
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
        final cls =
            snaps[1].docs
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
        final tch =
            snaps[2].docs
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
        final lrn =
            snaps[3].docs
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
        final loc =
            snaps[4].docs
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

  /// Loads every source of learner admission numbers (active, exited, and
  /// archived) strictly for uniqueness verification during learner creation,
  /// editing, restoring, or spreadsheet import. Never call from dashboards.
  Future<void> ensureAdmissionNoSourcesLoaded({
    bool forceRefresh = false,
  }) async {
    if (!useFirestore || _db == null) return;
    if (_currentUser?.role == PortalRole.parent) return;
    await Future.wait([
      ensureLearnersLoaded(forceRefresh: forceRefresh),
      ensureExitedLearnersLoaded(forceRefresh: forceRefresh),
      if (_currentUser?.role == PortalRole.admin)
        ensureArchivesLoaded(forceRefresh: forceRefresh),
    ]);
  }

  /// Refreshes active and archived catchment areas / regions for strict
  /// name uniqueness checks without touching exited learner collections.
  Future<void> ensureLocationUniquenessLoaded({
    bool forceRefresh = false,
  }) async {
    if (!useFirestore || _db == null) return;
    if (_currentUser?.role == PortalRole.parent) return;
    final db = _db;
    final isAdmin = _currentUser?.role == PortalRole.admin;
    final activeSnap = await db.collection('locations').get();
    final archivedSnap = isAdmin
        ? await db.collection('archived_locations').get()
        : null;
    if (!mounted) return;
    final activeLocations = activeSnap.docs
        .map((d) => LocationEntity.fromMap(d.id, d.data()))
        .toList();
    final archivedLocations = archivedSnap == null
        ? state.archivedLocations
        : (archivedSnap.docs
              .map(
                (d) => ArchivedRecord.fromArchiveMap<LocationEntity>(
                  d.id,
                  d.data(),
                  defaultSourceCollection: 'locations',
                  entityFromMap: LocationEntity.fromMap,
                ),
              )
              .toList()
            ..sort((a, b) => b.archivedAt.compareTo(a.archivedAt)));
    state = state.copyWith(
      locations: activeLocations,
      archivedLocations: archivedLocations,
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
        ensureSchemesLoaded(forceRefresh: forceRefresh),
        ensureTimetableLoaded(
          academicYear: targetYear,
          forceRefresh: forceRefresh,
        ),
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
          ensureSchemesLoaded(forceRefresh: forceRefresh),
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

  /// Lightweight initial loader for the Home Dashboard Overview. Defers heavy
  /// secondary scopes (assessments, schemes, archives, full audit logs) until
  /// the user opens Insights & Health or switches modules.
  Future<void> ensureDashboardOverviewLoaded({bool forceRefresh = false}) {
    final targetYear = normalizeAcademicYear(state.activeAcademicYear);
    if (_currentUser?.role == PortalRole.parent) {
      return Future.wait([
        ensureCatalogLoaded(forceRefresh: forceRefresh),
        ensureEventsForYearLoaded(
          academicYear: targetYear,
          forceRefresh: forceRefresh,
        ),
      ]);
    }
    if (_currentUser?.role == PortalRole.teacher) {
      return _loadScope(
        scope: 'dashboard_overview:$targetYear:teacher',
        forceRefresh: forceRefresh,
        loader: (_) async {
          await Future.wait([
            ensureCatalogLoaded(forceRefresh: forceRefresh),
            ensureEventsForYearLoaded(
              academicYear: targetYear,
              forceRefresh: forceRefresh,
            ),
            ensureTimetableLoaded(
              academicYear: targetYear,
              forceRefresh: forceRefresh,
            ),
            ensureAttendanceLoaded(
              academicYear: targetYear,
              forceRefresh: forceRefresh,
            ),
            ensureLessonPlansLoaded(
              academicYear: targetYear,
              forceRefresh: forceRefresh,
            ),
            ensureDiaryLoaded(
              academicYear: targetYear,
              forceRefresh: forceRefresh,
            ),
          ]);
          final scope = TeacherScope.resolve(
            state,
            role: PortalRole.teacher,
            user: _currentUser,
          );
          if (scope.homeroomClassroomIds.isNotEmpty) {
            await Future.wait([
              for (final cid in scope.homeroomClassroomIds)
                ensureLearnersLoaded(
                  classroomId: cid,
                  forceRefresh: forceRefresh,
                ),
            ]);
          }
        },
      );
    }
    return _loadScope(
      scope: 'dashboard_overview:$targetYear:admin',
      forceRefresh: forceRefresh,
      loader: (_) async {
        await Future.wait([
          ensureCatalogLoaded(forceRefresh: forceRefresh),
          refreshActiveLearnersCount(forceRefresh: forceRefresh),
          ensureEventsForYearLoaded(
            academicYear: targetYear,
            forceRefresh: forceRefresh,
          ),
          ensureAttendanceLoaded(
            academicYear: targetYear,
            forceRefresh: forceRefresh,
          ),
          ensureDiaryLoaded(
            academicYear: targetYear,
            forceRefresh: forceRefresh,
          ),
          ensureLessonPlansLoaded(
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
        ensureSchemesLoaded(forceRefresh: forceRefresh),
        ensureTimetableLoaded(
          academicYear: targetYear,
          forceRefresh: forceRefresh,
        ),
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
          ensureYearWorkspaceLoaded(targetYear, forceRefresh: forceRefresh),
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

    final ops =
        <
          ({
            DocumentReference<Map<String, dynamic>> ref,
            Map<String, dynamic> data,
            bool merge,
          })
        >[];
    final touchedAuditYears = <String>{};

    void pushCollection<T>(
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

    pushCollection(
      'academic_years',
      seed.academicYears,
      (x) => x.year,
      (x) => x.toMap(),
    );
    pushCollection('subjects', seed.subjects, (x) => x.id, (x) => x.toMap());
    pushCollection(
      'classrooms',
      seed.classrooms,
      (x) => x.id,
      (x) => x.toMap(),
    );
    pushCollection('locations', seed.locations, (x) => x.id, (x) => x.toMap());
    pushCollection('teachers', seed.teachers, (x) => x.id, (x) => x.toMap());
    pushCollection('learners', seed.learners, (x) => x.id, (x) => x.toMap());
    pushCollection(
      'component_schemas',
      seed.dynamicFields,
      (x) => x.id,
      (x) => x.toMap(),
    );
    pushCollection(
      'page_widgets',
      seed.pageWidgets,
      (x) => x.id.key,
      (x) => x.toMap(),
    );
    pushCollection(
      'schedule_days',
      seed.scheduleDays,
      (x) => x.id,
      (x) => x.toMap(),
    );
    pushCollection(
      'schemes_of_work',
      seed.strands,
      (x) => x.id,
      (x) => x.toMap(),
    );
    pushCollection(
      'diary_entries',
      seed.diaryEntries,
      (x) => x.id,
      (x) => x.toMap(),
    );
    pushCollection(
      'assessment_entries',
      seed.assessments,
      (x) => x.id,
      (x) => x.toMap(),
    );
    pushCollection(
      'lesson_plans',
      seed.lessonPlans,
      (x) => x.id,
      (x) => x.toMap(),
    );
    pushCollection(
      'timetable_slots',
      seed.timetableSlots,
      (x) => x.id,
      (x) => x.toMap(),
    );
    pushCollection(
      'attendance_records',
      seed.attendanceRecords,
      (x) => '${x.learnerId}_${x.date}',
      (x) => x.toMap(),
    );
    pushCollection(
      'school_events',
      seed.schoolEvents,
      (x) => x.id,
      (x) => x.toMap(),
    );

    for (final log in seed.auditLogs) {
      final yr = log.effectiveAcademicYear;
      final cat = log.resolvedCategory;
      touchedAuditYears.add(yr);
      ops.add((
        ref: _db
            .collection('audits')
            .doc(yr)
            .collection(cat.collectionName)
            .doc(log.id),
        data: log.toMap(),
        merge: false,
      ));
    }

    for (final yr in touchedAuditYears) {
      ops.add((
        ref: _db.collection('audits').doc(yr),
        data: _yearDocPayload(yr),
        merge: true,
      ));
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
      'schemes:ALL',
      'events:ALL',
      'exited_learners:ALL',
      'lessons:ALL',
      'assessments:ALL',
      'timetable:ALL',
      'diary:ALL',
      'attendance:ALL',
      for (final y in seededYears) ...['audit_logs:$y:ALL', 'workspace:$y:ALL'],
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
    final cleanClassroomId = (event.classroomId?.trim().isNotEmpty ?? false)
        ? event.classroomId!.trim()
        : null;
    final existingEvent = state.schoolEvents
        .where((e) => e.id == event.id)
        .firstOrNull;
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
    final resolvedGrade =
        event.gradeLevel ?? _gradeForClassroom(cleanClassroomId);
    final normalizedEvent = event.copyWith(
      classroomId: cleanClassroomId,
      clearClassroom: cleanClassroomId == null,
      academicYear: targetYear,
      gradeLevel: resolvedGrade,
    );
    final exists = existingEvent != null;
    final nextList = exists
        ? state.schoolEvents
              .map((e) => e.id == normalizedEvent.id ? normalizedEvent : e)
              .toList()
        : [...state.schoolEvents, normalizedEvent];
    nextList.sort((a, b) => a.date.compareTo(b.date));
    state = state.copyWith(schoolEvents: nextList);
    await _writeFirestore(
      (db) => db
          .collection('school_events')
          .doc(normalizedEvent.id)
          .set(normalizedEvent.toMap()),
    );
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
    final target = state.schoolEvents.where((e) => e.id == eventId).firstOrNull;
    if (role == PortalRole.teacher &&
        (target == null || (target.classroomId?.trim().isEmpty ?? true))) {
      throw StateError('Only admins can delete school-wide events.');
    }
    final targetYear =
        target?.effectiveAcademicYear ??
        normalizeAcademicYear(state.activeAcademicYear);
    state = state.copyWith(
      schoolEvents: state.schoolEvents.where((e) => e.id != eventId).toList(),
    );
    await _writeFirestore(
      (db) => db.collection('school_events').doc(eventId).delete(),
    );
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
    final current = state.diaryEntries
        .where((e) => e.id == entryId)
        .firstOrNull;
    if (current == null) {
      return;
    }
    final nextAck = !current.parentAcknowledged;
    final ackStamp = nextAck ? _nowIso() : null;
    final trimmedComment = parentComment?.trim();
    final targetYear = current.effectiveAcademicYear;
    final updatedEntry = current.copyWith(
      parentAcknowledged: nextAck,
      parentComment:
          nextAck && trimmedComment != null && trimmedComment.isNotEmpty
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
    await _writeFirestore((db) {
      final payload = {
        'parentAcknowledged': updatedEntry.parentAcknowledged,
        'parentComment': updatedEntry.parentComment,
        'acknowledgedAt': updatedEntry.acknowledgedAt,
        'updatedAt': _nowIso(),
      };
      return db
          .collection('diary_entries')
          .doc(entryId)
          .set(payload, SetOptions(merge: true));
    });
    final learner = state.findAnyLearnerById(updatedEntry.learnerId);
    final commentSuffix =
        updatedEntry.parentComment != null &&
            updatedEntry.parentComment!.isNotEmpty
        ? ' · Home observation: ${updatedEntry.parentComment}'
        : '';
    await _recordAudit(
      action: updatedEntry.parentAcknowledged ? 'signed' : 'updated',
      entityType: 'diary_entry',
      entityId: entryId,
      targetLabel:
          '${learner?.name ?? updatedEntry.learnerId} · Diary ${updatedEntry.date}',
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
      (db) =>
          db.collection('diary_entries').doc(enriched.id).set(enriched.toMap()),
      offlineFallbackOps: () => [
        OfflineWriteOp(
          id: 'diary_${enriched.id}',
          collectionPath: 'diary_entries',
          docId: enriched.id,
          payload: enriched.toMap(),
          label: 'Diary ${enriched.date}',
          queuedAt: _nowIso(),
        ),
      ],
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
    await _writeFirestore(
      (db) => db.collection('diary_entries').doc(entryId).delete(),
    );
    if (target != null) {
      final learner = state.findAnyLearnerById(target.learnerId);
      await _recordAudit(
        action: 'deleted',
        entityType: 'diary_entry',
        entityId: entryId,
        targetLabel:
            '${learner?.name ?? target.learnerId} · Diary ${target.date}',
        detail: 'Removed diary entry: ${target.homeworkSummary}',
        academicYear: targetYear,
        gradeLevel: target.gradeLevel,
        classroomId: target.classroomId,
        teacherId: target.teacherId,
        learnerId: target.learnerId,
      );
    }
  }

  /// Sends one homework/note payload to selected learners (or every active
  /// learner when [learnerIds] is null) in a classroom/stream.
  Future<int> broadcastClassroomDiary({
    required String classroomId,
    required String teacherId,
    required String date,
    required String homeworkSummary,
    required String teacherNote,
    required Map<String, dynamic> customFields,
    List<String>? learnerIds,
    String? subjectId,
    String? strandId,
    String? substrandId,
    String? coreCompetency,
    String? coreValue,
    String? pciFocus,
    String? cslActivity,
    String? academicYear,
  }) async {
    final targetIdSet = learnerIds?.toSet();
    final learners = state.activeLearners
        .where(
          (l) =>
              l.classroomId == classroomId &&
              (targetIdSet == null || targetIdSet.contains(l.id)),
        )
        .toList();
    if (learners.isEmpty) {
      return 0;
    }

    final targetYear = _resolveYear(explicitYear: academicYear, isoDate: date);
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
          cslActivity: cleanCsl != null && cleanCsl.isNotEmpty
              ? cleanCsl
              : null,
          teacherNote: teacherNote.trim(),
          parentAcknowledged: false,
          customFields: Map<String, dynamic>.from(customFields),
        ),
    ];

    state = state.copyWith(diaryEntries: [...generated, ...state.diaryEntries]);
    await _writeFirestore((db) {
      final batch = db.batch();
      for (final entry in generated) {
        batch.set(db.collection('diary_entries').doc(entry.id), entry.toMap());
      }
      return batch.commit();
    });
    final cls = state.classrooms.where((c) => c.id == classroomId).firstOrNull;
    await _recordAudit(
      action: 'broadcast',
      entityType: 'diary_entry',
      entityId: classroomId,
      targetLabel: '${cls?.name ?? classroomId} · $date',
      detail:
          'Sent diary note (${coreCompetency ?? 'General'}) to ${generated.length} learners: ${homeworkSummary.trim()}',
      academicYear: targetYear,
      gradeLevel: gradeLevel,
      classroomId: classroomId,
      teacherId: teacherId,
    );
    return generated.length;
  }

  Future<UniqueConflict?> addSchemeStrand(SchemeStrandEntity strand) async {
    final rawGrade = (strand.gradeLevel ?? '').trim().isNotEmpty
        ? normalizeGradeLevel(strand.gradeLevel!)
        : _gradeForClassroom(strand.classroomId);
    final resolvedGrade = (rawGrade != null && rawGrade.isNotEmpty)
        ? rawGrade
        : null;
    if (strand.substrands.length > 50) {
      throw StateError(
        'A scheme strand can hold at most 50 embedded substrands.',
      );
    }
    final syncedSubs = strand.substrands
        .map(
          (sub) => sub.copyWith(
            strandId: strand.id,
            subjectId: strand.subjectId,
            gradeLevel: resolvedGrade ?? sub.gradeLevel,
          ),
        )
        .toList();
    final enriched = strand.copyWith(
      classroomId: resolvedGrade != null ? '' : strand.classroomId,
      gradeLevel: resolvedGrade,
      substrands: syncedSubs,
    );
    final localConflict = UniquenessRegistry.checkSchemeStrand(
      state,
      classroomId: enriched.classroomId,
      subjectId: enriched.subjectId,
      code: enriched.code,
      gradeLevel: resolvedGrade,
      ignoreStrandId: enriched.id,
    );
    if (localConflict != null) {
      return localConflict;
    }
    await _writeFirestore(
      (db) => db
          .collection('schemes_of_work')
          .doc(enriched.id)
          .set(enriched.toMap()),
    );
    final nextStrands = [...state.strands, enriched];
    final nextSubs = [for (final s in nextStrands) ...s.substrands];
    state = state.copyWith(strands: nextStrands, substrands: nextSubs);
    _refCache.saveFromState(state);
    await _recordAudit(
      action: 'created',
      entityType: 'scheme_strand',
      entityId: enriched.id,
      targetLabel: '${enriched.code}: ${enriched.title}',
      detail:
          'Registered grade-shared scheme strand under ${resolvedGrade ?? 'School'} (${enriched.term})',
      gradeLevel: resolvedGrade,
      teacherId: enriched.createdByTeacherId,
    );
    return null;
  }

  Future<UniqueConflict?> updateSchemeStrand(SchemeStrandEntity updated) async {
    final existing = state.strands.where((s) => s.id == updated.id).firstOrNull;
    final rawGrade = (updated.gradeLevel ?? '').trim().isNotEmpty
        ? normalizeGradeLevel(updated.gradeLevel!)
        : (_gradeForClassroom(updated.classroomId) ??
              existing?.resolvedGradeLevel(state.classrooms));
    final resolvedGrade = (rawGrade != null && rawGrade.isNotEmpty)
        ? rawGrade
        : null;

    final baseSubs = updated.substrands.isNotEmpty
        ? updated.substrands
        : (existing != null && existing.substrands.isNotEmpty
              ? existing.substrands
              : state.substrands
                    .where((sub) => sub.strandId == updated.id)
                    .toList());
    if (baseSubs.length > 50) {
      throw StateError(
        'A scheme strand can hold at most 50 embedded substrands.',
      );
    }
    final syncedSubs = baseSubs
        .map(
          (sub) => sub.copyWith(
            strandId: updated.id,
            subjectId: updated.subjectId,
            gradeLevel: resolvedGrade,
          ),
        )
        .toList();

    final enriched = updated.copyWith(
      classroomId: resolvedGrade != null ? '' : updated.classroomId,
      gradeLevel: resolvedGrade,
      substrands: syncedSubs,
    );
    final localConflict = UniquenessRegistry.checkSchemeStrand(
      state,
      classroomId: enriched.classroomId,
      subjectId: enriched.subjectId,
      code: enriched.code,
      gradeLevel: resolvedGrade,
      ignoreStrandId: enriched.id,
    );
    if (localConflict != null) {
      return localConflict;
    }

    await _writeFirestore(
      (db) => db
          .collection('schemes_of_work')
          .doc(enriched.id)
          .set(enriched.toMap()),
    );

    final nextStrands = existing != null
        ? state.strands.map((s) => s.id == enriched.id ? enriched : s).toList()
        : [...state.strands, enriched];
    final nextSubs = [for (final s in nextStrands) ...s.substrands];

    state = state.copyWith(strands: nextStrands, substrands: nextSubs);
    _refCache.saveFromState(state);
    await _recordAudit(
      action: 'updated',
      entityType: 'scheme_strand',
      entityId: enriched.id,
      targetLabel: '${enriched.code}: ${enriched.title}',
      detail:
          'Updated grade-shared scheme strand for ${resolvedGrade ?? 'School'} (${enriched.term})',
      gradeLevel: resolvedGrade,
      teacherId: enriched.createdByTeacherId,
    );
    return null;
  }

  Future<void> deleteSchemeStrand(String strandId) async {
    final target = state.strands.where((s) => s.id == strandId).firstOrNull;
    final childCount = target != null
        ? target.substrands.length
        : state.substrands.where((sub) => sub.strandId == strandId).length;

    final nextStrands = state.strands.where((s) => s.id != strandId).toList();
    final nextSubs = [for (final s in nextStrands) ...s.substrands];
    state = state.copyWith(strands: nextStrands, substrands: nextSubs);
    _refCache.saveFromState(state);

    await _writeFirestore(
      (db) => db.collection('schemes_of_work').doc(strandId).delete(),
    );
    await _recordAudit(
      action: 'deleted',
      entityType: 'scheme_strand',
      entityId: strandId,
      targetLabel: target != null
          ? '${target.code}: ${target.title}'
          : strandId,
      detail:
          'Deleted strand and $childCount embedded child substrand${childCount == 1 ? '' : 's'}',
      gradeLevel: target?.gradeLevel,
      classroomId: (target != null && target.classroomId.isNotEmpty)
          ? target.classroomId
          : null,
    );
  }

  Future<UniqueConflict?> addSchemeSubstrand(
    SchemeSubstrandEntity substrand,
  ) async {
    final strand = state.strands
        .where((s) => s.id == substrand.strandId)
        .firstOrNull;
    if (strand == null) {
      throw StateError('Parent scheme strand ${substrand.strandId} not found.');
    }
    final resolvedGrade =
        substrand.gradeLevel ??
        strand.gradeLevel ??
        _gradeForClassroom(strand.classroomId);
    final enriched = substrand.copyWith(
      subjectId: strand.subjectId,
      gradeLevel: resolvedGrade,
    );
    final localConflict = UniquenessRegistry.checkSchemeSubstrand(
      state,
      strandId: enriched.strandId,
      subjectId: enriched.subjectId,
      code: enriched.code,
      gradeLevel: resolvedGrade,
      ignoreSubstrandId: enriched.id,
    );
    if (localConflict != null) {
      return localConflict;
    }
    final existingSubs = strand.substrands.isNotEmpty
        ? strand.substrands
        : state.substrands.where((s) => s.strandId == strand.id).toList();
    final nextChildSubs = [
      ...existingSubs.where((s) => s.id != enriched.id),
      enriched,
    ];
    if (nextChildSubs.length > 50) {
      throw StateError(
        'A scheme strand can hold at most 50 embedded substrands.',
      );
    }
    final updatedStrand = strand.copyWith(substrands: nextChildSubs);
    await _writeFirestore(
      (db) => db
          .collection('schemes_of_work')
          .doc(updatedStrand.id)
          .set(updatedStrand.toMap()),
    );
    final nextStrands = state.strands
        .map((s) => s.id == updatedStrand.id ? updatedStrand : s)
        .toList();
    final nextSubs = [for (final s in nextStrands) ...s.substrands];
    state = state.copyWith(strands: nextStrands, substrands: nextSubs);
    _refCache.saveFromState(state);
    final gradeLabel = resolvedGrade ?? '';
    await _recordAudit(
      action: 'created',
      entityType: 'scheme_substrand',
      entityId: enriched.id,
      targetLabel: '${enriched.code}: ${enriched.title}',
      detail:
          'Added substrand under ${strand.code}${gradeLabel.isNotEmpty ? ' ($gradeLabel)' : ''}',
      gradeLevel: resolvedGrade,
      classroomId: strand.classroomId.isNotEmpty ? strand.classroomId : null,
    );
    return null;
  }

  Future<UniqueConflict?> updateSchemeSubstrand(
    SchemeSubstrandEntity updated,
  ) async {
    final existing = state.substrands
        .where((s) => s.id == updated.id)
        .firstOrNull;
    final destStrand = state.strands
        .where((s) => s.id == updated.strandId)
        .firstOrNull;
    if (destStrand == null) {
      throw StateError('Parent scheme strand ${updated.strandId} not found.');
    }
    final resolvedGrade =
        updated.gradeLevel ??
        destStrand.gradeLevel ??
        _gradeForClassroom(destStrand.classroomId);
    final enriched = updated.copyWith(
      subjectId: destStrand.subjectId,
      gradeLevel: resolvedGrade,
    );
    final localConflict = UniquenessRegistry.checkSchemeSubstrand(
      state,
      strandId: enriched.strandId,
      subjectId: enriched.subjectId,
      code: enriched.code,
      gradeLevel: resolvedGrade,
      ignoreSubstrandId: enriched.id,
    );
    if (localConflict != null) {
      return localConflict;
    }

    final destExistingSubs = destStrand.substrands.isNotEmpty
        ? destStrand.substrands
        : state.substrands.where((s) => s.strandId == destStrand.id).toList();
    final alreadyInDest = destExistingSubs.any((s) => s.id == enriched.id);
    final nextDestSubs = alreadyInDest
        ? destExistingSubs
              .map((s) => s.id == enriched.id ? enriched : s)
              .toList()
        : [...destExistingSubs, enriched];
    if (nextDestSubs.length > 50) {
      throw StateError(
        'A scheme strand can hold at most 50 embedded substrands.',
      );
    }
    final updatedDestStrand = destStrand.copyWith(substrands: nextDestSubs);

    final oldStrandId = existing?.strandId;
    final movedStrands = oldStrandId != null && oldStrandId != destStrand.id;
    final oldStrand = movedStrands
        ? state.strands.where((s) => s.id == oldStrandId).firstOrNull
        : null;
    final updatedOldStrand = oldStrand?.copyWith(
      substrands: oldStrand.substrands
          .where((s) => s.id != enriched.id)
          .toList(),
    );

    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(
        db.collection('schemes_of_work').doc(updatedDestStrand.id),
        updatedDestStrand.toMap(),
      );
      if (updatedOldStrand != null) {
        batch.set(
          db.collection('schemes_of_work').doc(updatedOldStrand.id),
          updatedOldStrand.toMap(),
        );
      }
      return batch.commit();
    });

    final nextStrands = state.strands.map((s) {
      if (s.id == updatedDestStrand.id) return updatedDestStrand;
      if (updatedOldStrand != null && s.id == updatedOldStrand.id) {
        return updatedOldStrand;
      }
      return s;
    }).toList();
    final nextSubs = [for (final s in nextStrands) ...s.substrands];
    state = state.copyWith(strands: nextStrands, substrands: nextSubs);
    _refCache.saveFromState(state);
    await _recordAudit(
      action: 'updated',
      entityType: 'scheme_substrand',
      entityId: enriched.id,
      targetLabel: '${enriched.code}: ${enriched.title}',
      detail: 'Updated substrand (${enriched.targetLessons} target lessons)',
      gradeLevel: resolvedGrade,
      classroomId: destStrand.classroomId.isNotEmpty
          ? destStrand.classroomId
          : null,
    );
    return null;
  }

  Future<void> updateSubstrandResourcesAndMethods({
    required String substrandId,
    List<String>? learningResources,
    List<String>? assessmentMethods,
  }) async {
    final existing = state.substrands
        .where((s) => s.id == substrandId)
        .firstOrNull;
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
    final existing = state.lessonPlans
        .where((lp) => lp.id == lessonPlanId)
        .firstOrNull;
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
    await _writeFirestore(
      (db) => db
          .collection('learning_resources')
          .doc(enriched.id)
          .set(enriched.toMap()),
    );
    final exists = existing != null;
    final next =
        exists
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
      detail:
          'Updated reusable learning resource catalog (${enriched.category})',
    );
    return null;
  }

  Future<void> deleteLearningResource(String resourceId) async {
    final target = state.learningResources
        .where((r) => r.id == resourceId)
        .firstOrNull;
    state = state.copyWith(
      learningResources: state.learningResources
          .where((r) => r.id != resourceId)
          .toList(),
    );
    await _writeFirestore(
      (db) => db.collection('learning_resources').doc(resourceId).delete(),
    );
    await _recordAudit(
      action: 'deleted',
      entityType: 'learning_resource',
      entityId: resourceId,
      targetLabel: target != null
          ? '${target.code}: ${target.name}'
          : resourceId,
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
    await _writeFirestore(
      (db) => db
          .collection('assessment_methods')
          .doc(enriched.id)
          .set(enriched.toMap()),
    );
    final exists = existing != null;
    final next =
        exists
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
    final target = state.assessmentMethods
        .where((m) => m.id == methodId)
        .firstOrNull;
    state = state.copyWith(
      assessmentMethods: state.assessmentMethods
          .where((m) => m.id != methodId)
          .toList(),
    );
    await _writeFirestore(
      (db) => db.collection('assessment_methods').doc(methodId).delete(),
    );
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
    final existing = state.curriculumTags
        .where((t) => t.id == enriched.id)
        .firstOrNull;
    await _writeFirestore(
      (db) => db
          .collection('curriculum_tags')
          .doc(enriched.id)
          .set(enriched.toMap()),
    );
    final exists = existing != null;
    final next =
        exists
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
    final target = state.curriculumTags.where((t) => t.id == tagId).firstOrNull;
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
    state = state.copyWith(
      curriculumTags: state.curriculumTags.where((t) => t.id != tagId).toList(),
    );
    await _writeFirestore(
      (db) => db.collection('curriculum_tags').doc(tagId).delete(),
    );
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
    final existing = state.rubricDescriptors
        .where((r) => r.id == enriched.id)
        .firstOrNull;
    await _writeFirestore(
      (db) => db
          .collection('rubric_descriptors')
          .doc(enriched.id)
          .set(enriched.toMap()),
    );
    final exists = existing != null;
    final next =
        exists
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
    final target = state.rubricDescriptors
        .where((r) => r.id == rubricId)
        .firstOrNull;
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
    state = state.copyWith(
      rubricDescriptors: state.rubricDescriptors
          .where((r) => r.id != rubricId)
          .toList(),
    );
    await _writeFirestore(
      (db) => db.collection('rubric_descriptors').doc(rubricId).delete(),
    );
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

  Future<void> deleteSchemeSubstrand(String substrandId) async {
    final target = state.substrands
        .where((s) => s.id == substrandId)
        .firstOrNull;
    final strand = target == null
        ? null
        : state.strands.where((s) => s.id == target.strandId).firstOrNull;
    if (strand != null) {
      final updatedStrand = strand.copyWith(
        substrands: strand.substrands
            .where((s) => s.id != substrandId)
            .toList(),
      );
      final nextStrands = state.strands
          .map((s) => s.id == updatedStrand.id ? updatedStrand : s)
          .toList();
      final nextSubs = [for (final s in nextStrands) ...s.substrands];
      state = state.copyWith(strands: nextStrands, substrands: nextSubs);
      _refCache.saveFromState(state);
      await _writeFirestore(
        (db) => db
            .collection('schemes_of_work')
            .doc(updatedStrand.id)
            .set(updatedStrand.toMap()),
      );
    } else {
      state = state.copyWith(
        substrands: state.substrands.where((s) => s.id != substrandId).toList(),
      );
      _refCache.saveFromState(state);
    }
    await _recordAudit(
      action: 'deleted',
      entityType: 'scheme_substrand',
      entityId: substrandId,
      targetLabel: target != null
          ? '${target.code}: ${target.title}'
          : substrandId,
      detail:
          'Deleted scheme substrand under ${strand?.code ?? target?.strandId ?? ''}',
      gradeLevel: target?.gradeLevel ?? strand?.gradeLevel,
      classroomId: (strand != null && strand.classroomId.isNotEmpty)
          ? strand.classroomId
          : null,
    );
  }

  /// Upserts a batch of year-independent Scheme strands & embedded substrands
  /// into `schemes_of_work/{strandId}`.
  Future<({int strandsSaved, int substrandsSaved})> importSchemeBundle(
    List<SchemeStrandEntity> strands,
    List<SchemeSubstrandEntity> substrands,
  ) async {
    if (strands.isEmpty && substrands.isEmpty) {
      return (strandsSaved: 0, substrandsSaved: 0);
    }

    final enrichedStrands = strands.map((s) {
      final rawGrade = (s.gradeLevel ?? '').trim().isNotEmpty
          ? normalizeGradeLevel(s.gradeLevel!)
          : _gradeForClassroom(s.classroomId);
      final resolvedGrade = (rawGrade != null && rawGrade.isNotEmpty)
          ? rawGrade
          : null;
      return s.copyWith(
        classroomId: resolvedGrade != null ? '' : s.classroomId,
        gradeLevel: resolvedGrade,
      );
    }).toList();

    final strandMap = <String, SchemeStrandEntity>{
      for (final s in state.strands) s.id: s,
      for (final incoming in enrichedStrands)
        incoming.id: (() {
          final prev = state.strands
              .where((x) => x.id == incoming.id)
              .firstOrNull;
          final mergedSubs =
              _mergeById(
                    prev?.substrands ?? const <SchemeSubstrandEntity>[],
                    incoming.substrands,
                    (sub) => sub.id,
                  )
                  .map(
                    (sub) => sub.copyWith(
                      strandId: incoming.id,
                      subjectId: incoming.subjectId,
                      gradeLevel: incoming.gradeLevel ?? sub.gradeLevel,
                    ),
                  )
                  .toList();
          return incoming.copyWith(substrands: mergedSubs);
        })(),
    };

    final touchedStrandIds = <String>{for (final s in enrichedStrands) s.id};

    final enrichedSubs = <SchemeSubstrandEntity>[];
    for (final sub in substrands) {
      final parentStrand = strandMap[sub.strandId];
      if (parentStrand == null) {
        continue;
      }
      final enrichedSub = sub.copyWith(
        subjectId: parentStrand.subjectId,
        gradeLevel:
            sub.gradeLevel ??
            parentStrand.gradeLevel ??
            _gradeForClassroom(parentStrand.classroomId),
      );
      enrichedSubs.add(enrichedSub);
      final updatedSubs = _mergeById(parentStrand.substrands, [
        enrichedSub,
      ], (s) => s.id);
      if (updatedSubs.length > 50) {
        throw StateError(
          'Strand ${parentStrand.code} exceeds the 50-substrand document limit.',
        );
      }
      strandMap[parentStrand.id] = parentStrand.copyWith(
        substrands: updatedSubs,
      );
      touchedStrandIds.add(parentStrand.id);
    }

    final docsToWrite = [
      for (final id in touchedStrandIds)
        if (strandMap[id] != null) strandMap[id]!,
    ];

    await _writeFirestore((db) async {
      const chunkSize = 350;
      for (var i = 0; i < docsToWrite.length; i += chunkSize) {
        final batch = db.batch();
        final end = (i + chunkSize) > docsToWrite.length
            ? docsToWrite.length
            : i + chunkSize;
        for (var j = i; j < end; j++) {
          final st = docsToWrite[j];
          batch.set(db.collection('schemes_of_work').doc(st.id), st.toMap());
        }
        await batch.commit();
      }
    });

    final nextStrands = strandMap.values.toList();
    final nextSubstrands = [for (final s in nextStrands) ...s.substrands];
    final now = DateTime.now();
    final schemeScope = _scopeKey('schemes');

    state = state.copyWith(
      strands: nextStrands,
      substrands: nextSubstrands,
      loadedScopes: {...state.loadedScopes, schemeScope},
      lastSyncByScope: {...state.lastSyncByScope, schemeScope: now},
    );
    _refCache.saveFromState(state);

    await _recordAudit(
      action: 'imported',
      entityType: 'scheme_of_work',
      entityId: 'bulk_scheme_import',
      targetLabel: 'Scheme spreadsheet import',
      detail:
          'Upserted ${enrichedStrands.length} grade-shared strand${enrichedStrands.length == 1 ? '' : 's'} and ${enrichedSubs.length} embedded substrand${enrichedSubs.length == 1 ? '' : 's'}',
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
      final yr = _resolveYear(
        explicitYear: p.academicYear,
        isoDate: p.scheduledDate,
      );
      return p.copyWith(
        academicYear: yr,
        gradeLevel: p.gradeLevel ?? _gradeForClassroom(p.classroomId),
        taughtByTeacherId: p.status != LessonStatus.planned
            ? (p.taughtByTeacherId ?? p.teacherId)
            : null,
        taughtAt: p.status != LessonStatus.planned
            ? (p.taughtAt ?? nowIso)
            : null,
        updatedBy: _actorName,
        updatedAt: nowIso,
      );
    }).toList();

    await _writeFirestore((db) async {
      const chunkSize = 160;
      for (var i = 0; i < enriched.length; i += chunkSize) {
        final chunk = enriched.skip(i).take(chunkSize);
        final batch = db.batch();
        for (final lp in chunk) {
          batch.set(db.collection('lesson_plans').doc(lp.id), lp.toMap());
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
      classroomId: enriched.map((e) => e.classroomId).toSet().length == 1
          ? enriched.first.classroomId
          : null,
    );

    return enriched.length;
  }

  /// Saves many assessment entries at once (CSV import): one state update,
  /// chunked Firestore batches, and a single audit summary entry.
  Future<int> importAssessmentEntries(
    List<AssessmentEntryEntity> entries,
  ) async {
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
      for (var i = 0; i < enriched.length; i += 350) {
        final chunk = enriched.skip(i).take(350);
        final batch = db.batch();
        for (final e in chunk) {
          batch.set(db.collection('assessment_entries').doc(e.id), e.toMap());
        }
        await batch.commit();
      }
    });
    await _recordAudit(
      action: 'imported',
      entityType: 'assessment_entry',
      entityId: 'bulk_import',
      targetLabel: 'CSV import',
      detail:
          '${enriched.length} assessment${enriched.length == 1 ? '' : 's'} imported from CSV',
      academicYear: enriched.first.effectiveAcademicYear,
    );
    return enriched.length;
  }

  Future<void> addAssessmentEntry(AssessmentEntryEntity entry) async {
    final learner = state.findAnyLearnerById(entry.learnerId);
    final targetYear = _resolveYear(
      explicitYear: entry.academicYear,
      isoDate: entry.date,
    );
    final clsId = entry.classroomId ?? learner?.classroomId;
    final enriched = entry.copyWith(
      academicYear: targetYear,
      classroomId: clsId,
      gradeLevel: entry.gradeLevel ?? _gradeForClassroom(clsId),
    );
    state = state.copyWith(assessments: [enriched, ...state.assessments]);
    await _writeFirestore(
      (db) => db
          .collection('assessment_entries')
          .doc(enriched.id)
          .set(enriched.toMap()),
      offlineFallbackOps: () => [
        OfflineWriteOp(
          id: 'asm_${enriched.id}',
          collectionPath: 'assessment_entries',
          docId: enriched.id,
          payload: enriched.toMap(),
          label: 'Assessment ${enriched.scorePercent}%',
          queuedAt: _nowIso(),
        ),
      ],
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
    final substrand = state.substrands
        .where((s) => s.id == substrandId)
        .firstOrNull;
    if (learner == null || substrand == null) {
      return null;
    }

    final resolvedYear = _resolveYear(
      explicitYear: academicYear ?? state.activeAcademicYear,
      isoDate: date,
    );
    final resolvedDate =
        date ??
        '$resolvedYear-${DateTime.now().toIso8601String().substring(5, 10)}';
    final resolvedScore = (scorePercent ?? mastery.defaultScore).clamp(0, 100);
    final trimmedComment = performanceComment?.trim() ?? '';
    final resolvedComment = trimmedComment.isNotEmpty
        ? trimmedComment
        : mastery.defaultComment;
    final gradeLevel = _gradeForClassroom(learner.classroomId);

    final existingIdx = state.assessments.indexWhere(
      (a) =>
          a.learnerId == learnerId &&
          a.substrandId == substrandId &&
          a.effectiveAcademicYear == resolvedYear,
    );

    final existingAssessment = existingIdx >= 0
        ? state.assessments[existingIdx]
        : null;
    late final AssessmentEntryEntity updatedEntry;
    late final List<AssessmentEntryEntity> nextAssessments;

    if (existingAssessment != null) {
      updatedEntry = existingAssessment.copyWith(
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
      (db) => db
          .collection('assessment_entries')
          .doc(updatedEntry.id)
          .set(updatedEntry.toMap()),
      offlineFallbackOps: () => [
        OfflineWriteOp(
          id: 'asm_${updatedEntry.id}',
          collectionPath: 'assessment_entries',
          docId: updatedEntry.id,
          payload: updatedEntry.toMap(),
          label: 'Quick rating ${updatedEntry.mastery.label}',
          queuedAt: _nowIso(),
        ),
      ],
    );

    final scoreOrMasteryChanged =
        existingAssessment != null &&
        (existingAssessment.mastery != updatedEntry.mastery ||
            existingAssessment.scorePercent != updatedEntry.scorePercent);
    if (scoreOrMasteryChanged) {
      await _recordAudit(
        action: 'updated',
        entityType: 'assessment_entry',
        entityId: updatedEntry.id,
        targetLabel: '${learner.name} · ${substrand.title}',
        detail:
            '${existingAssessment.mastery.label} (${existingAssessment.scorePercent}%) -> ${updatedEntry.mastery.label} (${updatedEntry.scorePercent}%) · ${updatedEntry.assessmentType.key}',
        academicYear: resolvedYear,
        gradeLevel: gradeLevel,
        classroomId: learner.classroomId,
        teacherId: teacherId,
        learnerId: learner.id,
      );
    }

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
    final classroom = state.classrooms
        .where((c) => c.id == classroomId)
        .firstOrNull;
    final substrand = state.substrands
        .where((s) => s.id == substrandId)
        .firstOrNull;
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
        date ??
        '$resolvedYear-${DateTime.now().toIso8601String().substring(5, 10)}';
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
      for (final entry in touchedEntries) {
        batch.set(
          db.collection('assessment_entries').doc(entry.id),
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
      detail:
          'Rated ${learners.length} learners as ${mastery.label} (${assessmentType.key})',
      academicYear: resolvedYear,
      gradeLevel: gradeLevel,
      classroomId: classroomId,
      teacherId: teacherId,
    );

    return learners.length;
  }

  Future<bool> deleteAssessmentEntry(String assessmentId) async {
    final target = state.assessments
        .where((a) => a.id == assessmentId)
        .firstOrNull;
    if (target == null) {
      return false;
    }

    final learner = state.findAnyLearnerById(target.learnerId);
    final substrand = state.substrands
        .where((s) => s.id == target.substrandId)
        .firstOrNull;
    final targetYear = target.effectiveAcademicYear;
    state = state.copyWith(
      assessments: state.assessments
          .where((a) => a.id != assessmentId)
          .toList(),
    );

    await _writeFirestore(
      (db) => db.collection('assessment_entries').doc(assessmentId).delete(),
    );

    await _recordAudit(
      action: 'deleted',
      entityType: 'assessment_entry',
      entityId: assessmentId,
      targetLabel:
          '${learner?.name ?? target.learnerId} · ${substrand?.title ?? target.substrandId}',
      detail:
          'Removed ${target.mastery.label} (${target.scorePercent}%) assessment record',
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
    await _writeFirestore(
      (db) =>
          db.collection('lesson_plans').doc(enriched.id).set(enriched.toMap()),
    );
    state = state.copyWith(lessonPlans: [enriched, ...state.lessonPlans]);
    final teacher = state.teachers
        .where((t) => t.id == enriched.effectiveTeacherId)
        .firstOrNull;
    final cls = state.classrooms
        .where((c) => c.id == enriched.classroomId)
        .firstOrNull;
    await _recordAudit(
      action: enriched.status == LessonStatus.taught ? 'taught' : 'created',
      entityType: 'lesson_plan',
      entityId: enriched.id,
      targetLabel: enriched.title,
      detail:
          'Assigned to ${teacher?.name ?? enriched.teacherId} in ${cls?.name ?? enriched.classroomId} (${enriched.status.label})',
      academicYear: targetYear,
      gradeLevel: resolvedGrade,
      classroomId: enriched.classroomId,
      teacherId: enriched.effectiveTeacherId,
    );
    return null;
  }

  Future<UniqueConflict?> updateLessonPlan(LessonPlanEntity updated) async {
    final now = _nowIso();
    final existing = state.lessonPlans
        .where((lp) => lp.id == updated.id)
        .firstOrNull;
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
    await _writeFirestore(
      (db) =>
          db.collection('lesson_plans').doc(enriched.id).set(enriched.toMap()),
    );
    state = state.copyWith(
      lessonPlans: state.lessonPlans
          .map((lp) => lp.id == enriched.id ? enriched : lp)
          .toList(),
    );
    final teacher = state.teachers
        .where((t) => t.id == enriched.effectiveTeacherId)
        .firstOrNull;
    final cls = state.classrooms
        .where((c) => c.id == enriched.classroomId)
        .firstOrNull;
    await _recordAudit(
      action: enriched.status == LessonStatus.taught ? 'taught' : 'updated',
      entityType: 'lesson_plan',
      entityId: enriched.id,
      targetLabel: enriched.title,
      detail:
          'Updated for ${cls?.name ?? enriched.classroomId} · Teacher: ${teacher?.name ?? enriched.teacherId} (${enriched.lessonsDelivered} lessons)',
      academicYear: targetYear,
      gradeLevel: resolvedGrade,
      classroomId: enriched.classroomId,
      teacherId: enriched.effectiveTeacherId,
    );
    return null;
  }

  Future<void> deleteLessonPlan(String planId) async {
    final target = state.lessonPlans.where((lp) => lp.id == planId).firstOrNull;
    final targetYear =
        target?.effectiveAcademicYear ??
        normalizeAcademicYear(state.activeAcademicYear);
    state = state.copyWith(
      lessonPlans: state.lessonPlans.where((lp) => lp.id != planId).toList(),
    );
    await _writeFirestore(
      (db) => db.collection('lesson_plans').doc(planId).delete(),
    );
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
    final resolvedTeacherId =
        taughtByTeacherId ?? _currentUser?.teacherId ?? target?.teacherId ?? '';
    final targetYear =
        target?.effectiveAcademicYear ??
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
        return db
            .collection('lesson_plans')
            .doc(planId)
            .set(updatedPlan.toMap(), SetOptions(merge: true));
      }
      return db.collection('lesson_plans').doc(planId).update({
        'status': nextStatus.key,
        'lessonsDelivered': deliveredCount,
        'taughtByTeacherId': nextStatus != LessonStatus.planned
            ? resolvedTeacherId
            : null,
        'taughtAt': nextStatus != LessonStatus.planned ? now : null,
        'updatedBy': _actorName,
        'updatedAt': now,
      });
    });
    if (target != null) {
      final teacher = state.teachers
          .where((t) => t.id == resolvedTeacherId)
          .firstOrNull;
      final cls = state.classrooms
          .where((c) => c.id == target.classroomId)
          .firstOrNull;
      await _recordAudit(
        action: nextStatus == LessonStatus.taught ? 'taught' : 'updated',
        entityType: 'lesson_plan',
        entityId: planId,
        targetLabel: target.title,
        detail:
            '${nextStatus.label} ($deliveredCount lessons) in ${cls?.name ?? target.classroomId} by ${teacher?.name ?? resolvedTeacherId}',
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
    final existingRecord = state.attendanceRecords
        .where(
          (r) =>
              r.learnerId == enriched.learnerId &&
              r.date == enriched.date &&
              r.effectiveAcademicYear == targetYear,
        )
        .firstOrNull;
    final exists = existingRecord != null;
    final nextList = exists
        ? state.attendanceRecords
              .map(
                (r) =>
                    (r.learnerId == enriched.learnerId &&
                        r.date == enriched.date &&
                        r.effectiveAcademicYear == targetYear)
                    ? enriched
                    : r,
              )
              .toList()
        : [enriched, ...state.attendanceRecords];
    state = state.copyWith(attendanceRecords: nextList);
    final rollCallDocId = ClassRollCall.buildDocId(
      year: targetYear,
      classroomId: enriched.classroomId,
      date: enriched.date,
    );
    final trimmedRemark = enriched.remark.trim();
    final rollCallPatch = <String, dynamic>{
      'year': targetYear,
      'classroomId': enriched.classroomId,
      'date': enriched.date,
      'loggedById': enriched.teacherId,
      if (enriched.gradeLevel != null) 'gradeLevel': enriched.gradeLevel,
      'statuses': {enriched.learnerId: enriched.status.key},
      if (trimmedRemark.isNotEmpty ||
          (existingRecord != null && existingRecord.remark.trim().isNotEmpty))
        'remarks': {enriched.learnerId: trimmedRemark},
      if (enriched.customFields.isNotEmpty)
        'customFieldsByLearner': {enriched.learnerId: enriched.customFields},
      'updatedAt': _nowIso(),
    };
    await _writeFirestore(
      (db) => db
          .collection('roll_calls')
          .doc(rollCallDocId)
          .set(rollCallPatch, SetOptions(merge: true)),
      offlineFallbackOps: () => [
        OfflineWriteOp(
          id: 'rc_${rollCallDocId}_${enriched.learnerId}',
          collectionPath: 'roll_calls',
          docId: rollCallDocId,
          payload: rollCallPatch,
          merge: true,
          label: 'Attendance ${enriched.date}',
          queuedAt: _nowIso(),
        ),
      ],
    );
    final changedExisting =
        existingRecord != null &&
        (existingRecord.status != enriched.status ||
            existingRecord.remark != enriched.remark);
    if (changedExisting) {
      final learner = state.findAnyLearnerById(enriched.learnerId);
      final teacher = state.teachers
          .where((t) => t.id == enriched.teacherId)
          .firstOrNull;
      await _recordAudit(
        action: 'updated',
        entityType: 'attendance_record',
        entityId: enriched.id,
        targetLabel:
            '${learner?.name ?? enriched.learnerId} · ${enriched.date}',
        detail:
            'Changed ${existingRecord.status.label} -> ${enriched.status.label} by ${teacher?.name ?? enriched.teacherId}${enriched.remark.isNotEmpty ? ' (${enriched.remark})' : ''}',
        academicYear: targetYear,
        gradeLevel: enriched.gradeLevel,
        classroomId: enriched.classroomId,
        teacherId: enriched.teacherId,
        learnerId: enriched.learnerId,
      );
    }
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

    final targetYear = _resolveYear(explicitYear: academicYear, isoDate: date);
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
    final rollCall = ClassRollCall.fromRecords(
      year: targetYear,
      classroomId: classroomId,
      date: date,
      loggedById: teacherId,
      gradeLevel: gradeLevel,
      records: updatedRecords,
      updatedAt: _nowIso(),
    );
    await _writeFirestore(
      (db) =>
          db.collection('roll_calls').doc(rollCall.docId).set(rollCall.toMap()),
      offlineFallbackOps: () => [
        OfflineWriteOp(
          id: 'rc_${rollCall.docId}',
          collectionPath: 'roll_calls',
          docId: rollCall.docId,
          payload: rollCall.toMap(),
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
    final learners = state.activeLearners
        .where((l) => l.classroomId == classroomId)
        .toList();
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
      final priorDates =
          state.attendanceRecords
              .where(
                (r) =>
                    r.classroomId == classroomId &&
                    r.effectiveAcademicYear == targetYear &&
                    r.date.compareTo(toDate) < 0,
              )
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
      final prev = sourceRecords
          .where((r) => r.learnerId == learner.id)
          .firstOrNull;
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
        remark: prev.remark.isNotEmpty
            ? prev.remark
            : 'Copied from $sourceDate.',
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
    final rollCall = ClassRollCall.fromRecords(
      year: targetYear,
      classroomId: classroomId,
      date: toDate,
      loggedById: teacherId,
      gradeLevel: gradeLevel,
      records: copiedRecords,
      updatedAt: _nowIso(),
    );
    await _writeFirestore(
      (db) =>
          db.collection('roll_calls').doc(rollCall.docId).set(rollCall.toMap()),
      offlineFallbackOps: () => [
        OfflineWriteOp(
          id: 'rc_${rollCall.docId}',
          collectionPath: 'roll_calls',
          docId: rollCall.docId,
          payload: rollCall.toMap(),
          label: 'Register $toDate',
          queuedAt: _nowIso(),
        ),
      ],
    );

    final cls = state.classrooms.where((c) => c.id == classroomId).firstOrNull;
    await _recordAudit(
      action: 'copied',
      entityType: 'attendance_record',
      entityId: '${classroomId}_$toDate',
      targetLabel: '${cls?.name ?? classroomId} · $toDate',
      detail:
          'Copied ${copiedRecords.length} attendance marks from $sourceDate',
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

    final existing = state.scheduleDays
        .where((d) => d.id == candidate.id)
        .firstOrNull;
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

    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(
        db.collection('schedule_days').doc(normalized.id),
        normalized.toMap(),
      );
      for (final s in updatedSlots) {
        batch.set(db.collection('timetable_slots').doc(s.id), s.toMap());
      }
      return batch.commit();
    });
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
        (db) => db.collection('schedule_days').doc(dayId).set(savedDay.toMap()),
      );
    }
  }

  /// Sets the exact list of active classrooms for a schedule day in one write.
  Future<void> setDayClassroomMappings(
    String dayId,
    List<String> classroomIds,
  ) async {
    final cleanIds = classroomIds.toSet().toList();
    ScheduleDayEntity? updatedDay;
    state = state.copyWith(
      scheduleDays: state.scheduleDays.map((d) {
        if (d.id != dayId) return d;
        updatedDay = d.copyWith(classroomIds: cleanIds);
        return updatedDay!;
      }).toList(),
    );
    if (updatedDay != null) {
      final savedDay = updatedDay!;
      await _writeFirestore(
        (db) => db.collection('schedule_days').doc(dayId).set(savedDay.toMap()),
      );
    }
  }

  /// Ensures standard Mon-Fri school days exist and maps either a single
  /// classroom or all classrooms to them without removing custom days.
  Future<({int createdDays, int updatedDays})> applyStandardMonFriPreset({
    String? onlyClassroomId,
    bool mapAllClassrooms = false,
  }) async {
    const presets = [
      (code: 'Mon', label: 'Monday', order: 1, defaultTime: '08:00 - 08:45'),
      (code: 'Tue', label: 'Tuesday', order: 2, defaultTime: '08:00 - 08:45'),
      (code: 'Wed', label: 'Wednesday', order: 3, defaultTime: '08:00 - 08:45'),
      (code: 'Thu', label: 'Thursday', order: 4, defaultTime: '08:00 - 08:45'),
      (code: 'Fri', label: 'Friday', order: 5, defaultTime: '08:00 - 08:45'),
    ];
    final targetIds = mapAllClassrooms
        ? state.classrooms.map((c) => c.id).toSet()
        : (onlyClassroomId != null && onlyClassroomId.trim().isNotEmpty)
        ? {onlyClassroomId.trim()}
        : <String>{};

    final nextDays = [...state.scheduleDays];
    final dirtyDays = <ScheduleDayEntity>[];
    var created = 0;
    var updated = 0;

    for (final preset in presets) {
      final idx = nextDays.indexWhere(
        (d) => d.code.trim().toLowerCase() == preset.code.toLowerCase(),
      );
      if (idx == -1) {
        final newDay = ScheduleDayEntity(
          id: 'day_${preset.code.toLowerCase()}',
          code: preset.code,
          label: preset.label,
          order: preset.order,
          classroomIds: targetIds.toList(),
          defaultTimeRange: preset.defaultTime,
        );
        nextDays.add(newDay);
        dirtyDays.add(newDay);
        created++;
      } else {
        final existing = nextDays[idx];
        final mergedIds = {...existing.classroomIds, ...targetIds}.toList();
        if (mergedIds.length != existing.classroomIds.length) {
          final patched = existing.copyWith(classroomIds: mergedIds);
          nextDays[idx] = patched;
          dirtyDays.add(patched);
          updated++;
        }
      }
    }

    nextDays.sort((a, b) => a.order.compareTo(b.order));
    if (dirtyDays.isNotEmpty) {
      state = state.copyWith(scheduleDays: nextDays);
      await _writeFirestore((db) {
        final batch = db.batch();
        for (final d in dirtyDays) {
          batch.set(db.collection('schedule_days').doc(d.id), d.toMap());
        }
        return batch.commit();
      });
    }
    return (createdDays: created, updatedDays: updated);
  }

  Future<void> deleteScheduleDay(String dayId) async {
    final target = state.scheduleDays.where((d) => d.id == dayId).firstOrNull;
    if (target == null) {
      return;
    }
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
      for (final slot in removedSlots) {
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
      streamName: resolvedStream.isNotEmpty
          ? resolvedStream
          : classroom.streamName,
      roomCode: cleanRoom,
      updatedBy: _actorName,
      updatedAt: now,
    );
    final existing = state.classrooms
        .where((c) => c.id == enriched.id)
        .firstOrNull;

    final updatedDays = <ScheduleDayEntity>[];
    final nextDays = state.scheduleDays.map((d) {
      if (mapDayIds.contains(d.id) && !d.classroomIds.contains(enriched.id)) {
        final next = d.copyWith(classroomIds: [...d.classroomIds, enriched.id]);
        updatedDays.add(next);
        return next;
      }
      return d;
    }).toList();

    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(db.collection('classrooms').doc(enriched.id), enriched.toMap());
      for (final d in updatedDays) {
        batch.set(db.collection('schedule_days').doc(d.id), d.toMap());
      }
      return batch.commit();
    });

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
      detail:
          'Room ${enriched.roomCode}${classTeacher != null ? ' · Class Teacher: ${classTeacher.name}' : ''}',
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
    if (slot.day.trim().isEmpty || slot.timeRange.trim().isEmpty) {
      return 'Day and time range are required.';
    }
    if (slot.isTeachingBlock && slot.room.trim().isEmpty) {
      return 'Room code is required for teaching lessons.';
    }
    final targetYear = _resolveYear(explicitYear: slot.academicYear);
    final clearSub =
        !slot.isTeachingBlock ||
        slot.substituteTeacherId == null ||
        slot.substituteTeacherId!.trim().isEmpty ||
        slot.substituteTeacherId!.trim() == slot.teacherId;
    final enriched = slot.copyWith(
      clearLessonPlan: true,
      clearSubstitute: clearSub,
      subjectId: slot.isTeachingBlock ? slot.subjectId : '',
      teacherId: slot.isTeachingBlock ? slot.teacherId : '',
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

    final filteredSlots = state.timetableSlots
        .where((s) => !removedSlotIds.contains(s.id))
        .toList();
    final existsInFiltered = filteredSlots.any((s) => s.id == enriched.id);
    final baseSlots = existsInFiltered
        ? filteredSlots.map((s) => s.id == enriched.id ? enriched : s).toList()
        : [...filteredSlots, enriched];

    state = state.copyWith(timetableSlots: baseSlots);
    await _writeFirestore((db) {
      final batch = db.batch();
      for (final rem in removedSlots) {
        batch.delete(db.collection('timetable_slots').doc(rem.id));
      }
      batch.set(
        db.collection('timetable_slots').doc(enriched.id),
        enriched.toMap(),
      );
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

  /// Applies a non-teaching block (Assembly, Break, Lunch, Games, Activity)
  /// across multiple classrooms in a single atomic batch.
  Future<({int added, int skipped})> upsertTimetableBlockAcrossClasses(
    TimetableSlotEntity template,
    List<String> classroomIds, {
    bool skipConflicts = true,
  }) async {
    final targetYear = _resolveYear(explicitYear: template.academicYear);
    final uniqueClasses = classroomIds
        .where((id) => id.trim().isNotEmpty)
        .toSet()
        .toList();
    if (uniqueClasses.isEmpty) {
      return (added: 0, skipped: 0);
    }
    final workingSlots = state.timetableSlots
        .where((s) => s.effectiveAcademicYear == targetYear)
        .toList();
    final toCreate = <TimetableSlotEntity>[];
    var skipped = 0;
    final stamp = DateTime.now().microsecondsSinceEpoch;

    for (var i = 0; i < uniqueClasses.length; i++) {
      final cid = uniqueClasses[i];
      final candidate = template.copyWith(
        classroomId: cid,
        subjectId: '',
        teacherId: '',
        clearSubstitute: true,
        clearLessonPlan: true,
        academicYear: targetYear,
        gradeLevel: _gradeForClassroom(cid),
      );
      final stamped = TimetableSlotEntity(
        id: 'tt_blk_${stamp}_$i',
        classroomId: candidate.classroomId,
        subjectId: '',
        teacherId: '',
        day: candidate.day,
        period: candidate.period,
        timeRange: candidate.timeRange,
        room: candidate.room.trim(),
        academicYear: targetYear,
        gradeLevel: candidate.gradeLevel,
        blockType: candidate.normalizedBlockType,
        title: candidate.title,
      );
      final conflicts = TimetableConflictValidator.detectConflicts(
        existingSlots: workingSlots,
        candidate: stamped,
        classrooms: state.classrooms,
        teachers: state.teachers,
        subjects: state.subjects,
      );
      if (conflicts.isNotEmpty && skipConflicts) {
        skipped++;
        continue;
      }
      workingSlots.add(stamped);
      toCreate.add(stamped);
    }

    if (toCreate.isNotEmpty) {
      state = state.copyWith(
        timetableSlots: [...state.timetableSlots, ...toCreate],
      );
      await _writeFirestore((db) {
        final batch = db.batch();
        for (final s in toCreate) {
          batch.set(db.collection('timetable_slots').doc(s.id), s.toMap());
        }
        return batch.commit();
      });
    }
    return (added: toCreate.length, skipped: skipped);
  }

  /// Copies timetable slots (and optionally missing active days) from one
  /// classroom to another for the active academic year.
  Future<({int copied, int skipped, int daysMapped})>
  copyTimetableFromClassroom({
    required String sourceClassroomId,
    required String targetClassroomId,
    bool copyMappedDays = true,
    bool skipConflicts = true,
  }) async {
    if (sourceClassroomId == targetClassroomId) {
      return (copied: 0, skipped: 0, daysMapped: 0);
    }
    final targetYear = _resolveYear();
    final targetRoom =
        state.classrooms
            .where((c) => c.id == targetClassroomId)
            .firstOrNull
            ?.roomCode ??
        '';
    final targetGrade = _gradeForClassroom(targetClassroomId);

    final updatedDays = <ScheduleDayEntity>[];
    final nextDays = state.scheduleDays.map((d) {
      if (copyMappedDays &&
          d.classroomIds.contains(sourceClassroomId) &&
          !d.classroomIds.contains(targetClassroomId)) {
        final next = d.copyWith(
          classroomIds: [...d.classroomIds, targetClassroomId],
        );
        updatedDays.add(next);
        return next;
      }
      return d;
    }).toList();

    final sourceSlots = state.timetableSlots
        .where(
          (s) =>
              s.effectiveAcademicYear == targetYear &&
              s.classroomId == sourceClassroomId,
        )
        .toList();
    final workingSlots = state.timetableSlots
        .where((s) => s.effectiveAcademicYear == targetYear)
        .toList();

    final toCreate = <TimetableSlotEntity>[];
    var skipped = 0;
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final sourceRoom =
        state.classrooms
            .where((c) => c.id == sourceClassroomId)
            .firstOrNull
            ?.roomCode ??
        '';

    for (var i = 0; i < sourceSlots.length; i++) {
      final src = sourceSlots[i];
      final resolvedRoom =
          src.isTeachingBlock &&
              (src.room.trim().isEmpty ||
                  src.room.trim() == sourceRoom.trim()) &&
              targetRoom.trim().isNotEmpty
          ? targetRoom.trim()
          : src.room.trim();
      final candidate = TimetableSlotEntity(
        id: 'tt_cp_${stamp}_$i',
        classroomId: targetClassroomId,
        subjectId: src.isTeachingBlock ? src.subjectId : '',
        teacherId: src.isTeachingBlock ? src.teacherId : '',
        day: src.day,
        period: src.period,
        timeRange: src.timeRange,
        room: resolvedRoom,
        academicYear: targetYear,
        gradeLevel: targetGrade,
        blockType: src.normalizedBlockType,
        title: src.title,
      );
      final conflicts = TimetableConflictValidator.detectConflicts(
        existingSlots: workingSlots,
        candidate: candidate,
        classrooms: state.classrooms,
        teachers: state.teachers,
        subjects: state.subjects,
      );
      if (conflicts.isNotEmpty && skipConflicts) {
        skipped++;
        continue;
      }
      workingSlots.add(candidate);
      toCreate.add(candidate);
    }

    if (toCreate.isNotEmpty || updatedDays.isNotEmpty) {
      state = state.copyWith(
        scheduleDays: nextDays,
        timetableSlots: [...state.timetableSlots, ...toCreate],
      );
      await _writeFirestore((db) {
        final batch = db.batch();
        for (final d in updatedDays) {
          batch.set(db.collection('schedule_days').doc(d.id), d.toMap());
        }
        for (final s in toCreate) {
          batch.set(db.collection('timetable_slots').doc(s.id), s.toMap());
        }
        return batch.commit();
      });
    }
    return (
      copied: toCreate.length,
      skipped: skipped,
      daysMapped: updatedDays.length,
    );
  }

  Future<void> deleteTimetableSlot(String slotId) async {
    state = state.copyWith(
      timetableSlots: state.timetableSlots
          .where((s) => s.id != slotId)
          .toList(),
    );
    await _writeFirestore(
      (db) => db.collection('timetable_slots').doc(slotId).delete(),
    );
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
    await _writeFirestore(
      (db) =>
          db.collection('component_schemas').doc(field.id).set(field.toMap()),
    );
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
    await _writeFirestore(
      (db) => db
          .collection('component_schemas')
          .doc(normalized.id)
          .set(normalized.toMap()),
    );

    state = state.copyWith(
      dynamicFields: state.dynamicFields
          .map((f) => f.id == normalized.id ? normalized : f)
          .toList(),
    );
    return null;
  }

  /// Safe soft-archive: keeps historical records able to render old field labels.
  Future<void> archiveDynamicField(String fieldId) async {
    state = state.copyWith(
      dynamicFields: state.dynamicFields
          .map((f) => f.id == fieldId ? f.copyWith(archived: true) : f)
          .toList(),
    );
    await _writeFirestore(
      (db) => db.collection('component_schemas').doc(fieldId).update({
        'archived': true,
      }),
    );
  }

  Future<UniqueConflict?> restoreDynamicField(String fieldId) async {
    final existing = state.dynamicFields
        .where((f) => f.id == fieldId)
        .firstOrNull;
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
    state = state.copyWith(
      dynamicFields: state.dynamicFields
          .map((f) => f.id == fieldId ? f.copyWith(archived: false) : f)
          .toList(),
    );
    await _writeFirestore(
      (db) => db.collection('component_schemas').doc(fieldId).update({
        'archived': false,
      }),
    );
    return null;
  }

  Future<void> removeDynamicField(String fieldId) async {
    await archiveDynamicField(fieldId);
  }

  Future<String?> upsertLocation(LocationEntity location) async {
    final name = normalizeLocationName(location.name);
    final zone = location.zone.trim().isEmpty
        ? 'General Catchment'
        : location.zone.trim();
    if (name.isEmpty) {
      return 'Location name is required.';
    }
    if (canonicalCompactKey(name).isEmpty) {
      return 'Catchment area / region name must contain letters or numbers.';
    }
    await ensureLocationUniquenessLoaded(forceRefresh: true);
    final localConflict = UniquenessRegistry.checkLocation(
      state,
      name,
      ignoreLocationId: location.id,
    );
    if (localConflict != null) {
      return localConflict.message;
    }
    final now = _nowIso();
    final existing = state.locations
        .where((loc) => loc.id == location.id)
        .firstOrNull;
    final exists = existing != null;
    final enriched = location.copyWith(
      name: name,
      zone: zone,
      notes: location.notes.trim(),
      updatedBy: _actorName,
      updatedAt: now,
    );
    await _writeFirestore(
      (db) => db.collection('locations').doc(enriched.id).set(enriched.toMap()),
    );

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
      detail:
          '${enriched.zone}${enriched.notes.isNotEmpty ? ' · ${enriched.notes}' : ''}',
    );
    return null;
  }

  Future<void> archiveLocation(
    String locationId, {
    required String reason,
  }) async {
    final existing = state.locations
        .where((loc) => loc.id == locationId)
        .firstOrNull;
    if (existing == null) {
      return;
    }

    final cleanReason = reason.trim().isEmpty
        ? 'Archived by administrator'
        : reason.trim();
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
    final affectedLearners = state.learners
        .where((l) => l.locationId == locationId)
        .toList();
    state = state.copyWith(
      locations: state.locations.where((loc) => loc.id != locationId).toList(),
      archivedLocations: [
        archived,
        ...state.archivedLocations.where((a) => a.id != locationId),
      ],
      learners: state.learners
          .map(
            (l) => l.locationId == locationId
                ? l.copyWith(clearLocation: true)
                : l,
          )
          .toList(),
    );

    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(
        db.collection('archived_locations').doc(locationId),
        archived.toArchiveMap((e) => e.toMap()),
      );
      batch.delete(db.collection('locations').doc(locationId));
      for (final learner in affectedLearners) {
        batch.update(db.collection('learners').doc(learner.id), {
          'locationId': null,
        });
      }
      return batch.commit();
    });
    await _recordAudit(
      action: 'archived',
      entityType: 'location',
      entityId: locationId,
      targetLabel: existing.name,
      detail:
          'Moved catchment zone (${existing.zone}) to archived_locations · Reason: $cleanReason',
    );
  }

  Future<UniqueConflict?> restoreLocation(String locationId) async {
    await ensureLocationUniquenessLoaded(forceRefresh: true);
    final record = state.archivedLocations
        .where((a) => a.id == locationId)
        .firstOrNull;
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
    state = state.copyWith(
      archivedLocations: state.archivedLocations
          .where((a) => a.id != locationId)
          .toList(),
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

  Future<UniqueConflict?> updateLearnerProfile({
    required String learnerId,
    required String name,
    String? admissionNo,
    String? classroomId,
    required String enrollmentStatus,
    required String parentName,
    String? parentEmail,
    required String guardianPhone,
    required String internalHealthNote,
    required Map<String, dynamic> customFields,
    String? locationId,
    bool clearLocation = false,
    String? exitYear,
    String? exitReason,
    String? destinationSchool,
  }) async {
    final activeExisting = state.learners
        .where((l) => l.id == learnerId)
        .firstOrNull;
    final exitedExisting = state.findExitedLearnerById(learnerId);
    final baseLearner = activeExisting ?? exitedExisting?.learner;
    if (baseLearner == null) return null;

    final cleanAdm = (admissionNo != null && admissionNo.trim().isNotEmpty)
        ? normalizeAdmissionNo(admissionNo)
        : normalizeAdmissionNo(baseLearner.admissionNo);
    if (cleanAdm.isNotEmpty) {
      final admChanged =
          canonicalCompactKey(cleanAdm) !=
          canonicalCompactKey(baseLearner.admissionNo);
      if (admChanged) {
        await ensureAdmissionNoSourcesLoaded(forceRefresh: true);
      }
      final localConflict = UniquenessRegistry.checkLearnerAdm(
        state,
        cleanAdm,
        ignoreLearnerId: learnerId,
      );
      if (localConflict != null) {
        return localConflict;
      }
    }

    final cleanClassId = (classroomId != null && classroomId.trim().isNotEmpty)
        ? classroomId.trim()
        : baseLearner.classroomId;
    final cleanEmail = parentEmail != null
        ? parentEmail.trim()
        : baseLearner.parentEmail;

    final updatedFields = baseLearner.copyWith(
      name: name.trim(),
      admissionNo: cleanAdm,
      classroomId: cleanClassId,
      locationId: locationId,
      clearLocation: clearLocation,
      enrollmentStatus: enrollmentStatus,
      parentName: parentName.trim(),
      parentEmail: cleanEmail,
      guardianPhone: guardianPhone.trim(),
      internalHealthNote: internalHealthNote.trim(),
      customFields: Map<String, dynamic>.from(customFields),
    );

    final targetYear =
        (exitYear != null && isValidAcademicYearId(exitYear.trim()))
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
        return null;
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
        await _writeFirestore(
          (db) => db
              .collection('exited_learners')
              .doc(learnerId)
              .set(nextRecord.toMap()),
        );
        await _recordAudit(
          action: 'updated',
          entityType: 'learner',
          entityId: learnerId,
          targetLabel: updatedFields.name,
          detail:
              'Updated graduated learner profile (${exitedExisting.exitYear})',
          classroomId: updatedFields.classroomId,
          learnerId: learnerId,
        );
        return null;
      }
    }

    if (LearnerEntity.isTransferredStatus(enrollmentStatus)) {
      if (activeExisting != null) {
        await transferLearner(
          learnerId: learnerId,
          year: targetYear,
          reason: exitReason ?? 'Transferred to another school',
          destinationSchool: destinationSchool,
          updatedFields: updatedFields.copyWith(
            enrollmentStatus: 'Transferred',
          ),
        );
        return null;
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
        await _writeFirestore(
          (db) => db
              .collection('exited_learners')
              .doc(learnerId)
              .set(nextRecord.toMap()),
        );
        await _recordAudit(
          action: 'updated',
          entityType: 'learner',
          entityId: learnerId,
          targetLabel: updatedFields.name,
          detail:
              'Updated transferred learner profile (${exitedExisting.exitYear})',
          classroomId: updatedFields.classroomId,
          learnerId: learnerId,
        );
        return null;
      }
    }

    // Switching from exited cohort back to Active / Probation
    if (activeExisting == null && exitedExisting != null) {
      await restoreExitedLearnerToActive(
        learnerId: learnerId,
        enrollmentStatus: enrollmentStatus,
      );
    }

    final profileDelta = activeExisting == null
        ? 0
        : ((activeExisting.isExited ? 0 : -1) +
              (updatedFields.isExited ? 0 : 1));
    state = state.copyWith(
      learners: state.learners.map((l) {
        if (l.id != learnerId) return l;
        return updatedFields;
      }).toList(),
      cachedActiveLearnersCount: profileDelta == 0
          ? state.cachedActiveLearnersCount
          : _adjustedActiveLearnersCount(profileDelta),
    );
    final payload = <String, dynamic>{
      'name': name.trim(),
      'admissionNo': cleanAdm,
      'classroomId': cleanClassId,
      'enrollmentStatus': enrollmentStatus,
      'parentName': parentName.trim(),
      'parentEmail': cleanEmail,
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
    await _recordAudit(
      action: 'updated',
      entityType: 'learner',
      entityId: learnerId,
      targetLabel: name.trim(),
      detail:
          'Updated details ($enrollmentStatus) · Adm: $cleanAdm · Class: $cleanClassId · Parent: $parentName${cleanEmail.isNotEmpty ? ' ($cleanEmail)' : ''}',
      classroomId: cleanClassId,
      learnerId: learnerId,
    );
    return null;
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
    final existing = state.teachers
        .where((t) => t.id == teacher.id)
        .firstOrNull;
    await _writeFirestore(
      (db) => db.collection('teachers').doc(teacher.id).set(teacher.toMap()),
    );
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
      detail:
          'Email: ${teacher.email} · Subjects: ${teacher.subjectIds.join(', ')}',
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
    final cleanReason = reason.trim().isEmpty
        ? 'Archived by administrator'
        : reason.trim();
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
    final affectedClassrooms = state.classrooms
        .where((c) => c.classTeacherId == teacherId)
        .toList();
    final nextTeachers = state.teachers
        .where((t) => t.id != teacherId)
        .toList();
    final nextClassrooms = state.classrooms
        .map(
          (c) => c.classTeacherId == teacherId
              ? c.copyWith(clearClassTeacher: true)
              : c,
        )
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
      detail:
          'Moved faculty profile to archived_teachers · Reason: $cleanReason',
      teacherId: teacherId,
    );
  }

  Future<UniqueConflict?> restoreTeacher(String teacherId) async {
    final record = state.archivedTeachers
        .where((a) => a.id == teacherId)
        .firstOrNull;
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
    state = state.copyWith(
      archivedTeachers: state.archivedTeachers
          .where((a) => a.id != teacherId)
          .toList(),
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

  /// Generates a unique admission number (`ADM-<year>-<seq>`) that avoids
  /// colliding with active, graduated, transferred, or archived learners.
  String generateNextAdmissionNo({String? academicYear}) {
    final year = (academicYear ?? state.activeAcademicYear).trim().isNotEmpty
        ? (academicYear ?? state.activeAcademicYear).trim()
        : '${DateTime.now().year}';
    final prefix = 'ADM-$year-';
    final pattern = RegExp(
      '^ADM-${RegExp.escape(year)}-(\\d+)\$',
      caseSensitive: false,
    );
    var maxSeq = 0;
    void inspect(String adm) {
      final m = pattern.firstMatch(adm.trim());
      if (m != null) {
        final parsed = int.tryParse(m.group(1) ?? '');
        if (parsed != null && parsed > maxSeq) maxSeq = parsed;
      }
    }

    for (final l in state.learners) {
      inspect(l.admissionNo);
    }
    for (final g in state.graduatedLearners) {
      inspect(g.learner.admissionNo);
    }
    for (final t in state.transferredLearners) {
      inspect(t.learner.admissionNo);
    }
    for (final a in state.archivedLearners) {
      inspect(a.entity.admissionNo);
    }

    var seq = maxSeq > 0
        ? maxSeq + 1
        : state.learners.length +
              state.graduatedLearners.length +
              state.transferredLearners.length +
              state.archivedLearners.length +
              1;
    var candidate = '$prefix${seq.toString().padLeft(3, '0')}';
    while (UniquenessRegistry.checkLearnerAdm(state, candidate) != null) {
      seq++;
      candidate = '$prefix${seq.toString().padLeft(3, '0')}';
    }
    return candidate;
  }

  Future<UniqueConflict?> upsertLearner(LearnerEntity learner) async {
    await ensureAdmissionNoSourcesLoaded(forceRefresh: true);
    final rawAdm = normalizeAdmissionNo(learner.admissionNo);
    final effectiveLearner = rawAdm.isEmpty
        ? learner.copyWith(admissionNo: generateNextAdmissionNo())
        : learner.copyWith(admissionNo: rawAdm);
    final localConflict = UniquenessRegistry.checkLearnerAdm(
      state,
      effectiveLearner.admissionNo,
      ignoreLearnerId: effectiveLearner.id,
    );
    if (localConflict != null) {
      return localConflict;
    }
    final existing = state.learners
        .where((l) => l.id == effectiveLearner.id)
        .firstOrNull;
    await _writeFirestore(
      (db) => db
          .collection('learners')
          .doc(effectiveLearner.id)
          .set(effectiveLearner.toMap()),
    );
    final exists = existing != null;
    final next = exists
        ? state.learners
              .map((l) => l.id == effectiveLearner.id ? effectiveLearner : l)
              .toList()
        : [effectiveLearner, ...state.learners];
    final upsertDelta = existing == null
        ? (effectiveLearner.isExited ? 0 : 1)
        : ((existing.isExited ? 0 : -1) + (effectiveLearner.isExited ? 0 : 1));
    state = state.copyWith(
      learners: next,
      cachedActiveLearnersCount: upsertDelta == 0
          ? state.cachedActiveLearnersCount
          : _adjustedActiveLearnersCount(upsertDelta),
    );
    await _recordAudit(
      action: exists ? 'updated' : 'created',
      entityType: 'learner',
      entityId: effectiveLearner.id,
      targetLabel: effectiveLearner.name,
      detail:
          'Adm: ${effectiveLearner.admissionNo} · Class: ${effectiveLearner.classroomId} · Parent: ${effectiveLearner.parentName}',
      classroomId: effectiveLearner.classroomId,
      learnerId: effectiveLearner.id,
    );
    return null;
  }

  /// Batch-saves learners only after refreshing all active, exited, and
  /// archived admission numbers from Firestore and blocking any intra-batch
  /// or cross-cohort duplicate admission numbers.
  Future<LearnerBatchSaveResult> upsertLearnersGuarded(
    List<LearnerEntity> learners,
  ) async {
    if (learners.isEmpty) {
      return const LearnerBatchSaveResult(savedCount: 0);
    }

    await ensureAdmissionNoSourcesLoaded(forceRefresh: true);

    final seenAdmKeys = <String, String>{};
    final toWrite = <LearnerEntity>[];
    final blocked = <String>[];

    for (final raw in learners) {
      final cleanAdm = normalizeAdmissionNo(raw.admissionNo);
      final admKey = canonicalCompactKey(cleanAdm);
      if (cleanAdm.isEmpty || admKey.isEmpty) {
        blocked.add(
          'Blocked "${raw.name}": admission number "${raw.admissionNo}" is missing or invalid.',
        );
        continue;
      }
      if (seenAdmKeys.containsKey(admKey)) {
        blocked.add(
          'Blocked "${raw.name}": duplicate admission number "$cleanAdm" in import batch (conflicts with "${seenAdmKeys[admKey]}").',
        );
        continue;
      }
      final existingConflict = UniquenessRegistry.checkLearnerAdm(
        state,
        cleanAdm,
        ignoreLearnerId: raw.id,
      );
      if (existingConflict != null) {
        blocked.add('Blocked "${raw.name}": ${existingConflict.message}');
        continue;
      }
      seenAdmKeys[admKey] = raw.name;
      toWrite.add(raw.copyWith(admissionNo: cleanAdm));
    }

    if (toWrite.isEmpty) {
      return LearnerBatchSaveResult(savedCount: 0, blockedConflicts: blocked);
    }

    final existingIds = state.learners.map((l) => l.id).toSet();
    final created = toWrite.where((l) => !existingIds.contains(l.id)).toList();
    final updatedCount = toWrite.length - created.length;

    await _writeFirestore((db) async {
      const chunkSize = 180;
      for (var i = 0; i < toWrite.length; i += chunkSize) {
        final chunk = toWrite.skip(i).take(chunkSize);
        final batch = db.batch();
        for (final learner in chunk) {
          batch.set(
            db.collection('learners').doc(learner.id),
            learner.toMap(),
            SetOptions(merge: true),
          );
        }
        await batch.commit();
      }
    });

    final byId = {for (final l in toWrite) l.id: l};
    final updatedExisting = state.learners.map((l) => byId[l.id] ?? l).toList();
    state = state.copyWith(learners: [...created, ...updatedExisting]);
    if (!state.isScopeLoaded('learners:ALL')) {
      unawaited(refreshActiveLearnersCount(forceRefresh: true));
    }
    await _recordAudit(
      action: 'imported',
      entityType: 'learner',
      entityId: toWrite.first.classroomId,
      targetLabel:
          '${toWrite.length} learner${toWrite.length == 1 ? '' : 's'} saved via import',
      detail:
          'Batch saved ${toWrite.length} learner(s) (${created.length} new, $updatedCount updated)'
          '${blocked.isNotEmpty ? ' (${blocked.length} duplicate(s) blocked)' : ''}',
      classroomId: toWrite.first.classroomId,
    );
    return LearnerBatchSaveResult(
      savedCount: toWrite.length,
      createdCount: created.length,
      updatedCount: updatedCount,
      blockedConflicts: blocked,
    );
  }

  Future<int> upsertLearners(List<LearnerEntity> learners) async {
    final result = await upsertLearnersGuarded(learners);
    if (result.blockedConflicts.isNotEmpty) {
      throw StateError(result.blockedConflicts.first);
    }
    return result.savedCount;
  }

  Future<void> archiveLearner(
    String learnerId, {
    required String reason,
  }) async {
    final target = state.learners.where((l) => l.id == learnerId).firstOrNull;
    if (target == null) {
      return;
    }
    final cleanReason = reason.trim().isEmpty
        ? 'Archived by administrator'
        : reason.trim();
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
    // Preserve linked historical assessments, diary entries, and attendance records.
    state = state.copyWith(
      learners: state.learners.where((l) => l.id != learnerId).toList(),
      archivedLearners: [
        archived,
        ...state.archivedLearners.where((a) => a.id != learnerId),
      ],
      cachedActiveLearnersCount: target.isExited
          ? state.cachedActiveLearnersCount
          : _adjustedActiveLearnersCount(-1),
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(
        db.collection('archived_learners').doc(learnerId),
        archived.toArchiveMap((e) => e.toMap()),
      );
      batch.delete(db.collection('learners').doc(learnerId));
      return batch.commit();
    });
    await _recordAudit(
      action: 'archived',
      entityType: 'learner',
      entityId: learnerId,
      targetLabel: target.name,
      detail:
          'Moved learner (${target.admissionNo}) to archived_learners with historical CBE records preserved · Reason: $cleanReason',
      classroomId: target.classroomId,
      learnerId: learnerId,
    );
  }

  Future<UniqueConflict?> restoreLearner(String learnerId) async {
    await ensureAdmissionNoSourcesLoaded(forceRefresh: true);
    final record = state.archivedLearners
        .where((a) => a.id == learnerId)
        .firstOrNull;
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
    state = state.copyWith(
      archivedLearners: state.archivedLearners
          .where((a) => a.id != learnerId)
          .toList(),
      learners: [
        record.entity,
        ...state.learners.where((l) => l.id != learnerId),
      ],
      cachedActiveLearnersCount: record.entity.isExited
          ? state.cachedActiveLearnersCount
          : _adjustedActiveLearnersCount(1),
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(
        db.collection('learners').doc(learnerId),
        record.entity.toMap(),
      );
      batch.delete(db.collection('archived_learners').doc(learnerId));
      return batch.commit();
    });
    await _recordAudit(
      action: 'restored',
      entityType: 'learner',
      entityId: learnerId,
      targetLabel: record.entity.name,
      detail:
          'Restored learner (${record.entity.admissionNo}) from archived_learners',
      classroomId: record.entity.classroomId,
      learnerId: learnerId,
    );
    return null;
  }

  Future<void> deleteLearner(String learnerId) =>
      archiveLearner(learnerId, reason: 'Archived by administrator');

  /// Moves a learner out of active `learners` into flat `exited_learners/{learnerId}`.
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
    final cls = state.classrooms
        .where((c) => c.id == source.classroomId)
        .firstOrNull;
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

    state = state.copyWith(
      learners: state.learners.where((l) => l.id != learnerId).toList(),
      graduatedLearners: [
        record,
        ...state.graduatedLearners.where((g) => g.id != learnerId),
      ],
      transferredLearners: state.transferredLearners
          .where((t) => t.id != learnerId)
          .toList(),
      cachedActiveLearnersCount: (active != null && !active.isExited)
          ? _adjustedActiveLearnersCount(-1)
          : state.cachedActiveLearnersCount,
    );

    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(
        db.collection('exited_learners').doc(learnerId),
        record.toMap(),
      );
      if (active != null) {
        batch.delete(db.collection('learners').doc(learnerId));
      }
      return batch.commit();
    });

    await _recordAudit(
      action: 'graduated',
      entityType: 'learner',
      entityId: learnerId,
      targetLabel: graduatedEntity.name,
      detail:
          'Moved ${graduatedEntity.admissionNo} to exited_learners ($cleanYear) · $cleanReason',
      academicYear: cleanYear,
      classroomId: graduatedEntity.classroomId,
      learnerId: learnerId,
    );
  }

  /// Moves a learner out of active `learners` into flat `exited_learners/{learnerId}`.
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
    final cls = state.classrooms
        .where((c) => c.id == source.classroomId)
        .firstOrNull;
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
      destinationSchool: cleanDest != null && cleanDest.isNotEmpty
          ? cleanDest
          : null,
      fromGrade: cls?.gradeLevel,
      previousClassroomName: cls?.name,
    );

    state = state.copyWith(
      learners: state.learners.where((l) => l.id != learnerId).toList(),
      transferredLearners: [
        record,
        ...state.transferredLearners.where((t) => t.id != learnerId),
      ],
      graduatedLearners: state.graduatedLearners
          .where((g) => g.id != learnerId)
          .toList(),
      cachedActiveLearnersCount: (active != null && !active.isExited)
          ? _adjustedActiveLearnersCount(-1)
          : state.cachedActiveLearnersCount,
    );

    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(
        db.collection('exited_learners').doc(learnerId),
        record.toMap(),
      );
      if (active != null) {
        batch.delete(db.collection('learners').doc(learnerId));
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
          'Moved ${transferredEntity.admissionNo} to exited_learners ($cleanYear)$destSuffix · Reason: $cleanReason',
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
    await ensureAdmissionNoSourcesLoaded(forceRefresh: true);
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

    state = state.copyWith(
      graduatedLearners: state.graduatedLearners
          .where((g) => g.id != learnerId)
          .toList(),
      transferredLearners: state.transferredLearners
          .where((t) => t.id != learnerId)
          .toList(),
      learners: [restored, ...state.learners.where((l) => l.id != learnerId)],
      cachedActiveLearnersCount: _adjustedActiveLearnersCount(1),
    );

    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(db.collection('learners').doc(learnerId), restored.toMap());
      batch.delete(db.collection('exited_learners').doc(learnerId));
      return batch.commit();
    });

    await _recordAudit(
      action: 'restored',
      entityType: 'learner',
      entityId: learnerId,
      targetLabel: restored.name,
      detail:
          'Re-enrolled ${restored.admissionNo} from exited_learners (${record.exitType} ${record.exitYear}) to active learners',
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
    final existing = state.subjects
        .where((s) => s.id == normalized.id)
        .firstOrNull;
    await _writeFirestore(
      (db) =>
          db.collection('subjects').doc(normalized.id).set(normalized.toMap()),
    );
    final exists = existing != null;
    final next = exists
        ? state.subjects
              .map((s) => s.id == normalized.id ? normalized : s)
              .toList()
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
    final cleanReason = reason.trim().isEmpty
        ? 'Archived by administrator'
        : reason.trim();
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
      return batch.commit();
    });
    await _recordAudit(
      action: 'archived',
      entityType: 'subject',
      entityId: subjectId,
      targetLabel: '${target.code}: ${target.name}',
      detail:
          'Moved curriculum track to archived_subjects · Reason: $cleanReason',
    );
  }

  Future<UniqueConflict?> restoreSubject(String subjectId) async {
    final record = state.archivedSubjects
        .where((a) => a.id == subjectId)
        .firstOrNull;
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
    state = state.copyWith(
      archivedSubjects: state.archivedSubjects
          .where((a) => a.id != subjectId)
          .toList(),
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
    final target = state.classrooms
        .where((c) => c.id == classroomId)
        .firstOrNull;
    if (target == null) {
      return;
    }
    final cleanReason = reason.trim().isEmpty
        ? 'Archived by administrator'
        : reason.trim();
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
      return batch.commit();
    });
    await _recordAudit(
      action: 'archived',
      entityType: 'classroom',
      entityId: classroomId,
      targetLabel: target.name,
      detail:
          'Moved classroom stream to archived_classrooms · Reason: $cleanReason',
      classroomId: classroomId,
    );
  }

  Future<UniqueConflict?> restoreClassroom(String classroomId) async {
    final record = state.archivedClassrooms
        .where((a) => a.id == classroomId)
        .firstOrNull;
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
    state = state.copyWith(
      archivedClassrooms: state.archivedClassrooms
          .where((a) => a.id != classroomId)
          .toList(),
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

  /// Consolidates legacy year-partitioned operational collections,
  /// `schemes_by_year` / `scheme_strands` / `scheme_substrands`, `graduated` /
  /// `transferred`, and flat `audit_logs` / `audits/{year}/entries` into:
  /// - Year-independent `schemes_of_work/{strandId}` (embedded `substrands`)
  /// - Flat operational collections (`diary_entries`, `assessment_entries`,
  ///   `lesson_plans`, `attendance_records`, `timetable_slots`, `school_events`,
  ///   `exited_learners`)
  /// - Categorized `audits/{year}/{auditCategory}/{entryId}`
  Future<
    ({int consolidatedCount, int schemesMerged, Set<String> auditYearsTouched})
  >
  consolidateLegacyCollections() async {
    if (!useFirestore || _db == null) {
      return (
        consolidatedCount: 0,
        schemesMerged: 0,
        auditYearsTouched: <String>{},
      );
    }
    final role = _currentUser?.role ?? PortalRole.admin;
    if (role != PortalRole.admin) {
      throw StateError(
        'Only school administrators can consolidate legacy collections.',
      );
    }

    final db = _db;
    final knownYears = <String>{
      ...state.academicYears.map((y) => y.year),
      state.activeAcademicYear,
      '2024',
      '2025',
      '2026',
      '2027',
    };

    final ops =
        <
          ({
            DocumentReference<Map<String, dynamic>> ref,
            Map<String, dynamic> data,
            bool merge,
          })
        >[];
    final auditYearsTouched = <String>{};
    var consolidated = 0;

    // 1. Consolidate legacy Schemes into year-independent `schemes_of_work`
    final existingUnifiedSnaps = await Future.wait([
      db.collection('schemes_of_work').get(),
      db.collection('scheme_strands').get(),
      db.collection('scheme_substrands').get(),
    ]);

    final mergedStrandsByKey = <String, SchemeStrandEntity>{};
    final strandKeyById = <String, String>{};
    final embeddedSubsByStrandKey =
        <String, Map<String, SchemeSubstrandEntity>>{};

    String strandDedupKey(SchemeStrandEntity s) {
      final resolvedGrade =
          (s.gradeLevel != null && s.gradeLevel!.trim().isNotEmpty)
          ? normalizeGradeLevel(s.gradeLevel!)
          : (_gradeForClassroom(s.classroomId) ??
                s.classroomId.trim().toLowerCase());
      return '${resolvedGrade.toLowerCase()}::${s.subjectId.trim().toLowerCase()}::${s.code.trim().toUpperCase()}';
    }

    void absorbStrand(SchemeStrandEntity raw) {
      final resolvedGrade =
          (raw.gradeLevel != null && raw.gradeLevel!.trim().isNotEmpty)
          ? normalizeGradeLevel(raw.gradeLevel!)
          : _gradeForClassroom(raw.classroomId);
      final normalized = raw.copyWith(
        classroomId: resolvedGrade != null ? '' : raw.classroomId,
        gradeLevel: resolvedGrade,
      );
      final key = strandDedupKey(normalized);
      final existing = mergedStrandsByKey[key];
      final canonicalStrand =
          existing ?? normalized.copyWith(substrands: const []);
      mergedStrandsByKey[key] = canonicalStrand;
      strandKeyById[raw.id] = key;
      strandKeyById[canonicalStrand.id] = key;
      final bucket = embeddedSubsByStrandKey.putIfAbsent(key, () => {});
      for (final sub in normalized.substrands) {
        final subKey = sub.code.trim().toUpperCase();
        bucket.putIfAbsent(
          subKey,
          () => sub.copyWith(
            strandId: canonicalStrand.id,
            subjectId: canonicalStrand.subjectId,
            gradeLevel: canonicalStrand.gradeLevel,
          ),
        );
      }
    }

    void absorbSubstrand(SchemeSubstrandEntity sub) {
      final key = strandKeyById[sub.strandId];
      if (key == null) return;
      final canonicalStrand = mergedStrandsByKey[key];
      if (canonicalStrand == null) return;
      final bucket = embeddedSubsByStrandKey.putIfAbsent(key, () => {});
      final subKey = sub.code.trim().toUpperCase();
      bucket.putIfAbsent(
        subKey,
        () => sub.copyWith(
          strandId: canonicalStrand.id,
          subjectId: canonicalStrand.subjectId,
          gradeLevel: canonicalStrand.gradeLevel,
        ),
      );
    }

    for (final doc in existingUnifiedSnaps[0].docs) {
      absorbStrand(SchemeStrandEntity.fromMap(doc.id, doc.data()));
    }
    for (final doc in existingUnifiedSnaps[1].docs) {
      absorbStrand(SchemeStrandEntity.fromMap(doc.id, doc.data()));
    }
    for (final doc in existingUnifiedSnaps[2].docs) {
      absorbSubstrand(SchemeSubstrandEntity.fromMap(doc.id, doc.data()));
    }

    for (final yr in knownYears) {
      final snaps = await Future.wait([
        db.collection('schemes_by_year').doc(yr).collection('strands').get(),
        db.collection('schemes_by_year').doc(yr).collection('substrands').get(),
      ]);
      for (final doc in snaps[0].docs) {
        absorbStrand(SchemeStrandEntity.fromMap(doc.id, doc.data()));
        consolidated++;
      }
      for (final doc in snaps[1].docs) {
        absorbSubstrand(SchemeSubstrandEntity.fromMap(doc.id, doc.data()));
        consolidated++;
      }
    }

    final consolidatedStrands = <SchemeStrandEntity>[];
    for (final entry in mergedStrandsByKey.entries) {
      final subs = (embeddedSubsByStrandKey[entry.key]?.values.toList() ?? [])
        ..sort((a, b) => a.code.compareTo(b.code));
      final cappedSubs = subs.length > 50 ? subs.sublist(0, 50) : subs;
      final finalStrand = entry.value.copyWith(substrands: cappedSubs);
      consolidatedStrands.add(finalStrand);
      ops.add((
        ref: db.collection('schemes_of_work').doc(finalStrand.id),
        data: finalStrand.toMap(),
        merge: false,
      ));
    }

    // 2. Flatten legacy year-partitioned operational collections
    for (final yr in knownYears) {
      final snaps = await Future.wait([
        db.collection('diary_by_year').doc(yr).collection('entries').get(),
        db
            .collection('assessments_by_year')
            .doc(yr)
            .collection('entries')
            .get(),
        db.collection('lessons_by_year').doc(yr).collection('entries').get(),
        db.collection('attendance_by_year').doc(yr).collection('entries').get(),
        db.collection('timetable_by_year').doc(yr).collection('entries').get(),
        db.collection('events_by_year').doc(yr).collection('entries').get(),
        db.collection('graduated').doc(yr).collection('students').get(),
        db.collection('transferred').doc(yr).collection('students').get(),
      ]);
      for (final doc in snaps[0].docs) {
        final e = DiaryEntryEntity.fromMap(doc.id, doc.data());
        ops.add((
          ref: db.collection('diary_entries').doc(e.id),
          data: e.copyWith(academicYear: yr).toMap(),
          merge: true,
        ));
        consolidated++;
      }
      for (final doc in snaps[1].docs) {
        final a = AssessmentEntryEntity.fromMap(doc.id, doc.data());
        ops.add((
          ref: db.collection('assessment_entries').doc(a.id),
          data: a.copyWith(academicYear: yr).toMap(),
          merge: true,
        ));
        consolidated++;
      }
      for (final doc in snaps[2].docs) {
        final lp = LessonPlanEntity.fromMap(doc.id, doc.data());
        ops.add((
          ref: db.collection('lesson_plans').doc(lp.id),
          data: lp.copyWith(academicYear: yr).toMap(),
          merge: true,
        ));
        consolidated++;
      }
      for (final doc in snaps[3].docs) {
        final r = AttendanceRecordEntity.fromMap(doc.id, doc.data());
        ops.add((
          ref: db.collection('attendance_records').doc(doc.id),
          data: r.copyWith(academicYear: yr).toMap(),
          merge: true,
        ));
        consolidated++;
      }
      for (final doc in snaps[4].docs) {
        final s = TimetableSlotEntity.fromMap(doc.id, doc.data());
        ops.add((
          ref: db.collection('timetable_slots').doc(s.id),
          data: s.copyWith(academicYear: yr).toMap(),
          merge: true,
        ));
        consolidated++;
      }
      for (final doc in snaps[5].docs) {
        final ev = SchoolEventEntity.fromMap(doc.id, doc.data());
        ops.add((
          ref: db.collection('school_events').doc(ev.id),
          data: ev.copyWith(academicYear: yr).toMap(),
          merge: true,
        ));
        consolidated++;
      }
      for (final doc in snaps[6].docs) {
        final rec = ExitedLearnerRecord.fromMap(
          doc.id,
          doc.data(),
          defaultExitType: 'graduated',
          defaultYear: yr,
        );
        ops.add((
          ref: db.collection('exited_learners').doc(rec.id),
          data: rec.toMap(),
          merge: true,
        ));
        consolidated++;
      }
      for (final doc in snaps[7].docs) {
        final rec = ExitedLearnerRecord.fromMap(
          doc.id,
          doc.data(),
          defaultExitType: 'transferred',
          defaultYear: yr,
        );
        ops.add((
          ref: db.collection('exited_learners').doc(rec.id),
          data: rec.toMap(),
          merge: true,
        ));
        consolidated++;
      }
    }

    // 3. Re-bucket legacy `audit_logs` and `audits/{yr}/entries` into `audits/{yr}/{auditCategory}`
    final flatAuditSnap = await db.collection('audit_logs').get();
    for (final doc in flatAuditSnap.docs) {
      final log = AuditLogEntry.fromMap(doc.id, doc.data());
      final yr = log.effectiveAcademicYear;
      final cat = log.resolvedCategory;
      final enriched = log.copyWith(
        auditCategory: cat.collectionName,
        academicYear: yr,
        gradeLevel:
            log.gradeLevel ??
            _gradeForClassroom(log.classroomId) ??
            _gradeForLearner(log.learnerId),
      );
      auditYearsTouched.add(yr);
      ops.add((
        ref: db
            .collection('audits')
            .doc(yr)
            .collection(cat.collectionName)
            .doc(enriched.id),
        data: enriched.toMap(),
        merge: true,
      ));
      consolidated++;
    }
    for (final yr in knownYears) {
      final oldAuditSnap = await db
          .collection('audits')
          .doc(yr)
          .collection('entries')
          .get();
      for (final doc in oldAuditSnap.docs) {
        final log = AuditLogEntry.fromMap(doc.id, doc.data());
        final cat = log.resolvedCategory;
        final enriched = log.copyWith(
          auditCategory: cat.collectionName,
          academicYear: yr,
          gradeLevel:
              log.gradeLevel ??
              _gradeForClassroom(log.classroomId) ??
              _gradeForLearner(log.learnerId),
        );
        auditYearsTouched.add(yr);
        ops.add((
          ref: db
              .collection('audits')
              .doc(yr)
              .collection(cat.collectionName)
              .doc(enriched.id),
          data: enriched.toMap(),
          merge: true,
        ));
        consolidated++;
      }
    }

    for (final yr in auditYearsTouched) {
      ops.add((
        ref: db.collection('audits').doc(yr),
        data: _yearDocPayload(yr),
        merge: true,
      ));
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

    if (consolidatedStrands.isNotEmpty) {
      final nextSubs = [for (final s in consolidatedStrands) ...s.substrands];
      state = state.copyWith(
        strands: consolidatedStrands,
        substrands: nextSubs,
      );
      _refCache.saveFromState(state);
    }

    await _recordAudit(
      action: 'consolidated',
      entityType: 'academic_year',
      entityId: 'legacy_consolidation',
      targetLabel: 'Unified collections & categorized audits sync',
      detail:
          'Consolidated $consolidated legacy record(s), merged ${consolidatedStrands.length} year-independent scheme strand(s), and organized ${auditYearsTouched.length} audit year(s) by workflow category',
      academicYear: state.activeAcademicYear,
    );

    return (
      consolidatedCount: consolidated,
      schemesMerged: consolidatedStrands.length,
      auditYearsTouched: auditYearsTouched,
    );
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
    state = state.copyWith(
      learners: const [],
      archivedLearners: [...archivedDemoLearners, ...state.archivedLearners],
      diaryEntries: const [],
      assessments: const [],
      attendanceRecords: const [],
      lessonPlans: const [],
      timetableSlots: const [],
    );
    await _writeFirestore((db) async {
      final refsToDelete = <DocumentReference<Map<String, dynamic>>>[];
      final ops =
          <
            ({
              DocumentReference<Map<String, dynamic>> ref,
              Map<String, dynamic> data,
            })
          >[];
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
      detail:
          'Archived sample learners to archived_learners and cleared sample diary, attendance, and timetable data for real setup',
    );
  }

  String _compactAdmissionSummary(List<LearnerEntity> learners) {
    final preview = learners.take(10).map((l) => l.admissionNo).join(', ');
    if (learners.length <= 10) return preview;
    return '$preview, +${learners.length - 10} more';
  }

  /// Moves multiple active learners to [targetClassroomId] in chunked batches,
  /// skipping any learner already in that class and logging one summary audit.
  Future<BulkLearnerActionResult> bulkPromoteLearners({
    required List<String> learnerIds,
    required String targetClassroomId,
    required String reason,
  }) async {
    final targetClass = state.classrooms
        .where((c) => c.id == targetClassroomId)
        .firstOrNull;
    if (targetClass == null) {
      throw StateError('Target classroom not found.');
    }

    final cleanReason = reason.trim().isEmpty
        ? 'Promoted to ${targetClass.name}'
        : reason.trim();
    final uniqueIds = learnerIds.toSet();
    final activeById = {for (final l in state.learners) l.id: l};
    final toMove = <LearnerEntity>[];
    final previousActive = <LearnerEntity>[];
    final failures = <BulkLearnerFailure>[];
    var skipped = 0;

    for (final id in uniqueIds) {
      final existing = activeById[id];
      if (existing == null) {
        failures.add(
          BulkLearnerFailure(
            learnerId: id,
            learnerName: id,
            reason: 'Learner is not currently active.',
          ),
        );
        continue;
      }
      if (existing.classroomId == targetClassroomId) {
        skipped++;
        continue;
      }
      previousActive.add(existing);
      toMove.add(existing.copyWith(classroomId: targetClassroomId));
    }

    final succeededUpdated = <LearnerEntity>[];
    final succeededPrev = <LearnerEntity>[];
    const chunkSize = 350;

    for (var i = 0; i < toMove.length; i += chunkSize) {
      final end = (i + chunkSize) > toMove.length ? toMove.length : i + chunkSize;
      final chunk = toMove.sublist(i, end);
      final prevChunk = previousActive.sublist(i, end);
      try {
        await _writeFirestore((db) {
          final batch = db.batch();
          for (final l in chunk) {
            batch.set(db.collection('learners').doc(l.id), l.toMap());
          }
          return batch.commit();
        });
        succeededUpdated.addAll(chunk);
        succeededPrev.addAll(prevChunk);
      } catch (err) {
        for (final l in chunk) {
          failures.add(
            BulkLearnerFailure(
              learnerId: l.id,
              learnerName: l.name,
              reason: err.toString(),
            ),
          );
        }
      }
    }

    if (succeededUpdated.isNotEmpty) {
      final updatedMap = {for (final l in succeededUpdated) l.id: l};
      state = state.copyWith(
        learners: state.learners
            .map((l) => updatedMap[l.id] ?? l)
            .toList(),
      );
      await _recordAudit(
        action: 'bulk_promoted',
        entityType: 'learner',
        entityId: 'batch_${DateTime.now().millisecondsSinceEpoch}',
        targetLabel: '${succeededUpdated.length} learners -> ${targetClass.name}',
        detail:
            'Moved ${succeededUpdated.length} learners to ${targetClass.name} (${_compactAdmissionSummary(succeededUpdated)}) · Reason: $cleanReason',
        classroomId: targetClassroomId,
      );
    }

    final summaryParts = <String>[
      '${succeededUpdated.length} moved to ${targetClass.name}',
      if (skipped > 0) '$skipped skipped',
      if (failures.isNotEmpty) '${failures.length} failed',
    ];
    return BulkLearnerActionResult(
      action: BulkLearnerActionType.promote,
      updatedCount: succeededUpdated.length,
      skippedCount: skipped,
      failures: failures,
      summaryMessage: summaryParts.join(' · '),
      undoSnapshot: succeededPrev.isEmpty
          ? null
          : BulkLearnerUndoSnapshot(
              action: BulkLearnerActionType.promote,
              previousActiveLearners: succeededPrev,
              previousExitedRecords: const [],
              affectedIds: succeededPrev.map((l) => l.id).toList(),
              summaryLabel: '${succeededPrev.length} moved to ${targetClass.name}',
            ),
    );
  }

  /// Graduates multiple active learners into `exited_learners` in chunked
  /// batches with a single summary audit entry.
  Future<BulkLearnerActionResult> bulkGraduateLearners({
    required List<String> learnerIds,
    required String year,
    required String reason,
  }) => _bulkExitLearners(
    action: BulkLearnerActionType.graduate,
    exitType: 'graduated',
    enrollmentStatus: 'Graduated',
    learnerIds: learnerIds,
    year: year,
    reason: reason,
  );

  /// Transfers multiple active learners into `exited_learners` in chunked
  /// batches with a single summary audit entry.
  Future<BulkLearnerActionResult> bulkTransferLearners({
    required List<String> learnerIds,
    required String year,
    required String reason,
    String? destinationSchool,
  }) => _bulkExitLearners(
    action: BulkLearnerActionType.transfer,
    exitType: 'transferred',
    enrollmentStatus: 'Transferred',
    learnerIds: learnerIds,
    year: year,
    reason: reason,
    destinationSchool: destinationSchool,
  );

  Future<BulkLearnerActionResult> _bulkExitLearners({
    required BulkLearnerActionType action,
    required String exitType,
    required String enrollmentStatus,
    required List<String> learnerIds,
    required String year,
    required String reason,
    String? destinationSchool,
  }) async {
    final cleanYear = isValidAcademicYearId(year.trim())
        ? year.trim()
        : normalizeAcademicYear(state.activeAcademicYear);
    final rawReason = reason.trim().isEmpty
        ? (exitType == 'graduated'
              ? 'End-of-year graduation'
              : 'Transferred to another school')
        : reason.trim();
    final cleanReason = rawReason.length > 500
        ? rawReason.substring(0, 500)
        : rawReason;
    final rawDest = destinationSchool?.trim() ?? '';
    final cleanDest = rawDest.isEmpty
        ? null
        : (rawDest.length > 200 ? rawDest.substring(0, 200) : rawDest);

    final uniqueIds = learnerIds.toSet();
    final activeById = {for (final l in state.learners) l.id: l};
    final clsById = {for (final c in state.classrooms) c.id: c};
    final ts = _nowIso();

    final toExit = <ExitedLearnerRecord>[];
    final prevActive = <LearnerEntity>[];
    final failures = <BulkLearnerFailure>[];
    var skipped = 0;

    for (final id in uniqueIds) {
      final active = activeById[id];
      if (active == null) {
        if (state.findExitedLearnerById(id) != null) {
          skipped++;
        } else {
          failures.add(
            BulkLearnerFailure(
              learnerId: id,
              learnerName: id,
              reason: 'Learner is not currently active.',
            ),
          );
        }
        continue;
      }
      final cls = clsById[active.classroomId];
      final exitedEntity = active.copyWith(enrollmentStatus: enrollmentStatus);
      prevActive.add(active);
      toExit.add(
        ExitedLearnerRecord(
          id: id,
          learner: exitedEntity,
          exitType: exitType,
          exitYear: cleanYear,
          exitedAt: ts,
          exitedBy: _actorName,
          exitedByUid: _actorId,
          exitReason: cleanReason,
          destinationSchool: exitType == 'transferred' ? cleanDest : null,
          fromGrade: cls?.gradeLevel,
          previousClassroomName: cls?.name,
        ),
      );
    }

    final succeededRecords = <ExitedLearnerRecord>[];
    final succeededPrevActive = <LearnerEntity>[];
    const chunkSize = 180; // 180 * (1 set + 1 delete) = 360 ops < 500 limit

    for (var i = 0; i < toExit.length; i += chunkSize) {
      final end = (i + chunkSize) > toExit.length ? toExit.length : i + chunkSize;
      final chunk = toExit.sublist(i, end);
      final prevChunk = prevActive.sublist(i, end);
      try {
        await _writeFirestore((db) {
          final batch = db.batch();
          for (final rec in chunk) {
            batch.set(db.collection('exited_learners').doc(rec.id), rec.toMap());
            batch.delete(db.collection('learners').doc(rec.id));
          }
          return batch.commit();
        });
        succeededRecords.addAll(chunk);
        succeededPrevActive.addAll(prevChunk);
      } catch (err) {
        for (final rec in chunk) {
          failures.add(
            BulkLearnerFailure(
              learnerId: rec.id,
              learnerName: rec.learner.name,
              reason: err.toString(),
            ),
          );
        }
      }
    }

    if (succeededRecords.isNotEmpty) {
      final exitedIds = {for (final r in succeededRecords) r.id};
      final activeRemovedCount = succeededPrevActive
          .where((l) => !l.isExited)
          .length;
      state = state.copyWith(
        learners: state.learners
            .where((l) => !exitedIds.contains(l.id))
            .toList(),
        graduatedLearners: exitType == 'graduated'
            ? [
                ...succeededRecords,
                ...state.graduatedLearners.where(
                  (g) => !exitedIds.contains(g.id),
                ),
              ]
            : state.graduatedLearners
                  .where((g) => !exitedIds.contains(g.id))
                  .toList(),
        transferredLearners: exitType == 'transferred'
            ? [
                ...succeededRecords,
                ...state.transferredLearners.where(
                  (t) => !exitedIds.contains(t.id),
                ),
              ]
            : state.transferredLearners
                  .where((t) => !exitedIds.contains(t.id))
                  .toList(),
        cachedActiveLearnersCount: activeRemovedCount > 0
            ? _adjustedActiveLearnersCount(-activeRemovedCount)
            : state.cachedActiveLearnersCount,
      );

      final destSuffix = (exitType == 'transferred' && cleanDest != null)
          ? ' · Destination: $cleanDest'
          : '';
      await _recordAudit(
        action: exitType == 'graduated' ? 'bulk_graduated' : 'bulk_transferred',
        entityType: 'learner',
        entityId: 'batch_${DateTime.now().millisecondsSinceEpoch}',
        targetLabel: '${succeededRecords.length} learners ($exitType $cleanYear)',
        detail:
            'Moved ${succeededRecords.length} learners to exited_learners ($cleanYear)$destSuffix (${_compactAdmissionSummary(succeededRecords.map((r) => r.learner).toList())}) · Reason: $cleanReason',
        academicYear: cleanYear,
      );
    }

    final verb = exitType == 'graduated' ? 'graduated' : 'transferred';
    final summaryParts = <String>[
      '${succeededRecords.length} $verb ($cleanYear)',
      if (skipped > 0) '$skipped skipped',
      if (failures.isNotEmpty) '${failures.length} failed',
    ];
    return BulkLearnerActionResult(
      action: action,
      updatedCount: succeededRecords.length,
      skippedCount: skipped,
      failures: failures,
      summaryMessage: summaryParts.join(' · '),
      undoSnapshot: succeededPrevActive.isEmpty
          ? null
          : BulkLearnerUndoSnapshot(
              action: action,
              previousActiveLearners: succeededPrevActive,
              previousExitedRecords: const [],
              affectedIds: succeededPrevActive.map((l) => l.id).toList(),
              summaryLabel: '${succeededPrevActive.length} $verb',
            ),
    );
  }

  /// Restores multiple graduated or transferred learners back to active
  /// `learners` in chunked batches, skipping admission number conflicts.
  Future<BulkLearnerActionResult> bulkRestoreExitedLearners({
    required List<String> learnerIds,
    String? targetClassroomId,
    String? reason,
  }) async {
    final cleanReason = (reason != null && reason.trim().isNotEmpty)
        ? reason.trim()
        : 'Re-enrolled in batch';
    final hasValidTarget =
        targetClassroomId != null &&
        state.classrooms.any((c) => c.id == targetClassroomId);
    final uniqueIds = learnerIds.toSet();

    final toRestore = <LearnerEntity>[];
    final prevExited = <ExitedLearnerRecord>[];
    final failures = <BulkLearnerFailure>[];
    var skipped = 0;

    for (final id in uniqueIds) {
      final rec = state.findExitedLearnerById(id);
      if (rec == null) {
        if (state.learners.any((l) => l.id == id)) {
          skipped++;
        } else {
          failures.add(
            BulkLearnerFailure(
              learnerId: id,
              learnerName: id,
              reason: 'Exited record not found.',
            ),
          );
        }
        continue;
      }
      final conflict = UniquenessRegistry.checkLearnerAdm(
        state,
        rec.learner.admissionNo,
        ignoreLearnerId: id,
      );
      if (conflict != null) {
        failures.add(
          BulkLearnerFailure(
            learnerId: id,
            learnerName: rec.learner.name,
            reason: conflict.message,
          ),
        );
        continue;
      }
      final resolvedClassId = hasValidTarget
          ? targetClassroomId
          : (state.classrooms.any((c) => c.id == rec.learner.classroomId)
                ? rec.learner.classroomId
                : (state.classrooms.firstOrNull?.id ?? rec.learner.classroomId));
      prevExited.add(rec);
      toRestore.add(
        rec.learner.copyWith(
          classroomId: resolvedClassId,
          enrollmentStatus: 'Active',
        ),
      );
    }

    final succeededRestored = <LearnerEntity>[];
    final succeededPrevExited = <ExitedLearnerRecord>[];
    const chunkSize = 180;

    for (var i = 0; i < toRestore.length; i += chunkSize) {
      final end = (i + chunkSize) > toRestore.length
          ? toRestore.length
          : i + chunkSize;
      final chunk = toRestore.sublist(i, end);
      final prevChunk = prevExited.sublist(i, end);
      try {
        await _writeFirestore((db) {
          final batch = db.batch();
          for (final l in chunk) {
            batch.set(db.collection('learners').doc(l.id), l.toMap());
            batch.delete(db.collection('exited_learners').doc(l.id));
          }
          return batch.commit();
        });
        succeededRestored.addAll(chunk);
        succeededPrevExited.addAll(prevChunk);
      } catch (err) {
        for (final l in chunk) {
          failures.add(
            BulkLearnerFailure(
              learnerId: l.id,
              learnerName: l.name,
              reason: err.toString(),
            ),
          );
        }
      }
    }

    if (succeededRestored.isNotEmpty) {
      final restoredIds = {for (final l in succeededRestored) l.id};
      state = state.copyWith(
        graduatedLearners: state.graduatedLearners
            .where((g) => !restoredIds.contains(g.id))
            .toList(),
        transferredLearners: state.transferredLearners
            .where((t) => !restoredIds.contains(t.id))
            .toList(),
        learners: [
          ...succeededRestored,
          ...state.learners.where((l) => !restoredIds.contains(l.id)),
        ],
        cachedActiveLearnersCount: _adjustedActiveLearnersCount(
          succeededRestored.length,
        ),
      );
      await _recordAudit(
        action: 'bulk_restored',
        entityType: 'learner',
        entityId: 'batch_${DateTime.now().millisecondsSinceEpoch}',
        targetLabel: '${succeededRestored.length} learners re-enrolled',
        detail:
            'Re-enrolled ${succeededRestored.length} learners from exited_learners (${_compactAdmissionSummary(succeededRestored)}) · Reason: $cleanReason',
      );
    }

    final summaryParts = <String>[
      '${succeededRestored.length} re-enrolled',
      if (skipped > 0) '$skipped skipped',
      if (failures.isNotEmpty)
        '${failures.length} failed (${failures.first.learnerName}: ${failures.first.reason})',
    ];
    return BulkLearnerActionResult(
      action: BulkLearnerActionType.reenroll,
      updatedCount: succeededRestored.length,
      skippedCount: skipped,
      failures: failures,
      summaryMessage: summaryParts.join(' · '),
      undoSnapshot: succeededPrevExited.isEmpty
          ? null
          : BulkLearnerUndoSnapshot(
              action: BulkLearnerActionType.reenroll,
              previousActiveLearners: const [],
              previousExitedRecords: succeededPrevExited,
              affectedIds: succeededPrevExited.map((r) => r.id).toList(),
              summaryLabel: '${succeededPrevExited.length} re-enrolled',
            ),
    );
  }

  /// Reverts a just-executed bulk learner action using its exact pre-batch
  /// snapshot in chunked writes with one summary audit entry.
  Future<BulkLearnerActionResult> undoBulkLearnerAction(
    BulkLearnerUndoSnapshot snapshot,
  ) async {
    final failures = <BulkLearnerFailure>[];
    var restoredCount = 0;

    if (snapshot.action == BulkLearnerActionType.promote) {
      const chunkSize = 350;
      final restored = <LearnerEntity>[];
      for (var i = 0; i < snapshot.previousActiveLearners.length; i += chunkSize) {
        final end = (i + chunkSize) > snapshot.previousActiveLearners.length
            ? snapshot.previousActiveLearners.length
            : i + chunkSize;
        final chunk = snapshot.previousActiveLearners.sublist(i, end);
        try {
          await _writeFirestore((db) {
            final batch = db.batch();
            for (final l in chunk) {
              batch.set(db.collection('learners').doc(l.id), l.toMap());
            }
            return batch.commit();
          });
          restored.addAll(chunk);
        } catch (err) {
          for (final l in chunk) {
            failures.add(
              BulkLearnerFailure(
                learnerId: l.id,
                learnerName: l.name,
                reason: err.toString(),
              ),
            );
          }
        }
      }
      if (restored.isNotEmpty) {
        final map = {for (final l in restored) l.id: l};
        state = state.copyWith(
          learners: state.learners.map((l) => map[l.id] ?? l).toList(),
        );
        restoredCount = restored.length;
      }
    } else if (snapshot.action == BulkLearnerActionType.graduate ||
        snapshot.action == BulkLearnerActionType.transfer) {
      const chunkSize = 180;
      final restored = <LearnerEntity>[];
      for (var i = 0; i < snapshot.previousActiveLearners.length; i += chunkSize) {
        final end = (i + chunkSize) > snapshot.previousActiveLearners.length
            ? snapshot.previousActiveLearners.length
            : i + chunkSize;
        final chunk = snapshot.previousActiveLearners.sublist(i, end);
        try {
          await _writeFirestore((db) {
            final batch = db.batch();
            for (final l in chunk) {
              batch.set(db.collection('learners').doc(l.id), l.toMap());
              batch.delete(db.collection('exited_learners').doc(l.id));
            }
            return batch.commit();
          });
          restored.addAll(chunk);
        } catch (err) {
          for (final l in chunk) {
            failures.add(
              BulkLearnerFailure(
                learnerId: l.id,
                learnerName: l.name,
                reason: err.toString(),
              ),
            );
          }
        }
      }
      if (restored.isNotEmpty) {
        final ids = {for (final l in restored) l.id};
        state = state.copyWith(
          graduatedLearners: state.graduatedLearners
              .where((g) => !ids.contains(g.id))
              .toList(),
          transferredLearners: state.transferredLearners
              .where((t) => !ids.contains(t.id))
              .toList(),
          learners: [
            ...restored,
            ...state.learners.where((l) => !ids.contains(l.id)),
          ],
          cachedActiveLearnersCount: _adjustedActiveLearnersCount(
            restored.where((l) => !l.isExited).length,
          ),
        );
        restoredCount = restored.length;
      }
    } else if (snapshot.action == BulkLearnerActionType.reenroll) {
      const chunkSize = 180;
      final restoredExited = <ExitedLearnerRecord>[];
      for (var i = 0; i < snapshot.previousExitedRecords.length; i += chunkSize) {
        final end = (i + chunkSize) > snapshot.previousExitedRecords.length
            ? snapshot.previousExitedRecords.length
            : i + chunkSize;
        final chunk = snapshot.previousExitedRecords.sublist(i, end);
        try {
          await _writeFirestore((db) {
            final batch = db.batch();
            for (final r in chunk) {
              batch.set(db.collection('exited_learners').doc(r.id), r.toMap());
              batch.delete(db.collection('learners').doc(r.id));
            }
            return batch.commit();
          });
          restoredExited.addAll(chunk);
        } catch (err) {
          for (final r in chunk) {
            failures.add(
              BulkLearnerFailure(
                learnerId: r.id,
                learnerName: r.learner.name,
                reason: err.toString(),
              ),
            );
          }
        }
      }
      if (restoredExited.isNotEmpty) {
        final ids = {for (final r in restoredExited) r.id};
        final grads = restoredExited.where((r) => r.isGraduated).toList();
        final trans = restoredExited.where((r) => !r.isGraduated).toList();
        state = state.copyWith(
          learners: state.learners.where((l) => !ids.contains(l.id)).toList(),
          graduatedLearners: [
            ...grads,
            ...state.graduatedLearners.where((g) => !ids.contains(g.id)),
          ],
          transferredLearners: [
            ...trans,
            ...state.transferredLearners.where((t) => !ids.contains(t.id)),
          ],
          cachedActiveLearnersCount: _adjustedActiveLearnersCount(
            -restoredExited.length,
          ),
        );
        restoredCount = restoredExited.length;
      }
    }

    if (restoredCount > 0) {
      await _recordAudit(
        action: 'bulk_undone',
        entityType: 'learner',
        entityId: 'undo_${DateTime.now().millisecondsSinceEpoch}',
        targetLabel: 'Undid ${snapshot.summaryLabel}',
        detail: 'Reverted $restoredCount learner record(s) to previous state.',
      );
    }

    return BulkLearnerActionResult(
      action: snapshot.action,
      updatedCount: restoredCount,
      skippedCount: 0,
      failures: failures,
      summaryMessage: failures.isEmpty
          ? 'Undid previous batch ($restoredCount learner(s) restored).'
          : 'Restored $restoredCount learner(s); ${failures.length} failed.',
    );
  }
}

enum BulkLearnerActionType { promote, graduate, transfer, reenroll }

class BulkLearnerFailure {
  const BulkLearnerFailure({
    required this.learnerId,
    required this.learnerName,
    required this.reason,
  });

  final String learnerId;
  final String learnerName;
  final String reason;
}

class BulkLearnerUndoSnapshot {
  const BulkLearnerUndoSnapshot({
    required this.action,
    required this.previousActiveLearners,
    required this.previousExitedRecords,
    required this.affectedIds,
    required this.summaryLabel,
  });

  final BulkLearnerActionType action;
  final List<LearnerEntity> previousActiveLearners;
  final List<ExitedLearnerRecord> previousExitedRecords;
  final List<String> affectedIds;
  final String summaryLabel;
}

class BulkLearnerActionResult {
  const BulkLearnerActionResult({
    required this.action,
    required this.updatedCount,
    required this.skippedCount,
    required this.failures,
    required this.summaryMessage,
    this.undoSnapshot,
  });

  final BulkLearnerActionType action;
  final int updatedCount;
  final int skippedCount;
  final List<BulkLearnerFailure> failures;
  final String summaryMessage;
  final BulkLearnerUndoSnapshot? undoSnapshot;
}

