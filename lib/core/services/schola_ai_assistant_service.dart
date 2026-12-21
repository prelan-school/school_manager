import 'dart:convert';
import 'package:firebase_ai/firebase_ai.dart';
import 'package:firebase_core/firebase_core.dart';
import '../../features/assessment_books/domain/assessment_entry.dart';
import '../../features/schemes/domain/scheme_nodes.dart';
import '../../features/timetable/domain/timetable_slot.dart';
import '../ecs/admin_ai_insights.dart';
import '../ecs/ecs_seed_data.dart';
import '../ecs/school_entity.dart';
import 'admin_ai_service.dart';

class AiLessonPlanDraft {
  const AiLessonPlanDraft({
    required this.title,
    required this.specificLearningOutcomes,
    required this.keyInquiryQuestions,
    required this.learningExperiences,
    required this.assessmentActivity,
    required this.reflectionPrompt,
    required this.fromAiApi,
    this.fallbackReason,
  });

  final String title;
  final String specificLearningOutcomes;
  final List<String> keyInquiryQuestions;
  final String learningExperiences;
  final String assessmentActivity;
  final String reflectionPrompt;
  final bool fromAiApi;
  final String? fallbackReason;
}

class AiDiaryAssignmentDraft {
  const AiDiaryAssignmentDraft({
    required this.homeworkSummary,
    required this.cslActivity,
    required this.teacherNote,
    required this.fromAiApi,
    this.fallbackReason,
  });

  final String homeworkSummary;
  final String cslActivity;
  final String teacherNote;
  final bool fromAiApi;
  final String? fallbackReason;
}

class AiAssessmentCommentDraft {
  const AiAssessmentCommentDraft({
    required this.comment,
    required this.suggestedNextStep,
    required this.fromAiApi,
    this.fallbackReason,
  });

  final String comment;
  final String suggestedNextStep;
  final bool fromAiApi;
  final String? fallbackReason;
}

class AiActionTask {
  const AiActionTask({
    required this.id,
    required this.title,
    required this.ownerHint,
    required this.details,
    required this.severity,
    required this.targetRoute,
    this.completed = false,
  });

  final String id;
  final String title;
  final String ownerHint;
  final String details;
  final AdminInsightSeverity severity;
  final String targetRoute;
  final bool completed;

  AiActionTask copyWith({
    String? title,
    String? ownerHint,
    String? details,
    bool? completed,
  }) {
    return AiActionTask(
      id: id,
      title: title ?? this.title,
      ownerHint: ownerHint ?? this.ownerHint,
      details: details ?? this.details,
      severity: severity,
      targetRoute: targetRoute,
      completed: completed ?? this.completed,
    );
  }
}

class CoverCandidate {
  const CoverCandidate({
    required this.teacher,
    required this.teachesSameSubject,
    required this.dailyTeachingLoad,
  });

  final TeacherEntity teacher;
  final bool teachesSameSubject;
  final int dailyTeachingLoad;
}

class ScholaAiAssistantService {
  const ScholaAiAssistantService._();

  static final Schema _lessonDraftSchema = Schema.object(
    properties: {
      'title': Schema.string(
        description: 'Concise lesson focus title under 10 words.',
      ),
      'specificLearningOutcomes': Schema.string(
        description:
            'Clear measurable learner outcome starting with "By the end of the lesson, the learner should be able to...".',
      ),
      'keyInquiryQuestions': Schema.array(
        description: '2 to 3 focused inquiry questions.',
        items: Schema.string(),
      ),
      'learningExperiences': Schema.string(
        description:
            'Brief structured steps covering Introduction, Main Activity, and Conclusion.',
      ),
      'assessmentActivity': Schema.string(
        description:
            'Short practical check or assignment prompt to verify understanding.',
      ),
      'reflectionPrompt': Schema.string(
        description:
            'One short post-lesson reflection prompt for the teacher.',
      ),
    },
    optionalProperties: [],
  );

  static final Schema _diaryDraftSchema = Schema.object(
    properties: {
      'homeworkSummary': Schema.string(
        description:
            'Clear, age-appropriate homework or assignment task (1 to 2 sentences).',
      ),
      'cslActivity': Schema.string(
        description:
            'Optional short home or community-service learning prompt (1 sentence).',
      ),
      'teacherNote': Schema.string(
        description:
            'Polite, clear note to the parent/guardian explaining how to support the learner.',
      ),
    },
    optionalProperties: [],
  );

  static final Schema _assessmentCommentSchema = Schema.object(
    properties: {
      'comment': Schema.string(
        description:
            'Constructive, neutral CBE-aligned observation referencing mastery without inventing any learner name.',
      ),
      'suggestedNextStep': Schema.string(
        description:
            'One practical next step for class practice or parent reinforcement.',
      ),
    },
    optionalProperties: [],
  );

  static final Schema _refinedTasksSchema = Schema.object(
    properties: {
      'tasks': Schema.array(
        items: Schema.object(
          properties: {
            'id': Schema.string(description: 'Exact task id from the input list.'),
            'title': Schema.string(
              description: 'Action-verb task title under 10 words.',
            ),
            'ownerHint': Schema.string(
              description:
                  'Suggested role or owner (e.g. Class Teachers, Deputy Admin, Academic Lead).',
            ),
            'details': Schema.string(
              description:
                  'Concrete checklist step grounded only in the provided alert.',
            ),
          },
          optionalProperties: [],
        ),
      ),
    },
    optionalProperties: [],
  );

  static String _friendlyError(Object err) {
    final msg = err.toString().replaceFirst('Bad state: ', '').trim();
    if (msg.contains('App Check') || msg.contains('401')) {
      return 'Firebase App Check verification failed. Using local draft template instead.';
    }
    if (msg.isEmpty) {
      return 'Live AI is unavailable right now. Using local draft template instead.';
    }
    return msg;
  }

  static Future<AiLessonPlanDraft> draftLessonPlan({
    required String classroomName,
    required String gradeLevel,
    required String subjectName,
    required String strandTitle,
    required SchemeSubstrandEntity substrand,
    required String teacherFocus,
    int periodsAllocated = 1,
  }) async {
    final localFallback = _buildLocalLessonDraft(
      subjectName: subjectName,
      strandTitle: strandTitle,
      substrand: substrand,
      teacherFocus: teacherFocus,
      periodsAllocated: periodsAllocated,
    );

    if (Firebase.apps.isEmpty) {
      return AiLessonPlanDraft(
        title: localFallback.title,
        specificLearningOutcomes: localFallback.specificLearningOutcomes,
        keyInquiryQuestions: localFallback.keyInquiryQuestions,
        learningExperiences: localFallback.learningExperiences,
        assessmentActivity: localFallback.assessmentActivity,
        reflectionPrompt: localFallback.reflectionPrompt,
        fromAiApi: false,
        fallbackReason:
            'Firebase is not connected (Demo Mode). Created a structured local draft.',
      );
    }

    try {
      final model = AdminAiService.createStructuredModel(
        systemInstruction:
            'You are a practical curriculum planning assistant for teachers. '
            'Draft concise, classroom-ready lesson plans strictly matching the provided JSON schema. '
            'NEVER use emojis anywhere in your output. '
            'Do not invent student names or fake school data. Keep text direct and immediately usable.',
        schema: _lessonDraftSchema,
        temperature: 0.35,
      );
      final payload = {
        'classroom': classroomName,
        'gradeLevel': gradeLevel,
        'subject': subjectName,
        'strand': strandTitle,
        'substrandCode': substrand.code,
        'substrandTitle': substrand.title,
        'schemeOutcome': substrand.learningOutcome,
        'indicators': substrand.indicators,
        'existingQuestions': substrand.keyInquiryQuestions,
        'existingExperiences': substrand.learningExperiences,
        'resources': substrand.learningResources,
        'assessmentMethods': substrand.assessmentMethods,
        'periodsAllocated': periodsAllocated,
        'teacherFocus': teacherFocus.trim(),
      };
      final response = await model.generateContent([
        Content.text(
          'Draft a lesson plan from this curriculum context:\n${jsonEncode(payload)}',
        ),
      ]);
      final raw = (response.text ?? '').trim();
      if (raw.isEmpty) {
        return localFallback;
      }
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final questions = (map['keyInquiryQuestions'] as List? ?? const [])
          .map((e) => e.toString().trim())
          .where((s) => s.isNotEmpty)
          .toList();
      return AiLessonPlanDraft(
        title: (map['title'] as String? ?? '').trim().isNotEmpty
            ? (map['title'] as String).trim()
            : localFallback.title,
        specificLearningOutcomes:
            (map['specificLearningOutcomes'] as String? ?? '').trim().isNotEmpty
                ? (map['specificLearningOutcomes'] as String).trim()
                : localFallback.specificLearningOutcomes,
        keyInquiryQuestions:
            questions.isNotEmpty ? questions : localFallback.keyInquiryQuestions,
        learningExperiences:
            (map['learningExperiences'] as String? ?? '').trim().isNotEmpty
                ? (map['learningExperiences'] as String).trim()
                : localFallback.learningExperiences,
        assessmentActivity:
            (map['assessmentActivity'] as String? ?? '').trim().isNotEmpty
                ? (map['assessmentActivity'] as String).trim()
                : localFallback.assessmentActivity,
        reflectionPrompt:
            (map['reflectionPrompt'] as String? ?? '').trim().isNotEmpty
                ? (map['reflectionPrompt'] as String).trim()
                : localFallback.reflectionPrompt,
        fromAiApi: true,
      );
    } catch (err) {
      return AiLessonPlanDraft(
        title: localFallback.title,
        specificLearningOutcomes: localFallback.specificLearningOutcomes,
        keyInquiryQuestions: localFallback.keyInquiryQuestions,
        learningExperiences: localFallback.learningExperiences,
        assessmentActivity: localFallback.assessmentActivity,
        reflectionPrompt: localFallback.reflectionPrompt,
        fromAiApi: false,
        fallbackReason: _friendlyError(err),
      );
    }
  }

  static AiLessonPlanDraft _buildLocalLessonDraft({
    required String subjectName,
    required String strandTitle,
    required SchemeSubstrandEntity substrand,
    required String teacherFocus,
    required int periodsAllocated,
  }) {
    final focus = teacherFocus.trim();
    final focusSuffix = focus.isEmpty ? '' : ' ($focus)';
    final title = focus.isNotEmpty
        ? '${substrand.title}: $focus'
        : '${substrand.title} Practice';
    final outcome = substrand.learningOutcome.trim().isNotEmpty
        ? substrand.learningOutcome.trim()
        : 'By the end of the lesson, the learner should be able to apply ${substrand.title.toLowerCase()} in $subjectName tasks.';
    final questions = substrand.keyInquiryQuestions.isNotEmpty
        ? substrand.keyInquiryQuestions
        : [
            'How does ${substrand.title.toLowerCase()} help solve everyday problems?',
            'What key steps should we remember when practicing ${substrand.title.toLowerCase()}?',
          ];
    final experiences = substrand.learningExperiences.trim().isNotEmpty
        ? '${substrand.learningExperiences.trim()}${focus.isEmpty ? '' : '\nFocus adjustment: $focus.'}'
        : 'Introduction (5 min): Review prior work under $strandTitle and introduce key question.\n'
            'Main Activity (${periodsAllocated > 1 ? '45' : '25'} min): Guide learners through examples of ${substrand.title}$focusSuffix followed by paired practice.\n'
            'Conclusion (10 min): Share learner solutions and summarize common mistakes.';
    final assessment = substrand.suggestedEvidence.trim().isNotEmpty
        ? substrand.suggestedEvidence.trim()
        : 'Complete 3 to 5 short practice items on ${substrand.title} and verify orally with at least one peer pair.';
    return AiLessonPlanDraft(
      title: title.length > 72 ? '${title.substring(0, 69)}...' : title,
      specificLearningOutcomes: outcome,
      keyInquiryQuestions: questions,
      learningExperiences: experiences,
      assessmentActivity: assessment,
      reflectionPrompt:
          'Which part of ${substrand.title} needed extra guided practice, and which learners require follow-up next lesson?',
      fromAiApi: false,
    );
  }

  static Future<AiDiaryAssignmentDraft> draftDiaryAssignment({
    required String classroomLabel,
    required String subjectName,
    String? strandTitle,
    String? substrandTitle,
    required String teacherFocus,
    required bool isClassBroadcast,
  }) async {
    final localFallback = _buildLocalDiaryDraft(
      subjectName: subjectName,
      substrandTitle: substrandTitle,
      teacherFocus: teacherFocus,
      isClassBroadcast: isClassBroadcast,
    );

    if (Firebase.apps.isEmpty) {
      return AiDiaryAssignmentDraft(
        homeworkSummary: localFallback.homeworkSummary,
        cslActivity: localFallback.cslActivity,
        teacherNote: localFallback.teacherNote,
        fromAiApi: false,
        fallbackReason:
            'Firebase is not connected (Demo Mode). Created a structured local draft.',
      );
    }

    try {
      final model = AdminAiService.createStructuredModel(
        systemInstruction:
            'You are a school communication and homework drafting assistant. '
            'Write clear, concise assignments and parent diary notes matching the JSON schema. '
            'NEVER use emojis anywhere in your output. '
            'Do not include any learner names or placeholders like [Student Name]. Use neutral wording like "your child" or "learners".',
        schema: _diaryDraftSchema,
        temperature: 0.35,
      );
      final payload = {
        'audience': isClassBroadcast ? 'entire class' : 'single learner',
        'classroom': classroomLabel,
        'subject': subjectName,
        'strand': strandTitle ?? '',
        'substrand': substrandTitle ?? '',
        'teacherFocus': teacherFocus.trim(),
      };
      final response = await model.generateContent([
        Content.text(
          'Draft a daily school diary assignment and parent note from:\n${jsonEncode(payload)}',
        ),
      ]);
      final raw = (response.text ?? '').trim();
      if (raw.isEmpty) return localFallback;
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      return AiDiaryAssignmentDraft(
        homeworkSummary:
            (map['homeworkSummary'] as String? ?? '').trim().isNotEmpty
                ? (map['homeworkSummary'] as String).trim()
                : localFallback.homeworkSummary,
        cslActivity: (map['cslActivity'] as String? ?? '').trim(),
        teacherNote: (map['teacherNote'] as String? ?? '').trim().isNotEmpty
            ? (map['teacherNote'] as String).trim()
            : localFallback.teacherNote,
        fromAiApi: true,
      );
    } catch (err) {
      return AiDiaryAssignmentDraft(
        homeworkSummary: localFallback.homeworkSummary,
        cslActivity: localFallback.cslActivity,
        teacherNote: localFallback.teacherNote,
        fromAiApi: false,
        fallbackReason: _friendlyError(err),
      );
    }
  }

  static AiDiaryAssignmentDraft _buildLocalDiaryDraft({
    required String subjectName,
    String? substrandTitle,
    required String teacherFocus,
    required bool isClassBroadcast,
  }) {
    final topic = (substrandTitle != null && substrandTitle.trim().isNotEmpty)
        ? substrandTitle.trim()
        : subjectName;
    final focus = teacherFocus.trim();
    final hw = focus.isNotEmpty
        ? '$subjectName ($topic): $focus. Bring the completed work for review during the next lesson.'
        : 'Review today\'s $subjectName work on $topic and complete the assigned practice questions neatly in the exercise book.';
    final csl =
        'Discuss one real-life example of $topic at home and share it briefly in class tomorrow.';
    final note = isClassBroadcast
        ? 'Dear Parent/Guardian, please confirm the class assignment above is completed and signed before tomorrow morning.'
        : 'Dear Parent/Guardian, please review this $subjectName practice task together and sign the diary once completed.';
    return AiDiaryAssignmentDraft(
      homeworkSummary: hw,
      cslActivity: csl,
      teacherNote: note,
      fromAiApi: false,
    );
  }

  static Future<AiAssessmentCommentDraft> draftAssessmentComment({
    required String subjectName,
    required String substrandTitle,
    required MasteryLevel mastery,
    required int scorePercent,
    String? rubricDescriptor,
    String teacherHint = '',
  }) async {
    final localFallback = AiAssessmentCommentDraft(
      comment:
          '${mastery.defaultComment} Scored $scorePercent% in $subjectName ($substrandTitle).${teacherHint.trim().isNotEmpty ? ' ${teacherHint.trim()}' : ''}',
      suggestedNextStep: switch (mastery) {
        MasteryLevel.exceeding =>
          'Provide extension tasks or peer-mentoring prompts to deepen mastery.',
        MasteryLevel.meeting =>
          'Maintain consistent practice and check application on unfamiliar tasks.',
        MasteryLevel.approaching =>
          'Schedule short guided practice focusing on the key steps missed.',
        MasteryLevel.developing =>
          'Offer targeted remediation and check foundational understanding before moving on.',
      },
      fromAiApi: false,
    );

    if (Firebase.apps.isEmpty) {
      return AiAssessmentCommentDraft(
        comment: localFallback.comment,
        suggestedNextStep: localFallback.suggestedNextStep,
        fromAiApi: false,
        fallbackReason:
            'Firebase is not connected (Demo Mode). Created a structured local draft.',
      );
    }

    try {
      final model = AdminAiService.createStructuredModel(
        systemInstruction:
            'You are a CBE assessment feedback assistant for teachers. '
            'Write short, respectful, evidence-based comments matching the JSON schema. '
            'NEVER use emojis or invent learner names. Refer to "the learner".',
        schema: _assessmentCommentSchema,
        temperature: 0.3,
      );
      final payload = {
        'subject': subjectName,
        'substrand': substrandTitle,
        'masteryLevel': mastery.cbeLevelLabel,
        'scorePercent': scorePercent,
        'rubricDescriptor': rubricDescriptor ?? '',
        'teacherHint': teacherHint.trim(),
      };
      final response = await model.generateContent([
        Content.text(
          'Draft a concise teacher observation and next step from:\n${jsonEncode(payload)}',
        ),
      ]);
      final raw = (response.text ?? '').trim();
      if (raw.isEmpty) return localFallback;
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      return AiAssessmentCommentDraft(
        comment: (map['comment'] as String? ?? '').trim().isNotEmpty
            ? (map['comment'] as String).trim()
            : localFallback.comment,
        suggestedNextStep:
            (map['suggestedNextStep'] as String? ?? '').trim().isNotEmpty
                ? (map['suggestedNextStep'] as String).trim()
                : localFallback.suggestedNextStep,
        fromAiApi: true,
      );
    } catch (err) {
      return AiAssessmentCommentDraft(
        comment: localFallback.comment,
        suggestedNextStep: localFallback.suggestedNextStep,
        fromAiApi: false,
        fallbackReason: _friendlyError(err),
      );
    }
  }

  static List<AiActionTask> buildTasksFromBriefing(AdminBriefingReport report) {
    final tasks = <AiActionTask>[];
    for (var i = 0; i < report.urgentAlerts.length; i++) {
      final alert = report.urgentAlerts[i];
      final owner = switch (alert.category) {
        AdminInsightCategory.attendance => 'Class Teachers / Office',
        AdminInsightCategory.academics => 'Subject Teachers / HoD',
        AdminInsightCategory.curriculum => 'Academic Lead / Teachers',
        AdminInsightCategory.operations => 'School Admin',
      };
      final details = alert.recommendedAction.trim().isNotEmpty
          ? alert.recommendedAction.trim()
          : alert.summary.trim();
      tasks.add(
        AiActionTask(
          id: 'task_${i + 1}',
          title: alert.title,
          ownerHint: owner,
          details: details,
          severity: alert.severity,
          targetRoute: alert.targetRoute,
        ),
      );
    }
    return tasks;
  }

  static Future<({List<AiActionTask> tasks, bool fromAiApi, String? notice})>
      refineActionTasksWithAi(List<AiActionTask> baseTasks) async {
    if (baseTasks.isEmpty) {
      return (tasks: baseTasks, fromAiApi: false, notice: null);
    }
    if (Firebase.apps.isEmpty) {
      return (
        tasks: baseTasks,
        fromAiApi: false,
        notice:
            'Firebase is not connected (Demo Mode). Showing deterministic action checklist.',
      );
    }
    try {
      final model = AdminAiService.createStructuredModel(
        systemInstruction:
            'You turn school briefing alerts into crisp, actionable operational checklist items. '
            'Keep every id identical to input. NEVER use emojis anywhere.',
        schema: _refinedTasksSchema,
        temperature: 0.25,
      );
      final input = [
        for (final t in baseTasks)
          {
            'id': t.id,
            'title': t.title,
            'ownerHint': t.ownerHint,
            'details': t.details,
            'severity': t.severity.label,
          },
      ];
      final response = await model.generateContent([
        Content.text(
          'Rewrite these tasks into crisp action-verb checklist items:\n${jsonEncode(input)}',
        ),
      ]);
      final raw = (response.text ?? '').trim();
      if (raw.isEmpty) {
        return (tasks: baseTasks, fromAiApi: false, notice: null);
      }
      final map = Map<String, dynamic>.from(jsonDecode(raw) as Map);
      final list = (map['tasks'] as List? ?? const []);
      final byId = <String, Map<String, dynamic>>{};
      for (final item in list) {
        if (item is Map) {
          final row = Map<String, dynamic>.from(item);
          final id = (row['id'] as String? ?? '').trim();
          if (id.isNotEmpty) byId[id] = row;
        }
      }
      final refined = baseTasks.map((t) {
        final patch = byId[t.id];
        if (patch == null) return t;
        final nextTitle = (patch['title'] as String? ?? '').trim();
        final nextOwner = (patch['ownerHint'] as String? ?? '').trim();
        final nextDetails = (patch['details'] as String? ?? '').trim();
        return t.copyWith(
          title: nextTitle.isNotEmpty ? nextTitle : t.title,
          ownerHint: nextOwner.isNotEmpty ? nextOwner : t.ownerHint,
          details: nextDetails.isNotEmpty ? nextDetails : t.details,
        );
      }).toList();
      return (tasks: refined, fromAiApi: true, notice: null);
    } catch (err) {
      return (
        tasks: baseTasks,
        fromAiApi: false,
        notice: _friendlyError(err),
      );
    }
  }

  /// Pure deterministic clash-free substitute finder grounded directly in the
  /// active academic year's timetable slots and TimetableConflictValidator.
  static List<CoverCandidate> findClashFreeSubstitutes({
    required SchoolEcsState state,
    required TimetableSlotEntity slot,
  }) {
    if (!slot.isTeachingBlock) return const [];
    final yearSlots = state.activeYearTimetableSlots;
    final candidates = <CoverCandidate>[];
    for (final teacher in state.teachers) {
      if (teacher.id == slot.teacherId) continue;
      final probe = slot.copyWith(
        substituteTeacherId: teacher.id,
      );
      final conflicts = TimetableConflictValidator.detectConflicts(
        existingSlots: yearSlots,
        candidate: probe,
        ignoreSlotId: slot.id,
        classrooms: state.classrooms,
        teachers: state.teachers,
        subjects: state.subjects,
      );
      final hasTeacherConflict =
          conflicts.any((c) => c.type == TimetableConflictType.teacher);
      if (hasTeacherConflict) continue;

      final dailyLoad = yearSlots
          .where(
            (s) =>
                s.id != slot.id &&
                s.day.trim().toLowerCase() == slot.day.trim().toLowerCase() &&
                s.effectiveTeacherId == teacher.id,
          )
          .length;
      final teachesSameSubject =
          teacher.subjectIds.contains(slot.subjectId) ||
              yearSlots.any(
                (s) =>
                    s.teacherId == teacher.id && s.subjectId == slot.subjectId,
              );
      candidates.add(
        CoverCandidate(
          teacher: teacher,
          teachesSameSubject: teachesSameSubject,
          dailyTeachingLoad: dailyLoad,
        ),
      );
    }

    candidates.sort((a, b) {
      if (a.teachesSameSubject != b.teachesSameSubject) {
        return a.teachesSameSubject ? -1 : 1;
      }
      final loadCmp = a.dailyTeachingLoad.compareTo(b.dailyTeachingLoad);
      if (loadCmp != 0) return loadCmp;
      return a.teacher.name.toLowerCase().compareTo(b.teacher.name.toLowerCase());
    });
    return candidates;
  }
}
