import 'package:flutter_test/flutter_test.dart';
import 'package:schola_ecs/core/ecs/csv_imports.dart';
import 'package:schola_ecs/core/ecs/ecs_seed_data.dart';
import 'package:schola_ecs/core/utils/csv_parse.dart';

void main() {
  group('csv_parse', () {
    test('handles quotes, embedded newlines, CRLF and BOM', () {
      final rows = parseCsv('\uFEFFa,b\r\n"x, y","say ""hi""\nthere"\r\n\r\n1,2');
      expect(rows, [
        ['a', 'b'],
        ['x, y', 'say "hi"\nthere'],
        ['1', '2'],
      ]);
    });

    test('toRecords maps aliases and reports missing columns', () {
      final res = toRecords(parseCsv('Adm No,Score %,Date\nA1,80,2026-01-02'), const {
        'admission': ['admissionno', 'adm', 'admno'],
        'score': ['score', 'scorepercent'],
        'date': ['date'],
        'comment': ['comment'],
      });
      expect(res.records.first['admission'], 'A1');
      expect(res.missing, ['comment']);
      expect(res.rowNumbers, [2]);
    });

    test('date, score and mastery helpers', () {
      expect(isRealIsoDate('2026-02-28'), isTrue);
      expect(isRealIsoDate('2026-02-30'), isFalse);
      expect(parseScore('85%'), 85);
      expect(parseScore('101'), isNull);
      expect(masteryKeyFromScore(75), 'exceeding');
      expect(masteryKeyFromScore(49), 'approaching');
      expect(parseMasteryKey('BE'), 'developing');
      expect(parseMasteryKey('nope'), isNull);
    });
  });

  group('planAssessmentImport', () {
    final state = initialSchoolEcsState;
    final learner = state.learners.first;
    final sub = state.substrands.first;
    final teacher = state.teachers.first;

    test('accepts valid rows and reports bad ones with line numbers', () {
      final csv = [
        'admission_no,substrand_code,date,score,mastery,type,comment',
        '${learner.admissionNo},${sub.code},2026-03-02,82,,summative,Good work',
        '${learner.admissionNo},${sub.code},2026-13-40,82,,,bad date',
        'NOPE,${sub.code},2026-03-02,50,,,unknown learner',
        '${learner.admissionNo},${sub.code},2026-03-03,20,BE,,low',
      ].join('\n');
      final plan = planAssessmentImport(state, csv, teacherId: teacher.id);
      expect(plan.entries.length, 2);
      expect(plan.errors.length, 2);
      expect(plan.errors[0], contains('Row 3'));
      expect(plan.errors[1], contains('Row 4'));
      expect(plan.entries.map((e) => e.id).toSet().length, 2);
      expect(plan.entries.first.mastery.label, 'Exceeding');
      expect(plan.entries.first.subjectId, sub.subjectId);
    });

    test('missing required columns gives one clear error', () {
      final plan = planAssessmentImport(state, 'foo,bar\n1,2', teacherId: 't');
      expect(plan.entries, isEmpty);
      expect(plan.errors.single, contains('Missing required column'));
    });
  });

  group('planStaffImport', () {
    test('creates teachers, rejects duplicates and unknown subjects', () {
      final state = initialSchoolEcsState;
      final csv = [
        'name,email,subjects',
        'New Teacher,new.teacher@school.edu,',
        'Dup Teacher,new.teacher@school.edu,',
        'Bad Ref,bad.ref@school.edu,NoSuchSubject',
        'No Email,not-an-email,',
      ].join('\n');
      final plan = planStaffImport(state, csv);
      expect(plan.rows.length, 1);
      expect(plan.errors.length, 3);
      expect(plan.rows.single.teacher.email, 'new.teacher@school.edu');
      expect(plan.rows.single.teacher.id, startsWith('tch_new_teacher'));
    });

    test('emails already used by existing users are rejected', () {
      final plan = planStaffImport(
        initialSchoolEcsState,
        'name,email\nA B,taken@school.edu',
        existingEmails: {'Taken@School.edu'},
      );
      expect(plan.rows, isEmpty);
      expect(plan.errors.single, contains('already exists'));
    });
  });
}
