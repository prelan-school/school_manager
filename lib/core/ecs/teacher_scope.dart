import '../../features/assessment_books/domain/assessment_entry.dart';
import '../../features/auth/domain/auth_user.dart';
import '../../features/class_register/domain/attendance_record.dart';
import '../../features/learners/domain/learner.dart';
import '../../features/lesson_plans/domain/lesson_plan.dart';
import '../../features/schemes/domain/scheme_nodes.dart';
import '../../features/school_diary/domain/diary_entry.dart';
import '../../features/timetable/domain/timetable_slot.dart';
import 'ecs_seed_data.dart';
import 'school_entity.dart';

/// Strict role-based scope for the Teacher portal.
/// Resolves the signed-in teacher without falling back to unrelated staff
/// profiles and narrows classrooms, learners, subjects, schemes, diaries,
/// assessments, and timetable data strictly to that teacher's remit.
class TeacherScope {
  const TeacherScope({
    required this.isTeacher,
    required this.teacher,
    required this.teacherIds,
    required this.homeroomClassrooms,
    required this.homeroomClassroomIds,
    required this.assignedSubjects,
    required this.assignedSubjectIds,
    required this.timetableSlots,
    required this.timetableClassroomIds,
  });

  final bool isTeacher;
  final TeacherEntity? teacher;
  final Set<String> teacherIds;
  final List<ClassroomEntity> homeroomClassrooms;
  final Set<String> homeroomClassroomIds;
  final List<SubjectEntity> assignedSubjects;
  final Set<String> assignedSubjectIds;
  final List<TimetableSlotEntity> timetableSlots;
  final Set<String> timetableClassroomIds;

  String? get resolvedTeacherId =>
      teacher?.id ?? (teacherIds.isNotEmpty ? teacherIds.first : null);

  bool get hasTeacherProfile =>
      resolvedTeacherId != null && resolvedTeacherId!.isNotEmpty;

  factory TeacherScope.resolve(
    SchoolEcsState ecs, {
    required PortalRole role,
    AuthUser? user,
  }) {
    if (role != PortalRole.teacher) {
      return TeacherScope(
        isTeacher: false,
        teacher: null,
        teacherIds: const {},
        homeroomClassrooms: sortClassroomsByGrade(ecs.classrooms),
        homeroomClassroomIds: ecs.classrooms.map((c) => c.id).toSet(),
        assignedSubjects: ecs.subjects,
        assignedSubjectIds: ecs.subjects.map((s) => s.id).toSet(),
        timetableSlots: ecs.activeYearTimetableSlots,
        timetableClassroomIds:
            ecs.activeYearTimetableSlots.map((s) => s.classroomId).toSet(),
      );
    }

    TeacherEntity? matched;
    final cleanTid = (user?.teacherId ?? '').trim();
    if (cleanTid.isNotEmpty) {
      matched = ecs.teachers.where((t) => t.id == cleanTid).firstOrNull;
    }
    if (matched == null) {
      final cleanEmail = (user?.email ?? '').trim().toLowerCase();
      if (cleanEmail.isNotEmpty) {
        matched = ecs.teachers
            .where((t) => t.email.trim().toLowerCase() == cleanEmail)
            .firstOrNull;
      }
    }
    if (matched == null) {
      final cleanName = (user?.displayName ?? '').trim().toLowerCase();
      if (cleanName.isNotEmpty) {
        matched = ecs.teachers
            .where((t) => t.name.trim().toLowerCase() == cleanName)
            .firstOrNull;
      }
    }

    final ids = <String>{
      if (matched != null) matched.id,
      if (cleanTid.isNotEmpty) cleanTid,
    };

    final homerooms = sortClassroomsByGrade(
      ecs.classrooms
          .where(
            (c) =>
                c.classTeacherId != null && ids.contains(c.classTeacherId),
          )
          .toList(),
    );
    final homeroomIds = homerooms.map((c) => c.id).toSet();

    final subjectIds = matched?.subjectIds.toSet() ?? <String>{};
    final subjects =
        ecs.subjects.where((s) => subjectIds.contains(s.id)).toList();

    final slots = ecs.activeYearTimetableSlots
        .where((s) => s.isTeachingBlock && ids.any(s.involvesTeacher))
        .toList();
    final slotClassIds = slots.map((s) => s.classroomId).toSet();

    return TeacherScope(
      isTeacher: true,
      teacher: matched,
      teacherIds: ids,
      homeroomClassrooms: homerooms,
      homeroomClassroomIds: homeroomIds,
      assignedSubjects: subjects,
      assignedSubjectIds: subjectIds,
      timetableSlots: slots,
      timetableClassroomIds: slotClassIds,
    );
  }

  Set<String> get teachingClassroomIds =>
      {...homeroomClassroomIds, ...timetableClassroomIds};

  /// Streams where the teacher has homeroom pastoral duties (Register, Diary, Directory).
  List<ClassroomEntity> visibleClassrooms(SchoolEcsState ecs) =>
      isTeacher ? homeroomClassrooms : sortClassroomsByGrade(ecs.classrooms);

  /// Streams where the teacher either serves as homeroom teacher OR teaches
  /// on the timetable (Lesson Plans & Assessment Books).
  List<ClassroomEntity> visibleTeachingClassrooms(SchoolEcsState ecs) =>
      isTeacher
          ? sortClassroomsByGrade(
              ecs.classrooms
                  .where((c) => teachingClassroomIds.contains(c.id))
                  .toList(),
            )
          : sortClassroomsByGrade(ecs.classrooms);

  List<SubjectEntity> visibleSubjects(SchoolEcsState ecs) =>
      isTeacher ? assignedSubjects : ecs.subjects;

  List<TeacherEntity> visibleTeachers(SchoolEcsState ecs) =>
      isTeacher ? (teacher != null ? [teacher!] : const []) : ecs.teachers;

  /// Learners in the teacher's homeroom streams (pastoral scope).
  List<LearnerEntity> visibleLearners(List<LearnerEntity> learners) => isTeacher
      ? learners
          .where((l) => homeroomClassroomIds.contains(l.classroomId))
          .toList()
      : learners;

  /// Learners across all streams the teacher teaches (homeroom + timetable streams).
  List<LearnerEntity> visibleTeachingLearners(List<LearnerEntity> learners) =>
      isTeacher
          ? learners
              .where((l) => teachingClassroomIds.contains(l.classroomId))
              .toList()
          : learners;

  bool canViewClassroom(String? classroomId) =>
      !isTeacher ||
      (classroomId != null && homeroomClassroomIds.contains(classroomId));

  bool canTeachClassroom(String? classroomId) =>
      !isTeacher ||
      (classroomId != null && teachingClassroomIds.contains(classroomId));

  bool canViewSubject(String? subjectId) =>
      !isTeacher ||
      (subjectId != null && assignedSubjectIds.contains(subjectId));

  bool canViewLearner(LearnerEntity learner) =>
      !isTeacher || homeroomClassroomIds.contains(learner.classroomId);

  bool canTeachLearner(LearnerEntity learner) =>
      !isTeacher || teachingClassroomIds.contains(learner.classroomId);

  bool canViewSchemeStrand(SchemeStrandEntity strand) =>
      !isTeacher || assignedSubjectIds.contains(strand.subjectId);

  bool canViewSchemeSubstrand(SchemeSubstrandEntity substrand) =>
      !isTeacher || assignedSubjectIds.contains(substrand.subjectId);

  bool canViewLessonPlan(LessonPlanEntity plan) {
    if (!isTeacher) return true;
    if (!assignedSubjectIds.contains(plan.subjectId)) return false;
    return teacherIds.contains(plan.effectiveTeacherId) ||
        teacherIds.contains(plan.teacherId) ||
        teachingClassroomIds.contains(plan.classroomId);
  }

  bool canViewDiaryEntry(DiaryEntryEntity entry, SchoolEcsState ecs) {
    if (!isTeacher) return true;
    if (homeroomClassroomIds.contains(entry.classroomId)) return true;
    final learner = ecs.findAnyLearnerById(entry.learnerId);
    return learner != null && homeroomClassroomIds.contains(learner.classroomId);
  }

  bool canViewAssessment(AssessmentEntryEntity entry, SchoolEcsState ecs) {
    if (!isTeacher) return true;
    if (!assignedSubjectIds.contains(entry.subjectId)) return false;
    final learner = ecs.findAnyLearnerById(entry.learnerId);
    if (learner != null) {
      return teachingClassroomIds.contains(learner.classroomId);
    }
    return entry.classroomId != null &&
        teachingClassroomIds.contains(entry.classroomId);
  }

  bool canViewAttendance(AttendanceRecordEntity record) =>
      !isTeacher || homeroomClassroomIds.contains(record.classroomId);

  bool canViewTimetableSlot(TimetableSlotEntity slot) =>
      !isTeacher || teacherIds.any(slot.involvesTeacher);
}
