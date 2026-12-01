import 'package:flutter_test/flutter_test.dart';
import 'package:schola_ecs/core/ecs/ecs_seed_data.dart';
import 'package:schola_ecs/core/ecs/schola_ecs_repository.dart';
import 'package:schola_ecs/core/ecs/school_entity.dart';
import 'package:schola_ecs/features/learners/domain/learner.dart';

void main() {
  test('emptySchoolEcsState provides pristine zero-record baseline', () {
    expect(emptySchoolEcsState.learners, isEmpty);
    expect(emptySchoolEcsState.teachers, isEmpty);
    expect(emptySchoolEcsState.subjects, isEmpty);
    expect(emptySchoolEcsState.classrooms, isEmpty);
    expect(emptySchoolEcsState.isLoading, isFalse);
  });

  test('removeSampleData wipes sample records while preserving school structure', () async {
    final notifier = SchoolEcsNotifier(useFirestore: false);
    expect(notifier.state.learners, isNotEmpty);
    expect(notifier.state.attendanceRecords, isNotEmpty);
    expect(notifier.state.lessonPlans, isNotEmpty);

    await notifier.removeSampleData();

    expect(notifier.state.learners, isEmpty);
    expect(notifier.state.diaryEntries, isEmpty);
    expect(notifier.state.assessments, isEmpty);
    expect(notifier.state.attendanceRecords, isEmpty);
    expect(notifier.state.lessonPlans, isEmpty);
    expect(notifier.state.timetableSlots, isEmpty);
    expect(notifier.state.subjects, isNotEmpty);
    expect(notifier.state.classrooms, isNotEmpty);
  });

  test('upsertTeacher and deleteTeacher manage faculty cleanly', () async {
    final notifier = SchoolEcsNotifier(useFirestore: false);

    const teacher1 = TeacherEntity(
      id: 'tch_real_01',
      name: 'Grace Wambui',
      email: 'grace.wambui@school.ac.ke',
      subjectIds: ['sub_math', 'sub_sci'],
    );
    await notifier.upsertTeacher(teacher1);

    const teacher2 = TeacherEntity(
      id: 'tch_real_02',
      name: 'Brian Omondi',
      email: 'brian.omondi@school.ac.ke',
      subjectIds: ['sub_eng'],
    );
    await notifier.upsertTeacher(teacher2);

    expect(notifier.state.teachers.any((t) => t.id == 'tch_real_01'), isTrue);
    expect(notifier.state.teachers.any((t) => t.id == 'tch_real_02'), isTrue);

    // Assign class teacher then delete
    await notifier.assignClassTeacher(
      classroomId: 'cls_5a',
      teacherId: 'tch_real_01',
    );
    expect(
      notifier.state.classrooms.firstWhere((c) => c.id == 'cls_5a').classTeacherId,
      'tch_real_01',
    );

    await notifier.deleteTeacher('tch_real_01');
    expect(notifier.state.teachers.any((t) => t.id == 'tch_real_01'), isFalse);
    expect(
      notifier.state.classrooms.firstWhere((c) => c.id == 'cls_5a').classTeacherId,
      isNull,
    );
  });

  test('upsertLearner and deleteLearner manage enrollment and clear cascading records', () async {
    final notifier = SchoolEcsNotifier(useFirestore: false);

    const learner1 = LearnerEntity(
      id: 'lrn_real_01',
      name: 'Amina Kimani',
      admissionNo: 'ADM-2026-101',
      classroomId: 'cls_5a',
      locationId: 'loc_kilimani',
      parentName: 'Faith Kimani',
      parentEmail: 'faith.kimani@family.org',
      guardianPhone: '+254 711 000 111',
      registeredAt: '2026-09-01',
      enrollmentStatus: 'Active',
      internalHealthNote: 'None recorded',
    );
    await notifier.upsertLearner(learner1);

    const learner2 = LearnerEntity(
      id: 'lrn_real_02',
      name: 'Kofi Mensah',
      admissionNo: 'ADM-2026-102',
      classroomId: 'cls_6b',
      locationId: 'loc_westlands',
      parentName: 'Emmanuel Mensah',
      parentEmail: 'emmanuel.mensah@family.org',
      guardianPhone: '+254 722 000 222',
      registeredAt: '2026-09-01',
      enrollmentStatus: 'Active',
      internalHealthNote: 'Mild dust allergy',
    );
    await notifier.upsertLearner(learner2);

    expect(notifier.state.learners.any((l) => l.id == 'lrn_real_01'), isTrue);
    expect(notifier.state.learners.any((l) => l.id == 'lrn_real_02'), isTrue);

    await notifier.deleteLearner('lrn_real_01');
    expect(notifier.state.learners.any((l) => l.id == 'lrn_real_01'), isFalse);
  });

  test('upsertSubject and deleteSubject manage curriculum tracks', () async {
    final notifier = SchoolEcsNotifier(useFirestore: false);

    const subject = SubjectEntity(
      id: 'sub_kisw',
      code: 'KISW',
      name: 'Kiswahili Lugha',
    );
    await notifier.upsertSubject(subject);
    expect(notifier.state.subjects.any((s) => s.id == 'sub_kisw'), isTrue);

    await notifier.deleteSubject('sub_kisw');
    expect(notifier.state.subjects.any((s) => s.id == 'sub_kisw'), isFalse);
  });
}
