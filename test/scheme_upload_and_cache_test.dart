import 'package:flutter_test/flutter_test.dart';
import 'package:schola_ecs/core/ecs/csv_imports.dart';
import 'package:schola_ecs/core/ecs/ecs_seed_data.dart';
import 'package:schola_ecs/core/ecs/schola_ecs_repository.dart';
import 'package:schola_ecs/core/utils/csv_parse.dart';
import 'package:schola_ecs/features/assessment_books/domain/assessment_entry.dart';
import 'package:schola_ecs/features/assessment_books/domain/cbe_assessment_book_system.dart';
import 'package:schola_ecs/features/lesson_plans/domain/lesson_plan.dart';
import 'package:schola_ecs/features/schemes/domain/scheme_nodes.dart';

void main() {
  group('Spreadsheet delimiter & cell parsing', () {
    test('auto-detects Excel tab copy-paste, semicolon CSV, and strips UTF-8 BOM', () {
      const tsvSample =
          '\uFEFFclassroom\tsubject\tstrand_code\tstrand_title\tsubstrand_code\tsubstrand_title\tlearning_outcome\n'
          'Grade 5A\tMAT\t1.0\tNumbers\t1.1\tDecimals\tAdd decimals accurately';
      expect(detectSpreadsheetDelimiter(tsvSample), '\t');
      final tsvRows = parseCsv(tsvSample);
      expect(tsvRows.length, 2);
      expect(tsvRows.first.first, 'classroom');
      expect(tsvRows[1][5], 'Decimals');

      const semiSample = 'classroom;subject;title\nGrade 5A;MAT;Intro to Decimals';
      expect(detectSpreadsheetDelimiter(semiSample), ';');
      final semiRows = parseCsv(semiSample);
      expect(semiRows[1], ['Grade 5A', 'MAT', 'Intro to Decimals']);
    });

    test('splitMultiValueCell handles semicolons, pipes, and newlines cleanly', () {
      expect(
        splitMultiValueCell('Place value chart; Number cards | Dry-erase board\nCounters'),
        ['Place value chart', 'Number cards', 'Dry-erase board', 'Counters'],
      );
      expect(splitMultiValueCell('   '), isEmpty);
    });
  });

  group('planSchemeImport & Scheme -> Lesson Plan / Assessment Book inheritance', () {
    test('parses rich Scheme TSV/CSV, groups strands per classroom, preserves IDs on re-import, and validates errors', () {
      final state = initialSchoolEcsState;
      final existingStrand = state.strands.first;
      final existingSub = state.substrands.firstWhere((s) => s.strandId == existingStrand.id);
      final classroom = state.classrooms.firstWhere((c) => c.id == existingStrand.classroomId);
      final subject = state.subjects.firstWhere((s) => s.id == existingStrand.subjectId);

      final tsv = [
        [
          'classroom',
          'subject',
          'term',
          'week',
          'strand_code',
          'strand_title',
          'substrand_code',
          'substrand_title',
          'learning_outcome',
          'target_lessons',
          'indicators',
          'key_inquiry_questions',
          'learning_experiences',
          'learning_resources',
          'assessment_methods',
          'suggested_evidence',
          'core_competencies',
          'core_values',
          'pci_focus',
          'rubric_ee',
          'rubric_me',
          'rubric_ae',
          'rubric_be',
        ].join('\t'),
        // Row 2: Re-imports existing substrand -> must keep existing IDs and enrich rubric/curriculum metadata
        [
          classroom.name,
          subject.code,
          existingStrand.term,
          'Week 1-2',
          existingStrand.code,
          existingStrand.title,
          existingSub.code,
          '${existingSub.title} Updated',
          'Demonstrate mastery of ${existingSub.title.toLowerCase()}.',
          '6',
          'Solves multi-step tasks; Explains reasoning clearly',
          'How do we apply this in daily life?',
          'Learners collaborate in small groups using manipulatives.',
          'Place value charts; Digital tablets',
          'Observation Checklist; Written Quiz',
          'Completed group worksheet and exit ticket',
          'Critical Thinking; Communication',
          'Responsibility; Respect',
          'Financial Literacy',
          'Solves complex tasks independently and explains strategies.',
          'Solves standard tasks accurately.',
          'Solves simple tasks with guided prompts.',
          'Requires step-by-step teacher scaffolding.',
        ].join('\t'),
        // Row 3: Brand new substrand under same strand
        [
          classroom.name,
          subject.name,
          'Term 2',
          'Week 3',
          existingStrand.code,
          existingStrand.title,
          '9.9',
          'Rounding Strategies',
          'Round whole numbers to the nearest thousand.',
          '4',
          'Identifies rounding benchmark',
          'Why do estimates matter?',
          'Number line jumps.',
          'Number lines',
          'Oral Q&A',
          'Exit slip',
          'Learning to Learn',
          'Unity',
          'Citizenship',
          'Estimates and rounds multi-digit numbers mentally.',
          'Rounds accurately on number lines.',
          'Needs prompts on midpoint rules.',
          'Struggles to identify place value digit.',
        ].join('\t'),
        // Row 4: Invalid classroom -> error
        [
          'NonExistent Grade 99',
          subject.code,
          'Term 1',
          'Week 4',
          '2.0',
          'Bad Strand',
          '2.1',
          'Bad Sub',
          'Bad outcome',
          '4',
          '',
          '',
          '',
          '',
          '',
          '',
          '',
          '',
          '',
          '',
          '',
          '',
          '',
        ].join('\t'),
      ].join('\n');

      final plan = planSchemeImport(state, tsv, defaultTeacherId: 'tch_amara');
      expect(plan.errors.length, 1);
      expect(plan.errors.single, contains('Row 4'));
      expect(plan.strands.length, 1);
      expect(plan.strands.single.id, existingStrand.id);
      expect(plan.updatedStrandsCount, 1);
      expect(plan.newStrandsCount, 0);
      expect(plan.substrands.length, 2);
      expect(plan.updatedSubstrandsCount, 1);
      expect(plan.newSubstrandsCount, 1);

      final updatedSub = plan.substrands.firstWhere((s) => s.code == existingSub.code);
      expect(updatedSub.id, existingSub.id);
      expect(updatedSub.weekLabel, 'Week 1-2');
      expect(updatedSub.indicators.length, 2);
      expect(updatedSub.rubricFor('ee'), 'Solves complex tasks independently and explains strategies.');
      expect(updatedSub.rubricFor('be'), 'Requires step-by-step teacher scaffolding.');
      expect(updatedSub.hasRichCurriculumData, isTrue);
    });

    test('planLessonPlanImport inherits blank fields from Scheme and preserves manual overrides', () async {
      final notifier = SchoolEcsNotifier(useFirestore: false);
      final targetSub = notifier.state.substrands.first;
      final targetStrand =
          notifier.state.strands.firstWhere((s) => s.id == targetSub.strandId);
      final classroom =
          notifier.state.classrooms.firstWhere((c) => c.id == targetStrand.classroomId);
      final subject =
          notifier.state.subjects.firstWhere((s) => s.id == targetStrand.subjectId);

      // Enrich substrand first so inheritance fields are populated
      final enrichedSub = targetSub.copyWith(
        weekLabel: 'Week 2',
        indicators: const ['Identifies fractional parts', 'Compares unit fractions'],
        keyInquiryQuestions: const ['How do we share items equally?'],
        learningExperiences: 'Learners fold paper strips into halves and quarters.',
        learningResources: const ['Paper strips', 'Fraction wall'],
        assessmentMethods: const ['Observation Checklist'],
        suggestedEvidence: 'Labeled fraction strip chart',
        rubrics: const {
          'EE': 'Models equivalent fractions independently.',
          'ME': 'Models simple unit fractions accurately.',
          'AE': 'Needs prompts comparing denominators.',
          'BE': 'Needs concrete modeling support.',
        },
      );
      await notifier.importSchemeBundle(
        [targetStrand],
        [enrichedSub],
      );

      final csv = [
        'classroom,subject,substrand_code,week,lesson_title,scheduled_date,periods,status,specific_learning_outcomes,key_inquiry_questions,learning_experiences,learning_resources,assessment_activity',
        // Row 2 leaves instructional fields blank -> must inherit all 5 from Scheme
        '${classroom.name},${subject.code},${enrichedSub.code},Week 2,Lesson A: Paper Folding,2026-04-10,2,planned,,,,,',
        // Row 3 overrides outcome & resources while inheriting experiences/inquiry/assessment
        '${classroom.name},${subject.code},${enrichedSub.code},Week 2,Lesson B: Group Sort,2026-04-11,1,in_progress,Custom Outcome Override,,,Custom Kit,',
        // Row 4 invalid ISO date -> error
        '${classroom.name},${subject.code},${enrichedSub.code},Week 2,Bad Date Lesson,2026-02-30,1,planned,,,,,',
      ].join('\n');

      final lpPlan = planLessonPlanImport(
        notifier.state,
        csv,
        defaultTeacherId: 'tch_amara',
      );
      expect(lpPlan.errors.length, 1);
      expect(lpPlan.errors.single, contains('Row 4'));
      expect(lpPlan.plans.length, 2);
      expect(lpPlan.inheritedFieldsCount, 8); // 5 from Row 2 + 3 from Row 3

      final inheritedLesson = lpPlan.plans[0];
      expect(inheritedLesson.substrandId, enrichedSub.id);
      expect(inheritedLesson.specificLearningOutcomes, enrichedSub.learningOutcome);
      expect(inheritedLesson.keyInquiryQuestions, enrichedSub.keyInquiryQuestions);
      expect(inheritedLesson.learningExperiences, enrichedSub.learningExperiences);
      expect(inheritedLesson.learningResources, enrichedSub.learningResources);
      expect(
        inheritedLesson.assessmentActivity,
        'Observation Checklist — Labeled fraction strip chart',
      );

      final overriddenLesson = lpPlan.plans[1];
      expect(overriddenLesson.specificLearningOutcomes, 'Custom Outcome Override');
      expect(overriddenLesson.learningResources, const ['Custom Kit']);
      expect(overriddenLesson.learningExperiences, enrichedSub.learningExperiences);

      // Push imported lesson plans into repository & verify no duplicates
      await notifier.importLessonPlansBatch(lpPlan.plans);
      expect(
        notifier.state.lessonPlans.any((lp) => lp.id == inheritedLesson.id),
        isTrue,
      );

      // Verify CBE Assessment Book inherits substrand indicators and EE/ME/AE/BE rubrics
      final learner = notifier.state.learners
          .firstWhere((l) => l.classroomId == classroom.id);
      final report = buildLearnerCbeReport(notifier.state, learner.id)!;
      final subBreakdown = report.subjects
          .expand((s) => s.strands)
          .expand((st) => st.substrands)
          .firstWhere((sb) => sb.substrandId == enrichedSub.id);
      expect(subBreakdown.indicators, enrichedSub.indicators);
      expect(subBreakdown.assessmentMethods, enrichedSub.assessmentMethods);
      expect(subBreakdown.suggestedEvidence, enrichedSub.suggestedEvidence);
      expect(
        subBreakdown.rubrics[MasteryLevel.exceeding.shortCode],
        'Models equivalent fractions independently.',
      );
    });
  });

  group('Lazy Load-Once Cache & Push-CRUD in SchoolEcsNotifier', () {
    test('records loaded scopes and prevents duplicate entities across batch upserts', () async {
      final notifier = SchoolEcsNotifier(useFirestore: false);

      await notifier.ensureCatalogLoaded();
      await notifier.ensureSchemesLoaded(classroomId: 'cls_5a');
      await notifier.ensureLearnersLoaded(classroomId: 'cls_5a');
      await notifier.ensureLessonPlansLoaded(classroomId: 'cls_5a');
      await notifier.ensureAssessmentsLoaded(classroomId: 'cls_5a');
      await notifier.ensureTimetableLoaded(classroomId: 'cls_5a');
      await notifier.ensureDiaryLoaded(classroomId: 'cls_5a');
      await notifier.ensureAttendanceLoaded(classroomId: 'cls_5a');
      await notifier.ensureAuditLogsLoaded();
      await notifier.ensureArchivesLoaded();

      expect(notifier.state.isScopeLoaded('catalog'), isTrue);
      expect(notifier.state.isScopeLoaded('schemes:cls_5a'), isTrue);
      expect(notifier.state.isScopeLoaded('learners:cls_5a'), isTrue);
      expect(notifier.state.isScopeLoaded('lessons:cls_5a'), isTrue);
      expect(notifier.state.isScopeLoaded('assessments:cls_5a'), isTrue);
      expect(notifier.state.isScopeLoaded('timetable:cls_5a'), isTrue);
      expect(notifier.state.isScopeLoaded('diary:cls_5a'), isTrue);
      expect(notifier.state.isScopeLoaded('attendance:cls_5a'), isTrue);
      expect(notifier.state.isScopeLoaded('audit_logs'), isTrue);
      expect(notifier.state.isScopeLoaded('archives'), isTrue);

      final initialStrandCount = notifier.state.strands.length;
      final strand = notifier.state.strands.first;
      await notifier.importSchemeBundle(
        [strand.copyWith(title: 'Updated Strand Title')],
        const [],
      );
      expect(notifier.state.strands.length, initialStrandCount);
      expect(
        notifier.state.strands.firstWhere((s) => s.id == strand.id).title,
        'Updated Strand Title',
      );
    });

    test('LessonPlanEntity.inheritMissingFromSubstrand only fills empty fields', () {
      const sub = SchemeSubstrandEntity(
        id: 'sub_test',
        strandId: 'str_test',
        subjectId: 'sub_math',
        code: '1.1',
        title: 'Integers',
        learningOutcome: 'Perform integer operations',
        targetLessons: 5,
        keyInquiryQuestions: ['Where do negative numbers appear?'],
        learningExperiences: 'Use thermometer scale activities.',
        learningResources: ['Thermometer chart'],
        assessmentMethods: ['Written Quiz'],
        suggestedEvidence: 'Worked examples',
      );
      const draft = LessonPlanEntity(
        id: 'lp_test',
        teacherId: 'tch_1',
        classroomId: 'cls_5a',
        subjectId: 'sub_math',
        strandId: 'str_test',
        substrandId: 'sub_test',
        title: 'Intro',
        scheduledDate: '2026-05-01',
        lessonsDelivered: 0,
        status: LessonStatus.planned,
        reflectionNote: '',
        specificLearningOutcomes: 'Manual Outcome',
      );

      final merged = draft.inheritMissingFromSubstrand(sub);
      expect(merged.specificLearningOutcomes, 'Manual Outcome');
      expect(merged.keyInquiryQuestions, ['Where do negative numbers appear?']);
      expect(merged.learningExperiences, 'Use thermometer scale activities.');
      expect(merged.learningResources, ['Thermometer chart']);
      expect(merged.assessmentActivity, 'Written Quiz — Worked examples');
    });
  });
}
