import 'package:flutter_test/flutter_test.dart';
import 'package:schola_ecs/core/ecs/csv_imports.dart';
import 'package:schola_ecs/core/ecs/ecs_seed_data.dart';
import 'package:schola_ecs/core/utils/csv_parse.dart';
import 'package:schola_ecs/core/widgets/csv_import_dialog.dart';

void main() {
  group('Spreadsheet serialization & BOM helpers', () {
    test('escapeSpreadsheetCell & formatSpreadsheet handle quotes, commas, and newlines', () {
      final csv = formatSpreadsheet([
        ['classroom', 'learning_outcome'],
        ['Grade 5A', 'Add "fractions", decimals,\nand ratios'],
      ]);
      expect(csv, contains('\r\n'));
      final parsed = parseCsv(csv);
      expect(parsed.length, 2);
      expect(parsed[1][1], 'Add "fractions", decimals,\nand ratios');
    });

    test('convertCsvToTsv converts quoted CSV cleanly into Excel/Sheets TSV', () {
      final tsv = convertCsvToTsv(schemeCsvTemplate);
      expect(detectSpreadsheetDelimiter(tsv), '\t');
      final rows = parseCsv(tsv);
      expect(rows.length, 2);
      expect(rows.first.length, 23);
      expect(rows[1][5], 'Fractions, Decimals & Proportional Reasoning');
    });

    test('withUtf8Bom prepends BOM once without duplicating', () {
      expect(withUtf8Bom('a,b').startsWith('\uFEFFa,b'), isTrue);
      expect(withUtf8Bom('\uFEFFa,b'), '\uFEFFa,b');
    });
  });

  group('planLearnerImport', () {
    test('imports new learners, updates existing admission_no, and catches errors', () {
      final state = initialSchoolEcsState;
      final existing = state.learners.first;
      final cls = state.classrooms.first;
      final csv = [
        'admission_no,name,classroom,parent_name,parent_email,guardian_phone,registered_at,status',
        // Existing admission number -> updates existing learner id
        '${existing.admissionNo},${existing.name} Updated,${cls.name},Grace Updated,grace@example.com,+254700000111,2026-09-01,Active',
        // New learner omitting classroom -> falls back to cls.id
        'ADM-NEW-900,Samuel Kiptoo,,Peter Kiptoo,peter@example.com,+254700000222,2026-09-02,Active',
        // Invalid classroom
        'ADM-BAD-1,Bad Class,NonExistent Grade 99,,,,2026-09-01,Active',
        // Bad date
        'ADM-BAD-2,Bad Date,${cls.name},,,,2026-02-30,Active',
      ].join('\n');

      final plan = planLearnerImport(
        state,
        csv,
        fallbackClassroomId: cls.id,
      );
      expect(plan.errors.length, 2);
      expect(plan.errors[0], contains('Row 4'));
      expect(plan.errors[1], contains('Row 5'));
      expect(plan.updatedCount, 1);
      expect(plan.newCount, 1);
      expect(plan.learners.first.id, existing.id);
      expect(plan.learners[1].classroomId, cls.id);
    });
  });

  group('Downloadable templates round-trip into importers', () {
    final state = initialSchoolEcsState;

    test('buildSchemeEntryTemplateCsv round-trips cleanly through planSchemeImport', () {
      final cls = state.classrooms.first;
      final subj = state.subjects.first;
      final csv = buildSchemeEntryTemplateCsv(
        state,
        classroomId: cls.id,
        subjectId: subj.id,
      );
      final plan = planSchemeImport(
        state,
        csv,
        defaultTeacherId: state.teachers.first.id,
      );
      expect(plan.errors, isEmpty);
      expect(plan.substrands.length, 1);
      expect(plan.strands.single.classroomId, cls.id);
      expect(plan.strands.single.subjectId, subj.id);
    });

    test('buildLessonPlanEntryTemplateCsv links real Scheme substrands cleanly', () {
      final cls = state.classrooms.first;
      final csv = buildLessonPlanEntryTemplateCsv(
        state,
        classroomId: cls.id,
        date: DateTime(2026, 12, 1),
      );
      final plan = planLessonPlanImport(
        state,
        csv,
        defaultTeacherId: state.teachers.first.id,
      );
      expect(plan.errors, isEmpty);
      expect(plan.plans, isNotEmpty);
      expect(plan.inheritedFieldsCount, greaterThan(0));
    });

    test('buildAssessmentEntryTemplateCsv pre-fills class roster and parses back after scoring', () {
      final cls = state.classrooms.first;
      final sub = state.substrands.first;
      final csv = buildAssessmentEntryTemplateCsv(
        state,
        classroomId: cls.id,
        substrandId: sub.id,
        date: DateTime(2026, 12, 1),
      );
      final parsed = parseCsv(csv);
      expect(parsed.length, greaterThan(1));
      // Simulate a teacher filling blank score cells in Excel and saving
      final scoredRows = <List<String>>[
        parsed.first,
        for (var i = 1; i < parsed.length; i++)
          [
            parsed[i][0],
            parsed[i][1],
            parsed[i][2],
            '80',
            'EE',
            'formative',
            'Consistent work',
          ],
      ];
      final plan = planAssessmentImport(
        state,
        formatSpreadsheet(scoredRows),
        teacherId: state.teachers.first.id,
      );
      expect(plan.errors, isEmpty);
      expect(plan.entries.length, parsed.length - 1);
    });

    test('buildLearnerEntryTemplateCsv & buildStaffEntryTemplateCsv round-trip cleanly', () {
      final learnerCsv = buildLearnerEntryTemplateCsv(
        state,
        classroomId: state.classrooms.first.id,
      );
      final learnerPlan = planLearnerImport(state, learnerCsv);
      expect(learnerPlan.errors, isEmpty);
      expect(learnerPlan.learners.length, 2);

      final staffCsv = buildStaffEntryTemplateCsv(state);
      final staffPlan = planStaffImport(state, staffCsv);
      expect(staffPlan.errors, isEmpty);
      expect(staffPlan.rows.length, 1);
      expect(staffPlan.rows.single.teacher.subjectIds, isNotEmpty);
    });
  });
}
