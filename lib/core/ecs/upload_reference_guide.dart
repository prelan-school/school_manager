import 'package:schola_ecs/features/learners/domain/learner.dart';
import 'package:schola_ecs/features/schemes/domain/scheme_nodes.dart';

import '../utils/csv_parse.dart';
import 'ecs_seed_data.dart';
import 'school_entity.dart';

class UploadColumnSpec {
  const UploadColumnSpec({
    required this.header,
    required this.requiredInUpload,
    required this.acceptedValues,
    this.aliases = const [],
    this.inheritsFromScheme = false,
  });

  final String header;
  final bool requiredInUpload;
  final String acceptedValues;
  final List<String> aliases;
  final bool inheritsFromScheme;
}

class UploadTemplateGuideSpec {
  const UploadTemplateGuideSpec({
    required this.id,
    required this.title,
    required this.templateFileName,
    required this.summary,
    required this.keyDependencyNote,
    required this.columns,
  });

  final String id;
  final String title;
  final String templateFileName;
  final String summary;
  final String keyDependencyNote;
  final List<UploadColumnSpec> columns;
}

const List<UploadTemplateGuideSpec> uploadTemplateFieldSpecs = [
  UploadTemplateGuideSpec(
    id: 'schemes',
    title: 'Schemes of Work & CBE Rubrics',
    templateFileName: 'schemes-of-work-template.csv',
    summary:
        'Imports Strands, Substrands, Learning Outcomes, Resources, Assessment Methods, and CBE Rubrics.',
    keyDependencyNote:
        'Import Schemes BEFORE Lesson Plans or Assessment Scores so substrand_code values exist in the workspace.',
    columns: [
      UploadColumnSpec(
        header: 'grade',
        requiredInUpload: true,
        acceptedValues:
            'Whole-grade label or shorthand (e.g. "Grade 5", "5", "G5", "grade_5", "PP1", "Creche"). Shared automatically across all streams of that grade; legacy classroom names also map to their grade.',
        aliases: ['grade_level', 'classroom', 'class_name', 'class', 'stream'],
      ),
      UploadColumnSpec(
        header: 'subject_code',
        requiredInUpload: true,
        acceptedValues:
            'Subject code (e.g. MATH, ENG, KISW, SCI). Case-insensitive. Check the Subjects table below for valid learning area codes.',
        aliases: ['subject', 'learning_area', 'study_area'],
      ),
      UploadColumnSpec(
        header: 'term',
        requiredInUpload: false,
        acceptedValues:
            'Term 1, Term 2, Term 3 (also accepts 1, 2, 3, T1, T2, T3). Defaults to Term 1 if blank.',
        aliases: ['academic_term'],
      ),
      UploadColumnSpec(
        header: 'week',
        requiredInUpload: false,
        acceptedValues:
            'Week 1, Weeks 1-2, or shorthand (1, w1, 1-2). Normalized automatically.',
        aliases: ['weeks', 'week_label', 'week_no'],
      ),
      UploadColumnSpec(
        header: 'strand_code',
        requiredInUpload: true,
        acceptedValues:
            'Alphanumeric strand code (e.g. STR-M1). Used to group substrands under the same strand.',
        aliases: ['strand_no', 'strand_number'],
      ),
      UploadColumnSpec(
        header: 'strand_title',
        requiredInUpload: true,
        acceptedValues: 'Strand heading text.',
        aliases: ['strand', 'strand_name'],
      ),
      UploadColumnSpec(
        header: 'substrand_code',
        requiredInUpload: true,
        acceptedValues:
            'Unique alphanumeric substrand code within the strand (e.g. 1.1, 1.2). Referenced later by Lesson Plans & Assessments.',
        aliases: ['substrand_no', 'substrand_number', 'code'],
      ),
      UploadColumnSpec(
        header: 'substrand_title',
        requiredInUpload: true,
        acceptedValues: 'Substrand heading text.',
        aliases: ['substrand', 'substrand_name'],
      ),
      UploadColumnSpec(
        header: 'learning_outcome',
        requiredInUpload: true,
        acceptedValues:
            'Specific learning outcome statement for this substrand.',
        aliases: [
          'learning_outcomes',
          'specific_learning_outcome',
          'outcome',
          'slo',
        ],
      ),
      UploadColumnSpec(
        header: 'target_lessons',
        requiredInUpload: false,
        acceptedValues: 'Positive integer (e.g. 4, 6). Defaults to 4 if blank.',
        aliases: ['lessons', 'lessons_allocated', 'periods'],
      ),
      UploadColumnSpec(
        header: 'indicators',
        requiredInUpload: false,
        acceptedValues: 'Multiple items separated by semicolon ";" or "|".',
        aliases: ['specific_indicators', 'performance_indicators'],
      ),
      UploadColumnSpec(
        header: 'key_inquiry_questions',
        requiredInUpload: false,
        acceptedValues: 'Multiple questions separated by semicolon ";" or "|".',
        aliases: ['inquiry_questions', 'kiq'],
      ),
      UploadColumnSpec(
        header: 'learning_experiences',
        requiredInUpload: false,
        acceptedValues: 'Free-text description of learner activities.',
        aliases: ['suggested_learning_experiences', 'activities'],
      ),
      UploadColumnSpec(
        header: 'learning_resources',
        requiredInUpload: false,
        acceptedValues:
            'Comma-separated Learning Resource codes (e.g. "LR-FRC, LR-PVG") or registered names from Catalog below.',
        aliases: ['resources', 'materials', 'tlrs'],
      ),
      UploadColumnSpec(
        header: 'assessment_methods',
        requiredInUpload: false,
        acceptedValues:
            'Comma-separated Assessment Method codes (e.g. "OBS, ORL, WRT") or registered names from Catalog below.',
        aliases: ['assessment_method', 'assessment_tools'],
      ),
      UploadColumnSpec(
        header: 'suggested_evidence',
        requiredInUpload: false,
        acceptedValues: 'Expected learner portfolio or classwork artifact.',
        aliases: ['evidence', 'portfolio_evidence'],
      ),
      UploadColumnSpec(
        header: 'core_competencies',
        requiredInUpload: false,
        acceptedValues:
            'Registered Core Competency codes separated by semicolon ";" (e.g. CC-CTP;CC-COM). Full names are matched too. Codes are listed in the school content codes reference.',
        aliases: ['competencies'],
      ),
      UploadColumnSpec(
        header: 'core_values',
        requiredInUpload: false,
        acceptedValues:
            'Registered Core Value codes separated by semicolon ";" (e.g. CV-RSP;CV-INT). Full names are matched too. Codes are listed in the school content codes reference.',
        aliases: ['values'],
      ),
      UploadColumnSpec(
        header: 'pci_focus',
        requiredInUpload: false,
        acceptedValues:
            'Registered PCI codes separated by semicolon ";" (e.g. PCI-FIN;PCI-ENV). Full names are matched too. Codes are listed in the school content codes reference.',
        aliases: ['pcis', 'pertinent_contemporary_issues'],
      ),
      UploadColumnSpec(
        header: 'rubric_ee',
        requiredInUpload: false,
        acceptedValues:
            'Registered EE Rubric code (e.g. RUB-EE-NUM) or custom Exceeding Expectations (75-100%) descriptor text.',
        aliases: ['ee', 'exceeding'],
      ),
      UploadColumnSpec(
        header: 'rubric_me',
        requiredInUpload: false,
        acceptedValues:
            'Registered ME Rubric code (e.g. RUB-ME-NUM) or custom Meeting Expectations (50-74%) descriptor text.',
        aliases: ['me', 'meeting'],
      ),
      UploadColumnSpec(
        header: 'rubric_ae',
        requiredInUpload: false,
        acceptedValues:
            'Registered AE Rubric code (e.g. RUB-AE-NUM) or custom Approaching Expectations (25-49%) descriptor text.',
        aliases: ['ae', 'approaching'],
      ),
      UploadColumnSpec(
        header: 'rubric_be',
        requiredInUpload: false,
        acceptedValues:
            'Registered BE Rubric code (e.g. RUB-BE-NUM) or custom Below Expectations (0-24%) descriptor text.',
        aliases: ['be', 'below', 'developing'],
      ),
    ],
  ),
  UploadTemplateGuideSpec(
    id: 'lessons',
    title: 'Lesson Plans (Scheme-Linked)',
    templateFileName: 'lesson-plans-template.csv',
    summary:
        'Imports teacher lesson plans linked directly to existing Scheme Substrands via classroom + subject + substrand_code.',
    keyDependencyNote:
        'Use exact classroom name, subject code, and substrand_code from the tables below. Leave instructional columns blank to auto-inherit from the linked Scheme Substrand.',
    columns: [
      UploadColumnSpec(
        header: 'classroom',
        requiredInUpload: true,
        acceptedValues:
            'Exact single classroom name (e.g. "Grade 5A — Acacia"). Must match one classroom.',
        aliases: ['class', 'grade', 'classname'],
      ),
      UploadColumnSpec(
        header: 'subject_code',
        requiredInUpload: true,
        acceptedValues:
            'Subject code matching the Scheme (e.g. MATH). Full subject names are also accepted.',
        aliases: ['subject', 'learning_area', 'study_area'],
      ),
      UploadColumnSpec(
        header: 'substrand_code',
        requiredInUpload: true,
        acceptedValues:
            'Existing Scheme Substrand code for that subject (e.g. "1.1").',
        aliases: ['substrand', 'substrand_no', 'code'],
      ),
      UploadColumnSpec(
        header: 'week',
        requiredInUpload: false,
        acceptedValues: 'Week 1, Weeks 1-2, or shorthand (1, w1).',
        aliases: ['week_number', 'week_no'],
      ),
      UploadColumnSpec(
        header: 'lesson_title',
        requiredInUpload: true,
        acceptedValues: 'Specific lesson topic or focus title.',
        aliases: ['title', 'lesson_focus', 'topic'],
      ),
      UploadColumnSpec(
        header: 'scheduled_date',
        requiredInUpload: true,
        acceptedValues:
            'Strict ISO date YYYY-MM-DD (e.g. 2026-11-24). Determines target academic year.',
        aliases: ['date', 'lesson_date'],
      ),
      UploadColumnSpec(
        header: 'periods',
        requiredInUpload: false,
        acceptedValues: 'Positive integer (e.g. 1, 2). Defaults to 1 if blank.',
        aliases: ['periods_allocated', 'lessons', 'duration'],
      ),
      UploadColumnSpec(
        header: 'status',
        requiredInUpload: false,
        acceptedValues:
            'planned, in_progress, or taught (also accepts pending, draft, ongoing, active, completed, done). Defaults to planned.',
        aliases: ['lesson_status'],
      ),
      UploadColumnSpec(
        header: 'lessons_delivered',
        requiredInUpload: false,
        acceptedValues: 'Integer >= 0. Auto-derived from status if left blank.',
        aliases: ['delivered'],
      ),
      UploadColumnSpec(
        header: 'teacher',
        requiredInUpload: false,
        acceptedValues:
            'Teacher email (recommended) or full name from Teachers table below. Defaults to signed-in uploader.',
        aliases: ['teacher_email', 'teacher_name', 'assigned_teacher'],
      ),
      UploadColumnSpec(
        header: 'specific_learning_outcomes',
        requiredInUpload: false,
        inheritsFromScheme: true,
        acceptedValues:
            'Leave blank to inherit learning_outcome from the matched Scheme Substrand.',
        aliases: ['learning_outcome', 'learning_outcomes', 'slo'],
      ),
      UploadColumnSpec(
        header: 'key_inquiry_questions',
        requiredInUpload: false,
        inheritsFromScheme: true,
        acceptedValues:
            'Semicolon ";" separated. Leave blank to inherit from Scheme Substrand.',
        aliases: ['inquiry_questions', 'kiq'],
      ),
      UploadColumnSpec(
        header: 'learning_experiences',
        requiredInUpload: false,
        inheritsFromScheme: true,
        acceptedValues: 'Leave blank to inherit from Scheme Substrand.',
        aliases: ['activities'],
      ),
      UploadColumnSpec(
        header: 'learning_resources',
        requiredInUpload: false,
        inheritsFromScheme: true,
        acceptedValues:
            'Comma-separated resource codes (e.g. "LR-FRC, LR-PVG"). Leave blank to inherit from Scheme.',
        aliases: ['resources', 'materials', 'tlrs'],
      ),
      UploadColumnSpec(
        header: 'assessment_methods',
        requiredInUpload: false,
        inheritsFromScheme: true,
        acceptedValues:
            'Comma-separated method codes (e.g. "OBS, ORL"). Leave blank to inherit from Scheme.',
        aliases: ['assessment_method', 'method_codes', 'assessment_tools'],
      ),
      UploadColumnSpec(
        header: 'assessment_activity',
        requiredInUpload: false,
        inheritsFromScheme: true,
        acceptedValues:
            'Leave blank to inherit from Scheme assessment methods & evidence.',
        aliases: ['assessment', 'assessment_task'],
      ),
      UploadColumnSpec(
        header: 'reflection_note',
        requiredInUpload: false,
        acceptedValues: 'Optional post-lesson teacher reflection or prep note.',
        aliases: ['reflection', 'notes', 'remarks'],
      ),
    ],
  ),
  UploadTemplateGuideSpec(
    id: 'assessments',
    title: 'CBE Assessment Book Scores',
    templateFileName: 'assessment-scores-template.csv',
    summary:
        'Bulk records learner assessment scores and CBE mastery levels linked by admission_no and substrand_code.',
    keyDependencyNote:
        'Requires valid learner admission_no and existing Scheme substrand_code.',
    columns: [
      UploadColumnSpec(
        header: 'admission_no',
        requiredInUpload: true,
        acceptedValues:
            'Exact learner admission number from Enrolled Learners table (e.g. ADM-2025-014).',
        aliases: ['admission', 'adm', 'adm_no', 'admission_number'],
      ),
      UploadColumnSpec(
        header: 'substrand_code',
        requiredInUpload: true,
        acceptedValues:
            'Scheme substrand_code from the Curriculum Schemes table (e.g. 1.1).',
        aliases: ['substrand', 'code'],
      ),
      UploadColumnSpec(
        header: 'date',
        requiredInUpload: true,
        acceptedValues: 'Strict ISO date YYYY-MM-DD (e.g. 2026-11-24).',
      ),
      UploadColumnSpec(
        header: 'score',
        requiredInUpload: true,
        acceptedValues:
            'Numeric score from 0 to 100 (optional % sign allowed).',
        aliases: ['score_percent', 'percent'],
      ),
      UploadColumnSpec(
        header: 'mastery',
        requiredInUpload: false,
        acceptedValues:
            'EE / exceeding (75-100), ME / meeting (50-74), AE / approaching (25-49), BE / developing (0-24). Auto-calculated from score if blank.',
        aliases: ['level'],
      ),
      UploadColumnSpec(
        header: 'type',
        requiredInUpload: false,
        acceptedValues:
            'formative or summative. Defaults to formative if blank.',
        aliases: ['assessment_type'],
      ),
      UploadColumnSpec(
        header: 'comment',
        requiredInUpload: false,
        acceptedValues: 'Performance comment or remark.',
        aliases: ['performance_comment', 'remark'],
      ),
    ],
  ),
  UploadTemplateGuideSpec(
    id: 'learners',
    title: 'Learners Enrollment Roster',
    templateFileName: 'learners-roster-template.csv',
    summary:
        'Enrolls new learners or updates existing learners matched by admission_no.',
    keyDependencyNote:
        'Create classrooms in School Setup before referencing classroom names in this file.',
    columns: [
      UploadColumnSpec(
        header: 'admission_no',
        requiredInUpload: true,
        acceptedValues: 'Unique alphanumeric learner ID (e.g. ADM-2026-050).',
        aliases: ['admission', 'adm', 'adm_no', 'admission_number'],
      ),
      UploadColumnSpec(
        header: 'name',
        requiredInUpload: true,
        acceptedValues: 'Learner full name.',
        aliases: ['full_name', 'learner', 'learner_name', 'student'],
      ),
      UploadColumnSpec(
        header: 'classroom',
        requiredInUpload: false,
        acceptedValues:
            'Exact classroom name (e.g. "Grade 5A — Acacia"). Falls back to first classroom if omitted.',
        aliases: ['class', 'grade', 'classname'],
      ),
      UploadColumnSpec(
        header: 'parent_name',
        requiredInUpload: false,
        acceptedValues: 'Primary guardian full name.',
        aliases: [
          'guardian',
          'guardian_name',
          'parent',
          'parent/guardian',
          'caregiver',
        ],
      ),
      UploadColumnSpec(
        header: 'parent_email',
        requiredInUpload: false,
        acceptedValues: 'Guardian email address.',
        aliases: ['guardian_email', 'email', 'email_address'],
      ),
      UploadColumnSpec(
        header: 'guardian_phone',
        requiredInUpload: false,
        acceptedValues:
            'Guardian phone number. Format the column as Text in Excel to keep leading zeros.',
        aliases: [
          'phone',
          'phone_no',
          'phone_number',
          'parent_phone',
          'tel',
          'telephone',
          'parent_tel',
          'guardian_tel',
          'mobile',
          'contact',
          'whatsapp',
        ],
      ),
      UploadColumnSpec(
        header: 'registered_at',
        requiredInUpload: false,
        acceptedValues: 'ISO date YYYY-MM-DD (or YYYY/MM/DD).',
        aliases: [
          'registered',
          'date',
          'enrolled_at',
          'admission_date',
          'registration_date',
        ],
      ),
      UploadColumnSpec(
        header: 'status',
        requiredInUpload: false,
        acceptedValues:
            'Active, Probation, Graduated, or Transferred. Defaults to Active.',
        aliases: ['enrollment_status', 'enrolment_status', 'learner_status'],
      ),
    ],
  ),
  UploadTemplateGuideSpec(
    id: 'staff',
    title: 'Teachers & Staff Directory',
    templateFileName: 'teachers-template.csv',
    summary:
        'Imports teaching staff accounts and links learning areas using Subject Codes.',
    keyDependencyNote:
        'Separate multiple subject codes with a semicolon ";" (e.g. MATH;SCI).',
    columns: [
      UploadColumnSpec(
        header: 'name',
        requiredInUpload: true,
        acceptedValues: 'Teacher full name.',
        aliases: ['full_name', 'teacher', 'teacher_name'],
      ),
      UploadColumnSpec(
        header: 'email',
        requiredInUpload: true,
        acceptedValues: 'Unique valid email address.',
        aliases: ['email_address'],
      ),
      UploadColumnSpec(
        header: 'subjects',
        requiredInUpload: false,
        acceptedValues:
            'Semicolon-separated Subject Codes or names (e.g. MATH;SCI).',
        aliases: ['subject'],
      ),
    ],
  ),
];

class _FilteredReferenceData {
  const _FilteredReferenceData({
    required this.classrooms,
    required this.subjects,
    required this.strandsById,
    required this.substrands,
    required this.resources,
    required this.methods,
    required this.teachers,
    required this.learners,
    required this.scopeLabel,
    required this.isFiltered,
  });

  final List<ClassroomEntity> classrooms;
  final List<SubjectEntity> subjects;
  final Map<String, SchemeStrandEntity> strandsById;
  final List<SchemeSubstrandEntity> substrands;
  final List<LearningResourceEntity> resources;
  final List<AssessmentMethodEntity> methods;
  final List<TeacherEntity> teachers;
  final List<LearnerEntity> learners;
  final String scopeLabel;
  final bool isFiltered;
}

_FilteredReferenceData _collectReferenceData(
  SchoolEcsState state, {
  String? classroomId,
  String? subjectId,
}) {
  final allClassrooms = sortClassroomsByGrade(state.classrooms);
  final cleanClassId =
      (classroomId != null && classroomId.isNotEmpty && classroomId != 'ALL')
      ? classroomId
      : null;
  final cleanSubjectId =
      (subjectId != null && subjectId.isNotEmpty && subjectId != 'ALL')
      ? subjectId
      : null;

  final selectedClass = cleanClassId == null
      ? null
      : allClassrooms.where((c) => c.id == cleanClassId).firstOrNull;
  final selectedSubject = cleanSubjectId == null
      ? null
      : state.subjects.where((s) => s.id == cleanSubjectId).firstOrNull;

  final activeStrands = state.strands;
  final allStrandById = {for (final st in activeStrands) st.id: st};

  final filteredSubstrands = state.substrands.where((sub) {
    final parent = allStrandById[sub.strandId];
    if (selectedClass != null &&
        (parent == null ||
            !parent.appliesToClassroom(
              selectedClass,
              allClassrooms: state.classrooms,
            ))) {
      return false;
    }
    if (selectedSubject != null && sub.subjectId != selectedSubject.id) {
      return false;
    }
    return true;
  }).toList();

  final classOrder = {
    for (var i = 0; i < allClassrooms.length; i++) allClassrooms[i].id: i,
  };
  final subjectById = {for (final s in state.subjects) s.id: s};

  filteredSubstrands.sort((a, b) {
    final stA = allStrandById[a.strandId];
    final stB = allStrandById[b.strandId];
    final gradeA = (stA?.resolvedGradeLevel(state.classrooms) ?? '').isNotEmpty
        ? stA!.resolvedGradeLevel(state.classrooms)
        : normalizeGradeLevel(a.gradeLevel ?? '');
    final gradeB = (stB?.resolvedGradeLevel(state.classrooms) ?? '').isNotEmpty
        ? stB!.resolvedGradeLevel(state.classrooms)
        : normalizeGradeLevel(b.gradeLevel ?? '');
    final clsCmp = getGradeLevelOrder(gradeA).compareTo(
      getGradeLevelOrder(gradeB),
    );
    if (clsCmp != 0) return clsCmp;
    final subA = subjectById[a.subjectId]?.code ?? '';
    final subB = subjectById[b.subjectId]?.code ?? '';
    final subjCmp = subA.compareTo(subB);
    if (subjCmp != 0) return subjCmp;
    final termCmp = (stA?.term ?? '').compareTo(stB?.term ?? '');
    if (termCmp != 0) return termCmp;
    final strCmp = (stA?.code ?? '').compareTo(stB?.code ?? '');
    if (strCmp != 0) return strCmp;
    return a.code.compareTo(b.code);
  });

  final sortedSubjects = [...state.subjects]
    ..sort((a, b) => a.code.compareTo(b.code));
  final resources = state.learningResources.isNotEmpty
      ? [...state.learningResources]
      : [...defaultLearningResources];
  resources.sort((a, b) => a.code.compareTo(b.code));

  final methods = state.assessmentMethods.isNotEmpty
      ? [...state.assessmentMethods]
      : [...defaultAssessmentMethods];
  methods.sort((a, b) => a.code.compareTo(b.code));

  final teachers = [...state.teachers]
    ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  final learners =
      state.activeLearners.where((l) {
        if (selectedClass != null && l.classroomId != selectedClass.id) {
          return false;
        }
        return true;
      }).toList()..sort((a, b) {
        final clsCmp = (classOrder[a.classroomId] ?? 9999).compareTo(
          classOrder[b.classroomId] ?? 9999,
        );
        if (clsCmp != 0) return clsCmp;
        return a.admissionNo.compareTo(b.admissionNo);
      });

  final scopeParts = <String>[];
  if (selectedClass != null) scopeParts.add(selectedClass.name);
  if (selectedSubject != null) scopeParts.add(selectedSubject.code);
  final scopeLabel = scopeParts.isEmpty
      ? 'All School Data'
      : scopeParts.join(' · ');

  return _FilteredReferenceData(
    classrooms: selectedClass != null ? [selectedClass] : allClassrooms,
    subjects: sortedSubjects,
    strandsById: allStrandById,
    substrands: filteredSubstrands,
    resources: resources,
    methods: methods,
    teachers: teachers,
    learners: learners,
    scopeLabel: scopeLabel,
    isFiltered: selectedClass != null || selectedSubject != null,
  );
}

String _gradeShorthandExamples(String gradeLevel) {
  final canonical = normalizeGradeLevel(gradeLevel);
  final gradeSpec = staticGradeLevelFor(canonical);
  if (gradeSpec == null) return canonical;
  final parts = <String>{canonical, gradeSpec.shortCode, gradeSpec.id};
  final numMatch = RegExp(r'^Grade (\d+)$').firstMatch(canonical);
  if (numMatch != null) {
    parts.add(numMatch.group(1)!);
  }
  return parts.join(', ');
}

/// Generates an Excel / Google Sheets ready CSV exporting all live school reference
/// codes (Subjects, Classrooms, Strands, Substrands, Learning Resources, Assessment
/// Methods, Teachers, Active Learners) plus expected Upload Field Rules.
String buildUploadReferenceCodesCsv(
  SchoolEcsState state, {
  String? classroomId,
  String? subjectId,
  String? focusTemplateId,
}) {
  final refData = _collectReferenceData(
    state,
    classroomId: classroomId,
    subjectId: subjectId,
  );
  final classById = {for (final c in state.classrooms) c.id: c};
  final subjectById = {for (final s in state.subjects) s.id: s};
  final teacherById = {for (final t in state.teachers) t.id: t};

  final rows = <List<String>>[
    const [
      'section',
      'code_or_value',
      'title_or_label',
      'classroom_or_grade',
      'subject_code',
      'parent_code',
      'details_or_accepted_values',
      'used_in_templates',
    ],
  ];

  // 1. Subjects
  for (final s in refData.subjects) {
    rows.add([
      'SUBJECT',
      s.code,
      s.name,
      'All Grades',
      s.code,
      '',
      'Use "${s.code}" (or "${s.name}") in the subject column.',
      'Schemes, Lesson Plans, Teachers (separate multiple with ;)',
    ]);
  }

  // 2. Classrooms & Grade Aliases
  for (final c in refData.classrooms) {
    final stream = extractStreamName(c);
    final teacherName = c.classTeacherId == null
        ? 'Unassigned'
        : (teacherById[c.classTeacherId!]?.name ?? c.classTeacherId!);
    rows.add([
      'CLASSROOM',
      c.name,
      '${c.gradeLevel} (Stream: $stream)',
      c.gradeLevel,
      '',
      c.gradeLevel,
      'Room: ${c.roomCode} | Class Teacher: $teacherName | Grade for Schemes: ${_gradeShorthandExamples(c.gradeLevel)}',
      'Lesson Plans, Learners (Schemes use grade column)',
    ]);
  }

  // 3. Curriculum Strands & Substrands (Grade-Shared)
  final selectedFilterClass =
      (classroomId != null && classroomId.isNotEmpty && classroomId != 'ALL')
          ? classById[classroomId]
          : null;
  final seenStrandIds = <String>{};
  for (final sub in refData.substrands) {
    final strand = refData.strandsById[sub.strandId];
    final gradeName = (strand?.resolvedGradeLevel(state.classrooms) ?? '').isNotEmpty
        ? strand!.resolvedGradeLevel(state.classrooms)
        : normalizeGradeLevel(sub.gradeLevel ?? '');
    final subj = subjectById[sub.subjectId];
    if (strand != null && seenStrandIds.add(strand.id)) {
      rows.add([
        'STRAND',
        strand.code,
        strand.title,
        gradeName,
        subj?.code ?? '',
        strand.term,
        '${strand.term} | Shared across $gradeName',
        'Schemes (strand_code)',
      ]);
    }
    rows.add([
      'SUBSTRAND',
      sub.code,
      sub.title,
      gradeName,
      subj?.code ?? '',
      strand?.code ?? '',
      '${strand?.term ?? 'Term 1'} | ${sub.weekLabel.isEmpty ? 'No week' : sub.weekLabel} | Target Lessons: ${sub.targetLessons} | Resources: ${sub.learningResources.join(', ')} | Methods: ${sub.assessmentMethods.join(', ')} | Competencies: ${sub.coreCompetencies.join(';')} | Values: ${sub.coreValues.join(';')} | PCIs: ${sub.pciFocus.join(';')}',
      'Schemes (substrand_code), Lesson Plans (substrand_code), Assessments (substrand_code)',
    ]);
  }

  // Also include empty strands that have no substrands yet
  for (final strand in state.strands) {
    if (seenStrandIds.contains(strand.id)) continue;
    if (selectedFilterClass != null &&
        !strand.appliesToClassroom(
          selectedFilterClass,
          allClassrooms: state.classrooms,
        )) {
      continue;
    }
    if (subjectId != null &&
        subjectId.isNotEmpty &&
        subjectId != 'ALL' &&
        strand.subjectId != subjectId) {
      continue;
    }
    final gradeName = strand.resolvedGradeLevel(state.classrooms);
    final subj = subjectById[strand.subjectId];
    rows.add([
      'STRAND',
      strand.code,
      strand.title,
      gradeName,
      subj?.code ?? '',
      strand.term,
      '${strand.term} | Shared across $gradeName | No substrands yet',
      'Schemes (strand_code)',
    ]);
  }

  // 4. Learning Resources
  for (final r in refData.resources) {
    rows.add([
      'LEARNING_RESOURCE',
      r.code,
      r.name,
      '',
      '',
      r.category,
      r.description,
      'Schemes (learning_resources), Lesson Plans (learning_resources) — comma-separated',
    ]);
  }

  // 5. Assessment Methods
  for (final m in refData.methods) {
    rows.add([
      'ASSESSMENT_METHOD',
      m.code,
      m.name,
      '',
      '',
      'Catalog',
      m.description,
      'Schemes (assessment_methods), Lesson Plans (assessment_methods) — comma-separated',
    ]);
  }

  // 5b. Core Competencies, Core Values & PCIs
  const tagSectionNames = {
    CurriculumTagKind.competency: 'CORE_COMPETENCY',
    CurriculumTagKind.coreValue: 'CORE_VALUE',
    CurriculumTagKind.pci: 'PCI_FOCUS',
  };
  const tagColumns = {
    CurriculumTagKind.competency: 'core_competencies',
    CurriculumTagKind.coreValue: 'core_values',
    CurriculumTagKind.pci: 'pci_focus',
  };
  for (final kind in CurriculumTagKind.values) {
    for (final t in effectiveCurriculumTags(state.curriculumTags, kind)) {
      rows.add([
        tagSectionNames[kind]!,
        t.code,
        t.name,
        '',
        '',
        kind.label,
        t.description,
        'Schemes (${tagColumns[kind]}) — separate several with ";"',
      ]);
    }
  }

  // 5c. Reusable Rubric Descriptors (EE / ME / AE / BE)
  const rubricSectionNames = {
    RubricLevel.ee: 'RUBRIC_EE',
    RubricLevel.me: 'RUBRIC_ME',
    RubricLevel.ae: 'RUBRIC_AE',
    RubricLevel.be: 'RUBRIC_BE',
  };
  const rubricColumns = {
    RubricLevel.ee: 'rubric_ee',
    RubricLevel.me: 'rubric_me',
    RubricLevel.ae: 'rubric_ae',
    RubricLevel.be: 'rubric_be',
  };
  for (final lvl in RubricLevel.values) {
    for (final r in effectiveRubricDescriptors(state.rubricDescriptors, lvl)) {
      rows.add([
        rubricSectionNames[lvl]!,
        r.code,
        r.title,
        '',
        '',
        lvl.label,
        r.description,
        'Schemes (${rubricColumns[lvl]}) — enter one registered code',
      ]);
    }
  }

  // 6. Teachers
  for (final t in refData.teachers) {
    final subjCodes = t.subjectIds
        .map((id) => subjectById[id]?.code ?? id)
        .join(';');
    rows.add([
      'TEACHER',
      t.email,
      t.name,
      '',
      subjCodes,
      '',
      'Subjects: ${subjCodes.isEmpty ? 'None' : subjCodes}',
      'Lesson Plans (teacher column accepts email or full name)',
    ]);
  }

  // 7. Enrolled Learners
  for (final l in refData.learners) {
    final cls = classById[l.classroomId];
    rows.add([
      'LEARNER',
      l.admissionNo,
      l.name,
      cls?.name ?? l.classroomId,
      '',
      '',
      'Status: ${l.enrollmentStatus}',
      'Assessments (admission_no), Learners (update match key)',
    ]);
  }

  // 8. Upload Field Rules
  final specs =
      (focusTemplateId != null &&
          uploadTemplateFieldSpecs.any((s) => s.id == focusTemplateId))
      ? [
          ...uploadTemplateFieldSpecs.where((s) => s.id == focusTemplateId),
          ...uploadTemplateFieldSpecs.where((s) => s.id != focusTemplateId),
        ]
      : uploadTemplateFieldSpecs;

  for (final spec in specs) {
    for (final col in spec.columns) {
      final requirement = col.requiredInUpload
          ? 'REQUIRED'
          : (col.inheritsFromScheme
                ? 'OPTIONAL (AUTO-INHERITED FROM SCHEME)'
                : 'OPTIONAL');
      final aliasText = col.aliases.isEmpty
          ? ''
          : ' | Aliases: ${col.aliases.join(', ')}';
      rows.add([
        'FIELD_RULE',
        col.header,
        requirement,
        '',
        '',
        spec.id.toUpperCase(),
        '${col.acceptedValues}$aliasText',
        '${spec.title} (${spec.templateFileName})',
      ]);
    }
  }

  return formatSpreadsheet(rows);
}

String _htmlEscape(String raw) {
  return raw
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&#39;');
}

/// Generates a standalone, searchable, print-ready HTML Upload Support Handbook
/// documenting expected template columns + live school codes (Subject Codes,
/// Classrooms & Grade Shorthands, Active Strand & Substrand Codes, Learning
/// Resources, Assessment Methods, Teachers, and Learner Admission Numbers).
String buildUploadSupportGuideHtml(
  SchoolEcsState state, {
  String? classroomId,
  String? subjectId,
  String? focusTemplateId,
  DateTime? generatedAt,
}) {
  final refData = _collectReferenceData(
    state,
    classroomId: classroomId,
    subjectId: subjectId,
  );
  final classById = {for (final c in state.classrooms) c.id: c};
  final subjectById = {for (final s in state.subjects) s.id: s};
  final teacherById = {for (final t in state.teachers) t.id: t};
  final timestamp = (generatedAt ?? DateTime.now())
      .toIso8601String()
      .substring(0, 16)
      .replaceFirst('T', ' ');

  final strandCountBySubject = <String, int>{};
  final substrandCountBySubject = <String, int>{};
  for (final st in state.strands) {
    strandCountBySubject[st.subjectId] =
        (strandCountBySubject[st.subjectId] ?? 0) + 1;
  }
  for (final sub in state.substrands) {
    substrandCountBySubject[sub.subjectId] =
        (substrandCountBySubject[sub.subjectId] ?? 0) + 1;
  }

  final orderedTemplateSpecs =
      (focusTemplateId != null &&
          uploadTemplateFieldSpecs.any((s) => s.id == focusTemplateId))
      ? [
          ...uploadTemplateFieldSpecs.where((s) => s.id == focusTemplateId),
          ...uploadTemplateFieldSpecs.where((s) => s.id != focusTemplateId),
        ]
      : uploadTemplateFieldSpecs;

  final buf = StringBuffer();
  buf.writeln('<!DOCTYPE html>');
  buf.writeln('<html lang="en">');
  buf.writeln('<head>');
  buf.writeln('<meta charset="UTF-8">');
  buf.writeln(
    '<meta name="viewport" content="width=device-width, initial-scale=1.0">',
  );
  buf.writeln(
    '<title>Upload Support Guide &amp; Reference Codes (${_htmlEscape(state.activeAcademicYear)})</title>',
  );
  buf.writeln('''<style>
  :root {
    --ink: #09090B;
    --muted: #52525B;
    --subtle: #71717A;
    --bg: #F8FAFC;
    --card: #FFFFFF;
    --border: #E4E4E7;
    --accent: #4338CA;
    --accent-bg: #EEF2FF;
    --accent-border: #C7D2FE;
    --success: #047857;
    --success-bg: #ECFDF5;
    --warn: #B45309;
    --warn-bg: #FFFBEB;
  }
  * { box-sizing: border-box; }
  body {
    margin: 0;
    padding: 28px 20px 64px;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, "Helvetica Neue", Arial, sans-serif;
    color: var(--ink);
    background: var(--bg);
    line-height: 1.45;
  }
  .page { max-width: 1120px; margin: 0 auto; }
  .hero {
    background: var(--card);
    border: 1px solid var(--border);
    border-radius: 12px;
    padding: 22px 24px;
    margin-bottom: 18px;
  }
  .hero-top {
    display: flex;
    flex-wrap: wrap;
    justify-content: space-between;
    align-items: flex-start;
    gap: 12px;
  }
  h1 { margin: 0 0 6px; font-size: 22px; font-weight: 700; letter-spacing: -0.02em; }
  .subtitle { margin: 0; color: var(--muted); font-size: 13.5px; max-width: 780px; }
  .meta-row {
    display: flex;
    flex-wrap: wrap;
    gap: 8px;
    margin-top: 14px;
  }
  .chip {
    display: inline-flex;
    align-items: center;
    padding: 4px 10px;
    border-radius: 6px;
    font-size: 12px;
    font-weight: 600;
    border: 1px solid var(--border);
    background: #FAFAFA;
    color: var(--muted);
  }
  .chip.accent {
    background: var(--accent-bg);
    border-color: var(--accent-border);
    color: var(--accent);
  }
  .toolbar {
    background: var(--card);
    border: 1px solid var(--border);
    border-radius: 12px;
    padding: 14px 16px;
    margin-bottom: 18px;
    position: sticky;
    top: 10px;
    z-index: 20;
    box-shadow: 0 4px 16px rgba(9, 9, 11, 0.05);
  }
  .toolbar-row {
    display: flex;
    flex-wrap: wrap;
    gap: 10px;
    align-items: center;
    justify-content: space-between;
  }
  .search-input {
    flex: 1 1 280px;
    min-width: 220px;
    padding: 9px 12px;
    border: 1px solid var(--border);
    border-radius: 8px;
    font-size: 13.5px;
    color: var(--ink);
    background: #FFFFFF;
  }
  .search-input:focus {
    outline: 2px solid var(--accent-border);
    border-color: var(--accent);
  }
  .btn {
    border: 1px solid var(--border);
    background: #FFFFFF;
    color: var(--ink);
    border-radius: 8px;
    padding: 8px 13px;
    font-size: 12.5px;
    font-weight: 600;
    cursor: pointer;
    text-decoration: none;
  }
  .btn:hover { background: #F4F4F5; }
  .btn.primary {
    background: var(--accent);
    border-color: var(--accent);
    color: #FFFFFF;
  }
  .btn.primary:hover { opacity: 0.94; }
  .nav-links {
    display: flex;
    flex-wrap: wrap;
    gap: 6px;
    margin-top: 10px;
  }
  .nav-link {
    display: inline-block;
    padding: 4px 10px;
    border-radius: 6px;
    border: 1px solid var(--border);
    background: #FAFAFA;
    color: var(--muted);
    font-size: 12px;
    font-weight: 600;
    text-decoration: none;
  }
  .nav-link:hover {
    border-color: var(--accent-border);
    color: var(--accent);
    background: var(--accent-bg);
  }
  .card {
    background: var(--card);
    border: 1px solid var(--border);
    border-radius: 12px;
    padding: 18px 20px;
    margin-bottom: 16px;
  }
  .card-header {
    display: flex;
    flex-wrap: wrap;
    justify-content: space-between;
    align-items: center;
    gap: 8px;
    margin-bottom: 10px;
  }
  h2 { margin: 0; font-size: 17px; font-weight: 700; letter-spacing: -0.01em; }
  h3 { margin: 14px 0 6px; font-size: 14.5px; font-weight: 700; }
  .card-note { margin: 0 0 12px; font-size: 12.5px; color: var(--muted); }
  .callout {
    background: var(--accent-bg);
    border: 1px solid var(--accent-border);
    border-radius: 8px;
    padding: 10px 12px;
    font-size: 12.5px;
    color: #1E1B4B;
    margin-bottom: 12px;
  }
  .table-wrap { overflow-x: auto; }
  table {
    width: 100%;
    border-collapse: collapse;
    font-size: 12.5px;
  }
  th, td {
    text-align: left;
    padding: 8px 10px;
    border-bottom: 1px solid var(--border);
    vertical-align: top;
  }
  th {
    background: #F4F4F5;
    color: var(--muted);
    font-size: 11.5px;
    font-weight: 700;
    text-transform: uppercase;
    letter-spacing: 0.03em;
  }
  tr:last-child td { border-bottom: none; }
  .code-btn {
    display: inline-flex;
    align-items: center;
    gap: 6px;
    font-family: ui-monospace, SFMono-Regular, Menlo, Monaco, Consolas, monospace;
    font-size: 12px;
    font-weight: 700;
    padding: 3px 8px;
    border-radius: 5px;
    border: 1px solid var(--border);
    background: #FAFAFA;
    color: var(--ink);
    cursor: pointer;
    white-space: nowrap;
  }
  .code-btn:hover {
    border-color: var(--accent);
    background: var(--accent-bg);
    color: var(--accent);
  }
  .req-badge {
    display: inline-block;
    padding: 2px 7px;
    border-radius: 5px;
    font-size: 11px;
    font-weight: 700;
  }
  .req-yes { background: var(--accent-bg); color: var(--accent); border: 1px solid var(--accent-border); }
  .req-inh { background: var(--success-bg); color: var(--success); border: 1px solid #A7F3D0; }
  .req-opt { background: #F4F4F5; color: var(--muted); border: 1px solid var(--border); }
  .empty-note {
    padding: 14px;
    border-radius: 8px;
    background: var(--warn-bg);
    border: 1px solid #FDE68A;
    color: var(--warn);
    font-size: 12.5px;
  }
  .toast {
    position: fixed;
    bottom: 20px;
    right: 20px;
    background: #09090B;
    color: #FFFFFF;
    padding: 9px 14px;
    border-radius: 8px;
    font-size: 12.5px;
    font-weight: 600;
    opacity: 0;
    pointer-events: none;
    transition: opacity 0.16s ease;
    z-index: 50;
  }
  .toast.show { opacity: 1; }
  .hidden-row { display: none; }
  @media print {
    body { background: #FFFFFF; padding: 0; }
    .toolbar, .toast { display: none !important; }
    .card, .hero { break-inside: avoid-page; box-shadow: none; }
    .code-btn { border: none; padding: 0; background: transparent; }
  }
</style>''');
  buf.writeln('</head>');
  buf.writeln('<body>');
  buf.writeln('<div class="page">');

  // Hero Header
  buf.writeln('<section class="hero">');
  buf.writeln('<div class="hero-top">');
  buf.writeln('<div>');
  buf.writeln(
    '<h1>Upload Support Guide &amp; Live School Reference</h1>',
  );
  buf.writeln(
    '<p class="subtitle">Offline companion document for editing spreadsheet templates (.csv / .tsv). Copy exact Subject codes, Classroom names, Strand &amp; Substrand codes, Resource &amp; Method codes, Teacher emails, Learner admission numbers, and accepted column formats.</p>',
  );
  buf.writeln('</div>');
  buf.writeln(
    '<button class="btn primary" onclick="window.print()">Print / Save PDF</button>',
  );
  buf.writeln('</div>');
  buf.writeln('<div class="meta-row">');
  buf.writeln(
    '<span class="chip accent">Academic Year: ${_htmlEscape(state.activeAcademicYear)}</span>',
  );
  buf.writeln(
    '<span class="chip">Scope: ${_htmlEscape(refData.scopeLabel)}</span>',
  );
  buf.writeln('<span class="chip">Generated: ${_htmlEscape(timestamp)}</span>');
  buf.writeln('<span class="chip">${refData.subjects.length} Subjects</span>');
  buf.writeln(
    '<span class="chip">${refData.classrooms.length} Classrooms</span>',
  );
  buf.writeln(
    '<span class="chip">${refData.substrands.length} Substrands</span>',
  );
  buf.writeln(
    '<span class="chip">${refData.resources.length} Resources</span>',
  );
  buf.writeln(
    '<span class="chip">${refData.methods.length} Assessment Methods</span>',
  );
  buf.writeln(
    '<span class="chip">${state.rubricDescriptors.length} Rubric Codes</span>',
  );
  buf.writeln('<span class="chip">${refData.teachers.length} Teachers</span>');
  buf.writeln(
    '<span class="chip">${refData.learners.length} Active Learners</span>',
  );
  buf.writeln('</div>');
  buf.writeln('</section>');

  // Sticky Search & Navigation Toolbar
  buf.writeln('<div class="toolbar">');
  buf.writeln('<div class="toolbar-row">');
  buf.writeln(
    '<input id="searchBox" class="search-input" type="search" placeholder="Filter any table by code, subject, classroom, strand, substrand, admission no, or column name..." oninput="filterRows(this.value)">',
  );
  buf.writeln(
    '<span id="matchStatus" class="chip">Click any code box to copy to clipboard</span>',
  );
  buf.writeln('</div>');
  buf.writeln('<div class="nav-links">');
  buf.writeln(
    '<a class="nav-link" href="#sec-substrands">Strands &amp; Substrands</a>',
  );
  buf.writeln('<a class="nav-link" href="#sec-subjects">Subjects</a>');
  buf.writeln(
    '<a class="nav-link" href="#sec-classrooms">Classrooms &amp; Grades</a>',
  );
  buf.writeln(
    '<a class="nav-link" href="#sec-resources">Learning Resources</a>',
  );
  buf.writeln('<a class="nav-link" href="#sec-methods">Assessment Methods</a>');
  buf.writeln(
    '<a class="nav-link" href="#sec-tags">Competencies, Values &amp; PCIs</a>',
  );
  buf.writeln('<a class="nav-link" href="#sec-rubrics">Rubric Codes</a>');
  buf.writeln('<a class="nav-link" href="#sec-teachers">Teachers</a>');
  buf.writeln('<a class="nav-link" href="#sec-learners">Enrolled Learners</a>');
  buf.writeln(
    '<a class="nav-link" href="#sec-fields">Upload Field Specifications</a>',
  );
  buf.writeln('</div>');
  buf.writeln('</div>');

  // 1. Strands & Substrands
  buf.writeln('<section id="sec-substrands" class="card">');
  buf.writeln('<div class="card-header">');
  buf.writeln(
    '<h2>1. Curriculum Schemes: Strand &amp; Substrand Codes</h2>',
  );
  buf.writeln(
    '<span class="chip accent">${refData.substrands.length} Substrands</span>',
  );
  buf.writeln('</div>');
  buf.writeln(
    '<p class="card-note">Schemes of Work belong to a whole <strong>grade</strong> and are shared across every stream in that grade. Use these <strong>grade</strong>, <strong>subject</strong> code, and <strong>substrand_code</strong> values when authoring Schemes, Lesson Plans, or Assessment Score spreadsheets. Click any code to copy it.</p>',
  );
  if (refData.substrands.isEmpty) {
    buf.writeln(
      '<div class="empty-note">No Scheme Substrands found under the selected filter. Import or register Schemes of Work first so strand and substrand codes appear here.</div>',
    );
  } else {
    buf.writeln('<div class="table-wrap"><table><thead><tr>');
    buf.writeln(
      '<th>Grade (Shared)</th><th>Subject Code</th><th>Term &amp; Week</th><th>Strand Code &amp; Title</th><th>Substrand Code</th><th>Substrand Title</th><th>Resources &amp; Methods</th>',
    );
    buf.writeln('</tr></thead><tbody>');
    for (final sub in refData.substrands) {
      final strand = refData.strandsById[sub.strandId];
      final subj = subjectById[sub.subjectId];
      final gradeLabel = (strand?.resolvedGradeLevel(state.classrooms) ?? '').isNotEmpty
          ? strand!.resolvedGradeLevel(state.classrooms)
          : normalizeGradeLevel(sub.gradeLevel ?? '');
      final subjCode = subj?.code ?? sub.subjectId;
      final termText = strand?.term ?? 'Term 1';
      final weekText = sub.weekLabel.isEmpty ? '-' : sub.weekLabel;
      final resCodes = sub.learningResources.join(', ');
      final metCodes = sub.assessmentMethods.join(', ');
      buf.writeln('<tr class="filterable">');
      buf.writeln(
        '<td><button class="code-btn" type="button" onclick="copyCode(this)">${_htmlEscape(gradeLabel)}</button></td>',
      );
      buf.writeln(
        '<td><button class="code-btn" type="button" onclick="copyCode(this)">${_htmlEscape(subjCode)}</button></td>',
      );
      buf.writeln(
        '<td>${_htmlEscape(termText)}<br><small style="color:#71717A">${_htmlEscape(weekText)} · ${sub.targetLessons} lessons</small></td>',
      );
      buf.writeln(
        '<td><button class="code-btn" type="button" onclick="copyCode(this)">${_htmlEscape(strand?.code ?? '')}</button><br><small>${_htmlEscape(strand?.title ?? '')}</small></td>',
      );
      buf.writeln(
        '<td><button class="code-btn" type="button" onclick="copyCode(this)">${_htmlEscape(sub.code)}</button></td>',
      );
      buf.writeln('<td>${_htmlEscape(sub.title)}</td>');
      buf.writeln(
        '<td><small>Res: ${resCodes.isEmpty ? '-' : _htmlEscape(resCodes)}<br>Met: ${metCodes.isEmpty ? '-' : _htmlEscape(metCodes)}</small></td>',
      );
      buf.writeln('</tr>');
    }
    buf.writeln('</tbody></table></div>');
  }
  buf.writeln('</section>');

  // 2. Subjects
  buf.writeln('<section id="sec-subjects" class="card">');
  buf.writeln('<div class="card-header">');
  buf.writeln('<h2>2. Subjects / Learning Areas</h2>');
  buf.writeln('<span class="chip">${refData.subjects.length} Subjects</span>');
  buf.writeln('</div>');
  buf.writeln(
    '<p class="card-note">Use the <strong>subject code</strong> in Schemes, Lesson Plans, and Teachers (semicolon-separated for Teachers, e.g. <code>MATH;SCI</code>).</p>',
  );
  buf.writeln('<div class="table-wrap"><table><thead><tr>');
  buf.writeln(
    '<th>Subject Code</th><th>Learning Area Name</th><th>Active Strands</th><th>Active Substrands</th>',
  );
  buf.writeln('</tr></thead><tbody>');
  for (final s in refData.subjects) {
    buf.writeln('<tr class="filterable">');
    buf.writeln(
      '<td><button class="code-btn" type="button" onclick="copyCode(this)">${_htmlEscape(s.code)}</button></td>',
    );
    buf.writeln('<td>${_htmlEscape(s.name)}</td>');
    buf.writeln('<td>${strandCountBySubject[s.id] ?? 0}</td>');
    buf.writeln('<td>${substrandCountBySubject[s.id] ?? 0}</td>');
    buf.writeln('</tr>');
  }
  buf.writeln('</tbody></table></div>');
  buf.writeln('</section>');

  // 3. Classrooms & Grade Shorthands
  buf.writeln('<section id="sec-classrooms" class="card">');
  buf.writeln('<div class="card-header">');
  buf.writeln('<h2>3. Classrooms &amp; Accepted Grade Formats</h2>');
  buf.writeln(
    '<span class="chip">${refData.classrooms.length} Classrooms</span>',
  );
  buf.writeln('</div>');
  buf.writeln(
    '<p class="card-note">Lesson Plans and Learners require an exact single classroom name. Schemes of Work use the <strong>grade</strong> column and are shared automatically across all streams in that grade.</p>',
  );
  buf.writeln('<div class="table-wrap"><table><thead><tr>');
  buf.writeln(
    '<th>Exact Classroom Name</th><th>Grade Level</th><th>Accepted Grade Values (Schemes)</th><th>Room &amp; Class Teacher</th>',
  );
  buf.writeln('</tr></thead><tbody>');
  for (final c in refData.classrooms) {
    final teacherName = c.classTeacherId == null
        ? 'Unassigned'
        : (teacherById[c.classTeacherId!]?.name ?? c.classTeacherId!);
    buf.writeln('<tr class="filterable">');
    buf.writeln(
      '<td><button class="code-btn" type="button" onclick="copyCode(this)">${_htmlEscape(c.name)}</button></td>',
    );
    buf.writeln('<td>${_htmlEscape(c.gradeLevel)}</td>');
    buf.writeln(
      '<td><code>${_htmlEscape(_gradeShorthandExamples(c.gradeLevel))}</code></td>',
    );
    buf.writeln(
      '<td>${_htmlEscape(c.roomCode)} · ${_htmlEscape(teacherName)}</td>',
    );
    buf.writeln('</tr>');
  }
  buf.writeln('</tbody></table></div>');
  buf.writeln('</section>');

  // 4. Learning Resources
  buf.writeln('<section id="sec-resources" class="card">');
  buf.writeln('<div class="card-header">');
  buf.writeln('<h2>4. Learning Resources Catalog Codes</h2>');
  buf.writeln(
    '<span class="chip">${refData.resources.length} Resources</span>',
  );
  buf.writeln('</div>');
  buf.writeln(
    '<p class="card-note">Enter multiple resource codes separated by commas in <code>learning_resources</code> (for example: <code>LR-FRC, LR-PVG</code>).</p>',
  );
  buf.writeln('<div class="table-wrap"><table><thead><tr>');
  buf.writeln(
    '<th>Resource Code</th><th>Resource Name</th><th>Category</th><th>Description</th>',
  );
  buf.writeln('</tr></thead><tbody>');
  for (final r in refData.resources) {
    buf.writeln('<tr class="filterable">');
    buf.writeln(
      '<td><button class="code-btn" type="button" onclick="copyCode(this)">${_htmlEscape(r.code)}</button></td>',
    );
    buf.writeln('<td>${_htmlEscape(r.name)}</td>');
    buf.writeln('<td>${_htmlEscape(r.category)}</td>');
    buf.writeln('<td>${_htmlEscape(r.description)}</td>');
    buf.writeln('</tr>');
  }
  buf.writeln('</tbody></table></div>');
  buf.writeln('</section>');

  // 5. Assessment Methods
  buf.writeln('<section id="sec-methods" class="card">');
  buf.writeln('<div class="card-header">');
  buf.writeln('<h2>5. Assessment Methods Catalog Codes</h2>');
  buf.writeln('<span class="chip">${refData.methods.length} Methods</span>');
  buf.writeln('</div>');
  buf.writeln(
    '<p class="card-note">Enter multiple assessment method codes separated by commas in <code>assessment_methods</code> (for example: <code>OBS, ORL, WRT</code>).</p>',
  );
  buf.writeln('<div class="table-wrap"><table><thead><tr>');
  buf.writeln('<th>Method Code</th><th>Method Name</th><th>Description</th>');
  buf.writeln('</tr></thead><tbody>');
  for (final m in refData.methods) {
    buf.writeln('<tr class="filterable">');
    buf.writeln(
      '<td><button class="code-btn" type="button" onclick="copyCode(this)">${_htmlEscape(m.code)}</button></td>',
    );
    buf.writeln('<td>${_htmlEscape(m.name)}</td>');
    buf.writeln('<td>${_htmlEscape(m.description)}</td>');
    buf.writeln('</tr>');
  }
  buf.writeln('</tbody></table></div>');
  buf.writeln('</section>');

  // 5b. Core Competencies, Core Values & PCIs
  buf.writeln('<section id="sec-tags" class="card">');
  buf.writeln('<div class="card-header">');
  buf.writeln('<h2>6. Core Competencies, Core Values &amp; PCI Codes</h2>');
  buf.writeln(
    '<span class="chip">${state.curriculumTags.length} Codes</span>',
  );
  buf.writeln('</div>');
  buf.writeln(
    '<p class="card-note">Enter registered codes separated by semicolons in <code>core_competencies</code>, <code>core_values</code> and <code>pci_focus</code> (for example: <code>CC-CTP;CC-COM</code>). Full names are also matched, and codes never change once registered.</p>',
  );
  for (final kind in CurriculumTagKind.values) {
    final kindTags = effectiveCurriculumTags(state.curriculumTags, kind);
    buf.writeln('<h3>${_htmlEscape(kind.pluralLabel)}</h3>');
    buf.writeln('<div class="table-wrap"><table><thead><tr>');
    buf.writeln(
      '<th>${_htmlEscape(kind.label)} Code</th><th>Name</th><th>Description</th>',
    );
    buf.writeln('</tr></thead><tbody>');
    for (final t in kindTags) {
      buf.writeln('<tr class="filterable">');
      buf.writeln(
        '<td><button class="code-btn" type="button" onclick="copyCode(this)">${_htmlEscape(t.code)}</button></td>',
      );
      buf.writeln('<td>${_htmlEscape(t.name)}</td>');
      buf.writeln('<td>${_htmlEscape(t.description)}</td>');
      buf.writeln('</tr>');
    }
    buf.writeln('</tbody></table></div>');
  }
  buf.writeln('</section>');

  // 7. Reusable Rubric Descriptors (EE / ME / AE / BE)
  buf.writeln('<section id="sec-rubrics" class="card">');
  buf.writeln('<div class="card-header">');
  buf.writeln('<h2>7. Reusable Rubric Descriptor Codes (EE / ME / AE / BE)</h2>');
  buf.writeln(
    '<span class="chip">${state.rubricDescriptors.length} Codes</span>',
  );
  buf.writeln('</div>');
  buf.writeln(
    '<p class="card-note">Enter one registered rubric code in each of <code>rubric_ee</code>, <code>rubric_me</code>, <code>rubric_ae</code>, and <code>rubric_be</code> (for example: <code>RUB-EE-NUM</code>) to reuse standard descriptors without duplicating text across rows. Custom prose is also accepted.</p>',
  );
  for (final lvl in RubricLevel.values) {
    final levelRubrics =
        effectiveRubricDescriptors(state.rubricDescriptors, lvl);
    buf.writeln(
      '<h3>${_htmlEscape(lvl.shortCode)} &mdash; ${_htmlEscape(lvl.label)}</h3>',
    );
    buf.writeln('<div class="table-wrap"><table><thead><tr>');
    buf.writeln(
      '<th>Rubric Code</th><th>Focus Title</th><th>Descriptor Sentence</th>',
    );
    buf.writeln('</tr></thead><tbody>');
    for (final r in levelRubrics) {
      buf.writeln('<tr class="filterable">');
      buf.writeln(
        '<td><button class="code-btn" type="button" onclick="copyCode(this)">${_htmlEscape(r.code)}</button></td>',
      );
      buf.writeln('<td>${_htmlEscape(r.title)}</td>');
      buf.writeln('<td>${_htmlEscape(r.description)}</td>');
      buf.writeln('</tr>');
    }
    buf.writeln('</tbody></table></div>');
  }
  buf.writeln('</section>');

  // 8. Teachers
  buf.writeln('<section id="sec-teachers" class="card">');
  buf.writeln('<div class="card-header">');
  buf.writeln('<h2>8. Teachers &amp; Staff Reference</h2>');
  buf.writeln('<span class="chip">${refData.teachers.length} Teachers</span>');
  buf.writeln('</div>');
  buf.writeln(
    '<p class="card-note">Use the teacher <strong>email</strong> (or exact full name) in the Lesson Plans <code>teacher</code> column.</p>',
  );
  buf.writeln('<div class="table-wrap"><table><thead><tr>');
  buf.writeln(
    '<th>Teacher Email</th><th>Full Name</th><th>Assigned Subject Codes</th>',
  );
  buf.writeln('</tr></thead><tbody>');
  for (final t in refData.teachers) {
    final subjCodes = t.subjectIds
        .map((id) => subjectById[id]?.code ?? id)
        .join(';');
    buf.writeln('<tr class="filterable">');
    buf.writeln(
      '<td><button class="code-btn" type="button" onclick="copyCode(this)">${_htmlEscape(t.email)}</button></td>',
    );
    buf.writeln('<td>${_htmlEscape(t.name)}</td>');
    buf.writeln(
      '<td><code>${subjCodes.isEmpty ? '-' : _htmlEscape(subjCodes)}</code></td>',
    );
    buf.writeln('</tr>');
  }
  buf.writeln('</tbody></table></div>');
  buf.writeln('</section>');

  // 9. Enrolled Learners
  buf.writeln('<section id="sec-learners" class="card">');
  buf.writeln('<div class="card-header">');
  buf.writeln('<h2>9. Enrolled Learners (Admission Numbers)</h2>');
  buf.writeln('<span class="chip">${refData.learners.length} Learners</span>');
  buf.writeln('</div>');
  buf.writeln(
    '<p class="card-note">Use exact <code>admission_no</code> values when uploading CBE Assessment Book score sheets.</p>',
  );
  if (refData.learners.isEmpty) {
    buf.writeln(
      '<div class="empty-note">No active learners loaded for this selection.</div>',
    );
  } else {
    buf.writeln('<div class="table-wrap"><table><thead><tr>');
    buf.writeln(
      '<th>Admission No</th><th>Learner Name</th><th>Classroom</th><th>Status</th>',
    );
    buf.writeln('</tr></thead><tbody>');
    for (final l in refData.learners) {
      final clsName = classById[l.classroomId]?.name ?? l.classroomId;
      buf.writeln('<tr class="filterable">');
      buf.writeln(
        '<td><button class="code-btn" type="button" onclick="copyCode(this)">${_htmlEscape(l.admissionNo)}</button></td>',
      );
      buf.writeln('<td>${_htmlEscape(l.name)}</td>');
      buf.writeln('<td>${_htmlEscape(clsName)}</td>');
      buf.writeln('<td>${_htmlEscape(l.enrollmentStatus)}</td>');
      buf.writeln('</tr>');
    }
    buf.writeln('</tbody></table></div>');
  }
  buf.writeln('</section>');

  // 10. Upload Field Specifications
  buf.writeln('<section id="sec-fields" class="card">');
  buf.writeln('<div class="card-header">');
  buf.writeln('<h2>10. Spreadsheet Upload Field Specifications</h2>');
  buf.writeln(
    '<span class="chip">${orderedTemplateSpecs.length} Templates</span>',
  );
  buf.writeln('</div>');
  buf.writeln(
    '<p class="card-note">Exact header expectations, accepted aliases, enum values, and Scheme auto-inheritance behavior across all spreadsheet uploads.</p>',
  );
  for (final spec in orderedTemplateSpecs) {
    buf.writeln(
      '<div style="padding-top:12px;border-top:1px solid var(--border);margin-top:12px;">',
    );
    buf.writeln(
      '<h3>${_htmlEscape(spec.title)} <small style="color:#71717A;font-weight:500;">(${_htmlEscape(spec.templateFileName)} · ${spec.columns.length} columns)</small></h3>',
    );
    buf.writeln('<p class="card-note">${_htmlEscape(spec.summary)}</p>');
    buf.writeln(
      '<div class="callout">${_htmlEscape(spec.keyDependencyNote)}</div>',
    );
    buf.writeln('<div class="table-wrap"><table><thead><tr>');
    buf.writeln(
      '<th>Column Header</th><th>Requirement</th><th>Accepted Values &amp; Format</th><th>Accepted Header Aliases</th>',
    );
    buf.writeln('</tr></thead><tbody>');
    for (final col in spec.columns) {
      final badgeClass = col.requiredInUpload
          ? 'req-yes'
          : (col.inheritsFromScheme ? 'req-inh' : 'req-opt');
      final badgeLabel = col.requiredInUpload
          ? 'Required'
          : (col.inheritsFromScheme ? 'Optional (Inherited)' : 'Optional');
      buf.writeln('<tr class="filterable">');
      buf.writeln(
        '<td><button class="code-btn" type="button" onclick="copyCode(this)">${_htmlEscape(col.header)}</button></td>',
      );
      buf.writeln(
        '<td><span class="req-badge $badgeClass">$badgeLabel</span></td>',
      );
      buf.writeln('<td>${_htmlEscape(col.acceptedValues)}</td>');
      buf.writeln(
        '<td><small style="color:#71717A">${col.aliases.isEmpty ? '-' : _htmlEscape(col.aliases.join(', '))}</small></td>',
      );
      buf.writeln('</tr>');
    }
    buf.writeln('</tbody></table></div>');
    buf.writeln('</div>');
  }
  buf.writeln('</section>');

  buf.writeln('</div>');
  buf.writeln('<div id="toast" class="toast">Copied to clipboard</div>');
  buf.writeln('''<script>
  function copyCode(btn) {
    var text = (btn.textContent || '').trim();
    if (!text) return;
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(function() { showToast('Copied: ' + text); });
    } else {
      var ta = document.createElement('textarea');
      ta.value = text;
      document.body.appendChild(ta);
      ta.select();
      try { document.execCommand('copy'); showToast('Copied: ' + text); } catch (_) {}
      document.body.removeChild(ta);
    }
  }
  function showToast(msg) {
    var el = document.getElementById('toast');
    el.textContent = msg;
    el.classList.add('show');
    clearTimeout(window.__scholaToastTimer);
    window.__scholaToastTimer = setTimeout(function() { el.classList.remove('show'); }, 1600);
  }
  function filterRows(query) {
    var q = (query || '').trim().toLowerCase();
    var rows = document.querySelectorAll('tr.filterable');
    var shown = 0;
    for (var i = 0; i < rows.length; i++) {
      var row = rows[i];
      var match = !q || (row.textContent || '').toLowerCase().indexOf(q) !== -1;
      if (match) {
        row.classList.remove('hidden-row');
        shown++;
      } else {
        row.classList.add('hidden-row');
      }
    }
    var status = document.getElementById('matchStatus');
    if (status) {
      status.textContent = q
        ? (shown + ' matching row(s) shown')
        : 'Click any code box to copy to clipboard';
    }
  }
</script>''');
  buf.writeln('</body>');
  buf.writeln('</html>');
  return buf.toString();
}
