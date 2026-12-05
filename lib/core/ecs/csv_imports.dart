import '../../features/assessment_books/domain/assessment_entry.dart';
import '../utils/csv_parse.dart';
import 'ecs_seed_data.dart';
import 'school_entity.dart';

const int maxImportRows = 1000;

const String assessmentCsvTemplate =
    'admission_no,substrand_code,date,score,mastery,type,comment\r\n'
    'ADM-001,4.1.1,2026-03-02,82,,formative,Solid understanding of place value\r\n';

const String staffCsvTemplate = 'name,email,subjects\r\n'
    'Jane Wanjiru,jane.wanjiru@school.edu,Mathematics;Science\r\n';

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
  return cut.isEmpty ? 'teacher' : cut;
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
