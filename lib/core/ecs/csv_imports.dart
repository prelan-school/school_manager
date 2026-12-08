import '../../features/assessment_books/domain/assessment_entry.dart';
import '../../features/learners/domain/learner.dart';
import '../../features/lesson_plans/domain/lesson_plan.dart';
import '../../features/schemes/domain/scheme_nodes.dart';
import '../utils/csv_parse.dart';
import 'ecs_seed_data.dart';
import 'school_entity.dart';

const int maxImportRows = 1000;

const String assessmentCsvTemplate =
    'admission_no,substrand_code,date,score,mastery,type,comment\r\n'
    'ADM-001,4.1.1,2026-03-02,82,,formative,Solid understanding of place value\r\n';

const String staffCsvTemplate = 'name,email,subjects\r\n'
    'Jane Wanjiru,jane.wanjiru@school.edu,Mathematics;Science\r\n';

const String learnerCsvTemplate =
    'admission_no,name,classroom,parent_name,parent_email,guardian_phone,registered_at,status\r\n'
    'ADM-2026-050,Faith Wanjiku,Grade 5A,Mary Wanjiku,mary.wanjiku@family.org,+254 711 123456,2026-09-01,Active\r\n';

const String schemeCsvTemplate =
    'classroom,subject,term,week,strand_code,strand_title,substrand_code,substrand_title,learning_outcome,target_lessons,indicators,key_inquiry_questions,learning_experiences,learning_resources,assessment_methods,suggested_evidence,core_competencies,core_values,pci_focus,rubric_ee,rubric_me,rubric_ae,rubric_be\r\n'
    'Grade 5,MATH,Term 1,Weeks 1-2,STR-M1,"Fractions, Decimals & Proportional Reasoning",1.1,Equivalent Fractions & Decimals,"Convert between fractions, decimals, and visual area models accurately.",6,"Identifies equivalent tenths;Matches fraction strips to decimal place value","How do fractions and decimals show the same part of a whole?","Learners fold paper strips into equal parts and record matching decimal values on number lines.","Fraction wall chart;Place value grid;Squared exercise book","Observation;Oral questioning;Written exercise","Completed fraction-to-decimal equivalence chart","Critical Thinking & Problem Solving;Communication & Collaboration","Accuracy;Responsibility","Financial Literacy","Converts and explains multi-step equivalent models fluently without support.","Converts common fractions and decimals accurately on number lines.","Matches simple halves and quarters with occasional teacher prompts.","Requires concrete manipulatives and step-by-step guidance to identify fractions."\r\n';

const String lessonPlanCsvTemplate =
    'classroom,subject,substrand_code,week,lesson_title,scheduled_date,periods,status,lessons_delivered,teacher,specific_learning_outcomes,key_inquiry_questions,learning_experiences,learning_resources,assessment_activity,reflection_note\r\n'
    'Grade 5,MATH,1.1,Week 1,Fraction Walls & Tenths Number Lines,2026-11-24,2,planned,0,,,,,,,,Prepared fraction strip manipulatives for table groups.\r\n';

class LearnerImportPlan {
  const LearnerImportPlan({
    required this.learners,
    required this.errors,
    this.newCount = 0,
    this.updatedCount = 0,
  });

  final List<LearnerEntity> learners;
  final List<String> errors;
  final int newCount;
  final int updatedCount;
}

class AssessmentImportPlan {
  const AssessmentImportPlan(this.entries, this.errors);
  final List<AssessmentEntryEntity> entries;
  final List<String> errors;
}

class StaffImportRow {
  const StaffImportRow(this.teacher);
  final TeacherEntity teacher;
}

class StaffImportPlan {
  const StaffImportPlan(this.rows, this.errors);
  final List<StaffImportRow> rows;
  final List<String> errors;
}

class SchemeImportPlan {
  const SchemeImportPlan({
    required this.strands,
    required this.substrands,
    required this.errors,
    this.warnings = const [],
    this.newStrandsCount = 0,
    this.updatedStrandsCount = 0,
    this.newSubstrandsCount = 0,
    this.updatedSubstrandsCount = 0,
  });

  final List<SchemeStrandEntity> strands;
  final List<SchemeSubstrandEntity> substrands;
  final List<String> errors;
  final List<String> warnings;
  final int newStrandsCount;
  final int updatedStrandsCount;
  final int newSubstrandsCount;
  final int updatedSubstrandsCount;

  int get totalItems => strands.length + substrands.length;
}

class LessonPlanImportPlan {
  const LessonPlanImportPlan({
    required this.plans,
    required this.errors,
    this.warnings = const [],
    this.newPlansCount = 0,
    this.updatedPlansCount = 0,
    this.inheritedFieldsCount = 0,
  });

  final List<LessonPlanEntity> plans;
  final List<String> errors;
  final List<String> warnings;
  final int newPlansCount;
  final int updatedPlansCount;
  final int inheritedFieldsCount;
}

/// Validates an assessment-scores CSV and returns the entries to save plus
/// row-level errors (with line numbers). Pure: performs no I/O.
AssessmentImportPlan planAssessmentImport(
  SchoolEcsState state,
  String csvText, {
  required String teacherId,
  DateTime? now,
}) {
  final parsed = toRecords(parseCsv(csvText), const {
    'admission': ['admissionno', 'admission', 'adm', 'admno', 'admissionnumber'],
    'substrand': ['substrandcode', 'substrand', 'code'],
    'date': ['date'],
    'score': ['score', 'scorepercent', 'percent'],
    'mastery': ['mastery', 'level'],
    'type': ['type', 'assessmenttype'],
    'comment': ['comment', 'performancecomment', 'remark'],
  });
  const required = ['admission', 'substrand', 'date', 'score'];
  final missing = parsed.missing.where(required.contains).toList();
  if (missing.isNotEmpty) {
    return AssessmentImportPlan(
        const [], ['Missing required column(s): ${missing.join(', ')}.']);
  }
  if (parsed.records.isEmpty) {
    return const AssessmentImportPlan([], ['No data rows found below the header.']);
  }
  if (parsed.records.length > maxImportRows) {
    return AssessmentImportPlan(const [], [
      'Too many rows (${parsed.records.length}). Import at most $maxImportRows at a time.'
    ]);
  }

  final learners = {
    for (final l in state.learners) l.admissionNo.trim().toLowerCase(): l
  };
  final substrands = {
    for (final s in state.substrands) s.code.trim().toLowerCase(): s
  };
  final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final entries = <AssessmentEntryEntity>[];
  final errors = <String>[];

  for (var i = 0; i < parsed.records.length; i++) {
    final rec = parsed.records[i];
    final line = parsed.rowNumbers[i];
    final learner = learners[rec['admission']!.toLowerCase()];
    if (learner == null) {
      errors.add('Row $line: no learner with admission no "${rec['admission']}".');
      continue;
    }
    final sub = substrands[rec['substrand']!.toLowerCase()];
    if (sub == null) {
      errors.add('Row $line: unknown substrand code "${rec['substrand']}".');
      continue;
    }
    if (!isRealIsoDate(rec['date']!)) {
      errors.add('Row $line: date must be YYYY-MM-DD.');
      continue;
    }
    final score = parseScore(rec['score']!);
    if (score == null) {
      errors.add('Row $line: score must be a number from 0 to 100.');
      continue;
    }
    var masteryKey = masteryKeyFromScore(score);
    final rawMastery = rec['mastery'] ?? '';
    if (rawMastery.isNotEmpty) {
      final parsedKey = parseMasteryKey(rawMastery);
      if (parsedKey == null) {
        errors.add('Row $line: unknown mastery "$rawMastery".');
        continue;
      }
      masteryKey = parsedKey;
    }
    final mastery =
        MasteryLevel.values.firstWhere((m) => m.name == masteryKey);
    final type = (rec['type'] ?? '').toLowerCase() == 'summative'
        ? AssessmentType.summative
        : AssessmentType.formative;
    final comment = rec['comment'] ?? '';

    entries.add(AssessmentEntryEntity(
      id: 'asm_${stamp}_${i}_${learner.id.hashCode.abs() % 9973}',
      learnerId: learner.id,
      subjectId: sub.subjectId,
      strandId: sub.strandId,
      substrandId: sub.id,
      teacherId: teacherId,
      date: rec['date']!,
      mastery: mastery,
      scorePercent: score,
      performanceComment: comment.isEmpty ? 'Imported score' : comment,
      assessmentType: type,
    ));
  }
  return AssessmentImportPlan(entries, errors);
}

String _slug(String value) {
  final s = value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  final cut = s.length > 40 ? s.substring(0, 40) : s;
  return cut.isEmpty ? 'item' : cut;
}

Map<String, SubjectEntity> _subjectLookupMap(SchoolEcsState state) {
  final lookup = <String, SubjectEntity>{};
  for (final s in state.subjects) {
    lookup[s.id.trim().toLowerCase()] = s;
    lookup[s.code.trim().toLowerCase()] = s;
    lookup[s.name.trim().toLowerCase()] = s;
    lookup[normalizeHeader(s.code)] = s;
    lookup[normalizeHeader(s.name)] = s;
  }
  return lookup;
}

({ClassroomEntity? classroom, String? error}) _resolveClassroom(
  SchoolEcsState state,
  String rawValue,
) {
  final clean = rawValue.trim();
  if (clean.isEmpty) {
    return (classroom: null, error: 'classroom is required.');
  }
  final lower = clean.toLowerCase();
  final normalized = normalizeHeader(clean);

  // Exact id or name match first
  for (final c in state.classrooms) {
    if (c.id.trim().toLowerCase() == lower ||
        c.name.trim().toLowerCase() == lower ||
        normalizeHeader(c.name) == normalized) {
      return (classroom: c, error: null);
    }
  }

  // Grade level match (e.g. "Grade 5" or "PP1" or "Creche")
  final gradeMatches = state.classrooms.where((c) {
    return c.gradeLevel.trim().toLowerCase() == lower ||
        normalizeHeader(c.gradeLevel) == normalized;
  }).toList();
  if (gradeMatches.length == 1) {
    return (classroom: gradeMatches.first, error: null);
  }
  if (gradeMatches.length > 1) {
    return (
      classroom: null,
      error:
          'multiple classrooms match "$clean" (${gradeMatches.map((c) => c.name).join(', ')}); specify the exact classroom name.',
    );
  }

  return (classroom: null, error: 'unknown classroom "$clean".');
}

/// Validates a teachers CSV (name, email, optional subjects separated by ';').
/// [existingEmails] should hold every email already used by a teacher or user.
StaffImportPlan planStaffImport(
  SchoolEcsState state,
  String csvText, {
  Set<String> existingEmails = const {},
}) {
  final parsed = toRecords(parseCsv(csvText), const {
    'name': ['name', 'fullname', 'teacher', 'teachername'],
    'email': ['email', 'emailaddress'],
    'subjects': ['subjects', 'subject'],
  });
  final missing =
      parsed.missing.where((m) => m == 'name' || m == 'email').toList();
  if (missing.isNotEmpty) {
    return StaffImportPlan(
        const [], ['Missing required column(s): ${missing.join(', ')}.']);
  }
  if (parsed.records.isEmpty) {
    return const StaffImportPlan([], ['No data rows found below the header.']);
  }
  if (parsed.records.length > maxImportRows) {
    return StaffImportPlan(const [], [
      'Too many rows (${parsed.records.length}). Import at most $maxImportRows at a time.'
    ]);
  }

  final subjectLookup = <String, String>{};
  for (final s in state.subjects) {
    subjectLookup[s.id.toLowerCase()] = s.id;
    subjectLookup[s.code.toLowerCase()] = s.id;
    subjectLookup[s.name.toLowerCase()] = s.id;
  }
  final seen = <String>{
    ...existingEmails.map((e) => e.trim().toLowerCase()),
    ...state.teachers.map((t) => t.email.trim().toLowerCase()),
  };
  final usedIds = state.teachers.map((t) => t.id).toSet();
  final rows = <StaffImportRow>[];
  final errors = <String>[];
  final emailRe = RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$');

  for (var i = 0; i < parsed.records.length; i++) {
    final rec = parsed.records[i];
    final line = parsed.rowNumbers[i];
    final name = rec['name'] ?? '';
    final email = (rec['email'] ?? '').trim().toLowerCase();
    if (name.isEmpty) {
      errors.add('Row $line: name is required.');
      continue;
    }
    if (!emailRe.hasMatch(email)) {
      errors.add('Row $line: "${rec['email']}" is not a valid email.');
      continue;
    }
    if (seen.contains(email)) {
      errors.add('Row $line: $email already exists.');
      continue;
    }
    final subjectIds = <String>{};
    var bad = false;
    for (final token in (rec['subjects'] ?? '')
        .split(';')
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)) {
      final id = subjectLookup[token.toLowerCase()];
      if (id == null) {
        errors.add('Row $line: unknown subject "$token".');
        bad = true;
        break;
      }
      subjectIds.add(id);
    }
    if (bad) continue;

    var id = 'tch_${_slug(name)}';
    for (var n = 2; usedIds.contains(id); n++) {
      id = 'tch_${_slug(name)}_$n';
    }
    usedIds.add(id);
    seen.add(email);
    rows.add(StaffImportRow(TeacherEntity(
      id: id,
      name: name,
      email: email,
      subjectIds: subjectIds.toList(),
    )));
  }
  return StaffImportPlan(rows, errors);
}

/// Validates and plans a Schemes of Work spreadsheet import (Excel CSV/TSV or pasted range).
/// Groups strands by (classroomId, subjectId, strand_code) and preserves existing strand/substrand
/// IDs so re-imports never orphan Lesson Plans or Assessment Book entries.
SchemeImportPlan planSchemeImport(
  SchoolEcsState state,
  String rawText, {
  required String defaultTeacherId,
}) {
  final parsed = toRecords(parseCsv(rawText), const {
    'classroom': ['classroom', 'class', 'grade', 'gradelevel', 'classname'],
    'subject': ['subject', 'subjectcode', 'learningarea', 'studyarea'],
    'term': ['term', 'academicterm'],
    'week': ['week', 'weeks', 'weeklabel', 'weekno'],
    'strandCode': ['strandcode', 'strandno', 'strandnumber'],
    'strandTitle': ['strandtitle', 'strand', 'strandname'],
    'substrandCode': ['substrandcode', 'substrandno', 'substrandnumber', 'code'],
    'substrandTitle': ['substrandtitle', 'substrand', 'substrandname'],
    'learningOutcome': [
      'learningoutcome',
      'learningoutcomes',
      'specificlearningoutcome',
      'specificlearningoutcomes',
      'outcome',
      'slo',
    ],
    'targetLessons': ['targetlessons', 'lessons', 'lessonsallocated', 'periods'],
    'indicators': ['indicators', 'specificindicators', 'performanceindicators'],
    'keyInquiryQuestions': [
      'keyinquiryquestions',
      'inquiryquestions',
      'kiq',
      'keyinquiryquestion',
    ],
    'learningExperiences': [
      'learningexperiences',
      'suggestedlearningexperiences',
      'activities',
    ],
    'learningResources': [
      'learningresources',
      'resources',
      'materials',
      'tlrs',
    ],
    'assessmentMethods': [
      'assessmentmethods',
      'assessmentmethod',
      'assessmenttools',
    ],
    'suggestedEvidence': ['suggestedevidence', 'evidence', 'portfolioevidence'],
    'coreCompetencies': ['corecompetencies', 'competencies', 'corecompetency'],
    'coreValues': ['corevalues', 'values', 'corevalue'],
    'pciFocus': ['pcifocus', 'pcis', 'pertinentcontemporaryissues'],
    'rubricEe': ['rubricee', 'ee', 'exceeding', 'exceedingexpectations'],
    'rubricMe': ['rubricme', 'me', 'meeting', 'meetingexpectations'],
    'rubricAe': ['rubricae', 'ae', 'approaching', 'approachingexpectations'],
    'rubricBe': ['rubricbe', 'be', 'below', 'developing', 'belowexpectations'],
  });

  const required = [
    'classroom',
    'subject',
    'strandCode',
    'strandTitle',
    'substrandCode',
    'substrandTitle',
    'learningOutcome',
  ];
  final missing = parsed.missing.where(required.contains).toList();
  if (missing.isNotEmpty) {
    return SchemeImportPlan(
      strands: const [],
      substrands: const [],
      errors: ['Missing required column(s): ${missing.join(', ')}.'],
    );
  }
  if (parsed.records.isEmpty) {
    return const SchemeImportPlan(
      strands: [],
      substrands: [],
      errors: ['No data rows found below the header.'],
    );
  }
  if (parsed.records.length > maxImportRows) {
    return SchemeImportPlan(
      strands: const [],
      substrands: const [],
      errors: [
        'Too many rows (${parsed.records.length}). Import at most $maxImportRows at a time.'
      ],
    );
  }

  final subjectLookup = _subjectLookupMap(state);
  final existingStrandByKey = <String, SchemeStrandEntity>{
    for (final s in state.strands)
      '${s.classroomId}|${s.subjectId}|${s.code.trim().toLowerCase()}': s,
  };
  final existingSubByKey = <String, SchemeSubstrandEntity>{
    for (final sub in state.substrands)
      '${sub.strandId}|${sub.code.trim().toLowerCase()}': sub,
  };

  final stagedStrands = <String, SchemeStrandEntity>{};
  final stagedSubstrands = <String, SchemeSubstrandEntity>{};
  final errors = <String>[];
  final warnings = <String>[];
  var newStrands = 0;
  var updatedStrands = 0;
  var newSubstrands = 0;
  var updatedSubstrands = 0;

  for (var i = 0; i < parsed.records.length; i++) {
    final rec = parsed.records[i];
    final line = parsed.rowNumbers[i];

    final classRes = _resolveClassroom(state, rec['classroom'] ?? '');
    if (classRes.classroom == null) {
      errors.add('Row $line: ${classRes.error}');
      continue;
    }
    final classroom = classRes.classroom!;

    final subjRaw = (rec['subject'] ?? '').trim();
    final subject = subjectLookup[subjRaw.toLowerCase()] ??
        subjectLookup[normalizeHeader(subjRaw)];
    if (subject == null) {
      errors.add('Row $line: unknown subject "$subjRaw".');
      continue;
    }

    final strandCode = (rec['strandCode'] ?? '').trim();
    final strandTitle = (rec['strandTitle'] ?? '').trim();
    final subCode = (rec['substrandCode'] ?? '').trim();
    final subTitle = (rec['substrandTitle'] ?? '').trim();
    final outcome = (rec['learningOutcome'] ?? '').trim();

    if (strandCode.isEmpty || strandTitle.isEmpty) {
      errors.add('Row $line: strand_code and strand_title are required.');
      continue;
    }
    if (subCode.isEmpty || subTitle.isEmpty) {
      errors.add('Row $line: substrand_code and substrand_title are required.');
      continue;
    }
    if (outcome.isEmpty) {
      errors.add('Row $line: learning_outcome is required.');
      continue;
    }

    final rawLessons = (rec['targetLessons'] ?? '').trim();
    var targetLessons = 4;
    if (rawLessons.isNotEmpty) {
      final parsedLessons = int.tryParse(rawLessons);
      if (parsedLessons == null || parsedLessons <= 0) {
        errors.add('Row $line: target_lessons "$rawLessons" must be a positive integer.');
        continue;
      }
      targetLessons = parsedLessons;
    }

    final termRaw = (rec['term'] ?? '').trim();
    final term = termRaw.isEmpty ? 'Term 1' : termRaw;

    final strandKey =
        '${classroom.id}|${subject.id}|${strandCode.toLowerCase()}';
    var strand = stagedStrands[strandKey];
    if (strand == null) {
      final existingStrand = existingStrandByKey[strandKey];
      if (existingStrand != null) {
        strand = existingStrand.copyWith(
          title: strandTitle,
          term: term,
        );
        updatedStrands++;
      } else {
        strand = SchemeStrandEntity(
          id: 'str_${_slug(classroom.id)}_${_slug(subject.code)}_${_slug(strandCode)}',
          classroomId: classroom.id,
          subjectId: subject.id,
          code: strandCode,
          title: strandTitle,
          term: term,
          createdByTeacherId: defaultTeacherId,
        );
        newStrands++;
      }
      stagedStrands[strandKey] = strand;
    }

    final subKey = '${strand.id}|${subCode.toLowerCase()}';
    final existingSub = existingSubByKey[subKey];
    final rubrics = <String, String>{
      if ((rec['rubricEe'] ?? '').trim().isNotEmpty)
        'EE': rec['rubricEe']!.trim(),
      if ((rec['rubricMe'] ?? '').trim().isNotEmpty)
        'ME': rec['rubricMe']!.trim(),
      if ((rec['rubricAe'] ?? '').trim().isNotEmpty)
        'AE': rec['rubricAe']!.trim(),
      if ((rec['rubricBe'] ?? '').trim().isNotEmpty)
        'BE': rec['rubricBe']!.trim(),
    };

    if (stagedSubstrands.containsKey(subKey)) {
      warnings.add(
        'Row $line: duplicate substrand "$subCode" in same import batch — keeping latest row.',
      );
    } else if (existingSub != null) {
      updatedSubstrands++;
    } else {
      newSubstrands++;
    }

    stagedSubstrands[subKey] = SchemeSubstrandEntity(
      id: existingSub?.id ??
          'sub_${_slug(classroom.id)}_${_slug(subject.code)}_${_slug(subCode)}',
      strandId: strand.id,
      subjectId: subject.id,
      code: subCode,
      title: subTitle,
      learningOutcome: outcome,
      targetLessons: targetLessons,
      weekLabel: (rec['week'] ?? '').trim(),
      indicators: splitMultiValueCell(rec['indicators'] ?? ''),
      keyInquiryQuestions:
          splitMultiValueCell(rec['keyInquiryQuestions'] ?? ''),
      learningExperiences: (rec['learningExperiences'] ?? '').trim(),
      learningResources: splitMultiValueCell(rec['learningResources'] ?? ''),
      assessmentMethods: splitMultiValueCell(rec['assessmentMethods'] ?? ''),
      suggestedEvidence: (rec['suggestedEvidence'] ?? '').trim(),
      coreCompetencies: splitMultiValueCell(rec['coreCompetencies'] ?? ''),
      coreValues: splitMultiValueCell(rec['coreValues'] ?? ''),
      pciFocus: splitMultiValueCell(rec['pciFocus'] ?? ''),
      rubrics: rubrics,
    );
  }

  return SchemeImportPlan(
    strands: stagedStrands.values.toList(),
    substrands: stagedSubstrands.values.toList(),
    errors: errors,
    warnings: warnings,
    newStrandsCount: newStrands,
    updatedStrandsCount: updatedStrands,
    newSubstrandsCount: newSubstrands,
    updatedSubstrandsCount: updatedSubstrands,
  );
}

LessonStatus? _parseLessonStatus(String raw) {
  final norm = normalizeHeader(raw);
  switch (norm) {
    case '':
    case 'planned':
    case 'pending':
    case 'draft':
      return LessonStatus.planned;
    case 'inprogress':
    case 'ongoing':
    case 'active':
      return LessonStatus.inProgress;
    case 'taught':
    case 'completed':
    case 'done':
      return LessonStatus.taught;
    default:
      return null;
  }
}

/// Validates and plans a Lesson Plans spreadsheet import.
/// Resolves classroom + subject + substrand_code to link directly to the Scheme of Work,
/// and automatically inherits any blank outcome, inquiry questions, experiences, resources,
/// or assessment activity from the matched SchemeSubstrandEntity.
LessonPlanImportPlan planLessonPlanImport(
  SchoolEcsState state,
  String rawText, {
  required String defaultTeacherId,
  DateTime? now,
}) {
  final parsed = toRecords(parseCsv(rawText), const {
    'classroom': ['classroom', 'class', 'grade', 'gradelevel', 'classname'],
    'subject': ['subject', 'subjectcode', 'learningarea', 'studyarea'],
    'substrandCode': ['substrandcode', 'substrand', 'substrandno', 'code'],
    'week': ['week', 'weeknumber', 'weekno'],
    'title': ['lessontitle', 'title', 'lessonfocus', 'topic'],
    'scheduledDate': ['scheduleddate', 'date', 'lessondate'],
    'periods': ['periods', 'periodsallocated', 'lessons', 'duration'],
    'status': ['status', 'lessonstatus'],
    'lessonsDelivered': ['lessonsdelivered', 'delivered'],
    'teacher': ['teacher', 'teacheremail', 'teachername', 'assignedteacher'],
    'specificLearningOutcomes': [
      'specificlearningoutcomes',
      'learningoutcome',
      'learningoutcomes',
      'slo',
    ],
    'keyInquiryQuestions': ['keyinquiryquestions', 'inquiryquestions', 'kiq'],
    'learningExperiences': ['learningexperiences', 'activities'],
    'learningResources': ['learningresources', 'resources', 'materials'],
    'assessmentActivity': ['assessmentactivity', 'assessment', 'assessmentmethod'],
    'reflectionNote': ['reflectionnote', 'reflection', 'notes', 'remarks'],
  });

  const required = [
    'classroom',
    'subject',
    'substrandCode',
    'title',
    'scheduledDate',
  ];
  final missing = parsed.missing.where(required.contains).toList();
  if (missing.isNotEmpty) {
    return LessonPlanImportPlan(
      plans: const [],
      errors: ['Missing required column(s): ${missing.join(', ')}.'],
    );
  }
  if (parsed.records.isEmpty) {
    return const LessonPlanImportPlan(
      plans: [],
      errors: ['No data rows found below the header.'],
    );
  }
  if (parsed.records.length > maxImportRows) {
    return LessonPlanImportPlan(
      plans: const [],
      errors: [
        'Too many rows (${parsed.records.length}). Import at most $maxImportRows at a time.'
      ],
    );
  }

  final subjectLookup = _subjectLookupMap(state);
  final strandById = {for (final st in state.strands) st.id: st};
  final teacherLookup = <String, TeacherEntity>{};
  for (final t in state.teachers) {
    teacherLookup[t.id.trim().toLowerCase()] = t;
    teacherLookup[t.email.trim().toLowerCase()] = t;
    teacherLookup[t.name.trim().toLowerCase()] = t;
  }

  final existingPlanByKey = <String, LessonPlanEntity>{
    for (final lp in state.lessonPlans)
      '${lp.classroomId}|${lp.substrandId}|${lp.scheduledDate}|${lp.title.trim().toLowerCase()}':
          lp,
  };

  final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final plans = <LessonPlanEntity>[];
  final errors = <String>[];
  final warnings = <String>[];
  var newCount = 0;
  var updatedCount = 0;
  var inheritedFieldsCount = 0;

  for (var i = 0; i < parsed.records.length; i++) {
    final rec = parsed.records[i];
    final line = parsed.rowNumbers[i];

    final classRes = _resolveClassroom(state, rec['classroom'] ?? '');
    if (classRes.classroom == null) {
      errors.add('Row $line: ${classRes.error}');
      continue;
    }
    final classroom = classRes.classroom!;

    final subjRaw = (rec['subject'] ?? '').trim();
    final subject = subjectLookup[subjRaw.toLowerCase()] ??
        subjectLookup[normalizeHeader(subjRaw)];
    if (subject == null) {
      errors.add('Row $line: unknown subject "$subjRaw".');
      continue;
    }

    final subCode = (rec['substrandCode'] ?? '').trim();
    if (subCode.isEmpty) {
      errors.add('Row $line: substrand_code is required.');
      continue;
    }

    // Match substrand scoped to (classroom + subject) first, fallback to subject-wide.
    final classScopedSub = state.substrands.where((sub) {
      if (sub.subjectId != subject.id) return false;
      if (sub.code.trim().toLowerCase() != subCode.toLowerCase()) return false;
      final parentStrand = strandById[sub.strandId];
      return parentStrand?.classroomId == classroom.id;
    }).firstOrNull;

    final fallbackSub = classScopedSub ??
        state.substrands
            .where(
              (sub) =>
                  sub.subjectId == subject.id &&
                  sub.code.trim().toLowerCase() == subCode.toLowerCase(),
            )
            .firstOrNull;

    if (fallbackSub == null) {
      errors.add(
        'Row $line: substrand "$subCode" not found in Schemes of Work for ${subject.name}. Import Schemes first.',
      );
      continue;
    }
    if (classScopedSub == null) {
      warnings.add(
        'Row $line: substrand "$subCode" matched via ${subject.name} global scheme rather than ${classroom.name} scheme.',
      );
    }

    final title = (rec['title'] ?? '').trim();
    if (title.isEmpty) {
      errors.add('Row $line: lesson_title is required.');
      continue;
    }

    final date = (rec['scheduledDate'] ?? '').trim();
    if (!isRealIsoDate(date)) {
      errors.add('Row $line: scheduled_date "$date" must be YYYY-MM-DD.');
      continue;
    }

    final status = _parseLessonStatus(rec['status'] ?? '');
    if (status == null) {
      errors.add(
        'Row $line: unknown status "${rec['status']}". Use planned, in_progress, or taught.',
      );
      continue;
    }

    var periods = 1;
    final rawPeriods = (rec['periods'] ?? '').trim();
    if (rawPeriods.isNotEmpty) {
      final parsedPeriods = int.tryParse(rawPeriods);
      if (parsedPeriods == null || parsedPeriods <= 0) {
        errors.add('Row $line: periods "$rawPeriods" must be a positive integer.');
        continue;
      }
      periods = parsedPeriods;
    }

    var delivered = status == LessonStatus.taught
        ? periods
        : (status == LessonStatus.inProgress ? 1 : 0);
    final rawDelivered = (rec['lessonsDelivered'] ?? '').trim();
    if (rawDelivered.isNotEmpty) {
      final parsedDelivered = int.tryParse(rawDelivered);
      if (parsedDelivered == null || parsedDelivered < 0) {
        errors.add(
          'Row $line: lessons_delivered "$rawDelivered" must be 0 or higher.',
        );
        continue;
      }
      delivered = parsedDelivered;
    }

    var teacherId = defaultTeacherId;
    final rawTeacher = (rec['teacher'] ?? '').trim();
    if (rawTeacher.isNotEmpty) {
      final matchedTeacher = teacherLookup[rawTeacher.toLowerCase()];
      if (matchedTeacher == null) {
        errors.add('Row $line: unknown teacher "$rawTeacher".');
        continue;
      }
      teacherId = matchedTeacher.id;
    }

    final key =
        '${classroom.id}|${fallbackSub.id}|$date|${title.toLowerCase()}';
    final existing = existingPlanByKey[key];
    if (existing != null) {
      updatedCount++;
    } else {
      newCount++;
    }

    final rawOutcome = (rec['specificLearningOutcomes'] ?? '').trim();
    final rawKiq = splitMultiValueCell(rec['keyInquiryQuestions'] ?? '');
    final rawExp = (rec['learningExperiences'] ?? '').trim();
    final rawRes = splitMultiValueCell(rec['learningResources'] ?? '');
    final rawAssess = (rec['assessmentActivity'] ?? '').trim();

    if (rawOutcome.isEmpty && fallbackSub.learningOutcome.trim().isNotEmpty) {
      inheritedFieldsCount++;
    }
    if (rawKiq.isEmpty && fallbackSub.keyInquiryQuestions.isNotEmpty) {
      inheritedFieldsCount++;
    }
    if (rawExp.isEmpty && fallbackSub.learningExperiences.trim().isNotEmpty) {
      inheritedFieldsCount++;
    }
    if (rawRes.isEmpty && fallbackSub.learningResources.isNotEmpty) {
      inheritedFieldsCount++;
    }
    if (rawAssess.isEmpty &&
        (fallbackSub.assessmentMethods.isNotEmpty ||
            fallbackSub.suggestedEvidence.trim().isNotEmpty)) {
      inheritedFieldsCount++;
    }

    final draft = LessonPlanEntity(
      id: existing?.id ?? 'lp_imp_${stamp}_$i',
      teacherId: teacherId,
      classroomId: classroom.id,
      subjectId: fallbackSub.subjectId,
      strandId: fallbackSub.strandId,
      substrandId: fallbackSub.id,
      timetableSlotId: existing?.timetableSlotId,
      title: title,
      scheduledDate: date,
      lessonsDelivered: delivered,
      status: status,
      reflectionNote: (rec['reflectionNote'] ?? '').trim(),
      weekNumber: (rec['week'] ?? '').trim(),
      periodsAllocated: periods,
      specificLearningOutcomes: rawOutcome,
      keyInquiryQuestions: rawKiq,
      learningExperiences: rawExp,
      learningResources: rawRes,
      assessmentActivity: rawAssess,
    ).inheritMissingFromSubstrand(fallbackSub);

    plans.add(draft);
  }

  return LessonPlanImportPlan(
    plans: plans,
    errors: errors,
    warnings: warnings,
    newPlansCount: newCount,
    updatedPlansCount: updatedCount,
    inheritedFieldsCount: inheritedFieldsCount,
  );
}

/// Validates and plans a Learner roster spreadsheet import (CSV / Excel TSV / paste).
/// Supports an optional `classroom` column; when omitted or blank, falls back to [fallbackClassroomId].
LearnerImportPlan planLearnerImport(
  SchoolEcsState state,
  String rawText, {
  String? fallbackClassroomId,
  DateTime? now,
}) {
  final parsed = toRecords(parseCsv(rawText), const {
    'admissionNo': [
      'admissionno',
      'admission',
      'adm',
      'admno',
      'admissionnumber',
    ],
    'name': ['name', 'fullname', 'learner', 'learnername', 'student'],
    'classroom': ['classroom', 'class', 'grade', 'classname'],
    'parentName': ['parentname', 'guardian', 'guardianname', 'parent'],
    'parentEmail': ['parentemail', 'guardianemail', 'email'],
    'guardianPhone': ['guardianphone', 'phone', 'parentphone', 'mobile'],
    'registeredAt': ['registeredat', 'date', 'enrolledat', 'admissiondate'],
    'status': ['status', 'enrollmentstatus'],
  });

  const required = ['admissionNo', 'name'];
  final missing = parsed.missing.where(required.contains).toList();
  if (missing.isNotEmpty) {
    return LearnerImportPlan(
      learners: const [],
      errors: ['Missing required column(s): ${missing.join(', ')}.'],
    );
  }
  if (parsed.records.isEmpty) {
    return const LearnerImportPlan(
      learners: [],
      errors: ['No data rows found below the header.'],
    );
  }
  if (parsed.records.length > maxImportRows) {
    return LearnerImportPlan(
      learners: const [],
      errors: [
        'Too many rows (${parsed.records.length}). Import at most $maxImportRows at a time.'
      ],
    );
  }

  final fallbackClass = (fallbackClassroomId != null &&
          state.classrooms.any((c) => c.id == fallbackClassroomId))
      ? state.classrooms.firstWhere((c) => c.id == fallbackClassroomId)
      : state.classrooms.firstOrNull;
  final existingByAdm = <String, LearnerEntity>{
    for (final l in state.learners) l.admissionNo.trim().toLowerCase(): l,
  };
  final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final defaultDate = (now ?? DateTime.now()).toIso8601String().substring(0, 10);
  final seenAdm = <String>{};
  final learners = <LearnerEntity>[];
  final errors = <String>[];
  var newCount = 0;
  var updatedCount = 0;

  for (var i = 0; i < parsed.records.length; i++) {
    final rec = parsed.records[i];
    final line = parsed.rowNumbers[i];
    final adm = (rec['admissionNo'] ?? '').trim();
    final name = (rec['name'] ?? '').trim();
    if (adm.isEmpty || name.isEmpty) {
      errors.add('Row $line: admission_no and name are required.');
      continue;
    }
    final admKey = adm.toLowerCase();
    if (seenAdm.contains(admKey)) {
      errors.add('Row $line: duplicate admission_no "$adm" in batch.');
      continue;
    }

    final rawClass = (rec['classroom'] ?? '').trim();
    ClassroomEntity? resolvedClass;
    if (rawClass.isEmpty) {
      resolvedClass = fallbackClass;
      if (resolvedClass == null) {
        errors.add('Row $line: classroom is required because no default classroom exists.');
        continue;
      }
    } else {
      final res = _resolveClassroom(state, rawClass);
      if (res.classroom == null) {
        errors.add('Row $line: ${res.error}');
        continue;
      }
      resolvedClass = res.classroom;
    }

    final rawDate = (rec['registeredAt'] ?? '').trim();
    if (rawDate.isNotEmpty && !isRealIsoDate(rawDate)) {
      errors.add('Row $line: registered_at "$rawDate" must be YYYY-MM-DD.');
      continue;
    }

    final existing = existingByAdm[admKey];
    if (existing != null) {
      updatedCount++;
    } else {
      newCount++;
    }
    seenAdm.add(admKey);

    final rawParent = (rec['parentName'] ?? '').trim();
    final rawEmail = (rec['parentEmail'] ?? '').trim();
    final rawPhone = (rec['guardianPhone'] ?? '').trim();
    final rawStatus = (rec['status'] ?? '').trim();

    learners.add(
      LearnerEntity(
        id: existing?.id ?? 'lrn_${stamp}_$i',
        name: name,
        admissionNo: adm,
        classroomId: resolvedClass!.id,
        locationId: existing?.locationId,
        parentName: rawParent.isNotEmpty
            ? rawParent
            : (existing?.parentName ?? 'Guardian'),
        parentEmail: rawEmail.isNotEmpty
            ? rawEmail
            : (existing?.parentEmail ?? 'parent@school.org'),
        guardianPhone: rawPhone.isNotEmpty
            ? rawPhone
            : (existing?.guardianPhone ?? '+254 700 000000'),
        registeredAt: rawDate.isNotEmpty
            ? rawDate
            : (existing?.registeredAt ?? defaultDate),
        enrollmentStatus: rawStatus.isNotEmpty
            ? rawStatus
            : (existing?.enrollmentStatus ?? 'Active'),
        internalHealthNote: existing?.internalHealthNote ?? '',
        customFields: existing?.customFields ?? const {},
      ),
    );
  }

  return LearnerImportPlan(
    learners: learners,
    errors: errors,
    newCount: newCount,
    updatedCount: updatedCount,
  );
}

/// Generates a school-aware Scheme of Work Excel CSV template pre-populated with
/// real classroom names and subject codes so teachers avoid typo lookup failures.
String buildSchemeEntryTemplateCsv(
  SchoolEcsState state, {
  String? classroomId,
  String? subjectId,
}) {
  final classrooms = (classroomId != null &&
          classroomId.isNotEmpty &&
          classroomId != 'ALL')
      ? state.classrooms.where((c) => c.id == classroomId).toList()
      : state.classrooms.take(1).toList();
  final subjects = (subjectId != null &&
          subjectId.isNotEmpty &&
          subjectId != 'ALL')
      ? state.subjects.where((s) => s.id == subjectId).toList()
      : state.subjects.take(2).toList();

  if (classrooms.isEmpty || subjects.isEmpty) {
    return schemeCsvTemplate;
  }

  final rows = <List<String>>[
    const [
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
    ],
  ];

  final targetClass = classrooms.first;
  for (var i = 0; i < subjects.length; i++) {
    final subj = subjects[i];
    rows.add([
      targetClass.name,
      subj.code,
      'Term 1',
      'Weeks ${i * 2 + 1}-${i * 2 + 2}',
      '1.0',
      '${subj.name} Core Strand ${i + 1}',
      '1.${i + 1}',
      'Foundational Concept ${i + 1}',
      'Demonstrate practical understanding of ${subj.name.toLowerCase()} concept ${i + 1}.',
      '6',
      'Explains key rule clearly;Applies concept in guided activity',
      'How do we apply ${subj.name.toLowerCase()} in everyday tasks?',
      'Learners work in pairs to investigate practical examples and share solutions.',
      'Course textbook;Activity cards;Concrete manipulatives',
      'Observation;Oral questioning;Written exercise',
      'Completed group worksheet and learner reflection note',
      'Critical Thinking & Problem Solving;Communication & Collaboration',
      'Responsibility;Respect',
      'Life Skills Education',
      'Applies concepts independently and explains reasoning accurately.',
      'Completes standard tasks accurately with minimal guidance.',
      'Completes basic tasks with structured teacher prompts.',
      'Requires concrete modeling and step-by-step guidance.',
    ]);
  }
  return formatSpreadsheet(rows);
}

/// Generates a pre-linked Lesson Plan Excel CSV template containing real substrands
/// from the school's Schemes of Work. Instructional columns stay blank so auto-inheritance fills them on import.
String buildLessonPlanEntryTemplateCsv(
  SchoolEcsState state, {
  String? classroomId,
  String? subjectId,
  DateTime? date,
}) {
  final effectiveClass = (classroomId != null &&
          classroomId.isNotEmpty &&
          classroomId != 'ALL')
      ? state.classrooms.where((c) => c.id == classroomId).firstOrNull
      : state.classrooms.firstOrNull;
  if (effectiveClass == null) {
    return lessonPlanCsvTemplate;
  }

  final strandById = {for (final st in state.strands) st.id: st};
  final subjectById = {for (final s in state.subjects) s.id: s};
  final matchedSubstrands = state.substrands.where((sub) {
    final st = strandById[sub.strandId];
    if (st == null || st.classroomId != effectiveClass.id) return false;
    if (subjectId != null &&
        subjectId.isNotEmpty &&
        subjectId != 'ALL' &&
        sub.subjectId != subjectId) {
      return false;
    }
    return true;
  }).take(15).toList();

  if (matchedSubstrands.isEmpty) {
    return lessonPlanCsvTemplate;
  }

  final isoDate = (date ?? DateTime.now()).toIso8601String().substring(0, 10);
  final defaultTeacher = state.teachers
          .where((t) => t.id == effectiveClass.classTeacherId)
          .firstOrNull ??
      state.teachers.firstOrNull;

  final rows = <List<String>>[
    const [
      'classroom',
      'subject',
      'substrand_code',
      'week',
      'lesson_title',
      'scheduled_date',
      'periods',
      'status',
      'lessons_delivered',
      'teacher',
      'specific_learning_outcomes',
      'key_inquiry_questions',
      'learning_experiences',
      'learning_resources',
      'assessment_activity',
      'reflection_note',
    ],
  ];

  for (final sub in matchedSubstrands) {
    final subj = subjectById[sub.subjectId];
    if (subj == null) continue;
    rows.add([
      effectiveClass.name,
      subj.code,
      sub.code,
      sub.weekLabel.isNotEmpty ? sub.weekLabel : 'Week 1',
      '${sub.title} — Lesson 1',
      isoDate,
      '1',
      'planned',
      '0',
      defaultTeacher?.email ?? '',
      '',
      '',
      '',
      '',
      '',
      '',
    ]);
  }

  return rows.length <= 1 ? lessonPlanCsvTemplate : formatSpreadsheet(rows);
}

/// Generates a pre-filled Class Assessment Book Excel CSV sheet listing every
/// active learner in [classroomId] against the chosen [substrandId] so teachers only enter scores.
String buildAssessmentEntryTemplateCsv(
  SchoolEcsState state, {
  String? classroomId,
  String? substrandId,
  DateTime? date,
}) {
  final effectiveClass = (classroomId != null &&
          classroomId.isNotEmpty &&
          classroomId != 'ALL')
      ? state.classrooms.where((c) => c.id == classroomId).firstOrNull
      : state.classrooms.firstOrNull;
  if (effectiveClass == null) {
    return assessmentCsvTemplate;
  }

  final classLearners = state.learners
      .where(
        (l) =>
            l.classroomId == effectiveClass.id && l.enrollmentStatus != 'Alumni',
      )
      .toList();
  final strandById = {for (final st in state.strands) st.id: st};
  final targetSub = (substrandId != null && substrandId.isNotEmpty)
      ? state.substrands.where((s) => s.id == substrandId).firstOrNull
      : state.substrands.where((sub) {
          final st = strandById[sub.strandId];
          return st?.classroomId == effectiveClass.id;
        }).firstOrNull ?? state.substrands.firstOrNull;

  if (classLearners.isEmpty || targetSub == null) {
    return assessmentCsvTemplate;
  }

  final isoDate = (date ?? DateTime.now()).toIso8601String().substring(0, 10);
  final existingByLearner = {
    for (final a in state.assessments.where((a) => a.substrandId == targetSub.id))
      a.learnerId: a,
  };

  final rows = <List<String>>[
    const [
      'admission_no',
      'substrand_code',
      'date',
      'score',
      'mastery',
      'type',
      'comment',
    ],
  ];

  for (final learner in classLearners) {
    final existing = existingByLearner[learner.id];
    rows.add([
      learner.admissionNo,
      targetSub.code,
      existing?.date ?? isoDate,
      existing != null ? '${existing.scorePercent}' : '',
      existing != null ? existing.mastery.shortCode : '',
      existing?.assessmentType.key ?? 'formative',
      existing?.performanceComment ?? '',
    ]);
  }
  return formatSpreadsheet(rows);
}

/// Generates a Learner Roster CSV template pre-filled with the selected classroom name.
String buildLearnerEntryTemplateCsv(
  SchoolEcsState state, {
  String? classroomId,
  DateTime? date,
}) {
  final cls = (classroomId != null &&
          classroomId.isNotEmpty &&
          classroomId != 'ALL')
      ? state.classrooms.where((c) => c.id == classroomId).firstOrNull
      : state.classrooms.firstOrNull;
  if (cls == null) {
    return learnerCsvTemplate;
  }
  final isoDate = (date ?? DateTime.now()).toIso8601String().substring(0, 10);
  return formatSpreadsheet([
    const [
      'admission_no',
      'name',
      'classroom',
      'parent_name',
      'parent_email',
      'guardian_phone',
      'registered_at',
      'status',
    ],
    [
      'ADM-2026-050',
      'Faith Wanjiku',
      cls.name,
      'Mary Wanjiku',
      'mary.wanjiku@family.org',
      '+254 711 123456',
      isoDate,
      'Active',
    ],
    [
      'ADM-2026-051',
      'Brian Otieno',
      cls.name,
      'Peter Otieno',
      'peter.otieno@family.org',
      '+254 722 654321',
      isoDate,
      'Active',
    ],
  ]);
}

/// Generates a Staff / Teachers CSV template using real subject names configured in the school.
String buildStaffEntryTemplateCsv(SchoolEcsState state) {
  if (state.subjects.isEmpty) {
    return staffCsvTemplate;
  }
  final subjectSample = state.subjects.take(2).map((s) => s.code).join(';');
  return formatSpreadsheet([
    const ['name', 'email', 'subjects'],
    ['Jane Wanjiru', 'jane.wanjiru@school.edu', subjectSample],
  ]);
}

