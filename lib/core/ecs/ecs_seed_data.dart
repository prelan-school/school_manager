import '../../features/assessment_books/domain/assessment_entry.dart';
import '../../features/class_register/domain/attendance_record.dart';
import '../../features/home/domain/school_event.dart';
import '../../features/learners/domain/learner.dart';
import '../../features/lesson_plans/domain/lesson_plan.dart';
import '../../features/schemes/domain/scheme_nodes.dart';
import '../../features/school_diary/domain/diary_entry.dart';
import '../../features/timetable/domain/timetable_slot.dart';
import 'academic_year.dart';
import 'annual_rollover.dart';
import 'archived_record.dart';
import 'audit_log.dart';
import 'school_entity.dart';

class SchoolEcsState {
  const SchoolEcsState({
    required this.subjects,
    required this.classrooms,
    required this.teachers,
    required this.learners,
    required this.dynamicFields,
    required this.pageWidgets,
    required this.scheduleDays,
    required this.strands,
    required this.substrands,
    required this.diaryEntries,
    required this.assessments,
    required this.lessonPlans,
    required this.timetableSlots,
    required this.attendanceRecords,
    required this.schoolEvents,
    this.academicYears = defaultAcademicYears,
    this.activeAcademicYear = '2026',
    this.annualRollovers = const [],
    this.locations = const [],
    this.learningResources = const [],
    this.assessmentMethods = const [],
    this.curriculumTags = const [],
    this.rubricDescriptors = const [],
    this.auditLogs = const [],
    this.archivedSubjects = const [],
    this.archivedClassrooms = const [],
    this.archivedTeachers = const [],
    this.archivedLearners = const [],
    this.archivedLocations = const [],
    this.graduatedLearners = const [],
    this.transferredLearners = const [],
    this.isLiveSynced = false,
    this.isLoading = false,
    this.syncError,
    this.pendingSyncCount = 0,
    this.loadedScopes = const {},
    this.loadingScopes = const {},
    this.lastSyncByScope = const {},
    this.cachedActiveLearnersCount,
    this.schoolName = 'Schola School',
  });

  final List<SubjectEntity> subjects;
  final List<ClassroomEntity> classrooms;
  final List<TeacherEntity> teachers;
  final List<LearnerEntity> learners;
  final List<DynamicFieldDefinition> dynamicFields;
  final List<PageWidgetDefinition> pageWidgets;
  final List<ScheduleDayEntity> scheduleDays;
  final List<SchemeStrandEntity> strands;
  final List<SchemeSubstrandEntity> substrands;
  final List<DiaryEntryEntity> diaryEntries;
  final List<AssessmentEntryEntity> assessments;
  final List<LessonPlanEntity> lessonPlans;
  final List<TimetableSlotEntity> timetableSlots;
  final List<AttendanceRecordEntity> attendanceRecords;
  final List<SchoolEventEntity> schoolEvents;
  final List<AcademicYearEntity> academicYears;
  final String activeAcademicYear;
  final List<AnnualRolloverRecord> annualRollovers;
  final List<LocationEntity> locations;
  final List<LearningResourceEntity> learningResources;
  final List<AssessmentMethodEntity> assessmentMethods;
  final List<CurriculumTagEntity> curriculumTags;
  final List<RubricDescriptorEntity> rubricDescriptors;
  final List<AuditLogEntry> auditLogs;
  final List<ArchivedRecord<SubjectEntity>> archivedSubjects;
  final List<ArchivedRecord<ClassroomEntity>> archivedClassrooms;
  final List<ArchivedRecord<TeacherEntity>> archivedTeachers;
  final List<ArchivedRecord<LearnerEntity>> archivedLearners;
  final List<ArchivedRecord<LocationEntity>> archivedLocations;
  final List<ExitedLearnerRecord> graduatedLearners;
  final List<ExitedLearnerRecord> transferredLearners;
  final bool isLiveSynced;
  final bool isLoading;
  final String? syncError;
  final int pendingSyncCount;
  final Set<String> loadedScopes;
  final Set<String> loadingScopes;
  final Map<String, DateTime> lastSyncByScope;
  final int? cachedActiveLearnersCount;
  final String schoolName;

  /// School display name used across portal headers and printed documents.
  String get displaySchoolName =>
      schoolName.trim().isNotEmpty ? schoolName.trim() : 'Schola School';

  /// Currently school-enrolled learners across all years (independent of activeAcademicYear).
  List<LearnerEntity> get activeLearners =>
      learners.where((l) => !l.isExited).toList();

  /// Returns live enrolled count once learners are loaded, or the pre-aggregated
  /// cached summary counter while the full learner directory is deferred.
  int get displayActiveLearnersCount => isScopeLoaded('learners:ALL')
      ? activeLearners.length
      : (cachedActiveLearnersCount ?? activeLearners.length);

  List<ExitedLearnerRecord> graduatedLearnersForYear(String? year) {
    final clean = year?.trim();
    if (clean == null || clean.isEmpty || clean == 'ALL') {
      return graduatedLearners;
    }
    return graduatedLearners.where((r) => r.exitYear == clean).toList();
  }

  List<ExitedLearnerRecord> transferredLearnersForYear(String? year) {
    final clean = year?.trim();
    if (clean == null || clean.isEmpty || clean == 'ALL') {
      return transferredLearners;
    }
    return transferredLearners.where((r) => r.exitYear == clean).toList();
  }

  List<String> get exitedYears {
    final set = <String>{
      for (final g in graduatedLearners)
        if (g.exitYear.trim().isNotEmpty) g.exitYear.trim(),
      for (final t in transferredLearners)
        if (t.exitYear.trim().isNotEmpty) t.exitYear.trim(),
      for (final y in academicYears) y.year,
      activeAcademicYear,
    };
    final list = set.toList()..sort((a, b) => b.compareTo(a));
    return list;
  }

  ExitedLearnerRecord? findExitedLearnerById(String learnerId) {
    for (final g in graduatedLearners) {
      if (g.id == learnerId) return g;
    }
    for (final t in transferredLearners) {
      if (t.id == learnerId) return t;
    }
    return null;
  }

  LearnerEntity? findAnyLearnerById(String learnerId) {
    for (final l in learners) {
      if (l.id == learnerId) return l;
    }
    for (final g in graduatedLearners) {
      if (g.id == learnerId) return g.learner;
    }
    for (final t in transferredLearners) {
      if (t.id == learnerId) return t.learner;
    }
    for (final a in archivedLearners) {
      if (a.id == learnerId) return a.entity;
    }
    return null;
  }

  AcademicYearEntity get activeYearEntity {
    for (final y in academicYears) {
      if (y.year == activeAcademicYear) return y;
    }
    return AcademicYearEntity(
      year: activeAcademicYear,
      label: 'Academic Year $activeAcademicYear',
      status: AcademicYearStatus.active,
    );
  }

  List<SchemeStrandEntity> strandsForGrade({
    String? gradeLevel,
    String? classroomId,
  }) {
    final normGrade =
        gradeLevel != null && gradeLevel.trim().isNotEmpty && gradeLevel != 'ALL'
            ? normalizeGradeLevel(gradeLevel)
            : null;
    final cleanClassId =
        classroomId != null && classroomId.trim().isNotEmpty && classroomId != 'ALL'
            ? classroomId.trim()
            : null;
    final classGrade = cleanClassId == null
        ? null
        : classrooms
            .where((c) => c.id == cleanClassId)
            .firstOrNull
            ?.gradeLevel;
    final normClassGrade = (classGrade != null && classGrade.trim().isNotEmpty)
        ? normalizeGradeLevel(classGrade)
        : null;
    return strands.where((s) {
      final sGrade = s.resolvedGradeLevel(classrooms);
      if (normGrade != null && sGrade != normGrade) {
        return false;
      }
      if (cleanClassId != null) {
        if (sGrade.isNotEmpty && normClassGrade != null) {
          if (sGrade != normClassGrade) return false;
        } else if (s.classroomId != cleanClassId) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  List<SchemeSubstrandEntity> substrandsForGrade({
    String? gradeLevel,
    String? classroomId,
  }) {
    final validStrandIds = strandsForGrade(
      gradeLevel: gradeLevel,
      classroomId: classroomId,
    ).map((s) => s.id).toSet();
    final hasSegFilter = (gradeLevel != null && gradeLevel != 'ALL') ||
        (classroomId != null && classroomId != 'ALL');
    return substrands.where((sub) {
      if (validStrandIds.contains(sub.strandId)) return true;
      return !hasSegFilter;
    }).toList();
  }

  List<DiaryEntryEntity> diaryEntriesForYear(
    String year, {
    String? gradeLevel,
    String? classroomId,
  }) {
    final targetYear = normalizeAcademicYear(year);
    final normGrade =
        gradeLevel != null && gradeLevel.trim().isNotEmpty && gradeLevel != 'ALL'
            ? normalizeGradeLevel(gradeLevel)
            : null;
    final classGradeById = {
      for (final c in classrooms) c.id: normalizeGradeLevel(c.gradeLevel),
    };
    return diaryEntries.where((d) {
      if (d.effectiveAcademicYear != targetYear) return false;
      if (classroomId != null &&
          classroomId != 'ALL' &&
          d.classroomId != classroomId) {
        return false;
      }
      if (normGrade != null) {
        final dGrade = d.gradeLevel != null && d.gradeLevel!.trim().isNotEmpty
            ? normalizeGradeLevel(d.gradeLevel!)
            : (classGradeById[d.classroomId] ?? '');
        if (dGrade != normGrade) return false;
      }
      return true;
    }).toList();
  }

  List<AssessmentEntryEntity> assessmentsForYear(
    String year, {
    String? gradeLevel,
    String? classroomId,
  }) {
    final targetYear = normalizeAcademicYear(year);
    final normGrade =
        gradeLevel != null && gradeLevel.trim().isNotEmpty && gradeLevel != 'ALL'
            ? normalizeGradeLevel(gradeLevel)
            : null;
    final classGradeById = {
      for (final c in classrooms) c.id: normalizeGradeLevel(c.gradeLevel),
    };
    final learnerClassById = {
      for (final l in learners) l.id: l.classroomId,
    };
    return assessments.where((a) {
      if (a.effectiveAcademicYear != targetYear) return false;
      final effectiveCls = a.classroomId ?? learnerClassById[a.learnerId];
      if (classroomId != null &&
          classroomId != 'ALL' &&
          effectiveCls != classroomId) {
        return false;
      }
      if (normGrade != null) {
        final aGrade = a.gradeLevel != null && a.gradeLevel!.trim().isNotEmpty
            ? normalizeGradeLevel(a.gradeLevel!)
            : (effectiveCls != null ? (classGradeById[effectiveCls] ?? '') : '');
        if (aGrade != normGrade) return false;
      }
      return true;
    }).toList();
  }

  List<LessonPlanEntity> lessonPlansForYear(
    String year, {
    String? gradeLevel,
    String? classroomId,
  }) {
    final targetYear = normalizeAcademicYear(year);
    final normGrade =
        gradeLevel != null && gradeLevel.trim().isNotEmpty && gradeLevel != 'ALL'
            ? normalizeGradeLevel(gradeLevel)
            : null;
    final classGradeById = {
      for (final c in classrooms) c.id: normalizeGradeLevel(c.gradeLevel),
    };
    return lessonPlans.where((lp) {
      if (lp.effectiveAcademicYear != targetYear) return false;
      if (classroomId != null &&
          classroomId != 'ALL' &&
          lp.classroomId != classroomId) {
        return false;
      }
      if (normGrade != null) {
        final lpGrade = lp.gradeLevel != null && lp.gradeLevel!.trim().isNotEmpty
            ? normalizeGradeLevel(lp.gradeLevel!)
            : (classGradeById[lp.classroomId] ?? '');
        if (lpGrade != normGrade) return false;
      }
      return true;
    }).toList();
  }

  List<AttendanceRecordEntity> attendanceRecordsForYear(
    String year, {
    String? gradeLevel,
    String? classroomId,
  }) {
    final targetYear = normalizeAcademicYear(year);
    final normGrade =
        gradeLevel != null && gradeLevel.trim().isNotEmpty && gradeLevel != 'ALL'
            ? normalizeGradeLevel(gradeLevel)
            : null;
    final classGradeById = {
      for (final c in classrooms) c.id: normalizeGradeLevel(c.gradeLevel),
    };
    return attendanceRecords.where((r) {
      if (r.effectiveAcademicYear != targetYear) return false;
      if (classroomId != null &&
          classroomId != 'ALL' &&
          r.classroomId != classroomId) {
        return false;
      }
      if (normGrade != null) {
        final rGrade = r.gradeLevel != null && r.gradeLevel!.trim().isNotEmpty
            ? normalizeGradeLevel(r.gradeLevel!)
            : (classGradeById[r.classroomId] ?? '');
        if (rGrade != normGrade) return false;
      }
      return true;
    }).toList();
  }

  List<TimetableSlotEntity> timetableSlotsForYear(
    String year, {
    String? gradeLevel,
    String? classroomId,
  }) {
    final targetYear = normalizeAcademicYear(year);
    final normGrade =
        gradeLevel != null && gradeLevel.trim().isNotEmpty && gradeLevel != 'ALL'
            ? normalizeGradeLevel(gradeLevel)
            : null;
    final classGradeById = {
      for (final c in classrooms) c.id: normalizeGradeLevel(c.gradeLevel),
    };
    return timetableSlots.where((s) {
      if (s.effectiveAcademicYear != targetYear) return false;
      if (classroomId != null &&
          classroomId != 'ALL' &&
          s.classroomId != classroomId) {
        return false;
      }
      if (normGrade != null) {
        final sGrade = s.gradeLevel != null && s.gradeLevel!.trim().isNotEmpty
            ? normalizeGradeLevel(s.gradeLevel!)
            : (classGradeById[s.classroomId] ?? '');
        if (sGrade != normGrade) return false;
      }
      return true;
    }).toList();
  }

  List<SchoolEventEntity> schoolEventsForYear(
    String year, {
    String? gradeLevel,
    String? classroomId,
  }) {
    final targetYear = normalizeAcademicYear(year);
    final normGrade =
        gradeLevel != null && gradeLevel.trim().isNotEmpty && gradeLevel != 'ALL'
            ? normalizeGradeLevel(gradeLevel)
            : null;
    final classGradeById = {
      for (final c in classrooms) c.id: normalizeGradeLevel(c.gradeLevel),
    };
    return schoolEvents.where((e) {
      if (e.effectiveAcademicYear != targetYear) return false;
      if (classroomId != null &&
          classroomId != 'ALL' &&
          e.classroomId != classroomId) {
        return false;
      }
      if (normGrade != null) {
        final eGrade = e.gradeLevel != null && e.gradeLevel!.trim().isNotEmpty
            ? normalizeGradeLevel(e.gradeLevel!)
            : (e.classroomId != null ? (classGradeById[e.classroomId!] ?? '') : '');
        if (eGrade != normGrade) return false;
      }
      return true;
    }).toList();
  }

  List<AuditLogEntry> auditLogsForYear(
    String year, {
    String? gradeLevel,
    String? classroomId,
    AuditCategory? category,
  }) {
    final targetYear = normalizeAcademicYear(year);
    final normGrade =
        gradeLevel != null && gradeLevel.trim().isNotEmpty && gradeLevel != 'ALL'
            ? normalizeGradeLevel(gradeLevel)
            : null;
    final classGradeById = {
      for (final c in classrooms) c.id: normalizeGradeLevel(c.gradeLevel),
    };
    return auditLogs.where((log) {
      if (log.effectiveAcademicYear != targetYear) return false;
      if (category != null && log.resolvedCategory != category) return false;
      if (classroomId != null &&
          classroomId != 'ALL' &&
          log.classroomId != classroomId) {
        return false;
      }
      if (normGrade != null) {
        final lGrade =
            log.gradeLevel != null && log.gradeLevel!.trim().isNotEmpty
                ? normalizeGradeLevel(log.gradeLevel!)
                : (log.classroomId != null
                    ? (classGradeById[log.classroomId!] ?? '')
                    : '');
        if (lGrade != normGrade) return false;
      }
      return true;
    }).toList();
  }

  List<DiaryEntryEntity> get activeYearDiaryEntries =>
      diaryEntriesForYear(activeAcademicYear);
  List<AssessmentEntryEntity> get activeYearAssessments =>
      assessmentsForYear(activeAcademicYear);
  List<LessonPlanEntity> get activeYearLessonPlans =>
      lessonPlansForYear(activeAcademicYear);
  List<TimetableSlotEntity> get activeYearTimetableSlots =>
      timetableSlotsForYear(activeAcademicYear);
  List<AttendanceRecordEntity> get activeYearAttendanceRecords =>
      attendanceRecordsForYear(activeAcademicYear);
  List<SchoolEventEntity> get activeYearSchoolEvents =>
      schoolEventsForYear(activeAcademicYear);
  List<AuditLogEntry> get activeYearAuditLogs =>
      auditLogsForYear(activeAcademicYear);

  int get totalArchivedCount =>
      archivedSubjects.length +
      archivedClassrooms.length +
      archivedTeachers.length +
      archivedLearners.length +
      archivedLocations.length;

  bool isScopeLoaded(String scope) => loadedScopes.contains(scope);
  bool isScopeLoading(String scope) => loadingScopes.contains(scope);
  bool get hasAnyLoadingScope => loadingScopes.isNotEmpty;

  /// Number of scheme substrands and diary entries that reference [tag]
  /// (by code, id or legacy name).
  int curriculumTagUsageCount(CurriculumTagEntity tag) {
    bool matches(String? raw) {
      if (raw == null || raw.trim().isEmpty) return false;
      return findCurriculumTagByToken(curriculumTags, tag.kind, raw)?.id ==
          tag.id;
    }

    var count = 0;
    for (final s in substrands) {
      final list = switch (tag.kind) {
        CurriculumTagKind.competency => s.coreCompetencies,
        CurriculumTagKind.coreValue => s.coreValues,
        CurriculumTagKind.pci => s.pciFocus,
      };
      if (list.any(matches)) count++;
    }
    for (final d in diaryEntries) {
      final raw = switch (tag.kind) {
        CurriculumTagKind.competency => d.coreCompetency,
        CurriculumTagKind.coreValue => d.coreValue,
        CurriculumTagKind.pci => d.pciFocus,
      };
      if (matches(raw)) count++;
    }
    return count;
  }

  /// Number of scheme substrands that reference [rubric] (by code, id, title,
  /// or identical wording at that level).
  int rubricDescriptorUsageCount(RubricDescriptorEntity rubric) {
    var count = 0;
    for (final s in substrands) {
      final raw = s.rubricFor(rubric.level.shortCode);
      if (raw == null) continue;
      if (findRubricDescriptorByToken(
            rubricDescriptors,
            rubric.level,
            raw,
          )?.id ==
          rubric.id) {
        count++;
      }
    }
    return count;
  }

  SchoolEcsState copyWith({
    List<SubjectEntity>? subjects,
    List<ClassroomEntity>? classrooms,
    List<TeacherEntity>? teachers,
    List<LearnerEntity>? learners,
    List<DynamicFieldDefinition>? dynamicFields,
    List<PageWidgetDefinition>? pageWidgets,
    List<ScheduleDayEntity>? scheduleDays,
    List<SchemeStrandEntity>? strands,
    List<SchemeSubstrandEntity>? substrands,
    List<DiaryEntryEntity>? diaryEntries,
    List<AssessmentEntryEntity>? assessments,
    List<LessonPlanEntity>? lessonPlans,
    List<TimetableSlotEntity>? timetableSlots,
    List<AttendanceRecordEntity>? attendanceRecords,
    List<SchoolEventEntity>? schoolEvents,
    List<AcademicYearEntity>? academicYears,
    String? activeAcademicYear,
    List<AnnualRolloverRecord>? annualRollovers,
    List<LocationEntity>? locations,
    List<LearningResourceEntity>? learningResources,
    List<AssessmentMethodEntity>? assessmentMethods,
    List<CurriculumTagEntity>? curriculumTags,
    List<RubricDescriptorEntity>? rubricDescriptors,
    List<AuditLogEntry>? auditLogs,
    List<ArchivedRecord<SubjectEntity>>? archivedSubjects,
    List<ArchivedRecord<ClassroomEntity>>? archivedClassrooms,
    List<ArchivedRecord<TeacherEntity>>? archivedTeachers,
    List<ArchivedRecord<LearnerEntity>>? archivedLearners,
    List<ArchivedRecord<LocationEntity>>? archivedLocations,
    List<ExitedLearnerRecord>? graduatedLearners,
    List<ExitedLearnerRecord>? transferredLearners,
    bool? isLiveSynced,
    bool? isLoading,
    String? syncError,
    bool clearSyncError = false,
    int? pendingSyncCount,
    Set<String>? loadedScopes,
    Set<String>? loadingScopes,
    Map<String, DateTime>? lastSyncByScope,
    int? cachedActiveLearnersCount,
    String? schoolName,
  }) {
    return SchoolEcsState(
      subjects: subjects ?? this.subjects,
      classrooms: classrooms ?? this.classrooms,
      teachers: teachers ?? this.teachers,
      learners: learners ?? this.learners,
      dynamicFields: dynamicFields ?? this.dynamicFields,
      pageWidgets: pageWidgets ?? this.pageWidgets,
      scheduleDays: scheduleDays ?? this.scheduleDays,
      strands: strands ?? this.strands,
      substrands: substrands ?? this.substrands,
      diaryEntries: diaryEntries ?? this.diaryEntries,
      assessments: assessments ?? this.assessments,
      lessonPlans: lessonPlans ?? this.lessonPlans,
      timetableSlots: timetableSlots ?? this.timetableSlots,
      attendanceRecords: attendanceRecords ?? this.attendanceRecords,
      schoolEvents: schoolEvents ?? this.schoolEvents,
      academicYears: academicYears ?? this.academicYears,
      activeAcademicYear: activeAcademicYear ?? this.activeAcademicYear,
      annualRollovers: annualRollovers ?? this.annualRollovers,
      locations: locations ?? this.locations,
      learningResources: learningResources ?? this.learningResources,
      assessmentMethods: assessmentMethods ?? this.assessmentMethods,
      curriculumTags: curriculumTags ?? this.curriculumTags,
      rubricDescriptors: rubricDescriptors ?? this.rubricDescriptors,
      auditLogs: auditLogs ?? this.auditLogs,
      archivedSubjects: archivedSubjects ?? this.archivedSubjects,
      archivedClassrooms: archivedClassrooms ?? this.archivedClassrooms,
      archivedTeachers: archivedTeachers ?? this.archivedTeachers,
      archivedLearners: archivedLearners ?? this.archivedLearners,
      archivedLocations: archivedLocations ?? this.archivedLocations,
      graduatedLearners: graduatedLearners ?? this.graduatedLearners,
      transferredLearners: transferredLearners ?? this.transferredLearners,
      isLiveSynced: isLiveSynced ?? this.isLiveSynced,
      isLoading: isLoading ?? this.isLoading,
      syncError: clearSyncError ? null : (syncError ?? this.syncError),
      pendingSyncCount: pendingSyncCount ?? this.pendingSyncCount,
      loadedScopes: loadedScopes ?? this.loadedScopes,
      loadingScopes: loadingScopes ?? this.loadingScopes,
      lastSyncByScope: lastSyncByScope ?? this.lastSyncByScope,
      cachedActiveLearnersCount:
          cachedActiveLearnersCount ?? this.cachedActiveLearnersCount,
      schoolName: schoolName ?? this.schoolName,
    );
  }
}

const emptySchoolEcsState = SchoolEcsState(
  subjects: [],
  classrooms: [],
  teachers: [],
  learners: [],
  dynamicFields: [],
  pageWidgets: [],
  scheduleDays: [],
  strands: [],
  substrands: [],
  diaryEntries: [],
  assessments: [],
  lessonPlans: [],
  timetableSlots: [],
  attendanceRecords: [],
  schoolEvents: [],
  academicYears: defaultAcademicYears,
  activeAcademicYear: '2026',
  locations: [],
  learningResources: [],
  assessmentMethods: [],
  curriculumTags: [],
  rubricDescriptors: [],
  auditLogs: [],
  isLiveSynced: false,
  isLoading: false,
  loadedScopes: {},
  loadingScopes: {},
  lastSyncByScope: {},
);

final initialSchoolEcsState = SchoolEcsState(
  academicYears: defaultAcademicYears,
  activeAcademicYear: '2026',
  learningResources: defaultLearningResources,
  assessmentMethods: defaultAssessmentMethods,
  curriculumTags: defaultCurriculumTags,
  rubricDescriptors: defaultRubricDescriptors,
  subjects: const [
    SubjectEntity(id: 'sub_math', code: 'MATH', name: 'Mathematics'),
    SubjectEntity(id: 'sub_sci', code: 'SCI', name: 'Integrated Science'),
    SubjectEntity(id: 'sub_eng', code: 'ENG', name: 'English Literacy'),
  ],
  classrooms: const [
    ClassroomEntity(
      id: 'cls_5a',
      name: 'Grade 5A — Acacia',
      gradeLevel: 'Grade 5',
      streamName: 'A — Acacia',
      roomCode: 'B2-04',
      classTeacherId: 'tch_amara',
      updatedBy: 'Default Admin',
      updatedAt: '2026-09-01T08:00:00',
    ),
    ClassroomEntity(
      id: 'cls_6b',
      name: 'Grade 6B — Baobab',
      gradeLevel: 'Grade 6',
      streamName: 'B — Baobab',
      roomCode: 'B2-08',
      classTeacherId: 'tch_david',
      updatedBy: 'Default Admin',
      updatedAt: '2026-09-01T08:05:00',
    ),
  ],
  locations: const [
    LocationEntity(
      id: 'loc_westlands',
      name: 'Westlands',
      zone: 'North Bus Route A',
      notes: 'Morning pickup 06:50 · Drop-off 15:40',
      updatedBy: 'Default Admin',
      updatedAt: '2026-09-01T08:00:00',
    ),
    LocationEntity(
      id: 'loc_kilimani',
      name: 'Kilimani',
      zone: 'Central Shuttle Route B',
      notes: 'Morning pickup 07:05 · Drop-off 15:35',
      updatedBy: 'Default Admin',
      updatedAt: '2026-09-01T08:00:00',
    ),
    LocationEntity(
      id: 'loc_karen',
      name: 'Karen',
      zone: 'South-West Route C',
      notes: 'Morning pickup 06:40 · Drop-off 16:00',
      updatedBy: 'Default Admin',
      updatedAt: '2026-09-01T08:00:00',
    ),
    LocationEntity(
      id: 'loc_southb',
      name: 'South B / South C',
      zone: 'Mombasa Rd Route D',
      notes: 'Morning pickup 07:00 · Drop-off 15:45',
      updatedBy: 'Default Admin',
      updatedAt: '2026-09-01T08:00:00',
    ),
  ],
  scheduleDays: const [
    ScheduleDayEntity(id: 'day_mon', code: 'Mon', label: 'Monday', order: 1, classroomIds: ['cls_5a', 'cls_6b']),
    ScheduleDayEntity(id: 'day_tue', code: 'Tue', label: 'Tuesday', order: 2, classroomIds: ['cls_5a', 'cls_6b']),
    ScheduleDayEntity(id: 'day_wed', code: 'Wed', label: 'Wednesday', order: 3, classroomIds: ['cls_5a', 'cls_6b']),
    ScheduleDayEntity(id: 'day_thu', code: 'Thu', label: 'Thursday', order: 4, classroomIds: ['cls_5a', 'cls_6b']),
    ScheduleDayEntity(id: 'day_fri', code: 'Fri', label: 'Friday', order: 5, classroomIds: ['cls_5a', 'cls_6b']),
  ],
  teachers: const [
    TeacherEntity(
      id: 'tch_amara',
      name: 'Amara Okafor',
      email: 'amara.okafor@schola.edu',
      subjectIds: ['sub_math', 'sub_sci'],
    ),
    TeacherEntity(
      id: 'tch_david',
      name: 'David Kamau',
      email: 'david.kamau@schola.edu',
      subjectIds: ['sub_eng', 'sub_math'],
    ),
  ],
  learners: const [
    LearnerEntity(
      id: 'lrn_01',
      name: 'Zuri Mwangi',
      admissionNo: 'ADM-2025-014',
      classroomId: 'cls_5a',
      locationId: 'loc_kilimani',
      parentName: 'Grace Mwangi',
      parentEmail: 'grace.mwangi@family.org',
      guardianPhone: '+254 712 401 218',
      registeredAt: '2025-09-04',
      enrollmentStatus: 'Active',
      internalHealthNote: 'Mild pollen sensitivity during dry season; inhaler kept with matron.',
    ),
    LearnerEntity(
      id: 'lrn_02',
      name: 'Liam Mensah',
      admissionNo: 'ADM-2025-021',
      classroomId: 'cls_5a',
      locationId: 'loc_westlands',
      parentName: 'Kwame Mensah',
      parentEmail: 'kwame.mensah@family.org',
      guardianPhone: '+254 720 882 104',
      registeredAt: '2025-09-04',
      enrollmentStatus: 'Active',
      internalHealthNote: 'Front-row seating preferred for visual focus.',
    ),
    LearnerEntity(
      id: 'lrn_03',
      name: 'Nadia Hassan',
      admissionNo: 'ADM-2026-033',
      classroomId: 'cls_5a',
      locationId: 'loc_southb',
      parentName: 'Amina Hassan',
      parentEmail: 'amina.hassan@family.org',
      guardianPhone: '+254 733 114 909',
      registeredAt: '2026-01-12',
      enrollmentStatus: 'Active',
      internalHealthNote: 'No medical alerts recorded on file.',
    ),
    LearnerEntity(
      id: 'lrn_04',
      name: 'Maya Mwangi',
      admissionNo: 'ADM-2024-008',
      classroomId: 'cls_6b',
      locationId: 'loc_kilimani',
      parentName: 'Grace Mwangi',
      parentEmail: 'grace.mwangi@family.org',
      guardianPhone: '+254 712 401 218',
      registeredAt: '2025-09-04',
      enrollmentStatus: 'Active',
      internalHealthNote: 'Science club treasurer; cleared for all lab activities.',
    ),
  ],
  dynamicFields: const [
    DynamicFieldDefinition(
      id: 'fld_diary_awards',
      targetEntityType: EntityType.diaryEntry,
      key: 'awards',
      label: 'Awards & Recognition',
      fieldType: DynamicFieldType.text,
      visibleTo: [PortalRole.admin, PortalRole.teacher, PortalRole.parent],
      editableBy: [PortalRole.admin, PortalRole.teacher],
      description: 'Merit badges, star-of-the-day, or conduct commendations.',
    ),
    DynamicFieldDefinition(
      id: 'fld_diary_reading',
      targetEntityType: EntityType.diaryEntry,
      key: 'reading_minutes',
      label: 'Home Reading (mins)',
      fieldType: DynamicFieldType.number,
      visibleTo: [PortalRole.admin, PortalRole.teacher, PortalRole.parent],
      editableBy: [PortalRole.admin, PortalRole.teacher],
      description: 'Logged independent reading duration shared between class and home.',
    ),
    DynamicFieldDefinition(
      id: 'fld_assess_action',
      targetEntityType: EntityType.assessmentEntry,
      key: 'intervention_plan',
      label: 'Support / Extension Action',
      fieldType: DynamicFieldType.select,
      options: ['Enrichment Challenge', 'On-Track Practice', 'Small-Group Tutoring'],
      visibleTo: [PortalRole.admin, PortalRole.teacher, PortalRole.parent],
      editableBy: [PortalRole.admin, PortalRole.teacher],
      description: 'Follow-up instructional action tied to substrand mastery.',
    ),
    DynamicFieldDefinition(
      id: 'fld_reg_uniform',
      targetEntityType: EntityType.attendanceRecord,
      key: 'uniform_compliant',
      label: 'Uniform Check',
      fieldType: DynamicFieldType.boolean,
      visibleTo: [PortalRole.admin, PortalRole.teacher],
      editableBy: [PortalRole.admin, PortalRole.teacher],
      description: 'Internal morning inspection flag hidden from parent portal.',
    ),
  ],
  pageWidgets: const [
    PageWidgetDefinition(
      id: PageWidgetId.learnerOverview,
      pageId: 'learner_profile',
      title: 'Learner Summary & Longitudinal KPIs',
      description: 'Core registration identity, attendance rate, average mastery, and awards count.',
      allowedRoles: [PortalRole.admin, PortalRole.teacher, PortalRole.parent],
      order: 1,
      enabled: true,
    ),
    PageWidgetDefinition(
      id: PageWidgetId.learnerTimeline,
      pageId: 'learner_profile',
      title: 'Unified Longitudinal Timeline',
      description: 'Chronological stream combining diary notes, assessments, and attendance since registration.',
      allowedRoles: [PortalRole.admin, PortalRole.teacher, PortalRole.parent],
      order: 2,
      enabled: true,
    ),
    PageWidgetDefinition(
      id: PageWidgetId.learnerAssessments,
      pageId: 'learner_profile',
      title: 'Assessment Book & Substrand Mastery',
      description: 'Pulled Scheme Strand/Substrand evaluations, scores, and teacher performance comments.',
      allowedRoles: [PortalRole.admin, PortalRole.teacher, PortalRole.parent],
      order: 3,
      enabled: true,
    ),
    PageWidgetDefinition(
      id: PageWidgetId.learnerDiary,
      pageId: 'learner_profile',
      title: 'School Diary & Dynamic Awards',
      description: 'Homework log, teacher remarks, extra fields, and parent acknowledgment.',
      allowedRoles: [PortalRole.admin, PortalRole.teacher, PortalRole.parent],
      order: 4,
      enabled: true,
    ),
    PageWidgetDefinition(
      id: PageWidgetId.learnerAttendance,
      pageId: 'learner_profile',
      title: 'Class Register & Attendance Log',
      description: 'Daily punctuality and absence log (staff uniform checks hidden from parents).',
      allowedRoles: [PortalRole.admin, PortalRole.teacher, PortalRole.parent],
      order: 5,
      enabled: true,
    ),
    PageWidgetDefinition(
      id: PageWidgetId.learnerTimetable,
      pageId: 'learner_profile',
      title: 'Weekly Class Timetable',
      description: 'Scheduled periods, subjects, rooms, and assigned teachers.',
      allowedRoles: [PortalRole.admin, PortalRole.teacher, PortalRole.parent],
      order: 6,
      enabled: true,
    ),
    PageWidgetDefinition(
      id: PageWidgetId.learnerEnrollment,
      pageId: 'learner_profile',
      title: 'Registration, Guardian Audit & Staff Health Notes',
      description: 'Administrative enrollment dossier and internal staff-only medical notes.',
      allowedRoles: [PortalRole.admin, PortalRole.teacher],
      order: 7,
      enabled: true,
    ),
  ],
  strands: const [
    SchemeStrandEntity(
      id: 'str_m1',
      subjectId: 'sub_math',
      code: 'STR-M1',
      title: 'Fractions, Decimals & Proportional Reasoning',
      term: 'Term 1',
      createdByTeacherId: 'tch_amara',
      gradeLevel: 'Grade 5',
      substrands: [
        SchemeSubstrandEntity(
          id: 'sub_m1_1',
          strandId: 'str_m1',
          subjectId: 'sub_math',
          code: '1.1',
          title: 'Equivalent Fractions & Decimals',
          learningOutcome:
              'Convert between fractions, decimals, and visual area models accurately.',
          targetLessons: 6,
          gradeLevel: 'Grade 5',
          weekLabel: 'Weeks 1-2',
          keyInquiryQuestions: [
            'How do fractions and decimals show the same part of a whole?',
          ],
          learningExperiences:
              'Learners fold paper strips into equal parts and record matching decimal values on number lines.',
          learningResources: ['LR-FRC', 'LR-PVG', 'LR-WKB'],
          assessmentMethods: ['OBS', 'ORL', 'WRT'],
          suggestedEvidence: 'Completed fraction-to-decimal equivalence chart',
          rubrics: {
            'EE': 'RUB-EE-NUM',
            'ME': 'RUB-ME-NUM',
            'AE': 'RUB-AE-NUM',
            'BE': 'RUB-BE-NUM',
          },
        ),
        SchemeSubstrandEntity(
          id: 'sub_m1_2',
          strandId: 'str_m1',
          subjectId: 'sub_math',
          code: '1.2',
          title: 'Comparing Ratios in Word Problems',
          learningOutcome: 'Solve two-step ratio word problems using bar models.',
          targetLessons: 4,
          gradeLevel: 'Grade 5',
          weekLabel: 'Weeks 3-4',
          keyInquiryQuestions: [
            'How do visual bar models help compare two quantities fairly?',
          ],
          learningExperiences:
              'Learners work in pairs to model classroom sharing ratios using rectangular strip diagrams.',
          learningResources: ['LR-CRD', 'LR-WKB', 'LR-RTO'],
          assessmentMethods: ['OBS', 'WRT', 'PER'],
          suggestedEvidence: 'Two solved two-step ratio problems in workbook',
          rubrics: {
            'EE': 'RUB-EE-NUM',
            'ME': 'RUB-ME-NUM',
            'AE': 'RUB-AE-NUM',
            'BE': 'RUB-BE-NUM',
          },
        ),
      ],
    ),
    SchemeStrandEntity(
      id: 'str_s1',
      subjectId: 'sub_sci',
      code: 'STR-S1',
      title: 'Living Systems & Plant Nutrition',
      term: 'Term 1',
      createdByTeacherId: 'tch_amara',
      gradeLevel: 'Grade 5',
      substrands: [
        SchemeSubstrandEntity(
          id: 'sub_s1_1',
          strandId: 'str_s1',
          subjectId: 'sub_sci',
          code: '2.1',
          title: 'Photosynthesis & Leaf Structures',
          learningOutcome:
              'Explain chlorophyll role and starch test evidence in green leaves.',
          targetLessons: 5,
          gradeLevel: 'Grade 5',
          weekLabel: 'Weeks 1-2',
          keyInquiryQuestions: [
            'Why do green leaves turn blue-black when tested with iodine?',
          ],
          learningExperiences:
              'Learners examine leaf specimens and conduct guided starch indicator tests in small lab groups.',
          learningResources: ['LR-LAB', 'LR-CHM', 'LR-TXT'],
          assessmentMethods: ['PRJ', 'CHK', 'ORL'],
          suggestedEvidence: 'Lab observation checklist and labeled leaf sketch',
          rubrics: {
            'EE': 'RUB-EE-PRJ',
            'ME': 'RUB-ME-PRJ',
            'AE': 'RUB-AE-PRJ',
            'BE': 'RUB-BE-PRJ',
          },
        ),
      ],
    ),
    SchemeStrandEntity(
      id: 'str_e1',
      subjectId: 'sub_eng',
      code: 'STR-E1',
      title: 'Comprehension & Structured Argument',
      term: 'Term 1',
      createdByTeacherId: 'tch_david',
      gradeLevel: 'Grade 5',
      substrands: [
        SchemeSubstrandEntity(
          id: 'sub_e1_1',
          strandId: 'str_e1',
          subjectId: 'sub_eng',
          code: '3.1',
          title: 'Evidence-Based Claim Writing',
          learningOutcome:
              'Construct topic paragraphs supported by two textual citations.',
          targetLessons: 4,
          gradeLevel: 'Grade 5',
          weekLabel: 'Weeks 1-2',
          keyInquiryQuestions: [
            'How do direct citations strengthen an argument paragraph?',
          ],
          learningExperiences:
              'Learners highlight key sentences in passage cards and draft evidence-supported paragraphs.',
          learningResources: ['LR-TXT', 'LR-CRD', 'LR-WKB'],
          assessmentMethods: ['WRT', 'RUB', 'PER'],
          suggestedEvidence: 'Annotated claim paragraph with two cited excerpts',
          rubrics: {
            'EE': 'RUB-EE-LIT',
            'ME': 'RUB-ME-LIT',
            'AE': 'RUB-AE-LIT',
            'BE': 'RUB-BE-LIT',
          },
        ),
      ],
    ),
    SchemeStrandEntity(
      id: 'str_m2',
      subjectId: 'sub_math',
      code: 'STR-6M1',
      title: 'Scale Factors, Ratios & Geometric Measure',
      term: 'Term 1',
      createdByTeacherId: 'tch_david',
      gradeLevel: 'Grade 6',
      substrands: [
        SchemeSubstrandEntity(
          id: 'sub_m2_1',
          strandId: 'str_m2',
          subjectId: 'sub_math',
          code: '6.1',
          title: 'Scale Drawings & Ratio Modeling',
          learningOutcome:
              'Apply multi-step ratio bar models and architectural scale factors.',
          targetLessons: 4,
          gradeLevel: 'Grade 6',
          weekLabel: 'Weeks 1-2',
          keyInquiryQuestions: [
            'How do scale factors preserve proportions on floorplans?',
          ],
          learningExperiences:
              'Learners measure classroom objects and draw scaled representations on squared grids.',
          learningResources: ['LR-WKB', 'LR-MAN', 'LR-RTO'],
          assessmentMethods: ['PRJ', 'WRT', 'RUB'],
          suggestedEvidence: 'Scaled classroom diagram with key and ratio table',
        ),
      ],
    ),
    SchemeStrandEntity(
      id: 'str_e2',
      subjectId: 'sub_eng',
      code: 'STR-6E1',
      title: 'Comparative Expository & Analytical Writing',
      term: 'Term 1',
      createdByTeacherId: 'tch_david',
      gradeLevel: 'Grade 6',
      substrands: [
        SchemeSubstrandEntity(
          id: 'sub_e2_1',
          strandId: 'str_e2',
          subjectId: 'sub_eng',
          code: '6.2',
          title: 'Comparative Textual Analysis',
          learningOutcome:
              'Synthesize primary source quotes across two nonfiction texts.',
          targetLessons: 4,
          gradeLevel: 'Grade 6',
          weekLabel: 'Weeks 2-3',
          keyInquiryQuestions: [
            'What patterns emerge when comparing two authors on the same civic theme?',
          ],
          learningExperiences:
              'Learners compare two community essays using Venn organizers and present oral syntheses.',
          learningResources: ['LR-TXT', 'LR-CRD'],
          assessmentMethods: ['ORL', 'PRT', 'RUB'],
          suggestedEvidence:
              'Comparative organizer and two-source analytical brief',
        ),
      ],
    ),
    SchemeStrandEntity(
      id: 'str_m2_g5',
      subjectId: 'sub_math',
      code: 'STR-M2',
      title: 'Whole Numbers, Place Value & Fraction Bridge',
      term: 'Term 1',
      createdByTeacherId: 'tch_amara',
      gradeLevel: 'Grade 5',
      substrands: [
        SchemeSubstrandEntity(
          id: 'sub_m2_g5_1',
          strandId: 'str_m2_g5',
          subjectId: 'sub_math',
          code: '1.3',
          title: 'Place Value & Estimation Fluency',
          learningOutcome:
              'Round and decompose numbers up to 1,000,000 in multi-step tasks.',
          targetLessons: 5,
          gradeLevel: 'Grade 5',
          weekLabel: 'Weeks 5-6',
          keyInquiryQuestions: [
            'When is rounding most reliable for quick mental checks?',
          ],
          learningExperiences:
              'Learners build 6-digit numbers on place value grids and estimate sums in team challenges.',
          learningResources: ['LR-PVG', 'LR-MAN', 'LR-TXT'],
          assessmentMethods: ['OBS', 'ORL', 'WRT'],
          suggestedEvidence: 'Place value decomposition sheet',
        ),
      ],
    ),
  ],
  substrands: const [
    SchemeSubstrandEntity(
      id: 'sub_m1_1',
      strandId: 'str_m1',
      subjectId: 'sub_math',
      code: '1.1',
      title: 'Equivalent Fractions & Decimals',
      learningOutcome: 'Convert between fractions, decimals, and visual area models accurately.',
      targetLessons: 6,
      gradeLevel: 'Grade 5',
      weekLabel: 'Weeks 1-2',
      keyInquiryQuestions: ['How do fractions and decimals show the same part of a whole?'],
      learningExperiences: 'Learners fold paper strips into equal parts and record matching decimal values on number lines.',
      learningResources: ['LR-FRC', 'LR-PVG', 'LR-WKB'],
      assessmentMethods: ['OBS', 'ORL', 'WRT'],
      suggestedEvidence: 'Completed fraction-to-decimal equivalence chart',
      rubrics: {
        'EE': 'RUB-EE-NUM',
        'ME': 'RUB-ME-NUM',
        'AE': 'RUB-AE-NUM',
        'BE': 'RUB-BE-NUM',
      },
    ),
    SchemeSubstrandEntity(
      id: 'sub_m1_2',
      strandId: 'str_m1',
      subjectId: 'sub_math',
      code: '1.2',
      title: 'Comparing Ratios in Word Problems',
      learningOutcome: 'Solve two-step ratio word problems using bar models.',
      targetLessons: 4,
      gradeLevel: 'Grade 5',
      weekLabel: 'Weeks 3-4',
      keyInquiryQuestions: ['How do visual bar models help compare two quantities fairly?'],
      learningExperiences: 'Learners work in pairs to model classroom sharing ratios using rectangular strip diagrams.',
      learningResources: ['LR-CRD', 'LR-WKB', 'LR-RTO'],
      assessmentMethods: ['OBS', 'WRT', 'PER'],
      suggestedEvidence: 'Two solved two-step ratio problems in workbook',
      rubrics: {
        'EE': 'RUB-EE-NUM',
        'ME': 'RUB-ME-NUM',
        'AE': 'RUB-AE-NUM',
        'BE': 'RUB-BE-NUM',
      },
    ),
    SchemeSubstrandEntity(
      id: 'sub_s1_1',
      strandId: 'str_s1',
      subjectId: 'sub_sci',
      code: '2.1',
      title: 'Photosynthesis & Leaf Structures',
      learningOutcome: 'Explain chlorophyll role and starch test evidence in green leaves.',
      targetLessons: 5,
      gradeLevel: 'Grade 5',
      weekLabel: 'Weeks 1-2',
      keyInquiryQuestions: ['Why do green leaves turn blue-black when tested with iodine?'],
      learningExperiences: 'Learners examine leaf specimens and conduct guided starch indicator tests in small lab groups.',
      learningResources: ['LR-LAB', 'LR-CHM', 'LR-TXT'],
      assessmentMethods: ['PRJ', 'CHK', 'ORL'],
      suggestedEvidence: 'Lab observation checklist and labeled leaf sketch',
      rubrics: {
        'EE': 'RUB-EE-PRJ',
        'ME': 'RUB-ME-PRJ',
        'AE': 'RUB-AE-PRJ',
        'BE': 'RUB-BE-PRJ',
      },
    ),
    SchemeSubstrandEntity(
      id: 'sub_e1_1',
      strandId: 'str_e1',
      subjectId: 'sub_eng',
      code: '3.1',
      title: 'Evidence-Based Claim Writing',
      learningOutcome: 'Construct topic paragraphs supported by two textual citations.',
      targetLessons: 4,
      gradeLevel: 'Grade 5',
      weekLabel: 'Weeks 1-2',
      keyInquiryQuestions: ['How do direct citations strengthen an argument paragraph?'],
      learningExperiences: 'Learners highlight key sentences in passage cards and draft evidence-supported paragraphs.',
      learningResources: ['LR-TXT', 'LR-CRD', 'LR-WKB'],
      assessmentMethods: ['WRT', 'RUB', 'PER'],
      suggestedEvidence: 'Annotated claim paragraph with two cited excerpts',
      rubrics: {
        'EE': 'RUB-EE-LIT',
        'ME': 'RUB-ME-LIT',
        'AE': 'RUB-AE-LIT',
        'BE': 'RUB-BE-LIT',
      },
    ),
    SchemeSubstrandEntity(
      id: 'sub_m2_1',
      strandId: 'str_m2',
      subjectId: 'sub_math',
      code: '6.1',
      title: 'Scale Drawings & Ratio Modeling',
      learningOutcome: 'Apply multi-step ratio bar models and architectural scale factors.',
      targetLessons: 4,
      gradeLevel: 'Grade 6',
      weekLabel: 'Weeks 1-2',
      keyInquiryQuestions: ['How do scale factors preserve proportions on floorplans?'],
      learningExperiences: 'Learners measure classroom objects and draw scaled representations on squared grids.',
      learningResources: ['LR-WKB', 'LR-MAN', 'LR-RTO'],
      assessmentMethods: ['PRJ', 'WRT', 'RUB'],
      suggestedEvidence: 'Scaled classroom diagram with key and ratio table',
    ),
    SchemeSubstrandEntity(
      id: 'sub_e2_1',
      strandId: 'str_e2',
      subjectId: 'sub_eng',
      code: '6.2',
      title: 'Comparative Textual Analysis',
      learningOutcome: 'Synthesize primary source quotes across two nonfiction texts.',
      targetLessons: 4,
      gradeLevel: 'Grade 6',
      weekLabel: 'Weeks 2-3',
      keyInquiryQuestions: ['What patterns emerge when comparing two authors on the same civic theme?'],
      learningExperiences: 'Learners compare two community essays using Venn organizers and present oral syntheses.',
      learningResources: ['LR-TXT', 'LR-CRD'],
      assessmentMethods: ['ORL', 'PRT', 'RUB'],
      suggestedEvidence: 'Comparative organizer and two-source analytical brief',
    ),
    SchemeSubstrandEntity(
      id: 'sub_m2_g5_1',
      strandId: 'str_m2_g5',
      subjectId: 'sub_math',
      code: '1.3',
      title: 'Place Value & Estimation Fluency',
      learningOutcome: 'Round and decompose numbers up to 1,000,000 in multi-step tasks.',
      targetLessons: 5,
      gradeLevel: 'Grade 5',
      weekLabel: 'Weeks 5-6',
      keyInquiryQuestions: ['When is rounding most reliable for quick mental checks?'],
      learningExperiences: 'Learners build 6-digit numbers on place value grids and estimate sums in team challenges.',
      learningResources: ['LR-PVG', 'LR-MAN', 'LR-TXT'],
      assessmentMethods: ['OBS', 'ORL', 'WRT'],
      suggestedEvidence: 'Place value decomposition sheet',
    ),
  ],
  diaryEntries: const [
    DiaryEntryEntity(
      id: 'dry_01',
      learnerId: 'lrn_01',
      classroomId: 'cls_5a',
      teacherId: 'tch_amara',
      date: '2026-11-25',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
      subjectId: 'sub_math',
      strandId: 'str_m1',
      substrandId: 'sub_m1_1',
      coreCompetency: 'CC-COM',
      coreValue: 'CV-RSP',
      pciFocus: 'PCI-FIN',
      homeworkSummary: 'Complete Fraction Equivalence worksheet Q1-Q8 in workbook.',
      cslActivity: 'Compare two household shopping receipts into tenths and whole units with guardian.',
      teacherNote: 'Zuri led her table group during the decimal number-line activity.',
      parentAcknowledged: true,
      parentComment: 'Zuri explained decimal place value clearly using coins at home.',
      acknowledgedAt: '2026-11-25T16:40:00',
      customFields: {
        'awards': 'Collaborative Problem Solver Badge',
        'reading_minutes': 25,
      },
    ),
    DiaryEntryEntity(
      id: 'dry_02',
      learnerId: 'lrn_02',
      classroomId: 'cls_5a',
      teacherId: 'tch_david',
      date: '2026-11-25',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
      subjectId: 'sub_eng',
      strandId: 'str_e1',
      substrandId: 'sub_e1_1',
      coreCompetency: 'CC-CTP',
      coreValue: 'CV-INT',
      pciFocus: 'PCI-LSV',
      homeworkSummary: 'Draft two evidence sentences from Chapter 4.',
      cslActivity: 'Read aloud one civic story and discuss honest choices with a family member.',
      teacherNote: 'Needs reminder to underline supporting quotes before writing.',
      parentAcknowledged: false,
      customFields: {
        'awards': 'Neat Handwriting Mention',
        'reading_minutes': 15,
      },
    ),
    DiaryEntryEntity(
      id: 'dry_04',
      learnerId: 'lrn_03',
      classroomId: 'cls_5a',
      teacherId: 'tch_amara',
      date: '2026-11-25',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
      subjectId: 'sub_sci',
      strandId: 'str_s1',
      substrandId: 'sub_s1_1',
      coreCompetency: 'CC-IMC',
      coreValue: 'CV-CAR',
      pciFocus: 'PCI-ENV',
      homeworkSummary: 'Sketch three green leaves from the compound and label the midrib and veins.',
      cslActivity: 'Help water or tidy one home garden plant and observe sunlight direction.',
      teacherNote: 'Nadia carefully observed leaf starch test color changes in Lab 1.',
      parentAcknowledged: false,
      customFields: {
        'awards': 'Science Inquiry Spark',
        'reading_minutes': 20,
      },
    ),
    DiaryEntryEntity(
      id: 'dry_05',
      learnerId: 'lrn_04',
      classroomId: 'cls_6b',
      teacherId: 'tch_david',
      date: '2026-11-24',
      academicYear: '2026',
      gradeLevel: 'Grade 6',
      subjectId: 'sub_eng',
      strandId: 'str_e2',
      substrandId: 'sub_e2_1',
      coreCompetency: 'CC-CIT',
      coreValue: 'CV-PAT',
      pciFocus: 'PCI-HHN',
      homeworkSummary: 'Synthesize two primary source quotes comparing clean-water community projects.',
      cslActivity: 'Lead a 5-minute family check on clean drinking water storage and handwashing.',
      teacherNote: 'Maya delivered a persuasive peer summary citing two textual sources.',
      parentAcknowledged: true,
      parentComment: 'Maya organized our family water-stewardship checklist nicely.',
      acknowledgedAt: '2026-11-24T19:05:00',
      customFields: {
        'awards': 'Civic Stewardship Merit',
        'reading_minutes': 30,
      },
    ),
    DiaryEntryEntity(
      id: 'dry_03',
      learnerId: 'lrn_01',
      classroomId: 'cls_5a',
      teacherId: 'tch_amara',
      date: '2025-10-14',
      academicYear: '2025',
      gradeLevel: 'Grade 5',
      subjectId: 'sub_math',
      strandId: 'str_m1',
      substrandId: 'sub_m1_1',
      coreCompetency: 'CC-L2L',
      coreValue: 'CV-EXC',
      pciFocus: 'PCI-FIN',
      homeworkSummary: 'Complete Term 1 diagnostic fraction puzzle.',
      cslActivity: 'Practice measuring 1/2 and 1/4 cups during evening kitchen preparation.',
      teacherNote: 'Settled quickly into Grade 5A numeracy routines.',
      parentAcknowledged: true,
      parentComment: 'Completed practical fraction measuring cleanly.',
      acknowledgedAt: '2025-10-14T18:10:00',
      customFields: {
        'awards': 'Term 1 Numeracy Star',
        'reading_minutes': 20,
      },
    ),
  ],
  assessments: const [
    AssessmentEntryEntity(
      id: 'ass_01',
      learnerId: 'lrn_01',
      subjectId: 'sub_math',
      strandId: 'str_m1',
      substrandId: 'sub_m1_1',
      teacherId: 'tch_amara',
      date: '2026-11-24',
      mastery: MasteryLevel.exceeding,
      scorePercent: 92,
      performanceComment: 'Fluent conversion between improper fractions and decimals; explains visual models clearly.',
      academicYear: '2026',
      classroomId: 'cls_5a',
      gradeLevel: 'Grade 5',
      customFields: {'intervention_plan': 'Enrichment Challenge'},
    ),
    AssessmentEntryEntity(
      id: 'ass_02',
      learnerId: 'lrn_01',
      subjectId: 'sub_sci',
      strandId: 'str_s1',
      substrandId: 'sub_s1_1',
      teacherId: 'tch_amara',
      date: '2026-11-23',
      mastery: MasteryLevel.meeting,
      scorePercent: 84,
      performanceComment: 'Accurately recorded iodine starch test color changes.',
      academicYear: '2026',
      classroomId: 'cls_5a',
      gradeLevel: 'Grade 5',
      customFields: {'intervention_plan': 'On-Track Practice'},
    ),
    AssessmentEntryEntity(
      id: 'ass_03',
      learnerId: 'lrn_01',
      subjectId: 'sub_math',
      strandId: 'str_m1',
      substrandId: 'sub_m1_1',
      teacherId: 'tch_amara',
      date: '2025-11-18',
      mastery: MasteryLevel.meeting,
      scorePercent: 78,
      performanceComment: 'Solid Year-entry baseline on unit fractions; ready for decimal equivalence.',
      academicYear: '2025',
      classroomId: 'cls_5a',
      gradeLevel: 'Grade 5',
      customFields: {'intervention_plan': 'On-Track Practice'},
    ),
    AssessmentEntryEntity(
      id: 'ass_04',
      learnerId: 'lrn_02',
      subjectId: 'sub_math',
      strandId: 'str_m1',
      substrandId: 'sub_m1_1',
      teacherId: 'tch_amara',
      date: '2026-11-24',
      mastery: MasteryLevel.approaching,
      scorePercent: 68,
      performanceComment: 'Understands halves and quarters well; needs guided practice with hundredths.',
      academicYear: '2026',
      classroomId: 'cls_5a',
      gradeLevel: 'Grade 5',
      customFields: {'intervention_plan': 'Small-Group Tutoring'},
    ),
    AssessmentEntryEntity(
      id: 'ass_05',
      learnerId: 'lrn_01',
      subjectId: 'sub_eng',
      strandId: 'str_e1',
      substrandId: 'sub_e1_1',
      teacherId: 'tch_david',
      date: '2026-11-22',
      mastery: MasteryLevel.meeting,
      scorePercent: 81,
      performanceComment: 'Clear topic sentences backed by relevant narrative citations.',
      academicYear: '2026',
      classroomId: 'cls_5a',
      gradeLevel: 'Grade 5',
      customFields: {'intervention_plan': 'On-Track Practice'},
    ),
    AssessmentEntryEntity(
      id: 'ass_06',
      learnerId: 'lrn_04',
      subjectId: 'sub_eng',
      strandId: 'str_e2',
      substrandId: 'sub_e2_1',
      teacherId: 'tch_david',
      date: '2026-11-24',
      mastery: MasteryLevel.exceeding,
      scorePercent: 90,
      performanceComment: 'Cohesive structured argument comparing two primary excerpts.',
      academicYear: '2026',
      classroomId: 'cls_6b',
      gradeLevel: 'Grade 6',
      customFields: {'intervention_plan': 'Enrichment Challenge'},
    ),
    AssessmentEntryEntity(
      id: 'ass_07',
      learnerId: 'lrn_04',
      subjectId: 'sub_math',
      strandId: 'str_m2',
      substrandId: 'sub_m2_1',
      teacherId: 'tch_david',
      date: '2026-11-19',
      mastery: MasteryLevel.meeting,
      scorePercent: 79,
      performanceComment: 'Applies multi-step scale factors accurately in proportional tasks.',
      academicYear: '2026',
      classroomId: 'cls_6b',
      gradeLevel: 'Grade 6',
      customFields: {'intervention_plan': 'On-Track Practice'},
    ),
  ],
  lessonPlans: const [
    LessonPlanEntity(
      id: 'lp_01',
      teacherId: 'tch_amara',
      classroomId: 'cls_5a',
      subjectId: 'sub_math',
      strandId: 'str_m1',
      substrandId: 'sub_m1_1',
      title: 'Fraction Walls & Tenths Number Lines',
      scheduledDate: '2026-11-24',
      lessonsDelivered: 4,
      status: LessonStatus.taught,
      reflectionNote: 'Completed visual manipulatives; 85% of class solved exit ticket.',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
      weekNumber: 'Week 1',
      periodsAllocated: 2,
      learningResources: ['LR-FRC', 'LR-PVG', 'LR-WKB'],
      assessmentMethods: ['OBS', 'ORL', 'WRT'],
      assessmentActivity: 'Decimal equivalence exit ticket Q1-Q5',
      taughtByTeacherId: 'tch_amara',
      taughtAt: '2026-11-24T08:45:00',
      updatedBy: 'Amara Okafor',
      updatedAt: '2026-11-24T08:50:00',
    ),
    LessonPlanEntity(
      id: 'lp_02',
      teacherId: 'tch_amara',
      classroomId: 'cls_5a',
      subjectId: 'sub_math',
      strandId: 'str_m1',
      substrandId: 'sub_m1_2',
      title: 'Bar Models for Two-Quantity Ratios',
      scheduledDate: '2026-11-26',
      lessonsDelivered: 1,
      status: LessonStatus.inProgress,
      reflectionNote: 'First guided block taught; second practice period scheduled.',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
      weekNumber: 'Week 3',
      periodsAllocated: 2,
      learningResources: ['LR-CRD', 'LR-WKB'],
      assessmentMethods: ['OBS', 'WRT', 'PER'],
      assessmentActivity: 'Pair check on two bar-model ratio problems',
      taughtByTeacherId: 'tch_amara',
      taughtAt: '2026-11-26T08:45:00',
      updatedBy: 'Amara Okafor',
      updatedAt: '2026-11-26T08:50:00',
    ),
    LessonPlanEntity(
      id: 'lp_03',
      teacherId: 'tch_amara',
      classroomId: 'cls_5a',
      subjectId: 'sub_sci',
      strandId: 'str_s1',
      substrandId: 'sub_s1_1',
      title: 'Starch Test Lab Investigation',
      scheduledDate: '2026-11-24',
      lessonsDelivered: 3,
      status: LessonStatus.taught,
      reflectionNote: 'All 4 lab tables observed dark-blue positive starch reaction.',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
      weekNumber: 'Week 2',
      periodsAllocated: 2,
      learningResources: ['LR-LAB', 'LR-CHM'],
      assessmentMethods: ['PRJ', 'CHK'],
      assessmentActivity: 'Lab bench checklist and starch color observation',
      taughtByTeacherId: 'tch_amara',
      taughtAt: '2026-11-24T09:35:00',
      updatedBy: 'Amara Okafor',
      updatedAt: '2026-11-24T09:42:00',
    ),
    LessonPlanEntity(
      id: 'lp_04',
      teacherId: 'tch_david',
      classroomId: 'cls_5a',
      subjectId: 'sub_eng',
      strandId: 'str_e1',
      substrandId: 'sub_e1_1',
      title: 'Selecting Strong Textual Evidence',
      scheduledDate: '2026-11-27',
      lessonsDelivered: 0,
      status: LessonStatus.planned,
      reflectionNote: 'Prepared excerpt cards from term reader.',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
      weekNumber: 'Week 1',
      periodsAllocated: 1,
      learningResources: ['LR-TXT', 'LR-CRD'],
      assessmentMethods: ['WRT', 'RUB'],
      assessmentActivity: 'Claim paragraph draft with two inline quotes',
      updatedBy: 'David Kamau',
      updatedAt: '2026-11-25T14:15:00',
    ),
    LessonPlanEntity(
      id: 'lp_05',
      teacherId: 'tch_david',
      classroomId: 'cls_6b',
      subjectId: 'sub_math',
      strandId: 'str_m2',
      substrandId: 'sub_m2_1',
      title: 'Ratio Floorplan Modeling Lab',
      scheduledDate: '2026-11-28',
      lessonsDelivered: 0,
      status: LessonStatus.planned,
      reflectionNote: 'Ready in registry to assign onto Grade 6B or Weekend Clinic timetable.',
      academicYear: '2026',
      gradeLevel: 'Grade 6',
      weekNumber: 'Week 1',
      periodsAllocated: 2,
      learningResources: ['LR-WKB', 'LR-MAN', 'LR-RTO'],
      assessmentMethods: ['PRJ', 'RUB'],
      assessmentActivity: 'Floorplan scale measurement rubric check',
      updatedBy: 'David Kamau',
      updatedAt: '2026-11-25T15:00:00',
    ),
  ],
  timetableSlots: const [
    TimetableSlotEntity(
      id: 'slot_mon_1',
      classroomId: 'cls_5a',
      subjectId: 'sub_math',
      teacherId: 'tch_amara',
      day: 'Mon',
      period: 1,
      timeRange: '08:00 - 08:45',
      room: 'B2-04',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
    ),
    TimetableSlotEntity(
      id: 'slot_mon_2',
      classroomId: 'cls_5a',
      subjectId: 'sub_sci',
      teacherId: 'tch_amara',
      day: 'Mon',
      period: 2,
      timeRange: '08:50 - 09:35',
      room: 'Lab 1',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
    ),
    TimetableSlotEntity(
      id: 'slot_tue_1',
      classroomId: 'cls_5a',
      subjectId: 'sub_eng',
      teacherId: 'tch_david',
      day: 'Tue',
      period: 1,
      timeRange: '08:00 - 08:45',
      room: 'B2-04',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
    ),
    TimetableSlotEntity(
      id: 'slot_wed_1',
      classroomId: 'cls_5a',
      subjectId: 'sub_math',
      teacherId: 'tch_amara',
      day: 'Wed',
      period: 1,
      timeRange: '08:00 - 08:45',
      room: 'B2-04',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
    ),
    TimetableSlotEntity(
      id: 'slot_thu_2',
      classroomId: 'cls_5a',
      subjectId: 'sub_sci',
      teacherId: 'tch_amara',
      day: 'Thu',
      period: 2,
      timeRange: '08:50 - 09:35',
      room: 'Lab 1',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
    ),
    TimetableSlotEntity(
      id: 'slot_fri_1',
      classroomId: 'cls_5a',
      subjectId: 'sub_math',
      teacherId: 'tch_david',
      day: 'Fri',
      period: 1,
      timeRange: '08:00 - 08:45',
      room: 'B2-04',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
    ),
  ],
  attendanceRecords: const [
    AttendanceRecordEntity(
      id: 'att_01',
      learnerId: 'lrn_01',
      classroomId: 'cls_5a',
      teacherId: 'tch_amara',
      date: '2026-11-25',
      status: AttendanceStatus.present,
      remark: 'Arrived 07:45 AM.',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
      customFields: {'uniform_compliant': true},
    ),
    AttendanceRecordEntity(
      id: 'att_02',
      learnerId: 'lrn_01',
      classroomId: 'cls_5a',
      teacherId: 'tch_amara',
      date: '2025-09-08',
      status: AttendanceStatus.present,
      remark: 'First full week orientation.',
      academicYear: '2025',
      gradeLevel: 'Grade 5',
      customFields: {'uniform_compliant': true},
    ),
    AttendanceRecordEntity(
      id: 'att_03',
      learnerId: 'lrn_02',
      classroomId: 'cls_5a',
      teacherId: 'tch_amara',
      date: '2026-11-25',
      status: AttendanceStatus.late,
      remark: 'Bus route delay (10 mins).',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
      customFields: {'uniform_compliant': true},
    ),
    AttendanceRecordEntity(
      id: 'att_04',
      learnerId: 'lrn_03',
      classroomId: 'cls_5a',
      teacherId: 'tch_amara',
      date: '2026-11-25',
      status: AttendanceStatus.present,
      remark: '',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
      customFields: {'uniform_compliant': false},
    ),
  ],
  schoolEvents: const [
    SchoolEventEntity(
      id: 'evt_2027_01',
      date: '2027-01-12',
      title: '2027 Term 1 Opening Assembly & Staffing Readiness',
      description: 'Opening assembly, scheme verification, and classroom orientation.',
      kind: 'event',
      academicYear: '2027',
    ),
    SchoolEventEntity(
      id: 'evt_2027_02',
      date: '2027-02-05',
      title: 'Grade 5 Parent-Teacher Curriculum Briefing',
      description: 'Overview of 2027 Term 1 CBE strands and homework routines.',
      kind: 'meeting',
      classroomId: 'cls_5a',
      academicYear: '2027',
      gradeLevel: 'Grade 5',
    ),
    SchoolEventEntity(
      id: 'evt_01',
      date: '2026-11-28',
      title: 'National Science & Innovation Fair',
      description: 'Exhibition of Grade 5 & 6 project prototypes and lab reports.',
      kind: 'event',
      academicYear: '2026',
    ),
    SchoolEventEntity(
      id: 'evt_02',
      date: '2026-12-01',
      title: 'World AIDS Awareness Assembly',
      description: 'Morning school assembly and civic awareness session.',
      kind: 'holiday',
      academicYear: '2026',
    ),
    SchoolEventEntity(
      id: 'evt_03',
      date: '2026-12-05',
      title: 'Term 1 Final Assessments Begin',
      description: 'Scheduled mastery assessments across Mathematics and Science.',
      kind: 'exam',
      academicYear: '2026',
    ),
    SchoolEventEntity(
      id: 'evt_04',
      date: '2026-12-12',
      title: 'Jamhuri Day National Holiday',
      description: 'National public holiday celebrating republic day.',
      kind: 'holiday',
      academicYear: '2026',
    ),
    SchoolEventEntity(
      id: 'evt_05',
      date: '2026-12-18',
      title: 'Closing Day & Report Card Distribution',
      description: 'End of term ceremony, portfolio handover, and vacation kickoff.',
      kind: 'event',
      academicYear: '2026',
    ),
  ],
  auditLogs: const [
    AuditLogEntry(
      id: 'aud_2027_01',
      timestamp: '2027-01-08T09:15:00',
      actorId: 'demo_admin',
      actorName: 'Default Admin',
      actorRole: 'admin',
      action: 'created',
      entityType: 'academic_year',
      entityId: '2027',
      targetLabel: 'Academic Year 2027 Rollover Plan',
      detail: 'Initialized 2027 planning partition with Grade 5 and Grade 6 scheme templates',
      academicYear: '2027',
      gradeLevel: 'Grade 5',
      classroomId: 'cls_5a',
    ),
    AuditLogEntry(
      id: 'aud_2027_02',
      timestamp: '2027-01-09T10:30:00',
      actorId: 'tch_amara',
      actorName: 'Amara Okafor',
      actorRole: 'teacher',
      action: 'created',
      entityType: 'scheme_strand',
      entityId: 'str_m2_g5',
      targetLabel: 'STR-M2: Whole Numbers, Place Value & Fraction Bridge',
      detail: 'Registered Grade 5 Mathematics strand in Schemes of Work',
      academicYear: '2027',
      gradeLevel: 'Grade 5',
      classroomId: 'cls_5a',
      teacherId: 'tch_amara',
    ),
    AuditLogEntry(
      id: 'aud_01',
      timestamp: '2026-11-26T08:50:00',
      actorId: 'tch_amara',
      actorName: 'Amara Okafor',
      actorRole: 'teacher',
      action: 'updated',
      entityType: 'lesson_plan',
      entityId: 'lp_02',
      targetLabel: 'Bar Models for Two-Quantity Ratios',
      detail: 'Marked In Progress (1 period delivered) in Grade 5A — Acacia',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
      classroomId: 'cls_5a',
      teacherId: 'tch_amara',
    ),
    AuditLogEntry(
      id: 'aud_02',
      timestamp: '2026-11-25T16:40:00',
      actorId: 'demo_parent',
      actorName: 'Grace Mwangi',
      actorRole: 'parent',
      action: 'signed',
      entityType: 'diary_entry',
      entityId: 'dry_01',
      targetLabel: 'Zuri Mwangi · Diary 2026-11-25',
      detail: 'Parent acknowledged Fraction Equivalence homework entry',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
      classroomId: 'cls_5a',
      learnerId: 'lrn_01',
    ),
    AuditLogEntry(
      id: 'aud_03',
      timestamp: '2026-11-25T08:15:00',
      actorId: 'tch_amara',
      actorName: 'Amara Okafor',
      actorRole: 'teacher',
      action: 'recorded',
      entityType: 'attendance_record',
      entityId: 'att_03',
      targetLabel: 'Liam Mensah · Morning Register',
      detail: 'Logged Late status (Bus route delay, Uniform Compliant)',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
      classroomId: 'cls_5a',
      teacherId: 'tch_amara',
      learnerId: 'lrn_02',
    ),
    AuditLogEntry(
      id: 'aud_04',
      timestamp: '2026-11-24T14:20:00',
      actorId: 'tch_david',
      actorName: 'David Kamau',
      actorRole: 'teacher',
      action: 'recorded',
      entityType: 'assessment_entry',
      entityId: 'ass_06',
      targetLabel: 'Maya Mwangi · English Literacy',
      detail: 'Recorded Exceeding (90%) in Substrand 3.1',
      academicYear: '2026',
      gradeLevel: 'Grade 6',
      classroomId: 'cls_6b',
      teacherId: 'tch_david',
      learnerId: 'lrn_04',
    ),
    AuditLogEntry(
      id: 'aud_05',
      timestamp: '2026-11-24T09:42:00',
      actorId: 'tch_amara',
      actorName: 'Amara Okafor',
      actorRole: 'teacher',
      action: 'taught',
      entityType: 'lesson_plan',
      entityId: 'lp_03',
      targetLabel: 'Starch Test Lab Investigation',
      detail: 'Marked Taught (3 periods delivered) in Grade 5A — Acacia',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
      classroomId: 'cls_5a',
      teacherId: 'tch_amara',
    ),
    AuditLogEntry(
      id: 'aud_06',
      timestamp: '2026-11-24T08:50:00',
      actorId: 'tch_amara',
      actorName: 'Amara Okafor',
      actorRole: 'teacher',
      action: 'taught',
      entityType: 'lesson_plan',
      entityId: 'lp_01',
      targetLabel: 'Fraction Walls & Tenths Number Lines',
      detail: 'Marked Taught (4 periods delivered) in Grade 5A — Acacia',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
      classroomId: 'cls_5a',
      teacherId: 'tch_amara',
    ),
    AuditLogEntry(
      id: 'aud_07',
      timestamp: '2026-09-01T08:05:00',
      actorId: 'demo_admin',
      actorName: 'Default Admin',
      actorRole: 'admin',
      action: 'assigned',
      entityType: 'classroom',
      entityId: 'cls_6b',
      targetLabel: 'Grade 6B — Baobab',
      detail: 'Assigned David Kamau as Class Teacher for Room B2-08',
      academicYear: '2026',
      gradeLevel: 'Grade 6',
      classroomId: 'cls_6b',
      teacherId: 'tch_david',
    ),
    AuditLogEntry(
      id: 'aud_08',
      timestamp: '2026-09-01T08:00:00',
      actorId: 'demo_admin',
      actorName: 'Default Admin',
      actorRole: 'admin',
      action: 'assigned',
      entityType: 'classroom',
      entityId: 'cls_5a',
      targetLabel: 'Grade 5A — Acacia',
      detail: 'Assigned Amara Okafor as Class Teacher for Room B2-04',
      academicYear: '2026',
      gradeLevel: 'Grade 5',
      classroomId: 'cls_5a',
      teacherId: 'tch_amara',
    ),
    AuditLogEntry(
      id: 'aud_2025_01',
      timestamp: '2025-11-18T11:20:00',
      actorId: 'tch_amara',
      actorName: 'Amara Okafor',
      actorRole: 'teacher',
      action: 'recorded',
      entityType: 'assessment_entry',
      entityId: 'ass_03',
      targetLabel: 'Zuri Mwangi · Mathematics Baseline',
      detail: 'Recorded 2025 Year-entry fraction baseline (Meeting · 78%)',
      academicYear: '2025',
      gradeLevel: 'Grade 5',
      classroomId: 'cls_5a',
      teacherId: 'tch_amara',
      learnerId: 'lrn_01',
    ),
  ],
);
