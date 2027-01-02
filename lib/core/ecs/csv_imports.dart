import 'package:schola_ecs/core/ecs/archived_record.dart';

import '../../features/assessment_books/domain/assessment_entry.dart';
import '../../features/learners/domain/learner.dart';
import '../../features/lesson_plans/domain/lesson_plan.dart';
import '../../features/schemes/domain/scheme_nodes.dart';
import '../utils/csv_parse.dart';
import 'academic_year.dart';
import 'ecs_seed_data.dart';
import 'school_entity.dart';
import 'uniqueness_engine.dart';

const int maxImportRows = 1000;

enum ImportConflictMode { skip, update }

enum ImportConflictKind { existingActive, existingArchived, duplicateInFile }

class ImportConflictItem {
  const ImportConflictItem({
    required this.rowNumber,
    required this.kind,
    required this.identifier,
    required this.incomingLabel,
    required this.existingLabel,
    required this.message,
  });

  final int rowNumber;
  final ImportConflictKind kind;
  final String identifier;
  final String incomingLabel;
  final String existingLabel;
  final String message;

  bool get isOverwritable => kind == ImportConflictKind.existingActive;
}

const String assessmentCsvTemplate =
    'admission_no,substrand_code,date,score,mastery,type,comment\r\n'
    'ADM-2025-014,1.1,2026-11-24,88,,formative,Solid understanding of equivalent fractions and decimals\r\n';

const String staffCsvTemplate =
    'name,email,subjects\r\n'
    'Jane Wanjiru,jane.wanjiru@school.edu,MATH;SCI\r\n';

const String learnerCsvTemplate =
    'admission_no,name,classroom,parent_name,parent_email,guardian_phone,registered_at,status\r\n'
    'ADM-2026-050,Faith Wanjiku,Grade 5A — Acacia,Mary Wanjiku,mary.wanjiku@family.org,+254 711 123456,2026-09-01,Active\r\n';

const String schemeCsvTemplate =
    'grade,subject_code,term,week,strand_code,strand_title,substrand_code,substrand_title,learning_outcome,target_lessons,indicators,key_inquiry_questions,learning_experiences,learning_resources,assessment_methods,suggested_evidence,core_competencies,core_values,pci_focus,rubric_ee,rubric_me,rubric_ae,rubric_be\r\n'
    'Grade 5,MATH,Term 1,Weeks 1-2,STR-M1,"Fractions, Decimals & Proportional Reasoning",1.1,Equivalent Fractions & Decimals,"Convert between fractions, decimals, and visual area models accurately.",6,"Identifies equivalent tenths;Matches fraction strips to decimal place value","How do fractions and decimals show the same part of a whole?","Learners fold paper strips into equal parts and record matching decimal values on number lines.","LR-FRC, LR-PVG, LR-WKB","OBS, ORL, WRT","Completed fraction-to-decimal equivalence chart","CC-CTP;CC-COM","CV-INT;CV-RSP","PCI-FIN",RUB-EE-NUM,RUB-ME-NUM,RUB-AE-NUM,RUB-BE-NUM\r\n'
    'Grade 5,MATH,Term 1,Weeks 3-4,STR-M1,"Fractions, Decimals & Proportional Reasoning",1.2,Comparing Ratios in Word Problems,"Solve two-step ratio word problems using bar models.",4,"Draws labelled ratio bars correctly;Finds missing quantities from ratio totals","How do visual bar models help compare two quantities fairly?","Learners work in pairs to model classroom sharing ratios using rectangular strip diagrams.","LR-CRD, LR-WKB, LR-RTO","OBS, WRT, PER","Two solved two-step ratio problems in exercise book","CC-CTP;CC-L2L","CV-SJU;CV-RSP","PCI-FIN",RUB-EE-NUM,RUB-ME-NUM,RUB-AE-NUM,RUB-BE-NUM\r\n';

const String lessonPlanCsvTemplate =
    'classroom,subject_code,substrand_code,week,lesson_title,scheduled_date,periods,status,lessons_delivered,teacher,specific_learning_outcomes,key_inquiry_questions,learning_experiences,learning_resources,assessment_methods,assessment_activity,reflection_note\r\n'
    'Grade 5A — Acacia,MATH,1.1,Week 1,Fraction Walls & Tenths Number Lines,2026-11-24,2,planned,0,,,,,"LR-FRC, LR-PVG","OBS, ORL",,Prepared fraction strip manipulatives for table groups.\r\n';

class LearnerImportPlan {
  const LearnerImportPlan({
    required this.learners,
    required this.errors,
    this.warnings = const [],
    this.conflicts = const [],
    this.newCount = 0,
    this.updatedCount = 0,
    this.unchangedCount = 0,
    this.skippedConflictsCount = 0,
  });

  final List<LearnerEntity> learners;
  final List<String> errors;
  final List<String> warnings;
  final List<ImportConflictItem> conflicts;
  final int newCount;
  final int updatedCount;
  final int unchangedCount;
  final int skippedConflictsCount;
}

class AssessmentImportPlan {
  const AssessmentImportPlan(
    this.entries,
    this.errors, {
    this.warnings = const [],
  });
  final List<AssessmentEntryEntity> entries;
  final List<String> errors;
  final List<String> warnings;
}

class StaffImportRow {
  const StaffImportRow(this.teacher);
  final TeacherEntity teacher;
}

class StaffImportPlan {
  const StaffImportPlan(this.rows, this.errors, {this.conflicts = const []});
  final List<StaffImportRow> rows;
  final List<String> errors;
  final List<ImportConflictItem> conflicts;
}

class SchemeImportPlan {
  const SchemeImportPlan({
    required this.strands,
    required this.substrands,
    required this.errors,
    this.warnings = const [],
    this.conflicts = const [],
    this.newStrandsCount = 0,
    this.updatedStrandsCount = 0,
    this.newSubstrandsCount = 0,
    this.updatedSubstrandsCount = 0,
    this.skippedConflictsCount = 0,
    this.expandedRowsCount = 0,
    this.resolvedTargets = const [],
  });

  final List<SchemeStrandEntity> strands;
  final List<SchemeSubstrandEntity> substrands;
  final List<String> errors;
  final List<String> warnings;
  final List<ImportConflictItem> conflicts;
  final int newStrandsCount;
  final int updatedStrandsCount;
  final int newSubstrandsCount;
  final int updatedSubstrandsCount;
  final int skippedConflictsCount;
  final int expandedRowsCount;
  final List<String> resolvedTargets;

  int get totalItems => strands.length + substrands.length;
}

class LessonPlanImportPlan {
  const LessonPlanImportPlan({
    required this.plans,
    required this.errors,
    this.warnings = const [],
    this.conflicts = const [],
    this.newPlansCount = 0,
    this.updatedPlansCount = 0,
    this.skippedConflictsCount = 0,
    this.inheritedFieldsCount = 0,
  });

  final List<LessonPlanEntity> plans;
  final List<String> errors;
  final List<String> warnings;
  final List<ImportConflictItem> conflicts;
  final int newPlansCount;
  final int updatedPlansCount;
  final int skippedConflictsCount;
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
    'admission': [
      'admissionno',
      'admission',
      'adm',
      'admno',
      'admissionnumber',
    ],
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
    return AssessmentImportPlan(const [], [
      'Missing required column(s): ${missing.join(', ')}.',
    ]);
  }
  if (parsed.records.isEmpty) {
    return const AssessmentImportPlan([], [
      'No data rows found below the header.',
    ]);
  }
  if (parsed.records.length > maxImportRows) {
    return AssessmentImportPlan(const [], [
      'Too many rows (${parsed.records.length}). Import at most $maxImportRows at a time.',
    ]);
  }

  final learners = {
    for (final t in state.transferredLearners)
      t.learner.admissionNo.trim().toLowerCase(): t.learner,
    for (final g in state.graduatedLearners)
      g.learner.admissionNo.trim().toLowerCase(): g.learner,
    for (final l in state.activeLearners)
      l.admissionNo.trim().toLowerCase(): l,
  };
  final classGradeById = {
    for (final c in state.classrooms) c.id: normalizeGradeLevel(c.gradeLevel),
  };
  final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final entries = <AssessmentEntryEntity>[];
  final errors = <String>[];
  final warnings = <String>[];

  for (var i = 0; i < parsed.records.length; i++) {
    final rec = parsed.records[i];
    final line = parsed.rowNumbers[i];
    final learner = learners[rec['admission']!.toLowerCase()];
    if (learner == null) {
      errors.add(
        'Row $line: no learner with admission no "${rec['admission']}".',
      );
      continue;
    }
    final dateStr = rec['date']!;
    if (!isRealIsoDate(dateStr)) {
      errors.add('Row $line: date must be YYYY-MM-DD.');
      continue;
    }
    final dateYear = normalizeAcademicYear(dateStr.substring(0, 4));
    if (dateYear != state.activeAcademicYear) {
      warnings.add(
        'Row $line: assessment date "$dateStr" targets academic year $dateYear while workspace is ${state.activeAcademicYear}.',
      );
    }
    final subLookup = {
      for (final s in state.substrands) s.code.trim().toLowerCase(): s,
    };
    final sub = subLookup[rec['substrand']!.toLowerCase()];
    if (sub == null) {
      errors.add(
        'Row $line: unknown substrand code "${rec['substrand']}" in Schemes of Work.',
      );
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
    final mastery = MasteryLevel.values.firstWhere((m) => m.name == masteryKey);
    final type = (rec['type'] ?? '').toLowerCase() == 'summative'
        ? AssessmentType.summative
        : AssessmentType.formative;
    final comment = rec['comment'] ?? '';

    entries.add(
      AssessmentEntryEntity(
        id: 'asm_${stamp}_${i}_${learner.id.hashCode.abs() % 9973}',
        learnerId: learner.id,
        subjectId: sub.subjectId,
        strandId: sub.strandId,
        substrandId: sub.id,
        teacherId: teacherId,
        date: dateStr,
        mastery: mastery,
        scorePercent: score,
        performanceComment: comment.isEmpty ? 'Imported score' : comment,
        assessmentType: type,
        academicYear: dateYear,
        classroomId: learner.classroomId,
        gradeLevel: classGradeById[learner.classroomId],
      ),
    );
  }
  return AssessmentImportPlan(entries, errors, warnings: warnings);
}

String _slug(String value) {
  final s = value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_+|_+$'), '');
  final cut = s.length > 40 ? s.substring(0, 40) : s;
  return cut.isEmpty ? 'item' : cut;
}

String _effectiveTemplateDate(SchoolEcsState state, {DateTime? date}) {
  if (date != null) {
    return date.toIso8601String().substring(0, 10);
  }
  final today = DateTime.now();
  if (today.year.toString() == state.activeAcademicYear) {
    return today.toIso8601String().substring(0, 10);
  }
  return '${state.activeAcademicYear}-02-02';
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

List<ClassroomEntity> _matchStreamCandidates(
  List<ClassroomEntity> candidates,
  String streamHint,
) {
  final cleanHint = streamHint.trim();
  if (cleanHint.isEmpty) return candidates;
  final hintLower = cleanHint.toLowerCase();
  final hintNorm = normalizeHeader(cleanHint);
  final hintTokens = hintLower
      .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
      .trim()
      .split(RegExp(r'\s+'))
      .where((t) => t.isNotEmpty)
      .toList();

  final exact = candidates.where((c) {
    final stream = extractStreamName(c);
    final formatted = formatClassroomStreamName(c.gradeLevel, stream);
    return c.id.toLowerCase() == hintLower ||
        c.name.toLowerCase() == hintLower ||
        normalizeHeader(c.name) == hintNorm ||
        normalizeHeader(stream) == hintNorm ||
        normalizeHeader(formatted) == hintNorm;
  }).toList();
  if (exact.isNotEmpty) return exact;

  if (hintTokens.isEmpty) return const [];
  return candidates.where((c) {
    final streamTokens = extractStreamName(c)
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toSet();
    final nameTokens = c.name
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim()
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toSet();
    final allTokens = {...streamTokens, ...nameTokens};
    return hintTokens.every(allTokens.contains);
  }).toList();
}

({
  List<ClassroomEntity> classrooms,
  bool isGradeExpansion,
  String canonicalGrade,
  String? error,
})
_resolveTargetClassrooms(
  SchoolEcsState state,
  String rawValue, {
  String? rawGrade,
}) {
  final cleanClass = rawValue.trim();
  final cleanGrade = (rawGrade ?? '').trim();
  if (cleanClass.isEmpty && cleanGrade.isEmpty) {
    return (
      classrooms: const [],
      isGradeExpansion: false,
      canonicalGrade: '',
      error: 'classroom (or grade) is required.',
    );
  }

  final explicitGrade = cleanGrade.isNotEmpty
      ? normalizeGradeLevel(cleanGrade)
      : '';
  if (cleanGrade.isNotEmpty && !isValidStaticGradeLevel(explicitGrade)) {
    return (
      classrooms: const [],
      isGradeExpansion: false,
      canonicalGrade: '',
      error:
          'unknown grade "$cleanGrade". Use formats like 1, grade_1, Grade 1, PP1, or Creche.',
    );
  }

  if (cleanClass.isNotEmpty) {
    final lower = cleanClass.toLowerCase();
    final normalized = normalizeHeader(cleanClass);
    for (final c in state.classrooms) {
      if (c.id.trim().toLowerCase() == lower ||
          c.name.trim().toLowerCase() == lower ||
          normalizeHeader(c.name) == normalized) {
        final clsGrade = normalizeGradeLevel(c.gradeLevel);
        if (explicitGrade.isNotEmpty && clsGrade != explicitGrade) {
          return (
            classrooms: const [],
            isGradeExpansion: false,
            canonicalGrade: clsGrade,
            error:
                'grade "$cleanGrade" does not match classroom "${c.name}" ($clsGrade).',
          );
        }
        return (
          classrooms: [c],
          isGradeExpansion: false,
          canonicalGrade: clsGrade,
          error: null,
        );
      }
    }
  }

  final parsed = parseClassroomReference(cleanClass);
  final effectiveGrade = explicitGrade.isNotEmpty
      ? explicitGrade
      : parsed.gradeLabel;

  if (effectiveGrade.isNotEmpty &&
      parsed.gradeLabel.isNotEmpty &&
      parsed.gradeLabel != effectiveGrade) {
    return (
      classrooms: const [],
      isGradeExpansion: false,
      canonicalGrade: effectiveGrade,
      error:
          'classroom "$cleanClass" (${parsed.gradeLabel}) conflicts with grade "$cleanGrade" ($effectiveGrade).',
    );
  }

  if (effectiveGrade.isNotEmpty) {
    final gradeClassrooms = sortClassroomsByGrade(
      state.classrooms
          .where((c) => normalizeGradeLevel(c.gradeLevel) == effectiveGrade)
          .toList(),
    );
    if (gradeClassrooms.isEmpty) {
      return (
        classrooms: const [],
        isGradeExpansion: false,
        canonicalGrade: effectiveGrade,
        error:
            'no classrooms configured for "$effectiveGrade". Add a classroom in School Setup first.',
      );
    }

    final hint = cleanClass.isEmpty
        ? ''
        : (parsed.gradeLabel.isNotEmpty ? parsed.streamHint : cleanClass);
    if (hint.isEmpty) {
      return (
        classrooms: gradeClassrooms,
        isGradeExpansion: gradeClassrooms.length > 1,
        canonicalGrade: effectiveGrade,
        error: null,
      );
    }

    final streamMatches = _matchStreamCandidates(gradeClassrooms, hint);
    if (streamMatches.length == 1) {
      return (
        classrooms: streamMatches,
        isGradeExpansion: false,
        canonicalGrade: effectiveGrade,
        error: null,
      );
    }
    if (streamMatches.length > 1) {
      return (
        classrooms: const [],
        isGradeExpansion: false,
        canonicalGrade: effectiveGrade,
        error:
            'multiple streams match "$cleanClass" (${streamMatches.map((c) => c.name).join(', ')}); specify the exact stream.',
      );
    }
    return (
      classrooms: const [],
      isGradeExpansion: false,
      canonicalGrade: effectiveGrade,
      error:
          'no stream matching "$hint" in $effectiveGrade (available: ${gradeClassrooms.map((c) => c.name).join(', ')}).',
    );
  }

  final streamOnly = _matchStreamCandidates(state.classrooms, cleanClass);
  if (streamOnly.length == 1) {
    final matched = streamOnly.first;
    return (
      classrooms: [matched],
      isGradeExpansion: false,
      canonicalGrade: normalizeGradeLevel(matched.gradeLevel),
      error: null,
    );
  }
  if (streamOnly.length > 1) {
    return (
      classrooms: const [],
      isGradeExpansion: false,
      canonicalGrade: '',
      error:
          'multiple classrooms match "$cleanClass" (${streamOnly.map((c) => c.name).join(', ')}); include the grade (e.g. Grade 5A).',
    );
  }

  return (
    classrooms: const [],
    isGradeExpansion: false,
    canonicalGrade: '',
    error: 'unknown classroom "$cleanClass".',
  );
}

({ClassroomEntity? classroom, String? error}) _resolveClassroom(
  SchoolEcsState state,
  String rawValue,
) {
  final clean = rawValue.trim();
  if (clean.isEmpty) {
    return (classroom: null, error: 'classroom is required.');
  }
  final resolved = _resolveTargetClassrooms(state, clean);
  if (resolved.error != null) {
    return (classroom: null, error: resolved.error);
  }
  if (resolved.classrooms.length == 1) {
    return (classroom: resolved.classrooms.first, error: null);
  }
  if (resolved.classrooms.length > 1) {
    return (
      classroom: null,
      error:
          'multiple classrooms match "$clean" (${resolved.classrooms.map((c) => c.name).join(', ')}); specify the exact classroom name.',
    );
  }
  return (classroom: null, error: 'unknown classroom "$clean".');
}

({String gradeLabel, String? warning, String? error})
_resolveSingleSchemeGradeToken(SchoolEcsState state, String rawToken) {
  final clean = rawToken.trim();
  if (clean.isEmpty) {
    return (gradeLabel: '', warning: null, error: 'grade is required.');
  }

  final directGrade = normalizeGradeLevel(clean);
  if (isValidStaticGradeLevel(directGrade)) {
    return (gradeLabel: directGrade, warning: null, error: null);
  }

  final lower = clean.toLowerCase();
  final normalized = normalizeHeader(clean);
  for (final c in state.classrooms) {
    if (c.id.trim().toLowerCase() == lower ||
        c.name.trim().toLowerCase() == lower ||
        normalizeHeader(c.name) == normalized) {
      final clsGrade = normalizeGradeLevel(c.gradeLevel);
      if (isValidStaticGradeLevel(clsGrade)) {
        return (
          gradeLabel: clsGrade,
          warning:
              '"$clean" mapped to whole-grade scheme "$clsGrade" (shared across all $clsGrade streams).',
          error: null,
        );
      }
    }
  }

  final parsed = parseClassroomReference(clean);
  if (parsed.gradeLabel.isNotEmpty && isValidStaticGradeLevel(parsed.gradeLabel)) {
    return (
      gradeLabel: parsed.gradeLabel,
      warning: parsed.streamHint.isNotEmpty
          ? '"$clean" mapped to whole-grade scheme "${parsed.gradeLabel}" (shared across all ${parsed.gradeLabel} streams).'
          : null,
      error: null,
    );
  }

  final streamOnly = _matchStreamCandidates(state.classrooms, clean);
  if (streamOnly.isNotEmpty) {
    final grades = streamOnly
        .map((c) => normalizeGradeLevel(c.gradeLevel))
        .where(isValidStaticGradeLevel)
        .toSet();
    if (grades.length == 1) {
      final onlyGrade = grades.first;
      return (
        gradeLabel: onlyGrade,
        warning:
            '"$clean" mapped to whole-grade scheme "$onlyGrade" (shared across all $onlyGrade streams).',
        error: null,
      );
    }
    return (
      gradeLabel: '',
      warning: null,
      error:
          'multiple classrooms match "$clean" (${streamOnly.map((c) => c.name).join(', ')}); specify a grade such as Grade 5.',
    );
  }

  return (
    gradeLabel: '',
    warning: null,
    error:
        'unknown grade "$clean". Use formats like Grade 5, 5, G5, grade_5, PP1, or Creche.',
  );
}

({String gradeLabel, String? warning, String? error}) _resolveSchemeGrade(
  SchoolEcsState state, {
  required String rawGrade,
  String rawClassroom = '',
}) {
  final cleanGrade = rawGrade.trim();
  final cleanClass = rawClassroom.trim();
  if (cleanGrade.isEmpty && cleanClass.isEmpty) {
    return (gradeLabel: '', warning: null, error: 'grade is required.');
  }

  if (cleanGrade.isNotEmpty && cleanClass.isEmpty) {
    return _resolveSingleSchemeGradeToken(state, cleanGrade);
  }
  if (cleanGrade.isEmpty && cleanClass.isNotEmpty) {
    return _resolveSingleSchemeGradeToken(state, cleanClass);
  }

  final fromGrade = _resolveSingleSchemeGradeToken(state, cleanGrade);
  if (fromGrade.gradeLabel.isEmpty) {
    return fromGrade;
  }
  final fromClass = _resolveSingleSchemeGradeToken(state, cleanClass);
  if (fromClass.gradeLabel.isEmpty) {
    return fromClass;
  }
  if (fromGrade.gradeLabel != fromClass.gradeLabel) {
    return (
      gradeLabel: '',
      warning: null,
      error:
          'classroom "$cleanClass" (${fromClass.gradeLabel}) conflicts with grade "$cleanGrade" (${fromGrade.gradeLabel}).',
    );
  }
  return (
    gradeLabel: fromGrade.gradeLabel,
    warning: fromGrade.warning ?? fromClass.warning,
    error: null,
  );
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
  final missing = parsed.missing
      .where((m) => m == 'name' || m == 'email')
      .toList();
  if (missing.isNotEmpty) {
    return StaffImportPlan(const [], [
      'Missing required column(s): ${missing.join(', ')}.',
    ]);
  }
  if (parsed.records.isEmpty) {
    return const StaffImportPlan([], ['No data rows found below the header.']);
  }
  if (parsed.records.length > maxImportRows) {
    return StaffImportPlan(const [], [
      'Too many rows (${parsed.records.length}). Import at most $maxImportRows at a time.',
    ]);
  }

  final subjectLookup = <String, String>{};
  for (final s in state.subjects) {
    subjectLookup[s.id.toLowerCase()] = s.id;
    subjectLookup[s.code.toLowerCase()] = s.id;
    subjectLookup[s.name.toLowerCase()] = s.id;
  }
  final archivedByEmail = <String, ArchivedRecord<TeacherEntity>>{
    for (final a in state.archivedTeachers)
      a.entity.email.trim().toLowerCase(): a,
  };
  final existingTeacherByEmail = <String, TeacherEntity>{
    for (final t in state.teachers) t.email.trim().toLowerCase(): t,
  };
  final seen = <String, int>{
    for (final e in existingEmails) e.trim().toLowerCase(): 0,
    for (final t in state.teachers) t.email.trim().toLowerCase(): 0,
  };
  final usedIds = {
    ...state.teachers.map((t) => t.id),
    ...state.archivedTeachers.map((a) => a.id),
  };
  final rows = <StaffImportRow>[];
  final errors = <String>[];
  final conflicts = <ImportConflictItem>[];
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
    final archived = archivedByEmail[email];
    if (archived != null) {
      final msg =
          'Row $line: $email is reserved by archived teacher ${archived.entity.name}. Restore from archive instead.';
      errors.add(msg);
      conflicts.add(
        ImportConflictItem(
          rowNumber: line,
          kind: ImportConflictKind.existingArchived,
          identifier: email,
          incomingLabel: name,
          existingLabel: '${archived.entity.name} [Archived]',
          message: msg,
        ),
      );
      continue;
    }
    if (seen.containsKey(email)) {
      final firstRow = seen[email] ?? 0;
      final activeMatch = existingTeacherByEmail[email];
      final isFileDup = firstRow > 0;
      final msg = isFileDup
          ? 'Row $line: duplicate email "$email" in this CSV (first seen on row $firstRow).'
          : 'Row $line: $email already exists.';
      errors.add(msg);
      conflicts.add(
        ImportConflictItem(
          rowNumber: line,
          kind: isFileDup
              ? ImportConflictKind.duplicateInFile
              : ImportConflictKind.existingActive,
          identifier: email,
          incomingLabel: name,
          existingLabel: isFileDup
              ? 'Row $firstRow in spreadsheet'
              : (activeMatch?.name ?? 'Existing account ($email)'),
          message: msg,
        ),
      );
      continue;
    }
    final subjectIds = <String>{};
    var bad = false;
    for (final token
        in (rec['subjects'] ?? '')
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
    seen[email] = line;
    rows.add(
      StaffImportRow(
        TeacherEntity(
          id: id,
          name: name,
          email: email,
          subjectIds: subjectIds.toList(),
        ),
      ),
    );
  }
  return StaffImportPlan(rows, errors, conflicts: conflicts);
}

/// Validates and plans a Schemes of Work spreadsheet import (Excel CSV/TSV or pasted range).
/// Groups strands by (gradeLevel, subjectId, strand_code) so every scheme belongs to a whole grade
/// and is shared across all streams of that grade, preserving existing IDs so re-imports never orphan
/// Lesson Plans or Assessment Book entries.
SchemeImportPlan planSchemeImport(
  SchoolEcsState state,
  String rawText, {
  required String defaultTeacherId,
  ImportConflictMode conflictMode = ImportConflictMode.skip,
}) {
  final parsed = toRecords(parseCsv(rawText), const {
    'grade': ['grade', 'gradelevel'],
    'classroom': ['classroom', 'classname', 'class', 'stream'],
    'subject': ['subject', 'subjectcode', 'learningarea', 'studyarea'],
    'term': ['term', 'academicterm'],
    'week': ['week', 'weeks', 'weeklabel', 'weekno'],
    'strandCode': ['strandcode', 'strandno', 'strandnumber'],
    'strandTitle': ['strandtitle', 'strand', 'strandname'],
    'substrandCode': [
      'substrandcode',
      'substrandno',
      'substrandnumber',
      'code',
    ],
    'substrandTitle': ['substrandtitle', 'substrand', 'substrandname'],
    'learningOutcome': [
      'learningoutcome',
      'learningoutcomes',
      'specificlearningoutcome',
      'specificlearningoutcomes',
      'outcome',
      'slo',
    ],
    'targetLessons': [
      'targetlessons',
      'lessons',
      'lessonsallocated',
      'periods',
    ],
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
    'subject',
    'strandCode',
    'strandTitle',
    'substrandCode',
    'substrandTitle',
    'learningOutcome',
  ];
  final missing = parsed.missing.where(required.contains).toList();
  final hasClassroomCol = !parsed.missing.contains('classroom');
  final hasGradeCol = !parsed.missing.contains('grade');
  if (!hasGradeCol && !hasClassroomCol) {
    missing.insert(0, 'grade');
  }
  if (missing.isNotEmpty) {
    final friendly = missing.map((m) {
      switch (m) {
        case 'subject':
          return 'subject_code';
        case 'strandCode':
          return 'strand_code';
        case 'strandTitle':
          return 'strand_title';
        case 'substrandCode':
          return 'substrand_code';
        case 'substrandTitle':
          return 'substrand_title';
        case 'learningOutcome':
          return 'learning_outcome';
        default:
          return m;
      }
    }).toList();
    return SchemeImportPlan(
      strands: const [],
      substrands: const [],
      errors: ['Missing required column(s): ${friendly.join(', ')}.'],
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
        'Too many rows (${parsed.records.length}). Import at most $maxImportRows at a time.',
      ],
    );
  }

  final subjectLookup = _subjectLookupMap(state);
  final activeStrands = state.strands;
  final activeSubstrands = state.substrands;
  final existingStrandByKey = <String, SchemeStrandEntity>{};
  for (final s in activeStrands) {
    final sGrade = s.resolvedGradeLevel(state.classrooms);
    final key = '${sGrade.isNotEmpty ? sGrade : s.classroomId}|${s.subjectId}|${canonicalCompactKey(s.code)}';
    final existing = existingStrandByKey[key];
    if (existing == null ||
        (existing.classroomId.isNotEmpty && s.classroomId.isEmpty)) {
      existingStrandByKey[key] = s;
    }
  }
  final activeStrandById = {for (final s in activeStrands) s.id: s};
  final existingSubByKey = <String, SchemeSubstrandEntity>{
    for (final sub in activeSubstrands)
      '${sub.strandId}|${canonicalCompactKey(sub.code)}': sub,
  };
  final existingSubByGradeKey = <String, SchemeSubstrandEntity>{};
  for (final sub in activeSubstrands) {
    final pStrand = activeStrandById[sub.strandId];
    final gLabel = (pStrand?.resolvedGradeLevel(state.classrooms) ?? '').isNotEmpty
        ? pStrand!.resolvedGradeLevel(state.classrooms)
        : normalizeGradeLevel(sub.gradeLevel ?? '');
    if (gLabel.isNotEmpty) {
      existingSubByGradeKey.putIfAbsent(
        '$gLabel|${sub.subjectId}|${canonicalCompactKey(sub.code)}',
        () => sub,
      );
    }
  }

  final stagedStrands = <String, SchemeStrandEntity>{};
  final stagedSubstrands = <String, SchemeSubstrandEntity>{};
  final firstSubRowByKey = <String, int>{};
  final countedStrandUpdates = <String>{};
  final errors = <String>[];
  final warnings = <String>[];
  final conflicts = <ImportConflictItem>[];
  final resolvedTargets = <String>{};
  var newStrands = 0;
  var updatedStrands = 0;
  var newSubstrands = 0;
  var updatedSubstrands = 0;
  var skippedConflicts = 0;

  for (var i = 0; i < parsed.records.length; i++) {
    final rec = parsed.records[i];
    final line = parsed.rowNumbers[i];

    final gradeRes = _resolveSchemeGrade(
      state,
      rawGrade: rec['grade'] ?? '',
      rawClassroom: rec['classroom'] ?? '',
    );
    if (gradeRes.gradeLabel.isEmpty) {
      errors.add('Row $line: ${gradeRes.error}');
      continue;
    }
    if (gradeRes.warning != null) {
      warnings.add('Row $line: ${gradeRes.warning}');
    }

    final subjRaw = (rec['subject'] ?? '').trim();
    final subject =
        subjectLookup[subjRaw.toLowerCase()] ??
        subjectLookup[normalizeHeader(subjRaw)];
    if (subject == null) {
      errors.add(
        'Row $line: unknown subject code "$subjRaw". Check the Subjects reference table for valid learning area codes.',
      );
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
    if (canonicalCompactKey(strandCode).isEmpty) {
      errors.add(
        'Row $line: strand_code "$strandCode" has no alphanumeric code.',
      );
      continue;
    }
    if (subCode.isEmpty || subTitle.isEmpty) {
      errors.add('Row $line: substrand_code and substrand_title are required.');
      continue;
    }
    if (canonicalCompactKey(subCode).isEmpty) {
      errors.add(
        'Row $line: substrand_code "$subCode" has no alphanumeric code.',
      );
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
        errors.add(
          'Row $line: target_lessons "$rawLessons" must be a positive integer.',
        );
        continue;
      }
      targetLessons = parsedLessons;
    }

    final termRaw = (rec['term'] ?? '').trim();
    final normalizedTerm = termRaw.isEmpty
        ? 'Term 1'
        : tryNormalizeTermLabel(termRaw);
    if (normalizedTerm == null) {
      errors.add(
        'Row $line: unknown term "$termRaw". Use Term 1, Term 2, or Term 3 (or 1, 2, 3).',
      );
      continue;
    }
    final normalizedWeek = normalizeWeekLabel(rec['week'] ?? '');

    final eeCanon = canonicalizeRubricToken(
      state.rubricDescriptors,
      RubricLevel.ee,
      rec['rubricEe'] ?? '',
    );
    final meCanon = canonicalizeRubricToken(
      state.rubricDescriptors,
      RubricLevel.me,
      rec['rubricMe'] ?? '',
    );
    final aeCanon = canonicalizeRubricToken(
      state.rubricDescriptors,
      RubricLevel.ae,
      rec['rubricAe'] ?? '',
    );
    final beCanon = canonicalizeRubricToken(
      state.rubricDescriptors,
      RubricLevel.be,
      rec['rubricBe'] ?? '',
    );
    for (final entry in [
      (RubricLevel.ee, eeCanon),
      (RubricLevel.me, meCanon),
      (RubricLevel.ae, aeCanon),
      (RubricLevel.be, beCanon),
    ]) {
      if (entry.$2.canonical.isNotEmpty && entry.$2.looksLikeCode) {
        warnings.add(
          'Row $line: unregistered ${entry.$1.shortCode} rubric code "${entry.$2.canonical}" (stored as-is; register codes in Content Codes -> Rubrics for reuse).',
        );
      }
    }
    final rubrics = <String, String>{
      if (eeCanon.canonical.isNotEmpty) 'EE': eeCanon.canonical,
      if (meCanon.canonical.isNotEmpty) 'ME': meCanon.canonical,
      if (aeCanon.canonical.isNotEmpty) 'AE': aeCanon.canonical,
      if (beCanon.canonical.isNotEmpty) 'BE': beCanon.canonical,
    };

    final resCanonical = canonicalizeLearningResourceTokens(
      state.learningResources,
      splitCodeListCell(rec['learningResources'] ?? ''),
    );
    final methodCanonical = canonicalizeAssessmentMethodTokens(
      state.assessmentMethods,
      splitCodeListCell(rec['assessmentMethods'] ?? ''),
    );
    if (resCanonical.unmatched.isNotEmpty) {
      warnings.add(
        'Row $line: unregistered learning resource token(s): ${resCanonical.unmatched.join(', ')} (stored as-is; register codes in Content Codes for reuse).',
      );
    }
    if (methodCanonical.unmatched.isNotEmpty) {
      warnings.add(
        'Row $line: unregistered assessment method token(s): ${methodCanonical.unmatched.join(', ')} (stored as-is; register codes in Content Codes for reuse).',
      );
    }
    final compCanonical = canonicalizeCurriculumTagTokens(
      state.curriculumTags,
      CurriculumTagKind.competency,
      splitMultiValueCell(rec['coreCompetencies'] ?? ''),
    );
    final valueCanonical = canonicalizeCurriculumTagTokens(
      state.curriculumTags,
      CurriculumTagKind.coreValue,
      splitMultiValueCell(rec['coreValues'] ?? ''),
    );
    final pciCanonical = canonicalizeCurriculumTagTokens(
      state.curriculumTags,
      CurriculumTagKind.pci,
      splitMultiValueCell(rec['pciFocus'] ?? ''),
    );
    for (final entry in [
      (CurriculumTagKind.competency, compCanonical.unmatched),
      (CurriculumTagKind.coreValue, valueCanonical.unmatched),
      (CurriculumTagKind.pci, pciCanonical.unmatched),
    ]) {
      if (entry.$2.isNotEmpty) {
        warnings.add(
          'Row $line: unregistered ${entry.$1.label.toLowerCase()} token(s): ${entry.$2.join(', ')} (stored as-is; register codes in Content Codes for reuse).',
        );
      }
    }

    final canonicalGrade = gradeRes.gradeLabel;
    final gradeSlug = _slug(canonicalGradeId(canonicalGrade) ?? canonicalGrade);
    final strandCodeNorm = canonicalCompactKey(strandCode);
    final subCodeNorm = canonicalCompactKey(subCode);

    resolvedTargets.add(canonicalGrade);

    final strandKey = '$canonicalGrade|${subject.id}|$strandCodeNorm';
    final existingStrand = existingStrandByKey[strandKey];
    final targetStrandId =
        stagedStrands[strandKey]?.id ??
        existingStrand?.id ??
        'str_${gradeSlug}_${_slug(subject.code)}_${_slug(strandCode)}';

    final gradeSubKey = '$canonicalGrade|${subject.id}|$subCodeNorm';
    if (firstSubRowByKey.containsKey(gradeSubKey)) {
      final firstRow = firstSubRowByKey[gradeSubKey]!;
      final msg =
          'Row $line: duplicate substrand "$subCode" for $canonicalGrade · ${subject.code} in this file (first seen on row $firstRow).';
      errors.add(msg);
      conflicts.add(
        ImportConflictItem(
          rowNumber: line,
          kind: ImportConflictKind.duplicateInFile,
          identifier: '$subCode ($canonicalGrade)',
          incomingLabel: '$subCode: $subTitle',
          existingLabel: 'Row $firstRow in spreadsheet',
          message: msg,
        ),
      );
      continue;
    }
    firstSubRowByKey[gradeSubKey] = line;

    final subKey = '$targetStrandId|$subCodeNorm';
    final existingSub =
        existingSubByKey[subKey] ?? existingSubByGradeKey[gradeSubKey];
    if (existingSub != null) {
      conflicts.add(
        ImportConflictItem(
          rowNumber: line,
          kind: ImportConflictKind.existingActive,
          identifier: '$subCode · $canonicalGrade',
          incomingLabel: '$subCode: $subTitle ($targetLessons lessons)',
          existingLabel:
              '${existingSub.code}: ${existingSub.title} (${existingSub.targetLessons} lessons)',
          message:
              'Row $line: substrand "$subCode" already exists in $canonicalGrade · ${subject.code}.',
        ),
      );
      if (conflictMode == ImportConflictMode.skip) {
        skippedConflicts++;
        continue;
      }
      updatedSubstrands++;
    } else {
      newSubstrands++;
    }

    var strand = stagedStrands[strandKey];
    if (strand == null) {
      if (existingStrand != null) {
        if (conflictMode == ImportConflictMode.update) {
          strand = existingStrand.copyWith(
            classroomId: '',
            title: strandTitle,
            term: normalizedTerm,
            gradeLevel: canonicalGrade,
          );
          stagedStrands[strandKey] = strand;
          if (countedStrandUpdates.add(strandKey)) {
            updatedStrands++;
          }
        } else {
          strand = existingStrand;
        }
      } else {
        strand = SchemeStrandEntity(
          id: targetStrandId,
          classroomId: '',
          subjectId: subject.id,
          code: strandCode,
          title: strandTitle,
          term: normalizedTerm,
          createdByTeacherId: defaultTeacherId,
          gradeLevel: canonicalGrade,
        );
        stagedStrands[strandKey] = strand;
        newStrands++;
      }
    }

    stagedSubstrands[subKey] = SchemeSubstrandEntity(
      id:
          existingSub?.id ??
          'sub_${gradeSlug}_${_slug(subject.code)}_${_slug(subCode)}',
      strandId: strand.id,
      subjectId: subject.id,
      code: subCode,
      title: subTitle,
      learningOutcome: outcome,
      targetLessons: targetLessons,
      gradeLevel: canonicalGrade,
      weekLabel: normalizedWeek,
      indicators: splitMultiValueCell(rec['indicators'] ?? ''),
      keyInquiryQuestions: splitMultiValueCell(
        rec['keyInquiryQuestions'] ?? '',
      ),
      learningExperiences: (rec['learningExperiences'] ?? '').trim(),
      learningResources: resCanonical.canonical,
      assessmentMethods: methodCanonical.canonical,
      suggestedEvidence: (rec['suggestedEvidence'] ?? '').trim(),
      coreCompetencies: compCanonical.canonical,
      coreValues: valueCanonical.canonical,
      pciFocus: pciCanonical.canonical,
      rubrics: rubrics,
    );
  }

  return SchemeImportPlan(
    strands: stagedStrands.values.toList(),
    substrands: stagedSubstrands.values.toList(),
    errors: errors,
    warnings: warnings,
    conflicts: conflicts,
    newStrandsCount: newStrands,
    updatedStrandsCount: updatedStrands,
    newSubstrandsCount: newSubstrands,
    updatedSubstrandsCount: updatedSubstrands,
    skippedConflictsCount: skippedConflicts,
    expandedRowsCount: 0,
    resolvedTargets: resolvedTargets.toList(),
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
  ImportConflictMode conflictMode = ImportConflictMode.skip,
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
    'learningResources': [
      'learningresources',
      'resources',
      'materials',
      'tlrs',
    ],
    'assessmentMethods': [
      'assessmentmethods',
      'assessmentmethod',
      'methodcodes',
      'assessmenttools',
    ],
    'assessmentActivity': [
      'assessmentactivity',
      'assessment',
      'assessmenttask',
    ],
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
    final friendly = missing.map((m) {
      switch (m) {
        case 'subject':
          return 'subject_code';
        case 'substrandCode':
          return 'substrand_code';
        case 'title':
          return 'lesson_title';
        case 'scheduledDate':
          return 'scheduled_date';
        default:
          return m;
      }
    }).toList();
    return LessonPlanImportPlan(
      plans: const [],
      errors: ['Missing required column(s): ${friendly.join(', ')}.'],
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
        'Too many rows (${parsed.records.length}). Import at most $maxImportRows at a time.',
      ],
    );
  }

  final subjectLookup = _subjectLookupMap(state);
  final teacherLookup = <String, TeacherEntity>{};
  for (final t in state.teachers) {
    teacherLookup[t.id.trim().toLowerCase()] = t;
    teacherLookup[t.email.trim().toLowerCase()] = t;
    teacherLookup[t.name.trim().toLowerCase()] = t;
  }

  final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final plans = <LessonPlanEntity>[];
  final errors = <String>[];
  final warnings = <String>[];
  final conflicts = <ImportConflictItem>[];
  final seenPlanRowByKey = <String, int>{};
  var newCount = 0;
  var updatedCount = 0;
  var skippedConflicts = 0;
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
    final subject =
        subjectLookup[subjRaw.toLowerCase()] ??
        subjectLookup[normalizeHeader(subjRaw)];
    if (subject == null) {
      errors.add(
        'Row $line: unknown subject code "$subjRaw". Check the Subjects reference table for valid learning area codes.',
      );
      continue;
    }

    final date = (rec['scheduledDate'] ?? '').trim();
    if (!isRealIsoDate(date)) {
      errors.add('Row $line: scheduled_date "$date" must be YYYY-MM-DD.');
      continue;
    }
    final dateYear = normalizeAcademicYear(date.substring(0, 4));
    if (dateYear != state.activeAcademicYear) {
      warnings.add(
        'Row $line: scheduled_date "$date" targets academic year $dateYear while workspace is ${state.activeAcademicYear}.',
      );
    }

    final yearPlans = state.lessonPlansForYear(dateYear);
    final effectiveStrands = state.strands;
    final effectiveSubstrands = state.substrands;
    final strandById = {for (final st in effectiveStrands) st.id: st};
    final existingPlanByKey = <String, LessonPlanEntity>{
      for (final lp in yearPlans)
        '${lp.classroomId}|${lp.substrandId}|${lp.scheduledDate}|${canonicalLabelKey(lp.title)}':
            lp,
    };

    final subCode = (rec['substrandCode'] ?? '').trim();
    if (subCode.isEmpty) {
      errors.add('Row $line: substrand_code is required.');
      continue;
    }
    final subCodeNorm = canonicalCompactKey(subCode);

    // Match substrand scoped to (grade + subject) first, fallback to subject-wide.
    final classGrade = normalizeGradeLevel(classroom.gradeLevel);
    final classScopedSub = effectiveSubstrands.where((sub) {
      if (sub.subjectId != subject.id) return false;
      if (canonicalCompactKey(sub.code) != subCodeNorm) return false;
      final parentStrand = strandById[sub.strandId];
      if (parentStrand != null) {
        return parentStrand.appliesToClassroom(
          classroom,
          allClassrooms: state.classrooms,
        );
      }
      return sub.gradeLevel != null &&
          normalizeGradeLevel(sub.gradeLevel!) == classGrade;
    }).firstOrNull;

    final fallbackSub =
        classScopedSub ??
        effectiveSubstrands
            .where(
              (sub) =>
                  sub.subjectId == subject.id &&
                  canonicalCompactKey(sub.code) == subCodeNorm,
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
        'Row $line: substrand "$subCode" matched via ${subject.name} scheme rather than ${classGrade.isNotEmpty ? classGrade : classroom.name} scheme.',
      );
    }

    final title = (rec['title'] ?? '').trim();
    final titleNorm = canonicalLabelKey(title);
    if (title.isEmpty || titleNorm.isEmpty) {
      errors.add('Row $line: lesson_title is required.');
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
        errors.add(
          'Row $line: periods "$rawPeriods" must be a positive integer.',
        );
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

    final key = '${classroom.id}|${fallbackSub.id}|$date|$titleNorm';
    if (seenPlanRowByKey.containsKey(key)) {
      final firstRow = seenPlanRowByKey[key]!;
      final msg =
          'Row $line: duplicate lesson "$title" on $date for ${classroom.name} in this spreadsheet (first seen on row $firstRow).';
      errors.add(msg);
      conflicts.add(
        ImportConflictItem(
          rowNumber: line,
          kind: ImportConflictKind.duplicateInFile,
          identifier: '$date · ${classroom.name}',
          incomingLabel: title,
          existingLabel: 'Row $firstRow in spreadsheet',
          message: msg,
        ),
      );
      continue;
    }
    seenPlanRowByKey[key] = line;

    final existing = existingPlanByKey[key];
    if (existing != null) {
      conflicts.add(
        ImportConflictItem(
          rowNumber: line,
          kind: ImportConflictKind.existingActive,
          identifier: '$date · ${classroom.name}',
          incomingLabel: '$title ($periods periods · ${status.label})',
          existingLabel:
              '${existing.title} (${existing.periodsAllocated} periods · ${existing.status.label})',
          message:
              'Row $line: "$title" on $date already exists for ${classroom.name}.',
        ),
      );
      if (conflictMode == ImportConflictMode.skip) {
        skippedConflicts++;
        continue;
      }
      updatedCount++;
    } else {
      newCount++;
    }

    final rawOutcome = (rec['specificLearningOutcomes'] ?? '').trim();
    final rawKiq = splitMultiValueCell(rec['keyInquiryQuestions'] ?? '');
    final rawExp = (rec['learningExperiences'] ?? '').trim();
    final resCanonical = canonicalizeLearningResourceTokens(
      state.learningResources,
      splitCodeListCell(rec['learningResources'] ?? ''),
    );
    final methodCanonical = canonicalizeAssessmentMethodTokens(
      state.assessmentMethods,
      splitCodeListCell(rec['assessmentMethods'] ?? ''),
    );
    if (resCanonical.unmatched.isNotEmpty) {
      warnings.add(
        'Row $line: unregistered learning resource token(s): ${resCanonical.unmatched.join(', ')}.',
      );
    }
    if (methodCanonical.unmatched.isNotEmpty) {
      warnings.add(
        'Row $line: unregistered assessment method token(s): ${methodCanonical.unmatched.join(', ')}.',
      );
    }
    final rawRes = resCanonical.canonical;
    final rawMethods = methodCanonical.canonical;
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
    if (rawMethods.isEmpty && fallbackSub.assessmentMethods.isNotEmpty) {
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
      title: title,
      scheduledDate: date,
      lessonsDelivered: delivered,
      status: status,
      reflectionNote: (rec['reflectionNote'] ?? '').trim(),
      weekNumber: normalizeWeekLabel(rec['week'] ?? ''),
      periodsAllocated: periods,
      specificLearningOutcomes: rawOutcome,
      keyInquiryQuestions: rawKiq,
      learningExperiences: rawExp,
      learningResources: rawRes,
      assessmentMethods: rawMethods,
      assessmentActivity: rawAssess,
      academicYear: dateYear,
      gradeLevel: normalizeGradeLevel(classroom.gradeLevel),
    ).inheritMissingFromSubstrand(fallbackSub);

    plans.add(draft);
  }

  return LessonPlanImportPlan(
    plans: plans,
    errors: errors,
    warnings: warnings,
    conflicts: conflicts,
    newPlansCount: newCount,
    updatedPlansCount: updatedCount,
    skippedConflictsCount: skippedConflicts,
    inheritedFieldsCount: inheritedFieldsCount,
  );
}

String _cleanSpreadsheetCell(String raw) =>
    raw.replaceAll(RegExp(r'[\u00A0\s]+'), ' ').trim();

/// Normalizes unambiguous ISO-order dates (`YYYY-MM-DD`, `YYYY/MM/DD`, `YYYY-M-D`)
/// to canonical `YYYY-MM-DD`. Returns null when invalid or ambiguous (e.g. DD/MM).
String? _normalizeSpreadsheetIsoDate(String raw) {
  final clean = _cleanSpreadsheetCell(raw);
  if (clean.isEmpty) return '';
  final match = RegExp(r'^(\d{4})[-/](\d{1,2})[-/](\d{1,2})$').firstMatch(clean);
  if (match == null) return null;
  final y = match.group(1)!;
  final m = match.group(2)!.padLeft(2, '0');
  final d = match.group(3)!.padLeft(2, '0');
  final iso = '$y-$m-$d';
  return isRealIsoDate(iso) ? iso : null;
}

bool _looksLikeScientificPhone(String raw) =>
    RegExp(r'^\d+(?:\.\d+)?[eE][+-]?\d+$').hasMatch(raw.trim());

const Map<String, List<String>> _learnerImportAliases = {
  'admissionNo': [
    'admissionno',
    'admissionnumber',
    'admno',
    'admnumber',
    'admissionnum',
    'admnum',
    'admissionid',
    'admid',
    'admission',
    'adm',
  ],
  'name': [
    'name',
    'fullname',
    'learnername',
    'learnerfullname',
    'studentname',
    'studentfullname',
    'pupilname',
    'learner',
    'student',
    'pupil',
  ],
  'classroom': [
    'classroom',
    'classname',
    'classstream',
    'class',
    'gradelevel',
    'grade',
    'stream',
    'homeroom',
    'classgrade',
    'gradeclass',
  ],
  'parentName': [
    'parentname',
    'guardianname',
    'parentguardian',
    'parentorguardian',
    'guardianparent',
    'parentfullname',
    'guardianfullname',
    'guardian',
    'parent',
    'caregiver',
  ],
  'parentEmail': [
    'parentemail',
    'guardianemail',
    'parentemailaddress',
    'guardianemailaddress',
    'parentsemail',
    'guardiansemail',
    'emailaddress',
    'email',
  ],
  'guardianPhone': [
    'guardianphone',
    'parentphone',
    'guardianphoneno',
    'guardianphonenumber',
    'parentphoneno',
    'parentphonenumber',
    'guardiantel',
    'parenttel',
    'guardiantelno',
    'parenttelno',
    'guardiansphone',
    'parentsphone',
    'guardianstel',
    'parentstel',
    'guardianmobile',
    'parentmobile',
    'guardiancontact',
    'parentcontact',
    'telephone',
    'telno',
    'telnumber',
    'tel',
    'phonenumber',
    'phoneno',
    'phone',
    'mobilenumber',
    'mobileno',
    'mobile',
    'cellphone',
    'cell',
    'whatsappnumber',
    'whatsappno',
    'whatsapp',
    'contactnumber',
    'contactno',
    'contact',
  ],
  'registeredAt': [
    'registeredat',
    'registereddate',
    'registrationdate',
    'admissiondate',
    'dateofadmission',
    'dateadmitted',
    'enrolledat',
    'enrollmentdate',
    'enrolmentdate',
    'dateofenrollment',
    'dateenrolled',
    'registered',
    'date',
  ],
  'status': [
    'enrollmentstatus',
    'enrolmentstatus',
    'learnerstatus',
    'status',
    'state',
  ],
};

/// Validates and plans a Learner roster spreadsheet import (CSV / Excel TSV / paste).
/// Supports flexible headers (including `Tel`, `Phone`, `Parent/Guardian`, `Registered`)
/// so both proofread Excel sheets and exported roster CSVs round-trip cleanly.
/// On updates, non-empty incoming cells replace existing values while blank or omitted
/// optional columns preserve existing learner values (including classroom assignment).
LearnerImportPlan planLearnerImport(
  SchoolEcsState state,
  String rawText, {
  String? fallbackClassroomId,
  ImportConflictMode conflictMode = ImportConflictMode.skip,
  DateTime? now,
}) {
  final rawRows = parseCsv(rawText);
  final parsed = toRecords(rawRows, _learnerImportAliases);
  final unrecognizedHeaders = findUnrecognizedHeaders(
    rawRows,
    _learnerImportAliases,
  );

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
        'Too many rows (${parsed.records.length}). Import at most $maxImportRows at a time.',
      ],
    );
  }

  final fallbackClass =
      (fallbackClassroomId != null &&
          state.classrooms.any((c) => c.id == fallbackClassroomId))
      ? state.classrooms.firstWhere((c) => c.id == fallbackClassroomId)
      : state.classrooms.firstOrNull;
  final classNameById = {for (final c in state.classrooms) c.id: c.name};
  final existingByAdm = <String, LearnerEntity>{
    for (final l in state.learners) canonicalCompactKey(l.admissionNo): l,
  };
  final exitedByAdm = <String, ExitedLearnerRecord>{
    for (final g in state.graduatedLearners)
      canonicalCompactKey(g.learner.admissionNo): g,
    for (final t in state.transferredLearners)
      canonicalCompactKey(t.learner.admissionNo): t,
  };
  final archivedByAdm = <String, ArchivedRecord<LearnerEntity>>{
    for (final a in state.archivedLearners)
      canonicalCompactKey(a.entity.admissionNo): a,
  };
  final stamp = (now ?? DateTime.now()).millisecondsSinceEpoch;
  final defaultDate = (now ?? DateTime.now()).toIso8601String().substring(
    0,
    10,
  );
  final seenAdmRow = <String, int>{};
  final learners = <LearnerEntity>[];
  final errors = <String>[];
  final warnings = <String>[];
  final conflicts = <ImportConflictItem>[];
  var newCount = 0;
  var updatedCount = 0;
  var unchangedCount = 0;
  var skippedConflicts = 0;

  if (unrecognizedHeaders.isNotEmpty) {
    warnings.add(
      'Unrecognized column(s) ignored: ${unrecognizedHeaders.map((h) => '"$h"').join(', ')}. Check Column Reference to make sure data is not missed.',
    );
  }

  for (var i = 0; i < parsed.records.length; i++) {
    final rec = parsed.records[i];
    final line = parsed.rowNumbers[i];
    final adm = normalizeAdmissionNo(rec['admissionNo'] ?? '');
    final name = _cleanSpreadsheetCell(rec['name'] ?? '');
    if (adm.isEmpty || name.isEmpty) {
      errors.add('Row $line: admission_no and name are required.');
      continue;
    }
    final admKey = canonicalCompactKey(adm);
    if (admKey.isEmpty) {
      errors.add('Row $line: admission_no "$adm" has no letters or digits.');
      continue;
    }
    if (seenAdmRow.containsKey(admKey)) {
      final firstRow = seenAdmRow[admKey]!;
      final msg =
          'Row $line: duplicate admission_no "$adm" inside spreadsheet (matches row $firstRow).';
      errors.add(msg);
      conflicts.add(
        ImportConflictItem(
          rowNumber: line,
          kind: ImportConflictKind.duplicateInFile,
          identifier: adm,
          incomingLabel: name,
          existingLabel: 'Row $firstRow in spreadsheet',
          message: msg,
        ),
      );
      continue;
    }
    seenAdmRow[admKey] = line;

    final exited = exitedByAdm[admKey];
    if (exited != null) {
      final cohortLabel = exited.isGraduated
          ? 'Graduated (${exited.exitYear})'
          : 'Transferred (${exited.exitYear})';
      final msg =
          'Row $line: admission_no "$adm" belongs to ${exited.learner.name} [$cohortLabel]. Re-enroll from the ${exited.isGraduated ? 'Graduated' : 'Transferred'} directory instead.';
      errors.add(msg);
      conflicts.add(
        ImportConflictItem(
          rowNumber: line,
          kind: ImportConflictKind.existingArchived,
          identifier: adm,
          incomingLabel: name,
          existingLabel:
              '${exited.learner.name} (${exited.learner.admissionNo}) [$cohortLabel]',
          message: msg,
        ),
      );
      continue;
    }

    final archived = archivedByAdm[admKey];
    if (archived != null) {
      final msg =
          'Row $line: admission_no "$adm" is reserved by archived learner ${archived.entity.name} (${archived.entity.admissionNo}). Restore from archive instead.';
      errors.add(msg);
      conflicts.add(
        ImportConflictItem(
          rowNumber: line,
          kind: ImportConflictKind.existingArchived,
          identifier: adm,
          incomingLabel: name,
          existingLabel:
              '${archived.entity.name} (${archived.entity.admissionNo}) [Archived]',
          message: msg,
        ),
      );
      continue;
    }

    final existing = existingByAdm[admKey];
    final rawClass = _cleanSpreadsheetCell(rec['classroom'] ?? '');
    ClassroomEntity? resolvedClass;
    if (rawClass.isEmpty) {
      if (existing != null) {
        resolvedClass = state.classrooms
            .where((c) => c.id == existing.classroomId)
            .firstOrNull;
      } else {
        resolvedClass = fallbackClass;
        if (resolvedClass == null) {
          errors.add(
            'Row $line: classroom is required because no default classroom exists.',
          );
          continue;
        }
      }
    } else {
      final res = _resolveClassroom(state, rawClass);
      if (res.classroom == null) {
        errors.add('Row $line: ${res.error}');
        continue;
      }
      resolvedClass = res.classroom;
    }

    final rawDate = _cleanSpreadsheetCell(rec['registeredAt'] ?? '');
    final normalizedDate = _normalizeSpreadsheetIsoDate(rawDate);
    if (normalizedDate == null) {
      errors.add(
        'Row $line: registered_at "$rawDate" must be YYYY-MM-DD (or YYYY/MM/DD).',
      );
      continue;
    }

    final rawParent = _cleanSpreadsheetCell(rec['parentName'] ?? '');
    final rawEmail = _cleanSpreadsheetCell(rec['parentEmail'] ?? '');
    final rawPhone = _cleanSpreadsheetCell(rec['guardianPhone'] ?? '');
    final rawStatus = _cleanSpreadsheetCell(rec['status'] ?? '');

    if (rawPhone.isNotEmpty && _looksLikeScientificPhone(rawPhone)) {
      warnings.add(
        'Row $line: phone "$rawPhone" looks rounded into scientific notation by Excel. Format the phone column as Text before saving CSV.',
      );
    }

    final nextClassroomId = resolvedClass?.id ?? existing!.classroomId;
    final nextClassroomLabel =
        resolvedClass?.name ?? classNameById[nextClassroomId] ?? nextClassroomId;
    final nextParentName = rawParent.isNotEmpty
        ? rawParent
        : (existing?.parentName ?? 'Guardian');
    final nextParentEmail = rawEmail.isNotEmpty
        ? rawEmail
        : (existing?.parentEmail ?? 'parent@school.org');
    final nextPhone = rawPhone.isNotEmpty
        ? rawPhone
        : (existing?.guardianPhone ?? '+254 700 000000');
    final nextRegisteredAt = normalizedDate.isNotEmpty
        ? normalizedDate
        : (existing?.registeredAt ?? defaultDate);
    final nextStatus = rawStatus.isNotEmpty
        ? rawStatus
        : (existing?.enrollmentStatus ?? 'Active');

    if (existing != null &&
        !existing.isExited &&
        LearnerEntity.isTerminalStatus(nextStatus) &&
        conflictMode == ImportConflictMode.update) {
      warnings.add(
        'Row $line: "$name" status is set to "$nextStatus". Use Graduate/Transfer in the portal if you want to move them to the exited learners archive.',
      );
    }

    if (existing != null) {
      final existingClass =
          classNameById[existing.classroomId] ?? existing.classroomId;
      final changes = <String>[
        if (adm != existing.admissionNo)
          'Adm: ${existing.admissionNo} -> $adm',
        if (name != existing.name) 'Name: ${existing.name} -> $name',
        if (nextClassroomId != existing.classroomId)
          'Class: $existingClass -> $nextClassroomLabel',
        if (nextParentName != existing.parentName)
          'Parent: ${existing.parentName} -> $nextParentName',
        if (nextParentEmail != existing.parentEmail)
          'Email: ${existing.parentEmail} -> $nextParentEmail',
        if (nextPhone != existing.guardianPhone)
          'Tel: ${existing.guardianPhone} -> $nextPhone',
        if (nextRegisteredAt != existing.registeredAt)
          'Registered: ${existing.registeredAt} -> $nextRegisteredAt',
        if (nextStatus != existing.enrollmentStatus)
          'Status: ${existing.enrollmentStatus} -> $nextStatus',
      ];
      conflicts.add(
        ImportConflictItem(
          rowNumber: line,
          kind: ImportConflictKind.existingActive,
          identifier: adm,
          incomingLabel: changes.isEmpty
              ? 'No changes (already matches existing record)'
              : changes.join(' | '),
          existingLabel:
              '${existing.name} (${existing.admissionNo} · $existingClass · Tel: ${existing.guardianPhone.isEmpty ? '-' : existing.guardianPhone})',
          message:
              'Row $line: admission_no "$adm" already belongs to ${existing.name}.',
        ),
      );
      if (conflictMode == ImportConflictMode.skip) {
        skippedConflicts++;
        continue;
      }
      if (changes.isEmpty) {
        unchangedCount++;
      } else {
        updatedCount++;
      }
    } else {
      newCount++;
    }

    learners.add(
      LearnerEntity(
        id: existing?.id ?? 'lrn_${stamp}_$i',
        name: name,
        admissionNo: adm,
        classroomId: nextClassroomId,
        locationId: existing?.locationId,
        parentName: nextParentName,
        parentEmail: nextParentEmail,
        guardianPhone: nextPhone,
        registeredAt: nextRegisteredAt,
        enrollmentStatus: nextStatus,
        internalHealthNote: existing?.internalHealthNote ?? '',
        customFields: existing?.customFields ?? const {},
      ),
    );
  }

  return LearnerImportPlan(
    learners: learners,
    errors: errors,
    warnings: warnings,
    conflicts: conflicts,
    newCount: newCount,
    updatedCount: updatedCount,
    unchangedCount: unchangedCount,
    skippedConflictsCount: skippedConflicts,
  );
}

/// Generates a school-aware Scheme of Work Excel CSV template pre-populated with
/// canonical whole-grade labels, existing strand codes (where available), and active subject codes.
String buildSchemeEntryTemplateCsv(
  SchoolEcsState state, {
  String? classroomId,
  String? subjectId,
  String? gradeLevel,
}) {
  final sortedClasses = sortClassroomsByGrade(state.classrooms);
  String targetGrade = '';
  if (gradeLevel != null &&
      gradeLevel.isNotEmpty &&
      gradeLevel != 'ALL') {
    targetGrade = normalizeGradeLevel(gradeLevel);
  } else if (classroomId != null &&
      classroomId.isNotEmpty &&
      classroomId != 'ALL') {
    final cls = sortedClasses.where((c) => c.id == classroomId).firstOrNull;
    if (cls != null) {
      targetGrade = normalizeGradeLevel(cls.gradeLevel);
    }
  }
  if (targetGrade.isEmpty) {
    final firstClsGrade = sortedClasses.firstOrNull?.gradeLevel ?? '';
    targetGrade = firstClsGrade.isNotEmpty
        ? normalizeGradeLevel(firstClsGrade)
        : 'Grade 5';
  }

  final subjects =
      (subjectId != null && subjectId.isNotEmpty && subjectId != 'ALL')
      ? state.subjects.where((s) => s.id == subjectId).toList()
      : state.subjects.take(2).toList();

  if (subjects.isEmpty) {
    return schemeCsvTemplate;
  }

  final rows = <List<String>>[
    const [
      'grade',
      'subject_code',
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

  final defaultTerm = normalizeTermLabel(state.activeYearEntity.activeTerm);
  final activeStrands = state.strands;

  final sampleResources =
      (state.learningResources.isNotEmpty
              ? state.learningResources
              : defaultLearningResources)
          .take(3)
          .map((r) => r.code)
          .join(', ');
  final sampleMethods =
      (state.assessmentMethods.isNotEmpty
              ? state.assessmentMethods
              : defaultAssessmentMethods)
          .take(3)
          .map((m) => m.code)
          .join(', ');

  for (var i = 0; i < subjects.length; i++) {
    final subj = subjects[i];
    final existingStrand = activeStrands
        .where(
          (st) =>
              st.appliesToGrade(targetGrade, classrooms: state.classrooms) &&
              st.subjectId == subj.id,
        )
        .firstOrNull;
    final strandCode =
        existingStrand?.code ?? 'STR-${subj.code.toUpperCase()}1';
    final strandTitle =
        existingStrand?.title ?? '${subj.name} Core Strand ${i + 1}';
    final termLabel = existingStrand != null
        ? normalizeTermLabel(existingStrand.term, fallback: defaultTerm)
        : defaultTerm;

    rows.add([
      targetGrade,
      subj.code,
      termLabel,
      'Weeks ${i * 2 + 1}-${i * 2 + 2}',
      strandCode,
      strandTitle,
      '${i + 1}.1',
      'Foundational ${subj.name} Concept ${i + 1}',
      'Demonstrate practical understanding of ${subj.name.toLowerCase()} concept ${i + 1}.',
      '6',
      'Explains key rule clearly;Applies concept in guided activity',
      'How do we apply ${subj.name.toLowerCase()} in everyday tasks?',
      'Learners work in pairs to investigate practical examples and share solutions.',
      sampleResources,
      sampleMethods,
      'Completed group worksheet and learner reflection note',
      'CC-CTP;CC-COM',
      'CV-RSP;CV-RES',
      'PCI-LSV',
      effectiveRubricDescriptors(state.rubricDescriptors, RubricLevel.ee)
          .first
          .code,
      effectiveRubricDescriptors(state.rubricDescriptors, RubricLevel.me)
          .first
          .code,
      effectiveRubricDescriptors(state.rubricDescriptors, RubricLevel.ae)
          .first
          .code,
      effectiveRubricDescriptors(state.rubricDescriptors, RubricLevel.be)
          .first
          .code,
    ]);
  }
  return formatSpreadsheet(rows);
}

class SchemeExportBundle {
  const SchemeExportBundle({
    required this.csv,
    required this.strandCount,
    required this.substrandCount,
    required this.skippedEmptyStrandsCount,
  });

  final String csv;
  final int strandCount;
  final int substrandCount;
  final int skippedEmptyStrandsCount;
}

/// Exports existing Scheme of Work strands and substrands into the exact
/// 23-column CSV schema accepted by [planSchemeImport], so staff can edit in
/// Excel/Google Sheets and re-upload to replace existing rows or adapt them
/// for a new grade, term, or learning area.
SchemeExportBundle buildSchemeExportCsv(
  SchoolEcsState state, {
  required List<SchemeStrandEntity> strands,
  required List<SchemeSubstrandEntity> substrands,
  String? gradeLevel,
  String? subjectId,
}) {
  final gradeFilter = (gradeLevel != null &&
          gradeLevel.trim().isNotEmpty &&
          gradeLevel.trim() != 'ALL')
      ? normalizeGradeLevel(gradeLevel)
      : null;
  final subjectFilter = (subjectId != null &&
          subjectId.trim().isNotEmpty &&
          subjectId.trim() != 'ALL')
      ? subjectId.trim()
      : null;

  final subjectById = {for (final s in state.subjects) s.id: s};
  final matchingStrands = strands.where((st) {
    if (gradeFilter != null &&
        !st.appliesToGrade(gradeFilter, classrooms: state.classrooms)) {
      return false;
    }
    if (subjectFilter != null && st.subjectId != subjectFilter) {
      return false;
    }
    return true;
  }).toList();

  matchingStrands.sort((a, b) {
    final gA = a.resolvedGradeLevel(state.classrooms);
    final gB = b.resolvedGradeLevel(state.classrooms);
    final gCmp = gA.compareTo(gB);
    if (gCmp != 0) return gCmp;
    final sA = subjectById[a.subjectId]?.code ?? a.subjectId;
    final sB = subjectById[b.subjectId]?.code ?? b.subjectId;
    final sCmp = sA.compareTo(sB);
    if (sCmp != 0) return sCmp;
    final tCmp = a.term.compareTo(b.term);
    if (tCmp != 0) return tCmp;
    return a.code.compareTo(b.code);
  });

  final rows = <List<String>>[
    const [
      'grade',
      'subject_code',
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

  var exportedStrands = 0;
  var exportedSubstrands = 0;
  var skippedEmptyStrands = 0;

  for (final strand in matchingStrands) {
    final subs = substrands.where((sub) => sub.strandId == strand.id).toList()
      ..sort((a, b) => a.code.compareTo(b.code));
    if (subs.isEmpty) {
      skippedEmptyStrands++;
      continue;
    }
    exportedStrands++;
    final resolvedGrade = strand.resolvedGradeLevel(state.classrooms);
    final subjectCode =
        subjectById[strand.subjectId]?.code ?? strand.subjectId;
    for (final sub in subs) {
      exportedSubstrands++;
      final rowGrade = resolvedGrade.isNotEmpty
          ? resolvedGrade
          : normalizeGradeLevel(sub.gradeLevel ?? '');
      rows.add([
        rowGrade,
        subjectCode,
        strand.term,
        sub.weekLabel,
        strand.code,
        strand.title,
        sub.code,
        sub.title,
        sub.learningOutcome,
        '${sub.targetLessons}',
        sub.indicators.join('; '),
        sub.keyInquiryQuestions.join('; '),
        sub.learningExperiences,
        sub.learningResources.join(', '),
        sub.assessmentMethods.join(', '),
        sub.suggestedEvidence,
        sub.coreCompetencies.join('; '),
        sub.coreValues.join('; '),
        sub.pciFocus.join('; '),
        sub.rubricFor('EE') ?? '',
        sub.rubricFor('ME') ?? '',
        sub.rubricFor('AE') ?? '',
        sub.rubricFor('BE') ?? '',
      ]);
    }
  }

  return SchemeExportBundle(
    csv: formatSpreadsheet(rows),
    strandCount: exportedStrands,
    substrandCount: exportedSubstrands,
    skippedEmptyStrandsCount: skippedEmptyStrands,
  );
}

/// Generates a pre-linked Lesson Plan Excel CSV template containing real substrands
/// from Schemes of Work. Instructional columns stay blank so auto-inheritance fills them on import.
String buildLessonPlanEntryTemplateCsv(
  SchoolEcsState state, {
  String? classroomId,
  String? subjectId,
  DateTime? date,
}) {
  final effectiveClass =
      (classroomId != null && classroomId.isNotEmpty && classroomId != 'ALL')
      ? state.classrooms.where((c) => c.id == classroomId).firstOrNull
      : sortClassroomsByGrade(state.classrooms).firstOrNull;
  if (effectiveClass == null) {
    return lessonPlanCsvTemplate;
  }

  final allStrands = state.strands;
  final allSubstrands = state.substrands;
  final strandById = {for (final st in allStrands) st.id: st};
  final subjectById = {for (final s in state.subjects) s.id: s};
  final matchedSubstrands = allSubstrands
      .where((sub) {
        final st = strandById[sub.strandId];
        if (st == null ||
            !st.appliesToClassroom(
              effectiveClass,
              allClassrooms: state.classrooms,
            )) {
          return false;
        }
        if (subjectId != null &&
            subjectId.isNotEmpty &&
            subjectId != 'ALL' &&
            sub.subjectId != subjectId) {
          return false;
        }
        return true;
      })
      .take(15)
      .toList();

  if (matchedSubstrands.isEmpty) {
    return lessonPlanCsvTemplate;
  }

  final isoDate = _effectiveTemplateDate(state, date: date);
  final defaultTeacher =
      state.teachers
          .where((t) => t.id == effectiveClass.classTeacherId)
          .firstOrNull ??
      state.teachers.firstOrNull;

  final rows = <List<String>>[
    const [
      'classroom',
      'subject_code',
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
      'assessment_methods',
      'assessment_activity',
      'reflection_note',
    ],
  ];

  for (final sub in matchedSubstrands) {
    final subj = subjectById[sub.subjectId];
    if (subj == null) continue;
    final cleanWeek = normalizeWeekLabel(sub.weekLabel);
    rows.add([
      effectiveClass.name,
      subj.code,
      sub.code,
      cleanWeek.isNotEmpty ? cleanWeek : 'Week 1',
      '${sub.title} — Lesson 1',
      isoDate,
      '1',
      'planned',
      '0',
      defaultTeacher?.email ?? '',
      '',
      '',
      '',
      sub.learningResources.join(', '),
      sub.assessmentMethods.join(', '),
      '',
      '',
    ]);
  }

  return rows.length <= 1 ? lessonPlanCsvTemplate : formatSpreadsheet(rows);
}

/// Generates a pre-filled Class Assessment Book Excel CSV sheet listing every
/// active learner in [classroomId] against the chosen [substrandId].
String buildAssessmentEntryTemplateCsv(
  SchoolEcsState state, {
  String? classroomId,
  String? substrandId,
  DateTime? date,
}) {
  final effectiveClass =
      (classroomId != null && classroomId.isNotEmpty && classroomId != 'ALL')
      ? state.classrooms.where((c) => c.id == classroomId).firstOrNull
      : sortClassroomsByGrade(state.classrooms).firstOrNull;
  if (effectiveClass == null) {
    return assessmentCsvTemplate;
  }

  final classLearners = state.activeLearners
      .where((l) => l.classroomId == effectiveClass.id)
      .toList();
  final allStrands = state.strands;
  final allSubstrands = state.substrands;
  final strandById = {for (final st in allStrands) st.id: st};
  final targetSub = (substrandId != null && substrandId.isNotEmpty)
      ? allSubstrands.where((s) => s.id == substrandId).firstOrNull
      : allSubstrands.where((sub) {
              final st = strandById[sub.strandId];
              return st != null &&
                  st.appliesToClassroom(
                    effectiveClass,
                    allClassrooms: state.classrooms,
                  );
            }).firstOrNull ??
            allSubstrands.firstOrNull;

  if (classLearners.isEmpty || targetSub == null) {
    return assessmentCsvTemplate;
  }

  final isoDate = _effectiveTemplateDate(state, date: date);
  final existingByLearner = {
    for (final a in state.activeYearAssessments.where(
      (a) => a.substrandId == targetSub.id,
    ))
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
  final cls =
      (classroomId != null && classroomId.isNotEmpty && classroomId != 'ALL')
      ? state.classrooms.where((c) => c.id == classroomId).firstOrNull
      : sortClassroomsByGrade(state.classrooms).firstOrNull;
  if (cls == null) {
    return learnerCsvTemplate;
  }
  final isoDate = _effectiveTemplateDate(state, date: date);
  final yr = state.activeAcademicYear;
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
      'ADM-$yr-050',
      'Faith Wanjiku',
      cls.name,
      'Mary Wanjiku',
      'mary.wanjiku@family.org',
      '+254 711 123456',
      isoDate,
      'Active',
    ],
    [
      'ADM-$yr-051',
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

/// Exports the school's current active learners in the exact canonical CSV
/// format accepted by [planLearnerImport], making it easy to proofread names,
/// guardian emails, and phone numbers in Excel and re-upload to replace them.
String buildLearnerRosterExportCsv(SchoolEcsState state) {
  final active = state.activeLearners;
  if (active.isEmpty) {
    return buildLearnerEntryTemplateCsv(state);
  }
  final classNameById = {for (final c in state.classrooms) c.id: c.name};
  final sorted = [...active]
    ..sort((a, b) {
      final clsCmp = (classNameById[a.classroomId] ?? a.classroomId).compareTo(
        classNameById[b.classroomId] ?? b.classroomId,
      );
      if (clsCmp != 0) return clsCmp;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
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
    for (final l in sorted)
      [
        l.admissionNo,
        l.name,
        classNameById[l.classroomId] ?? '',
        l.parentName,
        l.parentEmail,
        l.guardianPhone,
        l.registeredAt,
        l.enrollmentStatus,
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
