import 'package:schola_ecs/features/schemes/domain/scheme_nodes.dart';

import '../../../core/ecs/ecs_seed_data.dart';
import '../../../core/ecs/school_entity.dart';
import '../../lesson_plans/domain/lesson_plan.dart';
import 'assessment_entry.dart';

class LearnerCbeSubstrandBreakdown {
  const LearnerCbeSubstrandBreakdown({
    required this.substrandId,
    required this.substrandCode,
    required this.substrandTitle,
    required this.learningOutcome,
    required this.targetLessons,
    this.assessment,
    this.indicators = const [],
    this.coreCompetencies = const [],
    this.coreValues = const [],
    this.assessmentMethods = const [],
    this.suggestedEvidence = '',
    this.rubrics = const {},
  });

  final String substrandId;
  final String substrandCode;
  final String substrandTitle;
  final String learningOutcome;
  final int targetLessons;
  final AssessmentEntryEntity? assessment;
  final List<String> indicators;
  final List<String> coreCompetencies;
  final List<String> coreValues;
  final List<String> assessmentMethods;
  final String suggestedEvidence;
  final Map<String, String> rubrics;

  String? rubricFor(String shortCode) {
    final normalized = shortCode.trim().toUpperCase();
    final direct = (rubrics[normalized] ?? rubrics[shortCode])?.trim();
    if (direct != null && direct.isNotEmpty) return direct;
    for (final entry in rubrics.entries) {
      if (entry.key.trim().toUpperCase() == normalized) {
        final val = entry.value.trim();
        if (val.isNotEmpty) return val;
      }
    }
    return null;
  }

  String? resolvedRubricFor(
    String shortCode,
    List<RubricDescriptorEntity> catalog,
  ) {
    return resolveRubricDescription(
      rubricFor(shortCode),
      catalog,
      RubricLevel.fromKey(shortCode),
    );
  }
}

class LearnerCbeStrandBreakdown {
  const LearnerCbeStrandBreakdown({
    required this.strandId,
    required this.strandCode,
    required this.strandTitle,
    required this.term,
    required this.substrands,
  });

  final String strandId;
  final String strandCode;
  final String strandTitle;
  final String term;
  final List<LearnerCbeSubstrandBreakdown> substrands;
}

class LearnerCbeSubjectBreakdown {
  const LearnerCbeSubjectBreakdown({
    required this.subjectId,
    required this.subjectName,
    required this.subjectCode,
    required this.strands,
    required this.assessedCount,
    required this.totalSubstrands,
    required this.exceedingCount,
    required this.meetingCount,
    required this.approachingCount,
    required this.developingCount,
    required this.averageScore,
  });

  final String subjectId;
  final String subjectName;
  final String subjectCode;
  final List<LearnerCbeStrandBreakdown> strands;
  final int assessedCount;
  final int totalSubstrands;
  final int exceedingCount;
  final int meetingCount;
  final int approachingCount;
  final int developingCount;
  final int averageScore;
}

class LearnerCbeReport {
  const LearnerCbeReport({
    required this.learnerId,
    required this.learnerName,
    required this.admissionNo,
    required this.classroomName,
    required this.totalSubstrands,
    required this.assessedCount,
    required this.exceedingCount,
    required this.meetingCount,
    required this.approachingCount,
    required this.developingCount,
    required this.proficientRate,
    required this.overallAverageScore,
    required this.subjects,
  });

  final String learnerId;
  final String learnerName;
  final String admissionNo;
  final String classroomName;
  final int totalSubstrands;
  final int assessedCount;
  final int exceedingCount;
  final int meetingCount;
  final int approachingCount;
  final int developingCount;
  final int proficientRate;
  final int overallAverageScore;
  final List<LearnerCbeSubjectBreakdown> subjects;
}

LearnerCbeReport? buildLearnerCbeReport(
  SchoolEcsState state,
  String learnerId, {
  Set<String>? allowedSubjectIds,
}) {
  final learner = state.findAnyLearnerById(learnerId);
  if (learner == null) {
    return null;
  }

  final classroom = state.classrooms
      .where((c) => c.id == learner.classroomId)
      .firstOrNull;
  final classroomName = classroom?.name ?? 'Unassigned';
  final learnerAssessments = state.activeYearAssessments
      .where(
        (a) =>
            a.learnerId == learnerId &&
            (allowedSubjectIds == null ||
                allowedSubjectIds.contains(a.subjectId)),
      )
      .toList();

  final visibleSubjects = allowedSubjectIds == null
      ? state.subjects
      : state.subjects.where((s) => allowedSubjectIds.contains(s.id)).toList();

  final subjectBreakdowns = visibleSubjects.map((subj) {
    final classStrands = classroom == null
        ? const <SchemeStrandEntity>[]
        : state.activeYearStrands
              .where(
                (st) =>
                    st.subjectId == subj.id &&
                    st.appliesToClassroom(
                      classroom,
                      allClassrooms: state.classrooms,
                    ),
              )
              .toList();
    final strands = classStrands.isNotEmpty
        ? classStrands
        : state.activeYearStrands
              .where((st) => st.subjectId == subj.id)
              .toList();

    var subjAssessed = 0;
    var subjTotalSubstrands = 0;
    var subjExceeding = 0;
    var subjMeeting = 0;
    var subjApproaching = 0;
    var subjDeveloping = 0;
    var totalScoreSum = 0;

    final strandBreakdowns = strands.map((st) {
      final substrands = state.activeYearSubstrands
          .where((sub) => sub.strandId == st.id)
          .toList();
      subjTotalSubstrands += substrands.length;

      final subBreakdowns = substrands.map((sub) {
        final assessment = learnerAssessments
            .where((a) => a.substrandId == sub.id)
            .firstOrNull;
        if (assessment != null) {
          subjAssessed += 1;
          totalScoreSum += assessment.scorePercent;
          switch (assessment.mastery) {
            case MasteryLevel.exceeding:
              subjExceeding += 1;
            case MasteryLevel.meeting:
              subjMeeting += 1;
            case MasteryLevel.approaching:
              subjApproaching += 1;
            case MasteryLevel.developing:
              subjDeveloping += 1;
          }
        }
        final resolvedRubrics = <String, String>{};
        for (final key in sub.rubrics.keys) {
          final desc = sub.resolvedRubricFor(key, state.rubricDescriptors);
          if (desc != null && desc.isNotEmpty) {
            resolvedRubrics[key.trim().toUpperCase()] = desc;
          }
        }
        return LearnerCbeSubstrandBreakdown(
          substrandId: sub.id,
          substrandCode: sub.code,
          substrandTitle: sub.title,
          learningOutcome: sub.learningOutcome,
          targetLessons: sub.targetLessons,
          assessment: assessment,
          indicators: sub.indicators,
          coreCompetencies: sub.coreCompetencies,
          coreValues: sub.coreValues,
          assessmentMethods: sub.assessmentMethods,
          suggestedEvidence: sub.suggestedEvidence,
          rubrics: resolvedRubrics,
        );
      }).toList();

      return LearnerCbeStrandBreakdown(
        strandId: st.id,
        strandCode: st.code,
        strandTitle: st.title,
        term: st.term,
        substrands: subBreakdowns,
      );
    }).toList();

    final averageScore = subjAssessed > 0
        ? (totalScoreSum / subjAssessed).round()
        : 0;

    return LearnerCbeSubjectBreakdown(
      subjectId: subj.id,
      subjectName: subj.name,
      subjectCode: subj.code,
      strands: strandBreakdowns,
      assessedCount: subjAssessed,
      totalSubstrands: subjTotalSubstrands,
      exceedingCount: subjExceeding,
      meetingCount: subjMeeting,
      approachingCount: subjApproaching,
      developingCount: subjDeveloping,
      averageScore: averageScore,
    );
  }).toList();

  final totalSubstrands = subjectBreakdowns.fold<int>(
    0,
    (sum, s) => sum + s.totalSubstrands,
  );
  final assessedCount = subjectBreakdowns.fold<int>(
    0,
    (sum, s) => sum + s.assessedCount,
  );
  final exceedingCount = subjectBreakdowns.fold<int>(
    0,
    (sum, s) => sum + s.exceedingCount,
  );
  final meetingCount = subjectBreakdowns.fold<int>(
    0,
    (sum, s) => sum + s.meetingCount,
  );
  final approachingCount = subjectBreakdowns.fold<int>(
    0,
    (sum, s) => sum + s.approachingCount,
  );
  final developingCount = subjectBreakdowns.fold<int>(
    0,
    (sum, s) => sum + s.developingCount,
  );

  final totalScoreAll = learnerAssessments.fold<int>(
    0,
    (sum, a) => sum + a.scorePercent,
  );
  final overallAverageScore = learnerAssessments.isNotEmpty
      ? (totalScoreAll / learnerAssessments.length).round()
      : 0;

  final proficientCount = exceedingCount + meetingCount;
  final proficientRate = assessedCount > 0
      ? ((proficientCount / assessedCount) * 100).round()
      : 0;

  return LearnerCbeReport(
    learnerId: learner.id,
    learnerName: learner.name,
    admissionNo: learner.admissionNo,
    classroomName: classroomName,
    totalSubstrands: totalSubstrands,
    assessedCount: assessedCount,
    exceedingCount: exceedingCount,
    meetingCount: meetingCount,
    approachingCount: approachingCount,
    developingCount: developingCount,
    proficientRate: proficientRate,
    overallAverageScore: overallAverageScore,
    subjects: subjectBreakdowns,
  );
}

enum SubstrandAuditStatus {
  fullyAssessed,
  partiallyAssessed,
  needsAssessment,
  notTaught,
}

class SchemeSubstrandAuditItem {
  const SchemeSubstrandAuditItem({
    required this.substrandId,
    required this.substrandCode,
    required this.substrandTitle,
    required this.learningOutcome,
    required this.strandId,
    required this.strandTitle,
    required this.strandCode,
    required this.taughtLessons,
    required this.assessedLearnersCount,
    required this.totalClassLearners,
    required this.status,
  });

  final String substrandId;
  final String substrandCode;
  final String substrandTitle;
  final String learningOutcome;
  final String strandId;
  final String strandTitle;
  final String strandCode;
  final int taughtLessons;
  final int assessedLearnersCount;
  final int totalClassLearners;
  final SubstrandAuditStatus status;
}

List<SchemeSubstrandAuditItem> buildSchemeAssessmentAudit(
  SchoolEcsState state,
  String classroomId,
  String subjectId,
) {
  final learners = state.activeLearners
      .where((l) => l.classroomId == classroomId)
      .toList();
  final totalLearners = learners.length;
  final learnerIds = learners.map((l) => l.id).toSet();

  final classroom = state.classrooms
      .where((c) => c.id == classroomId)
      .firstOrNull;
  final classStrands = classroom == null
      ? const <SchemeStrandEntity>[]
      : state.activeYearStrands
            .where(
              (st) =>
                  st.subjectId == subjectId &&
                  st.appliesToClassroom(
                    classroom,
                    allClassrooms: state.classrooms,
                  ),
            )
            .toList();
  final strands = classStrands.isNotEmpty
      ? classStrands
      : state.activeYearStrands
            .where((st) => st.subjectId == subjectId)
            .toList();

  final results = <SchemeSubstrandAuditItem>[];

  for (final strand in strands) {
    final substrands = state.activeYearSubstrands
        .where((sub) => sub.strandId == strand.id)
        .toList();
    for (final sub in substrands) {
      final taughtLessons = state.activeYearLessonPlans
          .where(
            (lp) =>
                lp.classroomId == classroomId &&
                lp.substrandId == sub.id &&
                lp.status == LessonStatus.taught,
          )
          .length;

      final assessedLearnersCount = state.activeYearAssessments
          .where(
            (a) => a.substrandId == sub.id && learnerIds.contains(a.learnerId),
          )
          .length;

      var status = SubstrandAuditStatus.notTaught;
      if (taughtLessons > 0) {
        if (assessedLearnersCount >= totalLearners && totalLearners > 0) {
          status = SubstrandAuditStatus.fullyAssessed;
        } else if (assessedLearnersCount > 0) {
          status = SubstrandAuditStatus.partiallyAssessed;
        } else {
          status = SubstrandAuditStatus.needsAssessment;
        }
      } else if (assessedLearnersCount > 0) {
        status = assessedLearnersCount >= totalLearners
            ? SubstrandAuditStatus.fullyAssessed
            : SubstrandAuditStatus.partiallyAssessed;
      }

      results.add(
        SchemeSubstrandAuditItem(
          substrandId: sub.id,
          substrandCode: sub.code,
          substrandTitle: sub.title,
          learningOutcome: sub.learningOutcome,
          strandId: strand.id,
          strandTitle: strand.title,
          strandCode: strand.code,
          taughtLessons: taughtLessons,
          assessedLearnersCount: assessedLearnersCount,
          totalClassLearners: totalLearners,
          status: status,
        ),
      );
    }
  }

  return results;
}
