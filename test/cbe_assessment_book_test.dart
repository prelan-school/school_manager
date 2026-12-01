import 'package:flutter_test/flutter_test.dart';
import 'package:schola_ecs/core/ecs/schola_ecs_repository.dart';
import 'package:schola_ecs/features/assessment_books/domain/assessment_entry.dart';
import 'package:schola_ecs/features/assessment_books/domain/cbe_assessment_book_system.dart';

void main() {
  test('quickRateAssessment creates and updates CBE assessment without duplicating', () async {
    final notifier = SchoolEcsNotifier(useFirestore: false);
    final learner = notifier.state.learners.first;
    final substrand = notifier.state.substrands.first;
    final teacher = notifier.state.teachers.first;

    final created = await notifier.quickRateAssessment(
      learnerId: learner.id,
      substrandId: substrand.id,
      teacherId: teacher.id,
      mastery: MasteryLevel.exceeding,
      scorePercent: 92,
      assessmentType: AssessmentType.formative,
      performanceComment: 'Outstanding work.',
    );

    expect(created, isNotNull);
    expect(created!.mastery, MasteryLevel.exceeding);
    expect(created.scorePercent, 92);
    expect(created.assessmentType, AssessmentType.formative);

    final updated = await notifier.quickRateAssessment(
      learnerId: learner.id,
      substrandId: substrand.id,
      teacherId: teacher.id,
      mastery: MasteryLevel.meeting,
      scorePercent: 78,
      assessmentType: AssessmentType.summative,
    );

    expect(updated, isNotNull);
    expect(updated!.id, created.id);
    expect(updated.mastery, MasteryLevel.meeting);
    expect(updated.scorePercent, 78);
    expect(updated.assessmentType, AssessmentType.summative);
  });

  test('batchRateAssessments, buildLearnerCbeReport, buildSchemeAssessmentAudit, and deleteAssessmentEntry work together', () async {
    final notifier = SchoolEcsNotifier(useFirestore: false);
    final learner = notifier.state.learners.first;
    final substrand = notifier.state.substrands.first;
    final teacher = notifier.state.teachers.first;

    final ratedCount = await notifier.batchRateAssessments(
      classroomId: learner.classroomId,
      substrandId: substrand.id,
      teacherId: teacher.id,
      mastery: MasteryLevel.meeting,
      assessmentType: AssessmentType.formative,
    );

    expect(ratedCount, greaterThan(0));

    final classLearners = notifier.state.learners
        .where((l) => l.classroomId == learner.classroomId && l.enrollmentStatus != 'Alumni')
        .toList();
    expect(ratedCount, classLearners.length);

    final report = buildLearnerCbeReport(notifier.state, learner.id);
    expect(report, isNotNull);
    expect(report!.learnerId, learner.id);
    expect(report.totalSubstrands, greaterThan(0));
    expect(report.assessedCount, greaterThanOrEqualTo(1));

    final audit = buildSchemeAssessmentAudit(
      notifier.state,
      learner.classroomId,
      substrand.subjectId,
    );
    expect(audit, isNotEmpty);
    final targetAudit = audit.firstWhere((item) => item.substrandId == substrand.id);
    expect(targetAudit.assessedLearnersCount, classLearners.length);
    expect(targetAudit.status, SubstrandAuditStatus.fullyAssessed);

    final toDelete = notifier.state.assessments.first;
    final deleted = await notifier.deleteAssessmentEntry(toDelete.id);
    expect(deleted, isTrue);
    expect(notifier.state.assessments.any((a) => a.id == toDelete.id), isFalse);
  });
}
