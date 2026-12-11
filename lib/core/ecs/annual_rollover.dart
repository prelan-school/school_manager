import '../../features/learners/domain/learner.dart';
import 'ecs_seed_data.dart';
import 'school_entity.dart';
import 'uniqueness_engine.dart';

enum AnnualRolloverStatus {
  applied('applied', 'Applied'),
  rolledBack('rolled_back', 'Rolled Back');

  const AnnualRolloverStatus(this.key, this.label);
  final String key;
  final String label;

  static AnnualRolloverStatus fromKey(String? raw) {
    return AnnualRolloverStatus.values.firstWhere(
      (s) => s.key == raw,
      orElse: () => AnnualRolloverStatus.applied,
    );
  }
}

class LearnerPromotionSnapshot {
  const LearnerPromotionSnapshot({
    required this.learnerId,
    required this.learnerName,
    required this.admissionNo,
    required this.previousClassroomId,
    required this.previousEnrollmentStatus,
    required this.newClassroomId,
    required this.newEnrollmentStatus,
    required this.fromGrade,
    required this.toGrade,
    this.graduated = false,
  });

  final String learnerId;
  final String learnerName;
  final String admissionNo;
  final String previousClassroomId;
  final String previousEnrollmentStatus;
  final String newClassroomId;
  final String newEnrollmentStatus;
  final String fromGrade;
  final String toGrade;
  final bool graduated;

  factory LearnerPromotionSnapshot.fromMap(Map<String, dynamic> map) {
    return LearnerPromotionSnapshot(
      learnerId: map['learnerId'] as String? ?? '',
      learnerName: map['learnerName'] as String? ?? '',
      admissionNo: map['admissionNo'] as String? ?? '',
      previousClassroomId: map['previousClassroomId'] as String? ?? '',
      previousEnrollmentStatus:
          map['previousEnrollmentStatus'] as String? ?? 'Active',
      newClassroomId: map['newClassroomId'] as String? ?? '',
      newEnrollmentStatus:
          map['newEnrollmentStatus'] as String? ?? 'Active',
      fromGrade: map['fromGrade'] as String? ?? '',
      toGrade: map['toGrade'] as String? ?? '',
      graduated: map['graduated'] as bool? ?? false,
    );
  }

  Map<String, dynamic> toMap() => {
        'learnerId': learnerId,
        'learnerName': learnerName,
        'admissionNo': admissionNo,
        'previousClassroomId': previousClassroomId,
        'previousEnrollmentStatus': previousEnrollmentStatus,
        'newClassroomId': newClassroomId,
        'newEnrollmentStatus': newEnrollmentStatus,
        'fromGrade': fromGrade,
        'toGrade': toGrade,
        'graduated': graduated,
      };
}

class AnnualRolloverRecord {
  const AnnualRolloverRecord({
    required this.id,
    required this.fromYear,
    required this.toYear,
    required this.status,
    required this.executedAt,
    required this.executedBy,
    this.executedByUid,
    this.rolledBackAt,
    this.rolledBackBy,
    this.rolledBackByUid,
    this.learnerSnapshots = const [],
    this.createdClassroomIds = const [],
    this.previousYearStatuses = const {},
    this.promotedCount = 0,
    this.graduatedCount = 0,
  });

  final String id;
  final String fromYear;
  final String toYear;
  final AnnualRolloverStatus status;
  final String executedAt;
  final String executedBy;
  final String? executedByUid;
  final String? rolledBackAt;
  final String? rolledBackBy;
  final String? rolledBackByUid;
  final List<LearnerPromotionSnapshot> learnerSnapshots;
  final List<String> createdClassroomIds;
  final Map<String, String> previousYearStatuses;
  final int promotedCount;
  final int graduatedCount;

  bool get isApplied => status == AnnualRolloverStatus.applied;

  AnnualRolloverRecord copyWith({
    AnnualRolloverStatus? status,
    String? rolledBackAt,
    String? rolledBackBy,
    String? rolledBackByUid,
  }) {
    return AnnualRolloverRecord(
      id: id,
      fromYear: fromYear,
      toYear: toYear,
      status: status ?? this.status,
      executedAt: executedAt,
      executedBy: executedBy,
      executedByUid: executedByUid,
      rolledBackAt: rolledBackAt ?? this.rolledBackAt,
      rolledBackBy: rolledBackBy ?? this.rolledBackBy,
      rolledBackByUid: rolledBackByUid ?? this.rolledBackByUid,
      learnerSnapshots: learnerSnapshots,
      createdClassroomIds: createdClassroomIds,
      previousYearStatuses: previousYearStatuses,
      promotedCount: promotedCount,
      graduatedCount: graduatedCount,
    );
  }

  factory AnnualRolloverRecord.fromMap(String id, Map<String, dynamic> map) {
    final rawSnapshots = map['learnerSnapshots'] as List<dynamic>? ?? const [];
    final rawCreated =
        map['createdClassroomIds'] as List<dynamic>? ?? const [];
    final rawStatuses =
        map['previousYearStatuses'] as Map<dynamic, dynamic>? ?? const {};
    return AnnualRolloverRecord(
      id: id,
      fromYear: map['fromYear'] as String? ?? '',
      toYear: map['toYear'] as String? ?? '',
      status: AnnualRolloverStatus.fromKey(map['status'] as String?),
      executedAt: map['executedAt'] as String? ?? '',
      executedBy: map['executedBy'] as String? ?? '',
      executedByUid: map['executedByUid'] as String?,
      rolledBackAt: map['rolledBackAt'] as String?,
      rolledBackBy: map['rolledBackBy'] as String?,
      rolledBackByUid: map['rolledBackByUid'] as String?,
      learnerSnapshots: rawSnapshots
          .whereType<Map<dynamic, dynamic>>()
          .map(
            (m) => LearnerPromotionSnapshot.fromMap(
              Map<String, dynamic>.from(m),
            ),
          )
          .toList(),
      createdClassroomIds:
          rawCreated.map((e) => e.toString()).where((s) => s.isNotEmpty).toList(),
      previousYearStatuses: {
        for (final entry in rawStatuses.entries)
          entry.key.toString(): entry.value.toString(),
      },
      promotedCount: (map['promotedCount'] as num?)?.toInt() ?? 0,
      graduatedCount: (map['graduatedCount'] as num?)?.toInt() ?? 0,
    );
  }

  Map<String, dynamic> toMap() => {
        'fromYear': fromYear,
        'toYear': toYear,
        'status': status.key,
        'executedAt': executedAt,
        'executedBy': executedBy,
        if (executedByUid != null) 'executedByUid': executedByUid,
        if (rolledBackAt != null) 'rolledBackAt': rolledBackAt,
        if (rolledBackBy != null) 'rolledBackBy': rolledBackBy,
        if (rolledBackByUid != null) 'rolledBackByUid': rolledBackByUid,
        'learnerSnapshots': learnerSnapshots.map((s) => s.toMap()).toList(),
        'createdClassroomIds': createdClassroomIds,
        'previousYearStatuses': previousYearStatuses,
        'promotedCount': promotedCount,
        'graduatedCount': graduatedCount,
      };
}

class AnnualRolloverPlan {
  const AnnualRolloverPlan({
    required this.fromYear,
    required this.toYear,
    required this.snapshots,
    required this.autoCreatedClassrooms,
    required this.gradeTransitionCounts,
    required this.promotedCount,
    required this.graduatedCount,
    required this.skippedCount,
    required this.warnings,
  });

  final String fromYear;
  final String toYear;
  final List<LearnerPromotionSnapshot> snapshots;
  final List<ClassroomEntity> autoCreatedClassrooms;
  final Map<String, int> gradeTransitionCounts;
  final int promotedCount;
  final int graduatedCount;
  final int skippedCount;
  final List<String> warnings;

  int get totalAffected => promotedCount + graduatedCount;
}

class AnnualRolloverPlanner {
  static bool isTerminalEnrollmentStatus(String raw) {
    final clean = raw.trim().toLowerCase();
    return clean == 'graduated' ||
        clean == 'alumni' ||
        clean == 'transferred' ||
        clean == 'withdrawn' ||
        clean == 'archived' ||
        clean == 'inactive';
  }

  static String suggestNextYear(String currentYear) {
    final parsed = int.tryParse(currentYear.trim());
    if (parsed == null || parsed < 2000 || parsed >= 2099) {
      return '2027';
    }
    return '${parsed + 1}';
  }

  static String _safeSlug(String raw) {
    final cleaned = raw
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    if (cleaned.isEmpty) return 'a';
    return cleaned.length > 24 ? cleaned.substring(0, 24) : cleaned;
  }

  static ClassroomEntity? _matchTargetClassroom({
    required ClassroomEntity sourceClassroom,
    required List<ClassroomEntity> sourceGradeClassrooms,
    required List<ClassroomEntity> targetGradeClassrooms,
  }) {
    if (targetGradeClassrooms.isEmpty) return null;
    if (targetGradeClassrooms.length == 1) return targetGradeClassrooms.first;

    final srcStream = extractStreamName(sourceClassroom);
    final srcKey = UniquenessRegistry.canonicalLabelKey(srcStream);
    for (final candidate in targetGradeClassrooms) {
      final candStream = extractStreamName(candidate);
      if (UniquenessRegistry.canonicalLabelKey(candStream) == srcKey &&
          srcKey.isNotEmpty) {
        return candidate;
      }
    }

    // Match leading stream letter/word if stream names differ by label (e.g., "5A - Acacia" -> "6A - Alpha").
    final srcTokens = srcStream
        .toLowerCase()
        .split(RegExp(r'[^a-z0-9]+'))
        .where((t) => t.isNotEmpty)
        .toList();
    if (srcTokens.isNotEmpty) {
      for (final candidate in targetGradeClassrooms) {
        final candTokens = extractStreamName(candidate)
            .toLowerCase()
            .split(RegExp(r'[^a-z0-9]+'))
            .where((t) => t.isNotEmpty)
            .toList();
        if (candTokens.isNotEmpty && candTokens.first == srcTokens.first) {
          return candidate;
        }
      }
    }

    // Positional stream index fallback (sorted by stream).
    final srcIndex =
        sourceGradeClassrooms.indexWhere((c) => c.id == sourceClassroom.id);
    if (srcIndex >= 0 && srcIndex < targetGradeClassrooms.length) {
      return targetGradeClassrooms[srcIndex];
    }
    return targetGradeClassrooms.first;
  }

  static AnnualRolloverPlan buildPlan({
    required SchoolEcsState state,
    required String fromYear,
    required String toYear,
  }) {
    final allClassrooms = sortClassroomsByGrade(state.classrooms);
    final classById = {for (final c in allClassrooms) c.id: c};
    final autoCreated = <ClassroomEntity>[];
    final snapshots = <LearnerPromotionSnapshot>[];
    final transitionCounts = <String, int>{};
    final warnings = <String>[];
    var promoted = 0;
    var graduated = 0;
    var skipped = 0;

    List<ClassroomEntity> classroomsForGrade(String gradeLabel) {
      final norm = normalizeGradeLevel(gradeLabel);
      return sortClassroomsByGrade([
        ...allClassrooms.where((c) => normalizeGradeLevel(c.gradeLevel) == norm),
        ...autoCreated.where((c) => normalizeGradeLevel(c.gradeLevel) == norm),
      ]);
    }

    for (final learner in state.learners) {
      if (isTerminalEnrollmentStatus(learner.enrollmentStatus)) {
        skipped++;
        continue;
      }
      final currentClass = classById[learner.classroomId];
      if (currentClass == null) {
        skipped++;
        warnings.add(
          'Skipped ${learner.name} (${learner.admissionNo}): classroom "${learner.classroomId}" not found.',
        );
        continue;
      }
      final currentGrade = staticGradeLevelFor(currentClass.gradeLevel);
      if (currentGrade == null) {
        skipped++;
        warnings.add(
          'Skipped ${learner.name} (${learner.admissionNo}): unrecognized grade "${currentClass.gradeLevel}".',
        );
        continue;
      }

      final nextGrade = nextStaticGradeLevel(currentGrade.label);
      if (nextGrade == null) {
        // Terminal grade (Grade 12) -> Graduated
        graduated++;
        final key = '${currentGrade.label} -> Graduated';
        transitionCounts[key] = (transitionCounts[key] ?? 0) + 1;
        snapshots.add(
          LearnerPromotionSnapshot(
            learnerId: learner.id,
            learnerName: learner.name,
            admissionNo: learner.admissionNo,
            previousClassroomId: learner.classroomId,
            previousEnrollmentStatus: learner.enrollmentStatus,
            newClassroomId: learner.classroomId,
            newEnrollmentStatus: 'Graduated',
            fromGrade: currentGrade.label,
            toGrade: 'Graduated',
            graduated: true,
          ),
        );
        continue;
      }

      final sourceGradeClasses = classroomsForGrade(currentGrade.label);
      var targetGradeClasses = classroomsForGrade(nextGrade.label);
      var targetClass = _matchTargetClassroom(
        sourceClassroom: currentClass,
        sourceGradeClassrooms: sourceGradeClasses,
        targetGradeClassrooms: targetGradeClasses,
      );

      if (targetClass == null) {
        final rawStream = extractStreamName(currentClass);
        final streamName = rawStream.isEmpty ? 'A' : rawStream;
        final baseId =
            'cls_rollover_${toYear}_${nextGrade.id}_${_safeSlug(streamName)}';
        var candidateId = baseId;
        var suffix = 2;
        final existingIds = {
          ...allClassrooms.map((c) => c.id),
          ...autoCreated.map((c) => c.id),
        };
        while (existingIds.contains(candidateId)) {
          candidateId = '${baseId}_$suffix';
          suffix++;
        }
        final created = ClassroomEntity(
          id: candidateId,
          name: formatClassroomStreamName(nextGrade.label, streamName),
          gradeLevel: nextGrade.label,
          streamName: streamName,
          roomCode: currentClass.roomCode.trim().isEmpty
              ? 'TBD'
              : currentClass.roomCode,
        );
        autoCreated.add(created);
        targetClass = created;
      }

      promoted++;
      final key = '${currentGrade.label} -> ${nextGrade.label}';
      transitionCounts[key] = (transitionCounts[key] ?? 0) + 1;
      snapshots.add(
        LearnerPromotionSnapshot(
          learnerId: learner.id,
          learnerName: learner.name,
          admissionNo: learner.admissionNo,
          previousClassroomId: learner.classroomId,
          previousEnrollmentStatus: learner.enrollmentStatus,
          newClassroomId: targetClass.id,
          newEnrollmentStatus: learner.enrollmentStatus,
          fromGrade: currentGrade.label,
          toGrade: nextGrade.label,
          graduated: false,
        ),
      );
    }

    return AnnualRolloverPlan(
      fromYear: fromYear,
      toYear: toYear,
      snapshots: snapshots,
      autoCreatedClassrooms: autoCreated,
      gradeTransitionCounts: transitionCounts,
      promotedCount: promoted,
      graduatedCount: graduated,
      skippedCount: skipped,
      warnings: warnings,
    );
  }
}
