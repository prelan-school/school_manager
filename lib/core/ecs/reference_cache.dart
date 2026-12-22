import 'dart:convert';

import '../../features/home/domain/school_event.dart';
import '../../features/schemes/domain/scheme_nodes.dart';
import '../platform/web_io.dart';
import 'academic_year.dart';
import 'ecs_seed_data.dart';
import 'school_entity.dart';

class ReferenceCacheSnapshot {
  const ReferenceCacheSnapshot({
    required this.activeAcademicYear,
    required this.academicYears,
    required this.subjects,
    required this.classrooms,
    required this.teachers,
    required this.locations,
    required this.scheduleDays,
    required this.schoolEvents,
    this.strands = const [],
    this.cachedActiveLearnersCount,
    this.schoolName = 'School Portal',
    this.cachedAtIso,
  });

  final String activeAcademicYear;
  final List<AcademicYearEntity> academicYears;
  final List<SubjectEntity> subjects;
  final List<ClassroomEntity> classrooms;
  final List<TeacherEntity> teachers;
  final List<LocationEntity> locations;
  final List<ScheduleDayEntity> scheduleDays;
  final List<SchoolEventEntity> schoolEvents;
  final List<SchemeStrandEntity> strands;
  final int? cachedActiveLearnersCount;
  final String schoolName;
  final String? cachedAtIso;

  List<SchemeSubstrandEntity> get substrands => [
        for (final strand in strands) ...strand.substrands,
      ];
}

/// Lightweight stale-while-revalidate browser cache for read-heavy reference
/// catalogs and dashboard KPI summary counts.
class ReferenceCatalogCacheStore {
  ReferenceCatalogCacheStore({required String userKey})
      : _storageKey = 'schola_ref_cache_v1_$userKey';

  final String _storageKey;

  ReferenceCacheSnapshot? load() {
    final raw = readLocal(_storageKey);
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      final map = Map<String, dynamic>.from(decoded);

      List<T> decodeList<T>(
        String key,
        T Function(String id, Map<String, dynamic> m) builder,
      ) {
        final rawList = map[key];
        if (rawList is! List) return const [];
        final out = <T>[];
        for (final entry in rawList) {
          if (entry is Map) {
            final entryMap = Map<String, dynamic>.from(entry);
            final id = (entryMap['id'] as String?)?.trim() ?? '';
            if (id.isNotEmpty) {
              out.add(builder(id, entryMap));
            }
          }
        }
        return out;
      }

      final activeYear = normalizeAcademicYear(
        map['activeAcademicYear'] as String?,
      );
      final rawYears = decodeList('academicYears', AcademicYearEntity.fromMap);
      final rawEvents = decodeList('schoolEvents', SchoolEventEntity.fromMap)
        ..sort((a, b) => a.date.compareTo(b.date));
      final classrooms = sortClassroomsByGrade(
        decodeList('classrooms', ClassroomEntity.fromMap),
      );
      final scheduleDays =
          decodeList('scheduleDays', ScheduleDayEntity.fromMap)
            ..sort((a, b) => a.order.compareTo(b.order));
      final strands = decodeList('strands', SchemeStrandEntity.fromMap);

      final countNum = map['cachedActiveLearnersCount'];
      final cachedLearnersCount =
          countNum is num ? countNum.toInt() : null;

      return ReferenceCacheSnapshot(
        activeAcademicYear: activeYear,
        academicYears: rawYears.isEmpty
            ? defaultAcademicYears
            : sortAcademicYearsDescending(rawYears),
        subjects: decodeList('subjects', SubjectEntity.fromMap),
        classrooms: classrooms,
        teachers: decodeList('teachers', TeacherEntity.fromMap),
        locations: decodeList('locations', LocationEntity.fromMap),
        scheduleDays: scheduleDays,
        schoolEvents: rawEvents,
        strands: strands,
        cachedActiveLearnersCount: cachedLearnersCount,
        schoolName: (map['schoolName'] as String?)?.trim().isNotEmpty == true
            ? (map['schoolName'] as String).trim()
            : 'School Portal',
        cachedAtIso: map['cachedAtIso'] as String?,
      );
    } catch (_) {
      return null;
    }
  }

  void saveFromState(SchoolEcsState state, {int? overrideLearnersCount}) {
    try {
      Map<String, dynamic> withId(String id, Map<String, dynamic> payload) => {
            ...payload,
            'id': id,
          };

      final resolvedLearnersCount = overrideLearnersCount ??
          (state.isScopeLoaded('learners:ALL')
              ? state.activeLearners.length
              : state.cachedActiveLearnersCount);

      final subsByStrand = <String, List<SchemeSubstrandEntity>>{};
      for (final sub in state.substrands) {
        subsByStrand.putIfAbsent(sub.strandId, () => []).add(sub);
      }
      final normalizedStrands = [
        for (final st in state.strands)
          st.copyWith(
            substrands: st.substrands.isNotEmpty
                ? st.substrands
                : (subsByStrand[st.id] ?? const []),
          ),
      ];

      final payload = <String, dynamic>{
        'activeAcademicYear': state.activeAcademicYear,
        'academicYears': [
          for (final y in state.academicYears) withId(y.year, y.toMap()),
        ],
        'subjects': [
          for (final s in state.subjects) withId(s.id, s.toMap()),
        ],
        'classrooms': [
          for (final c in state.classrooms) withId(c.id, c.toMap()),
        ],
        'teachers': [
          for (final t in state.teachers) withId(t.id, t.toMap()),
        ],
        'locations': [
          for (final loc in state.locations) withId(loc.id, loc.toMap()),
        ],
        'scheduleDays': [
          for (final d in state.scheduleDays) withId(d.id, d.toMap()),
        ],
        'schoolEvents': [
          for (final e in state.schoolEvents) withId(e.id, e.toMap()),
        ],
        'strands': [
          for (final st in normalizedStrands) withId(st.id, st.toMap()),
        ],
        if (resolvedLearnersCount != null)
          'cachedActiveLearnersCount': resolvedLearnersCount,
        'schoolName': state.displaySchoolName,
        'cachedAtIso': DateTime.now().toIso8601String().substring(0, 19),
      };
      writeLocal(_storageKey, jsonEncode(payload));
    } catch (_) {
      // Ignore browser storage quota / private-browsing exceptions cleanly.
    }
  }
}
