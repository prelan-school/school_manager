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
import 'archived_record.dart';
import 'audit_log.dart';
import 'ecs_seed_data.dart';
import 'school_entity.dart';

/// Optional history window for staff sessions: pass
/// `--dart-define=HISTORY_DAYS=180` to load only recent attendance/diary live.
/// Default 0 = load everything (needed for "since registration" reports).
const int _historyDays = int.fromEnvironment('HISTORY_DAYS', defaultValue: 0);

Query<Map<String, dynamic>> _historyQuery(
  FirebaseFirestore db,
  String collection,
) {
  final Query<Map<String, dynamic>> base = db.collection(collection);
  if (_historyDays <= 0) return base;
  final cutoff = DateTime.now()
      .subtract(const Duration(days: _historyDays))
      .toIso8601String()
      .substring(0, 10);
  return base.where('date', isGreaterThanOrEqualTo: cutoff);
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
                  isLiveSynced: true,
                )
              : initialSchoolEcsState,
        ) {
    if (useFirestore && _db != null && currentUser != null) {
      _startFirestoreSubscriptions(currentUser);
    }
  }

  final bool useFirestore;
  final FirebaseFirestore? _db;
  final AuthUser? _currentUser;
  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final Map<String, String> _streamErrors = {};

  String get _actorId => _currentUser?.uid ?? 'system_admin';
  String get _actorName => _currentUser?.displayName ?? 'Administrator';
  String get _actorRole => _currentUser?.role.key ?? PortalRole.admin.key;
  String _nowIso() => DateTime.now().toIso8601String().substring(0, 19);

  String _friendlyFirestoreError(Object err, {String? contextLabel}) {
    final dbId = _db?.databaseId ?? 'default';
    final prefix = contextLabel != null ? '$contextLabel: ' : '';
    if (err is FirebaseException) {
      final lower = (err.message ?? '').toLowerCase();
      if (err.code == 'not-found' ||
          lower.contains('does not exist') ||
          (lower.contains('database') && lower.contains('not found'))) {
        return '${prefix}School database "$dbId" could not be found. Please contact your administrator.';
      }
      if (err.code == 'permission-denied') {
        return '${prefix}Access restricted right now. Verify your email or contact your school administrator.';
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

  void _clearStreamError(String key) {
    if (!mounted) return;
    final removed = _streamErrors.remove(key);
    if (removed != null) {
      if (_streamErrors.isEmpty) {
        state = state.copyWith(clearSyncError: true);
      } else {
        state = state.copyWith(syncError: _streamErrors.values.first);
      }
    }
  }

  Future<void> _writeFirestore(
    Future<void> Function(FirebaseFirestore db) writeOp,
  ) async {
    final db = _db;
    if (!useFirestore || db == null) {
      return;
    }
    try {
      await writeOp(db);
      if (mounted && _streamErrors.isEmpty && state.syncError != null) {
        state = state.copyWith(clearSyncError: true);
      }
    } catch (err) {
      final msg = _friendlyFirestoreError(err);
      if (mounted) {
        state = state.copyWith(syncError: msg);
      }
      throw StateError(msg);
    }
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
          state = state.copyWith(syncError: _friendlyFirestoreError(err));
        }
      }),
    );
  }

  Future<void> _recordAudit({
    required String action,
    required String entityType,
    required String entityId,
    required String targetLabel,
    required String detail,
    String? actorId,
    String? actorName,
    String? actorRole,
    String? classroomId,
    String? teacherId,
    String? learnerId,
  }) async {
    final ts = _nowIso();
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
      classroomId: classroomId,
      teacherId: teacherId,
      learnerId: learnerId,
    );
    state = state.copyWith(auditLogs: [entry, ...state.auditLogs]);
    _enqueueFirestoreWrite(
      (db) => db.collection('audit_logs').doc(entry.id).set(entry.toMap()),
    );
  }

  void _startFirestoreSubscriptions(AuthUser user) {
    final db = _db;
    if (db == null) {
      return;
    }
    _cancelSubscriptions();
    _streamErrors.clear();

    void listenCol(
      String key,
      Stream<QuerySnapshot<Map<String, dynamic>>> stream,
      void Function(QuerySnapshot<Map<String, dynamic>> snap) onData,
    ) {
      _subscriptions.add(
        stream.listen(
          (snap) {
            _clearStreamError(key);
            onData(snap);
          },
          onError: (Object err) => _recordStreamError(key, err),
        ),
      );
    }

    listenCol('subjects', db.collection('subjects').snapshots(), (snap) {
      state = state.copyWith(
        subjects:
            snap.docs.map((d) => SubjectEntity.fromMap(d.id, d.data())).toList(),
        isLiveSynced: true,
      );
    });

    listenCol('classrooms', db.collection('classrooms').snapshots(), (snap) {
      state = state.copyWith(
        classrooms: sortClassroomsByGrade(
          snap.docs
              .map((d) => ClassroomEntity.fromMap(d.id, d.data()))
              .toList(),
        ),
        isLiveSynced: true,
      );
    });

    listenCol('teachers', db.collection('teachers').snapshots(), (snap) {
      state = state.copyWith(
        teachers:
            snap.docs.map((d) => TeacherEntity.fromMap(d.id, d.data())).toList(),
        isLiveSynced: true,
      );
    });

    listenCol(
      'component_schemas',
      db.collection('component_schemas').snapshots(),
      (snap) {
        state = state.copyWith(
          dynamicFields: snap.docs
              .map((d) => DynamicFieldDefinition.fromMap(d.id, d.data()))
              .toList(),
          isLiveSynced: true,
        );
      },
    );

    listenCol('page_widgets', db.collection('page_widgets').snapshots(), (snap) {
      final widgets = snap.docs
          .map((d) => PageWidgetDefinition.fromMap(d.id, d.data()))
          .toList()
        ..sort((a, b) => a.order.compareTo(b.order));
      state = state.copyWith(
        pageWidgets:
            widgets.isEmpty ? initialSchoolEcsState.pageWidgets : widgets,
        isLiveSynced: true,
      );
    });

    listenCol(
      'scheme_strands',
      db.collection('scheme_strands').snapshots(),
      (snap) {
        state = state.copyWith(
          strands: snap.docs
              .map((d) => SchemeStrandEntity.fromMap(d.id, d.data()))
              .toList(),
          isLiveSynced: true,
        );
      },
    );

    listenCol(
      'scheme_substrands',
      db.collection('scheme_substrands').snapshots(),
      (snap) {
        state = state.copyWith(
          substrands: snap.docs
              .map((d) => SchemeSubstrandEntity.fromMap(d.id, d.data()))
              .toList(),
          isLiveSynced: true,
        );
      },
    );

    listenCol('schedule_days', db.collection('schedule_days').snapshots(),
        (snap) {
      final days = snap.docs
          .map((d) => ScheduleDayEntity.fromMap(d.id, d.data()))
          .toList()
        ..sort((a, b) => a.order.compareTo(b.order));
      state = state.copyWith(scheduleDays: days, isLiveSynced: true);
    });

    listenCol(
      'timetable_slots',
      db.collection('timetable_slots').snapshots(),
      (snap) {
        state = state.copyWith(
          timetableSlots: snap.docs
              .map((d) => TimetableSlotEntity.fromMap(d.id, d.data()))
              .toList(),
          isLiveSynced: true,
        );
      },
    );

    listenCol('locations', db.collection('locations').snapshots(), (snap) {
      state = state.copyWith(
        locations: snap.docs
            .map((d) => LocationEntity.fromMap(d.id, d.data()))
            .toList(),
        isLiveSynced: true,
      );
    });

    listenCol('school_events', db.collection('school_events').snapshots(),
        (snap) {
      final events = snap.docs
          .map((d) => SchoolEventEntity.fromMap(d.id, d.data()))
          .toList()
        ..sort((a, b) => a.date.compareTo(b.date));
      state = state.copyWith(schoolEvents: events, isLiveSynced: true);
    });

    if (user.role == PortalRole.parent) {
      final scopedIds = user.linkedLearnerIds.take(10).toList();
      if (scopedIds.isEmpty) {
        state = state.copyWith(
          learners: const [],
          diaryEntries: const [],
          assessments: const [],
          attendanceRecords: const [],
          lessonPlans: const [],
          isLiveSynced: true,
        );
        return;
      }

      listenCol(
        'learners',
        db
            .collection('learners')
            .where(FieldPath.documentId, whereIn: scopedIds)
            .snapshots(),
        (snap) {
          state = state.copyWith(
            learners: snap.docs
                .map((d) => LearnerEntity.fromMap(d.id, d.data()))
                .toList(),
            lessonPlans: const [],
            isLiveSynced: true,
          );
        },
      );

      listenCol(
        'diary_entries',
        db
            .collection('diary_entries')
            .where('learnerId', whereIn: scopedIds)
            .snapshots(),
        (snap) {
          final entries = snap.docs
              .map((d) => DiaryEntryEntity.fromMap(d.id, d.data()))
              .toList()
            ..sort((a, b) => b.date.compareTo(a.date));
          state = state.copyWith(diaryEntries: entries, isLiveSynced: true);
        },
      );

      listenCol(
        'assessment_entries',
        db
            .collection('assessment_entries')
            .where('learnerId', whereIn: scopedIds)
            .snapshots(),
        (snap) {
          final items = snap.docs
              .map((d) => AssessmentEntryEntity.fromMap(d.id, d.data()))
              .toList()
            ..sort((a, b) => b.date.compareTo(a.date));
          state = state.copyWith(assessments: items, isLiveSynced: true);
        },
      );

      listenCol(
        'attendance_records',
        db
            .collection('attendance_records')
            .where('learnerId', whereIn: scopedIds)
            .snapshots(),
        (snap) {
          final items = snap.docs
              .map((d) => AttendanceRecordEntity.fromMap(d.id, d.data()))
              .toList()
            ..sort((a, b) => b.date.compareTo(a.date));
          state = state.copyWith(
            attendanceRecords: items,
            isLiveSynced: true,
          );
        },
      );
      return;
    }

    // Staff (Admin / Teacher) school-wide live collection subscriptions
    listenCol('learners', db.collection('learners').snapshots(), (snap) {
      state = state.copyWith(
        learners:
            snap.docs.map((d) => LearnerEntity.fromMap(d.id, d.data())).toList(),
        isLiveSynced: true,
      );
    });

    listenCol('diary_entries', _historyQuery(db, 'diary_entries').snapshots(),
        (snap) {
      final entries = snap.docs
          .map((d) => DiaryEntryEntity.fromMap(d.id, d.data()))
          .toList()
        ..sort((a, b) => b.date.compareTo(a.date));
      state = state.copyWith(diaryEntries: entries, isLiveSynced: true);
    });

    listenCol(
      'assessment_entries',
      db.collection('assessment_entries').snapshots(),
      (snap) {
        final items = snap.docs
            .map((d) => AssessmentEntryEntity.fromMap(d.id, d.data()))
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
        state = state.copyWith(assessments: items, isLiveSynced: true);
      },
    );

    listenCol('lesson_plans', db.collection('lesson_plans').snapshots(),
        (snap) {
      final plans = snap.docs
          .map((d) => LessonPlanEntity.fromMap(d.id, d.data()))
          .toList()
        ..sort((a, b) => b.scheduledDate.compareTo(a.scheduledDate));
      state = state.copyWith(lessonPlans: plans, isLiveSynced: true);
    });

    listenCol(
      'attendance_records',
      _historyQuery(db, 'attendance_records').snapshots(),
      (snap) {
        final items = snap.docs
            .map((d) => AttendanceRecordEntity.fromMap(d.id, d.data()))
            .toList()
          ..sort((a, b) => b.date.compareTo(a.date));
        state = state.copyWith(
          attendanceRecords: items,
          isLiveSynced: true,
        );
      },
    );

    listenCol(
      'audit_logs',
      db
          .collection('audit_logs')
          .orderBy('timestamp', descending: true)
          .limit(120)
          .snapshots(),
      (snap) {
        final logs = snap.docs
            .map((d) => AuditLogEntry.fromMap(d.id, d.data()))
            .toList()
          ..sort((a, b) => b.timestamp.compareTo(a.timestamp));
        state = state.copyWith(auditLogs: logs, isLiveSynced: true);
      },
    );

    if (user.role == PortalRole.admin) {
      listenCol(
        'archived_subjects',
        db.collection('archived_subjects').snapshots(),
        (snap) {
          final items = snap.docs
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
          state = state.copyWith(archivedSubjects: items, isLiveSynced: true);
        },
      );

      listenCol(
        'archived_classrooms',
        db.collection('archived_classrooms').snapshots(),
        (snap) {
          final items = snap.docs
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
          state = state.copyWith(archivedClassrooms: items, isLiveSynced: true);
        },
      );

      listenCol(
        'archived_teachers',
        db.collection('archived_teachers').snapshots(),
        (snap) {
          final items = snap.docs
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
          state = state.copyWith(archivedTeachers: items, isLiveSynced: true);
        },
      );

      listenCol(
        'archived_learners',
        db.collection('archived_learners').snapshots(),
        (snap) {
          final items = snap.docs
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
          state = state.copyWith(archivedLearners: items, isLiveSynced: true);
        },
      );

      listenCol(
        'archived_locations',
        db.collection('archived_locations').snapshots(),
        (snap) {
          final items = snap.docs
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
          state = state.copyWith(archivedLocations: items, isLiveSynced: true);
        },
      );
    }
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

    final ops = <({DocumentReference<Map<String, dynamic>> ref, Map<String, dynamic> data})>[];
    void pushAll<T>(
      String col,
      Iterable<T> items,
      String Function(T) idOf,
      Map<String, dynamic> Function(T) mapOf,
    ) {
      for (final item in items) {
        ops.add((ref: _db.collection(col).doc(idOf(item)), data: mapOf(item)));
      }
    }

    pushAll('subjects', seed.subjects, (x) => x.id, (x) => x.toMap());
    pushAll('classrooms', seed.classrooms, (x) => x.id, (x) => x.toMap());
    pushAll('locations', seed.locations, (x) => x.id, (x) => x.toMap());
    pushAll('teachers', seed.teachers, (x) => x.id, (x) => x.toMap());
    pushAll('learners', seed.learners, (x) => x.id, (x) => x.toMap());
    pushAll('component_schemas', seed.dynamicFields, (x) => x.id, (x) => x.toMap());
    pushAll('page_widgets', seed.pageWidgets, (x) => x.id.key, (x) => x.toMap());
    pushAll('scheme_strands', seed.strands, (x) => x.id, (x) => x.toMap());
    pushAll('scheme_substrands', seed.substrands, (x) => x.id, (x) => x.toMap());
    pushAll('diary_entries', seed.diaryEntries, (x) => x.id, (x) => x.toMap());
    pushAll('assessment_entries', seed.assessments, (x) => x.id, (x) => x.toMap());
    pushAll('lesson_plans', seed.lessonPlans, (x) => x.id, (x) => x.toMap());
    pushAll('schedule_days', seed.scheduleDays, (x) => x.id, (x) => x.toMap());
    pushAll('timetable_slots', seed.timetableSlots, (x) => x.id, (x) => x.toMap());
    pushAll(
      'attendance_records',
      seed.attendanceRecords,
      (x) => '${x.learnerId}_${x.date}',
      (x) => x.toMap(),
    );
    pushAll('school_events', seed.schoolEvents, (x) => x.id, (x) => x.toMap());
    pushAll('audit_logs', seed.auditLogs, (x) => x.id, (x) => x.toMap());

    await _writeFirestore((db) async {
      const chunkSize = 350;
      for (var i = 0; i < ops.length; i += chunkSize) {
        final batch = db.batch();
        final end = (i + chunkSize) > ops.length ? ops.length : i + chunkSize;
        for (var j = i; j < end; j++) {
          batch.set(ops[j].ref, ops[j].data);
        }
        await batch.commit();
      }
    });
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

    final normalizedEvent = event.copyWith(
      classroomId: cleanClassroomId,
      clearClassroom: cleanClassroomId == null,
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
    final updatedEntry = current.copyWith(
      parentAcknowledged: nextAck,
      parentComment: nextAck && trimmedComment != null && trimmedComment.isNotEmpty
          ? trimmedComment
          : current.parentComment,
      acknowledgedAt: ackStamp,
      clearAcknowledgedAt: !nextAck,
    );

    state = state.copyWith(
      diaryEntries: state.diaryEntries
          .map((e) => e.id == entryId ? updatedEntry : e)
          .toList(),
    );
    await _writeFirestore(
      (db) => db.collection('diary_entries').doc(entryId).update({
        'parentAcknowledged': updatedEntry.parentAcknowledged,
        'parentComment': updatedEntry.parentComment,
        'acknowledgedAt': updatedEntry.acknowledgedAt,
        'updatedAt': _nowIso(),
      }),
    );
    final learner =
        state.learners.where((l) => l.id == updatedEntry.learnerId).firstOrNull;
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
      classroomId: updatedEntry.classroomId,
      learnerId: updatedEntry.learnerId,
    );
  }

  Future<void> addDiaryEntry(DiaryEntryEntity entry) async {
    state = state.copyWith(diaryEntries: [entry, ...state.diaryEntries]);
    await _writeFirestore(
      (db) => db.collection('diary_entries').doc(entry.id).set(entry.toMap()),
    );
    final learner =
        state.learners.where((l) => l.id == entry.learnerId).firstOrNull;
    final teacher =
        state.teachers.where((t) => t.id == entry.teacherId).firstOrNull;
    await _recordAudit(
      action: 'recorded',
      entityType: 'diary_entry',
      entityId: entry.id,
      targetLabel: '${learner?.name ?? entry.learnerId} · Diary ${entry.date}',
      detail: 'Logged CBE diary by ${teacher?.name ?? entry.teacherId}: ${entry.homeworkSummary}',
      classroomId: entry.classroomId,
      teacherId: entry.teacherId,
      learnerId: entry.learnerId,
    );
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
  }) async {
    final learners =
        state.learners.where((l) => l.classroomId == classroomId).toList();
    if (learners.isEmpty) {
      return 0;
    }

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
      detail: 'Broadcast CBE diary (${coreCompetency ?? 'General'}) to ${generated.length} learners: ${homeworkSummary.trim()}',
      classroomId: classroomId,
      teacherId: teacherId,
    );
    return generated.length;
  }

  Future<void> addSchemeStrand(SchemeStrandEntity strand) async {
    state = state.copyWith(strands: [...state.strands, strand]);
    await _writeFirestore(
      (db) => db.collection('scheme_strands').doc(strand.id).set(strand.toMap()),
    );
    final cls =
        state.classrooms.where((c) => c.id == strand.classroomId).firstOrNull;
    await _recordAudit(
      action: 'created',
      entityType: 'scheme_strand',
      entityId: strand.id,
      targetLabel: '${strand.code}: ${strand.title}',
      detail: 'Registered scheme strand under ${cls?.name ?? strand.classroomId} (${strand.term})',
      classroomId: strand.classroomId,
      teacherId: strand.createdByTeacherId,
    );
  }

  Future<void> addSchemeSubstrand(SchemeSubstrandEntity substrand) async {
    state = state.copyWith(substrands: [...state.substrands, substrand]);
    await _writeFirestore(
      (db) => db
          .collection('scheme_substrands')
          .doc(substrand.id)
          .set(substrand.toMap()),
    );
    final strand =
        state.strands.where((s) => s.id == substrand.strandId).firstOrNull;
    final cls = strand == null
        ? null
        : state.classrooms.where((c) => c.id == strand.classroomId).firstOrNull;
    await _recordAudit(
      action: 'created',
      entityType: 'scheme_substrand',
      entityId: substrand.id,
      targetLabel: '${substrand.code}: ${substrand.title}',
      detail: 'Added substrand under ${strand?.code ?? substrand.strandId} (${cls?.name ?? strand?.classroomId ?? ''})',
      classroomId: strand?.classroomId,
    );
  }

  /// Saves many assessment entries at once (CSV import): one state update,
  /// chunked Firestore batches, and a single audit summary entry.
  Future<int> importAssessmentEntries(List<AssessmentEntryEntity> entries) async {
    if (entries.isEmpty) return 0;
    state = state.copyWith(assessments: [...entries, ...state.assessments]);
    await _writeFirestore((db) async {
      for (var i = 0; i < entries.length; i += 400) {
        final chunk = entries.skip(i).take(400);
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
      detail: '${entries.length} assessment${entries.length == 1 ? '' : 's'} imported from CSV',
    );
    return entries.length;
  }

  Future<void> addAssessmentEntry(AssessmentEntryEntity entry) async {
    state = state.copyWith(assessments: [entry, ...state.assessments]);
    await _writeFirestore(
      (db) => db
          .collection('assessment_entries')
          .doc(entry.id)
          .set(entry.toMap()),
    );
    final learner =
        state.learners.where((l) => l.id == entry.learnerId).firstOrNull;
    final subj =
        state.subjects.where((s) => s.id == entry.subjectId).firstOrNull;
    final teacher =
        state.teachers.where((t) => t.id == entry.teacherId).firstOrNull;
    await _recordAudit(
      action: 'recorded',
      entityType: 'assessment_entry',
      entityId: entry.id,
      targetLabel: '${learner?.name ?? entry.learnerId} · ${subj?.name ?? entry.subjectId}',
      detail: 'Scored ${entry.scorePercent}% (${entry.mastery.label}) by ${teacher?.name ?? entry.teacherId}',
      classroomId: learner?.classroomId,
      teacherId: entry.teacherId,
      learnerId: entry.learnerId,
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
  }) async {
    final learner = state.learners.where((l) => l.id == learnerId).firstOrNull;
    final substrand = state.substrands.where((s) => s.id == substrandId).firstOrNull;
    if (learner == null || substrand == null) {
      return null;
    }

    final resolvedDate = date ?? DateTime.now().toIso8601String().substring(0, 10);
    final resolvedScore = (scorePercent ?? mastery.defaultScore).clamp(0, 100);
    final trimmedComment = performanceComment?.trim() ?? '';
    final resolvedComment =
        trimmedComment.isNotEmpty ? trimmedComment : mastery.defaultComment;

    final existingIdx = state.assessments.indexWhere(
      (a) => a.learnerId == learnerId && a.substrandId == substrandId,
    );

    late final AssessmentEntryEntity updatedEntry;
    late final List<AssessmentEntryEntity> nextAssessments;

    if (existingIdx >= 0) {
      updatedEntry = state.assessments[existingIdx].copyWith(
        teacherId: teacherId,
        date: resolvedDate,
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
    );

    await _recordAudit(
      action: existingIdx >= 0 ? 'updated' : 'recorded',
      entityType: 'assessment_entry',
      entityId: updatedEntry.id,
      targetLabel: '${learner.name} · ${substrand.title}',
      detail: '${updatedEntry.mastery.label} (${updatedEntry.scorePercent}%) · ${updatedEntry.assessmentType.key}',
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
  }) async {
    final classroom = state.classrooms.where((c) => c.id == classroomId).firstOrNull;
    final substrand = state.substrands.where((s) => s.id == substrandId).firstOrNull;
    if (classroom == null || substrand == null) {
      return 0;
    }

    final learners = state.learners
        .where((l) => l.classroomId == classroomId && l.enrollmentStatus != 'Alumni')
        .toList();
    if (learners.isEmpty) {
      return 0;
    }

    final resolvedDate = date ?? DateTime.now().toIso8601String().substring(0, 10);
    final resolvedScore = mastery.defaultScore;
    final resolvedComment = mastery.defaultComment;
    final currentAssessments = [...state.assessments];
    final touchedEntries = <AssessmentEntryEntity>[];

    for (var i = 0; i < learners.length; i++) {
      final learner = learners[i];
      final existingIdx = currentAssessments.indexWhere(
        (a) => a.learnerId == learner.id && a.substrandId == substrandId,
      );
      if (existingIdx >= 0) {
        final updated = currentAssessments[existingIdx].copyWith(
          teacherId: teacherId,
          date: resolvedDate,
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
      detail: 'Rated ${learners.length} learners as ${mastery.label} (${assessmentType.key})',
      classroomId: classroomId,
      teacherId: teacherId,
    );

    return learners.length;
  }

  Future<bool> deleteAssessmentEntry(String assessmentId) async {
    final target = state.assessments.where((a) => a.id == assessmentId).firstOrNull;
    if (target == null) {
      return false;
    }

    final learner = state.learners.where((l) => l.id == target.learnerId).firstOrNull;
    final substrand = state.substrands.where((s) => s.id == target.substrandId).firstOrNull;
    state = state.copyWith(
      assessments: state.assessments.where((a) => a.id != assessmentId).toList(),
    );

    await _writeFirestore(
      (db) => db.collection('assessment_entries').doc(assessmentId).delete(),
    );

    await _recordAudit(
      action: 'deleted',
      entityType: 'assessment_entry',
      entityId: assessmentId,
      targetLabel: '${learner?.name ?? target.learnerId} · ${substrand?.title ?? target.substrandId}',
      detail: 'Removed ${target.mastery.label} (${target.scorePercent}%) assessment record',
      classroomId: learner?.classroomId,
      teacherId: target.teacherId,
      learnerId: target.learnerId,
    );

    return true;
  }

  ({
    List<LessonPlanEntity> lessonPlans,
    List<TimetableSlotEntity> timetableSlots,
    List<String> changedPlanIds,
    List<String> changedSlotIds,
  }) _syncLessonSlotBinding({
    required List<LessonPlanEntity> plans,
    required List<TimetableSlotEntity> slots,
    String? planId,
    String? slotId,
  }) {
    final changedPlanIds = <String>{};
    final changedSlotIds = <String>{};

    final nextPlans = plans.map((lp) {
      if (planId != null && lp.id == planId) {
        changedPlanIds.add(lp.id);
        return lp.copyWith(
          timetableSlotId: slotId,
          clearTimetableSlot: slotId == null || slotId.isEmpty,
        );
      }
      if (slotId != null &&
          slotId.isNotEmpty &&
          lp.timetableSlotId == slotId &&
          lp.id != planId) {
        changedPlanIds.add(lp.id);
        return lp.copyWith(clearTimetableSlot: true);
      }
      return lp;
    }).toList();

    final nextSlots = slots.map((sl) {
      if (slotId != null && slotId.isNotEmpty && sl.id == slotId) {
        changedSlotIds.add(sl.id);
        return sl.copyWith(
          lessonPlanId: planId,
          clearLessonPlan: planId == null || planId.isEmpty,
        );
      }
      if (planId != null &&
          planId.isNotEmpty &&
          sl.lessonPlanId == planId &&
          sl.id != slotId) {
        changedSlotIds.add(sl.id);
        return sl.copyWith(clearLessonPlan: true);
      }
      return sl;
    }).toList();

    return (
      lessonPlans: nextPlans,
      timetableSlots: nextSlots,
      changedPlanIds: changedPlanIds.toList(),
      changedSlotIds: changedSlotIds.toList(),
    );
  }

  Future<void> addLessonPlan(LessonPlanEntity plan) async {
    final now = _nowIso();
    final enriched = plan.copyWith(
      taughtByTeacherId: plan.status != LessonStatus.planned
          ? (plan.taughtByTeacherId ?? plan.teacherId)
          : null,
      taughtAt: plan.status != LessonStatus.planned
          ? (plan.taughtAt ?? now)
          : null,
      updatedBy: _actorName,
      updatedAt: now,
    );
    final slotId = (enriched.timetableSlotId?.trim().isNotEmpty ?? false)
        ? enriched.timetableSlotId
        : null;
    final synced = _syncLessonSlotBinding(
      plans: [enriched, ...state.lessonPlans],
      slots: state.timetableSlots,
      planId: enriched.id,
      slotId: slotId,
    );
    state = state.copyWith(
      lessonPlans: synced.lessonPlans,
      timetableSlots: synced.timetableSlots,
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      for (final pid in synced.changedPlanIds) {
        final item = synced.lessonPlans.firstWhere((e) => e.id == pid);
        batch.set(db.collection('lesson_plans').doc(pid), item.toMap());
      }
      for (final sid in synced.changedSlotIds) {
        final item = synced.timetableSlots.firstWhere((e) => e.id == sid);
        batch.set(db.collection('timetable_slots').doc(sid), item.toMap());
      }
      return batch.commit();
    });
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
      classroomId: enriched.classroomId,
      teacherId: enriched.effectiveTeacherId,
    );
  }

  Future<void> updateLessonPlan(LessonPlanEntity updated) async {
    final now = _nowIso();
    final enriched = updated.copyWith(
      taughtByTeacherId: updated.status != LessonStatus.planned
          ? (updated.taughtByTeacherId ?? updated.teacherId)
          : null,
      taughtAt: updated.status != LessonStatus.planned
          ? (updated.taughtAt ?? now)
          : null,
      updatedBy: _actorName,
      updatedAt: now,
    );
    final slotId = (enriched.timetableSlotId?.trim().isNotEmpty ?? false)
        ? enriched.timetableSlotId
        : null;
    final replaced = state.lessonPlans
        .map((lp) => lp.id == enriched.id ? enriched : lp)
        .toList();
    final synced = _syncLessonSlotBinding(
      plans: replaced,
      slots: state.timetableSlots,
      planId: enriched.id,
      slotId: slotId,
    );
    state = state.copyWith(
      lessonPlans: synced.lessonPlans,
      timetableSlots: synced.timetableSlots,
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(db.collection('lesson_plans').doc(enriched.id), enriched.toMap());
      for (final pid in synced.changedPlanIds) {
        final item = synced.lessonPlans.firstWhere((e) => e.id == pid);
        batch.set(db.collection('lesson_plans').doc(pid), item.toMap());
      }
      for (final sid in synced.changedSlotIds) {
        final item = synced.timetableSlots.firstWhere((e) => e.id == sid);
        batch.set(db.collection('timetable_slots').doc(sid), item.toMap());
      }
      return batch.commit();
    });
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
      classroomId: enriched.classroomId,
      teacherId: enriched.effectiveTeacherId,
    );
  }

  Future<void> deleteLessonPlan(String planId) async {
    final touchedSlots = <String>[];
    final nextSlots = state.timetableSlots.map((sl) {
      if (sl.lessonPlanId == planId) {
        touchedSlots.add(sl.id);
        return sl.copyWith(clearLessonPlan: true);
      }
      return sl;
    }).toList();

    state = state.copyWith(
      lessonPlans: state.lessonPlans.where((lp) => lp.id != planId).toList(),
      timetableSlots: nextSlots,
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.delete(db.collection('lesson_plans').doc(planId));
      for (final sid in touchedSlots) {
        final item = nextSlots.firstWhere((e) => e.id == sid);
        batch.set(db.collection('timetable_slots').doc(sid), item.toMap());
      }
      return batch.commit();
    });
  }

  Future<String?> assignLessonToTimetableSlot({
    required String lessonPlanId,
    String? timetableSlotId,
    bool syncSlotSubjectAndTeacher = false,
  }) async {
    final plan = state.lessonPlans.where((lp) => lp.id == lessonPlanId).firstOrNull;
    if (plan == null) {
      return 'Registered lesson not found.';
    }

    final cleanSlotId =
        (timetableSlotId?.trim().isNotEmpty ?? false) ? timetableSlotId!.trim() : null;

    if (cleanSlotId == null) {
      final synced = _syncLessonSlotBinding(
        plans: state.lessonPlans,
        slots: state.timetableSlots,
        planId: plan.id,
        slotId: null,
      );
      state = state.copyWith(
        lessonPlans: synced.lessonPlans,
        timetableSlots: synced.timetableSlots,
      );
      await _writeFirestore((db) {
        final batch = db.batch();
        for (final pid in synced.changedPlanIds) {
          final item = synced.lessonPlans.firstWhere((e) => e.id == pid);
          batch.set(db.collection('lesson_plans').doc(pid), item.toMap());
        }
        for (final sid in synced.changedSlotIds) {
          final item = synced.timetableSlots.firstWhere((e) => e.id == sid);
          batch.set(db.collection('timetable_slots').doc(sid), item.toMap());
        }
        return batch.commit();
      });
      return null;
    }

    final targetSlot =
        state.timetableSlots.where((s) => s.id == cleanSlotId).firstOrNull;
    if (targetSlot == null) {
      return 'Timetable slot not found.';
    }

    var baseSlots = state.timetableSlots;
    if (syncSlotSubjectAndTeacher) {
      final candidate = targetSlot.copyWith(
        subjectId: plan.subjectId,
        teacherId: plan.teacherId,
      );
      final conflict = TimetableConflictValidator.detectConflict(
        existingSlots: state.timetableSlots,
        candidate: candidate,
        ignoreSlotId: targetSlot.id,
      );
      if (conflict != null) {
        return conflict;
      }
      baseSlots = baseSlots
          .map((s) => s.id == targetSlot.id ? candidate : s)
          .toList();
    }

    final updatedPlans = state.lessonPlans
        .map((lp) => lp.id == plan.id
            ? lp.copyWith(
                classroomId: targetSlot.classroomId,
                timetableSlotId: targetSlot.id,
              )
            : lp)
        .toList();
    final synced = _syncLessonSlotBinding(
      plans: updatedPlans,
      slots: baseSlots,
      planId: plan.id,
      slotId: targetSlot.id,
    );
    state = state.copyWith(
      lessonPlans: synced.lessonPlans,
      timetableSlots: synced.timetableSlots,
    );

    await _writeFirestore((db) {
      final batch = db.batch();
      for (final pid in synced.changedPlanIds) {
        final item = synced.lessonPlans.firstWhere((e) => e.id == pid);
        batch.set(db.collection('lesson_plans').doc(pid), item.toMap());
      }
      for (final sid in synced.changedSlotIds) {
        final item = synced.timetableSlots.firstWhere((e) => e.id == sid);
        batch.set(db.collection('timetable_slots').doc(sid), item.toMap());
      }
      return batch.commit();
    });
    return null;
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
    state = state.copyWith(
      lessonPlans: state.lessonPlans
          .map(
            (lp) => lp.id == planId
                ? lp.copyWith(
                    status: nextStatus,
                    lessonsDelivered: deliveredCount,
                    taughtByTeacherId: nextStatus != LessonStatus.planned
                        ? resolvedTeacherId
                        : null,
                    taughtAt: nextStatus != LessonStatus.planned ? now : null,
                    updatedBy: _actorName,
                    updatedAt: now,
                  )
                : lp,
          )
          .toList(),
    );
    await _writeFirestore(
      (db) => db.collection('lesson_plans').doc(planId).update({
        'status': nextStatus.key,
        'lessonsDelivered': deliveredCount,
        'taughtByTeacherId':
            nextStatus != LessonStatus.planned ? resolvedTeacherId : null,
        'taughtAt': nextStatus != LessonStatus.planned ? now : null,
        'updatedBy': _actorName,
        'updatedAt': now,
      }),
    );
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
        classroomId: target.classroomId,
        teacherId: resolvedTeacherId,
      );
    }
  }

  Future<void> upsertAttendance(AttendanceRecordEntity record) async {
    final exists = state.attendanceRecords.any(
      (r) => r.learnerId == record.learnerId && r.date == record.date,
    );
    final nextList = exists
        ? state.attendanceRecords
            .map((r) =>
                (r.learnerId == record.learnerId && r.date == record.date)
                    ? record
                    : r)
            .toList()
        : [record, ...state.attendanceRecords];
    state = state.copyWith(attendanceRecords: nextList);
    await _writeFirestore(
      (db) => db
          .collection('attendance_records')
          .doc('${record.learnerId}_${record.date}')
          .set(record.toMap()),
    );
    final learner =
        state.learners.where((l) => l.id == record.learnerId).firstOrNull;
    final teacher =
        state.teachers.where((t) => t.id == record.teacherId).firstOrNull;
    await _recordAudit(
      action: 'recorded',
      entityType: 'attendance_record',
      entityId: record.id,
      targetLabel: '${learner?.name ?? record.learnerId} · ${record.date}',
      detail: 'Marked ${record.status.label} by ${teacher?.name ?? record.teacherId}${record.remark.isNotEmpty ? ' (${record.remark})' : ''}',
      classroomId: record.classroomId,
      teacherId: record.teacherId,
      learnerId: record.learnerId,
    );
  }

  /// Marks every learner in [classroomId] present for [date] in one batch.
  Future<int> markClassroomAllPresent({
    required String classroomId,
    required String teacherId,
    required String date,
  }) async {
    final learners =
        state.learners.where((l) => l.classroomId == classroomId).toList();
    if (learners.isEmpty) {
      return 0;
    }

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
    await _writeFirestore((db) {
      final batch = db.batch();
      for (final rec in updatedRecords) {
        batch.set(
          db.collection('attendance_records').doc('${rec.learnerId}_${rec.date}'),
          rec.toMap(),
        );
      }
      return batch.commit();
    });
    return updatedRecords.length;
  }

  /// Copies prior register statuses for [classroomId] onto [toDate] in one batch.
  Future<({int count, String? sourceDate, String? error})>
      copyClassroomAttendanceFromDate({
    required String classroomId,
    required String teacherId,
    required String toDate,
    String? fromDate,
  }) async {
    final learners =
        state.learners.where((l) => l.classroomId == classroomId).toList();
    if (learners.isEmpty) {
      return (
        count: 0,
        sourceDate: null,
        error: 'No learners enrolled in the selected classroom.',
      );
    }

    var sourceDate = fromDate?.trim();
    if (sourceDate == null || sourceDate.isEmpty) {
      final priorDates = state.attendanceRecords
          .where((r) => r.classroomId == classroomId && r.date.compareTo(toDate) < 0)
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
    await _writeFirestore((db) {
      final batch = db.batch();
      for (final rec in copiedRecords) {
        batch.set(
          db.collection('attendance_records').doc('${rec.learnerId}_${rec.date}'),
          rec.toMap(),
        );
      }
      return batch.commit();
    });

    final cls =
        state.classrooms.where((c) => c.id == classroomId).firstOrNull;
    await _recordAudit(
      action: 'copied',
      entityType: 'attendance_record',
      entityId: '${classroomId}_$toDate',
      targetLabel: '${cls?.name ?? classroomId} · $toDate',
      detail: 'Copied ${copiedRecords.length} attendance marks from $sourceDate',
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
    final duplicate = state.scheduleDays.any(
      (d) =>
          d.id != candidate.id &&
          d.code.trim().toLowerCase() == code.toLowerCase(),
    );
    if (duplicate) {
      return 'Schedule day "$code" already exists.';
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

    state = state.copyWith(scheduleDays: nextDays, timetableSlots: nextSlots);
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(db.collection('schedule_days').doc(normalized.id), normalized.toMap());
      for (final s in updatedSlots) {
        batch.set(db.collection('timetable_slots').doc(s.id), s.toMap());
      }
      return batch.commit();
    });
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

    final removedSlotIds = state.timetableSlots
        .where((s) => s.day == target.code)
        .map((s) => s.id)
        .toSet();
    final detachedPlanIds = <String>[];
    final nextPlans = state.lessonPlans.map((lp) {
      if (lp.timetableSlotId != null &&
          removedSlotIds.contains(lp.timetableSlotId)) {
        detachedPlanIds.add(lp.id);
        return lp.copyWith(clearTimetableSlot: true);
      }
      return lp;
    }).toList();

    state = state.copyWith(
      scheduleDays: state.scheduleDays.where((d) => d.id != dayId).toList(),
      timetableSlots: state.timetableSlots
          .where((s) => !removedSlotIds.contains(s.id))
          .toList(),
      lessonPlans: nextPlans,
    );

    await _writeFirestore((db) {
      final batch = db.batch();
      batch.delete(db.collection('schedule_days').doc(dayId));
      for (final sid in removedSlotIds) {
        batch.delete(db.collection('timetable_slots').doc(sid));
      }
      for (final pid in detachedPlanIds) {
        final item = nextPlans.firstWhere((e) => e.id == pid);
        batch.set(db.collection('lesson_plans').doc(pid), item.toMap());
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
    final duplicate = state.classrooms.where((c) {
      if (c.id == classroom.id) return false;
      if (normalizeGradeLevel(c.gradeLevel) != normalizedGrade) return false;
      if (resolvedStream.isNotEmpty) {
        return extractStreamName(c).toLowerCase() ==
            resolvedStream.toLowerCase();
      }
      return c.name.trim().toLowerCase() == resolvedName.toLowerCase();
    }).firstOrNull;
    if (duplicate != null) {
      return '$normalizedGrade already has stream "${resolvedStream.isNotEmpty ? resolvedStream : duplicate.name}". Choose another stream label.';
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
    final exists = state.classrooms.any((c) => c.id == enriched.id);
    final nextClasses = sortClassroomsByGrade(
      exists
          ? state.classrooms
              .map((c) => c.id == enriched.id ? enriched : c)
              .toList()
          : [...state.classrooms, enriched],
    );

    final updatedDays = <ScheduleDayEntity>[];
    final nextDays = state.scheduleDays.map((d) {
      if (mapDayIds.contains(d.id) && !d.classroomIds.contains(enriched.id)) {
        final next = d.copyWith(classroomIds: [...d.classroomIds, enriched.id]);
        updatedDays.add(next);
        return next;
      }
      return d;
    }).toList();

    state = state.copyWith(classrooms: nextClasses, scheduleDays: nextDays);
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(db.collection('classrooms').doc(enriched.id), enriched.toMap());
      for (final d in updatedDays) {
        batch.set(db.collection('schedule_days').doc(d.id), d.toMap());
      }
      return batch.commit();
    });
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
    required String teacherId,
  }) async {
    final now = _nowIso();
    ClassroomEntity? updated;
    state = state.copyWith(
      classrooms: state.classrooms.map((c) {
        if (c.id != classroomId) {
          return c;
        }
        updated = c.copyWith(
          classTeacherId: teacherId,
          updatedBy: _actorName,
          updatedAt: now,
        );
        return updated!;
      }).toList(),
    );
    if (updated != null) {
      await _writeFirestore(
        (db) => db.collection('classrooms').doc(classroomId).update({
          'classTeacherId': teacherId,
          'updatedBy': _actorName,
          'updatedAt': now,
        }),
      );
      final teacher =
          state.teachers.where((t) => t.id == teacherId).firstOrNull;
      await _recordAudit(
        action: 'assigned',
        entityType: 'classroom',
        entityId: classroomId,
        targetLabel: updated!.name,
        detail: 'Assigned ${teacher?.name ?? teacherId} as Class Teacher',
        classroomId: classroomId,
        teacherId: teacherId,
      );
    }
  }

  /// Validates against classroom/teacher/room double-booking before saving,
  /// and keeps linked registered lesson <-> slot bindings synchronized.
  Future<String?> upsertTimetableSlot(
    TimetableSlotEntity slot, {
    String? ignoreSlotId,
    bool syncLessonBinding = false,
  }) async {
    if (slot.day.trim().isEmpty ||
        slot.room.trim().isEmpty ||
        slot.timeRange.trim().isEmpty) {
      return 'Day, time range, and room code are required.';
    }
    final conflict = TimetableConflictValidator.detectConflict(
      existingSlots: state.timetableSlots,
      candidate: slot,
      ignoreSlotId: ignoreSlotId,
    );
    if (conflict != null) {
      return conflict;
    }

    final exists = state.timetableSlots.any((s) => s.id == slot.id);
    final baseSlots = exists
        ? state.timetableSlots.map((s) => s.id == slot.id ? slot : s).toList()
        : [...state.timetableSlots, slot];

    final planId = (slot.lessonPlanId?.trim().isNotEmpty ?? false)
        ? slot.lessonPlanId!.trim()
        : null;

    if (!syncLessonBinding && planId == null) {
      state = state.copyWith(timetableSlots: baseSlots);
      await _writeFirestore(
        (db) => db.collection('timetable_slots').doc(slot.id).set(slot.toMap()),
      );
      return null;
    }

    final preUpdatedPlans = planId != null
        ? state.lessonPlans
            .map((lp) => lp.id == planId
                ? lp.copyWith(
                    classroomId: slot.classroomId,
                    teacherId: slot.teacherId,
                  )
                : lp)
            .toList()
        : state.lessonPlans;

    final synced = _syncLessonSlotBinding(
      plans: preUpdatedPlans,
      slots: baseSlots,
      planId: planId,
      slotId: slot.id,
    );
    state = state.copyWith(
      timetableSlots: synced.timetableSlots,
      lessonPlans: synced.lessonPlans,
    );

    await _writeFirestore((db) {
      final batch = db.batch();
      batch.set(
        db.collection('timetable_slots').doc(slot.id),
        synced.timetableSlots.firstWhere((e) => e.id == slot.id).toMap(),
      );
      for (final pid in synced.changedPlanIds) {
        final item = synced.lessonPlans.firstWhere((e) => e.id == pid);
        batch.set(db.collection('lesson_plans').doc(pid), item.toMap());
      }
      for (final sid in synced.changedSlotIds) {
        final item = synced.timetableSlots.firstWhere((e) => e.id == sid);
        batch.set(db.collection('timetable_slots').doc(sid), item.toMap());
      }
      return batch.commit();
    });
    return null;
  }

  Future<void> deleteTimetableSlot(String slotId) async {
    final detachedPlans = <String>[];
    final nextPlans = state.lessonPlans.map((lp) {
      if (lp.timetableSlotId == slotId) {
        detachedPlans.add(lp.id);
        return lp.copyWith(clearTimetableSlot: true);
      }
      return lp;
    }).toList();

    state = state.copyWith(
      timetableSlots: state.timetableSlots.where((s) => s.id != slotId).toList(),
      lessonPlans: nextPlans,
    );
    await _writeFirestore((db) {
      final batch = db.batch();
      batch.delete(db.collection('timetable_slots').doc(slotId));
      for (final pid in detachedPlans) {
        final item = nextPlans.firstWhere((e) => e.id == pid);
        batch.set(db.collection('lesson_plans').doc(pid), item.toMap());
      }
      return batch.commit();
    });
  }

  Future<void> registerDynamicField(DynamicFieldDefinition field) async {
    state = state.copyWith(dynamicFields: [...state.dynamicFields, field]);
    await _writeFirestore(
      (db) => db.collection('component_schemas').doc(field.id).set(field.toMap()),
    );
  }

  Future<void> updateDynamicField(DynamicFieldDefinition updated) async {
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

    state = state.copyWith(
      dynamicFields: state.dynamicFields
          .map((f) => f.id == normalized.id ? normalized : f)
          .toList(),
    );
    await _writeFirestore(
      (db) => db
          .collection('component_schemas')
          .doc(normalized.id)
          .set(normalized.toMap()),
    );
  }

  /// Safe soft-archive: keeps historical records able to render old field labels.
  Future<void> archiveDynamicField(String fieldId) async {
    state = state.copyWith(
      dynamicFields: state.dynamicFields
          .map((f) => f.id == fieldId ? f.copyWith(archived: true) : f)
          .toList(),
    );
    await _writeFirestore(
      (db) => db
          .collection('component_schemas')
          .doc(fieldId)
          .update({'archived': true}),
    );
  }

  Future<void> restoreDynamicField(String fieldId) async {
    state = state.copyWith(
      dynamicFields: state.dynamicFields
          .map((f) => f.id == fieldId ? f.copyWith(archived: false) : f)
          .toList(),
    );
    await _writeFirestore(
      (db) => db
          .collection('component_schemas')
          .doc(fieldId)
          .update({'archived': false}),
    );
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
    final duplicate = state.locations.any(
      (loc) =>
          loc.id != location.id &&
          loc.name.trim().toLowerCase() == name.toLowerCase(),
    );
    if (duplicate) {
      return 'Location "$name" already exists.';
    }
    final now = _nowIso();
    final exists = state.locations.any((loc) => loc.id == location.id);
    final enriched = location.copyWith(
      name: name,
      zone: zone,
      notes: location.notes.trim(),
      updatedBy: _actorName,
      updatedAt: now,
    );
    final nextLocations = exists
        ? state.locations
            .map((loc) => loc.id == enriched.id ? enriched : loc)
            .toList()
        : [...state.locations, enriched];

    state = state.copyWith(locations: nextLocations);
    await _writeFirestore(
      (db) => db.collection('locations').doc(enriched.id).set(enriched.toMap()),
    );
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
    final archived = ArchivedRecord<LocationEntity>(
      id: existing.id,
      entity: existing,
      archivedAt: _nowIso(),
      archivedBy: _actorName,
      archivedByUid: _actorId,
      archiveReason: cleanReason,
      sourceCollection: 'locations',
    );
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

  Future<void> restoreLocation(String locationId) async {
    final record =
        state.archivedLocations.where((a) => a.id == locationId).firstOrNull;
    if (record == null) {
      return;
    }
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
      return batch.commit();
    });
    await _recordAudit(
      action: 'restored',
      entityType: 'location',
      entityId: locationId,
      targetLabel: record.entity.name,
      detail: 'Restored catchment zone from archived_locations',
    );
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
  }) async {
    state = state.copyWith(
      learners: state.learners.map((l) {
        if (l.id != learnerId) {
          return l;
        }
        return l.copyWith(
          name: name.trim(),
          locationId: locationId,
          clearLocation: clearLocation,
          enrollmentStatus: enrollmentStatus,
          parentName: parentName.trim(),
          guardianPhone: guardianPhone.trim(),
          internalHealthNote: internalHealthNote.trim(),
          customFields: Map<String, dynamic>.from(customFields),
        );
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

  Future<void> upsertTeacher(TeacherEntity teacher) async {
    final exists = state.teachers.any((t) => t.id == teacher.id);
    final next = exists
        ? state.teachers.map((t) => t.id == teacher.id ? teacher : t).toList()
        : [...state.teachers, teacher];
    state = state.copyWith(teachers: next);
    await _writeFirestore(
      (db) => db.collection('teachers').doc(teacher.id).set(teacher.toMap()),
    );
    await _recordAudit(
      action: exists ? 'updated' : 'created',
      entityType: 'teacher',
      entityId: teacher.id,
      targetLabel: teacher.name,
      detail: 'Email: ${teacher.email} · Subjects: ${teacher.subjectIds.join(', ')}',
    );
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
    final archived = ArchivedRecord<TeacherEntity>(
      id: target.id,
      entity: target,
      archivedAt: _nowIso(),
      archivedBy: _actorName,
      archivedByUid: _actorId,
      archiveReason: cleanReason,
      sourceCollection: 'teachers',
    );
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

  Future<void> restoreTeacher(String teacherId) async {
    final record =
        state.archivedTeachers.where((a) => a.id == teacherId).firstOrNull;
    if (record == null) {
      return;
    }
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
  }

  Future<void> deleteTeacher(String teacherId) =>
      archiveTeacher(teacherId, reason: 'Archived by administrator');

  Future<void> upsertLearner(LearnerEntity learner) async {
    final exists = state.learners.any((l) => l.id == learner.id);
    final next = exists
        ? state.learners.map((l) => l.id == learner.id ? learner : l).toList()
        : [learner, ...state.learners];
    state = state.copyWith(learners: next);
    await _writeFirestore(
      (db) => db.collection('learners').doc(learner.id).set(learner.toMap()),
    );
    await _recordAudit(
      action: exists ? 'updated' : 'created',
      entityType: 'learner',
      entityId: learner.id,
      targetLabel: learner.name,
      detail: 'Class: ${learner.classroomId} · Guardian: ${learner.parentName}',
      classroomId: learner.classroomId,
      learnerId: learner.id,
    );
  }

  Future<int> upsertLearners(List<LearnerEntity> learners) async {
    if (learners.isEmpty) {
      return 0;
    }
    final byId = {for (final l in learners) l.id: l};
    final updatedExisting =
        state.learners.map((l) => byId[l.id] ?? l).toList();
    final existingIds = state.learners.map((l) => l.id).toSet();
    final created =
        learners.where((l) => !existingIds.contains(l.id)).toList();
    state = state.copyWith(learners: [...created, ...updatedExisting]);
    await _writeFirestore((db) {
      final batch = db.batch();
      for (final learner in learners) {
        batch.set(
          db.collection('learners').doc(learner.id),
          learner.toMap(),
        );
      }
      return batch.commit();
    });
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
    final archived = ArchivedRecord<LearnerEntity>(
      id: target.id,
      entity: target,
      archivedAt: _nowIso(),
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
      detail: 'Moved learner (${target.admissionNo}) to archived_learners with historical CBE records preserved · Reason: $cleanReason',
      classroomId: target.classroomId,
      learnerId: learnerId,
    );
  }

  Future<void> restoreLearner(String learnerId) async {
    final record =
        state.archivedLearners.where((a) => a.id == learnerId).firstOrNull;
    if (record == null) {
      return;
    }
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
  }

  Future<void> deleteLearner(String learnerId) =>
      archiveLearner(learnerId, reason: 'Archived by administrator');

  Future<void> upsertSubject(SubjectEntity subject) async {
    final exists = state.subjects.any((s) => s.id == subject.id);
    final next = exists
        ? state.subjects.map((s) => s.id == subject.id ? subject : s).toList()
        : [...state.subjects, subject];
    state = state.copyWith(subjects: next);
    await _writeFirestore(
      (db) => db.collection('subjects').doc(subject.id).set(subject.toMap()),
    );
    await _recordAudit(
      action: exists ? 'updated' : 'created',
      entityType: 'subject',
      entityId: subject.id,
      targetLabel: '${subject.code}: ${subject.name}',
      detail: 'Registered subject curriculum track',
    );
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
    final archived = ArchivedRecord<SubjectEntity>(
      id: target.id,
      entity: target,
      archivedAt: _nowIso(),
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
      detail: 'Moved curriculum track to archived_subjects · Reason: $cleanReason',
    );
  }

  Future<void> restoreSubject(String subjectId) async {
    final record =
        state.archivedSubjects.where((a) => a.id == subjectId).firstOrNull;
    if (record == null) {
      return;
    }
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
      return batch.commit();
    });
    await _recordAudit(
      action: 'restored',
      entityType: 'subject',
      entityId: subjectId,
      targetLabel: '${record.entity.code}: ${record.entity.name}',
      detail: 'Restored curriculum track from archived_subjects',
    );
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
    final archived = ArchivedRecord<ClassroomEntity>(
      id: target.id,
      entity: target,
      archivedAt: _nowIso(),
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
      detail: 'Moved classroom stream to archived_classrooms · Reason: $cleanReason',
      classroomId: classroomId,
    );
  }

  Future<void> restoreClassroom(String classroomId) async {
    final record =
        state.archivedClassrooms.where((a) => a.id == classroomId).firstOrNull;
    if (record == null) {
      return;
    }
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
  }

  Future<void> deleteClassroom(String classroomId) =>
      archiveClassroom(classroomId, reason: 'Archived by administrator');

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
      final batch = db.batch();
      final learnerSnap = await db.collection('learners').get();
      for (final doc in learnerSnap.docs) {
        batch.set(
          db.collection('archived_learners').doc(doc.id),
          {
            ...doc.data(),
            'archivedAt': now,
            'archivedBy': _actorName,
            'archivedByUid': _actorId,
            'archiveReason': 'Sample demo data cleared',
            'sourceCollection': 'learners',
          },
        );
        batch.delete(doc.reference);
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
          batch.delete(doc.reference);
        }
      }
      await batch.commit();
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

