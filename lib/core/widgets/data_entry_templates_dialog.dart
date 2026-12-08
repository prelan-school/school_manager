import 'package:material_ui/material_ui.dart';
import '../../app/app_theme.dart';
import '../ecs/csv_imports.dart';
import '../ecs/ecs_seed_data.dart';
import '../platform/web_io.dart';
import '../utils/csv_parse.dart';
import 'action_feedback.dart';
import 'csv_import_dialog.dart';

class _TemplateSpec {
  const _TemplateSpec({
    required this.id,
    required this.title,
    required this.description,
    required this.columnCountLabel,
    required this.requiredColumns,
    required this.sampleFileBase,
    required this.sampleCsv,
    this.prefilledFileBase,
    this.prefilledCsv,
  });

  final String id;
  final String title;
  final String description;
  final String columnCountLabel;
  final String requiredColumns;
  final String sampleFileBase;
  final String sampleCsv;
  final String? prefilledFileBase;
  final String? prefilledCsv;
}

String _fileSlug(String raw) {
  final slug = raw
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  return slug.isEmpty ? 'school' : slug;
}

/// Centralized Downloadable Data Entry Templates modal offering sample CSV,
/// Excel/Sheets TSV, and school-contextualized pre-filled CSV downloads
/// across Schemes, Lesson Plans, Assessment Books, Learners, and Staff.
Future<void> showDataEntryTemplatesDialog({
  required BuildContext context,
  required SchoolEcsState ecs,
  String? initialClassroomId,
  String? initialSubjectId,
  String? initialSubstrandId,
}) {
  var selectedClassroomId = (initialClassroomId != null &&
          ecs.classrooms.any((c) => c.id == initialClassroomId))
      ? initialClassroomId
      : (ecs.classrooms.firstOrNull?.id ?? 'ALL');
  var selectedSubjectId = (initialSubjectId != null &&
          ecs.subjects.any((s) => s.id == initialSubjectId))
      ? initialSubjectId
      : 'ALL';

  return showDialog<void>(
    context: context,
    builder: (dialogCtx) => StatefulBuilder(
      builder: (ctx, setModalState) {
        final p = ctx.schola;
        final activeClass = selectedClassroomId == 'ALL'
            ? ecs.classrooms.firstOrNull
            : ecs.classrooms
                .where((c) => c.id == selectedClassroomId)
                .firstOrNull;
        final classSlug = _fileSlug(activeClass?.name ?? 'all-classes');
        final activeSub = (initialSubstrandId != null &&
                ecs.substrands.any((s) => s.id == initialSubstrandId))
            ? ecs.substrands.firstWhere((s) => s.id == initialSubstrandId)
            : ecs.substrands
                .where(
                  (sub) =>
                      selectedSubjectId == 'ALL' ||
                      sub.subjectId == selectedSubjectId,
                )
                .firstOrNull;

        void triggerDownload(String filename, String content, {bool tsv = false}) {
          downloadTextFile(
            filename,
            withUtf8Bom(tsv ? convertCsvToTsv(content) : content),
            mime: tsv
                ? 'text/tab-separated-values;charset=utf-8'
                : 'text/csv;charset=utf-8',
          );
          showActionSnackBar(
            context,
            kind: ActionFeedbackKind.info,
            message: 'Downloaded $filename.',
          );
        }

        final schemePrefilled = buildSchemeEntryTemplateCsv(
          ecs,
          classroomId: selectedClassroomId,
          subjectId: selectedSubjectId,
        );
        final lessonPrefilled = buildLessonPlanEntryTemplateCsv(
          ecs,
          classroomId: selectedClassroomId,
          subjectId: selectedSubjectId,
        );
        final assessmentPrefilled = buildAssessmentEntryTemplateCsv(
          ecs,
          classroomId: selectedClassroomId,
          substrandId: activeSub?.id,
        );
        final learnerPrefilled = buildLearnerEntryTemplateCsv(
          ecs,
          classroomId: selectedClassroomId,
        );
        final staffPrefilled = buildStaffEntryTemplateCsv(ecs);

        final specs = <_TemplateSpec>[
          _TemplateSpec(
            id: 'schemes',
            title: 'Schemes of Work & CBE Rubrics',
            description:
                'Upload Strands, Substrands, Learning Outcomes, Inquiry Questions, Learning Experiences, Resources, Competencies, and EE/ME/AE/BE Rubrics.',
            columnCountLabel: '23 Columns',
            requiredColumns:
                'Required: classroom, subject, strand_code, strand_title, substrand_code, substrand_title, learning_outcome',
            sampleFileBase: 'schemes-of-work-template',
            sampleCsv: schemeCsvTemplate,
            prefilledFileBase: 'schemes-$classSlug-template',
            prefilledCsv:
                schemePrefilled != schemeCsvTemplate ? schemePrefilled : null,
          ),
          _TemplateSpec(
            id: 'lessons',
            title: 'Lesson Plans (Scheme-Linked)',
            description:
                'Import lesson rows linked by substrand_code. Blank instructional fields automatically inherit Outcomes, Inquiry Questions, Experiences, Resources, and Assessment from your Scheme.',
            columnCountLabel: '16 Columns',
            requiredColumns:
                'Required: classroom, subject, substrand_code, lesson_title, scheduled_date',
            sampleFileBase: 'lesson-plans-template',
            sampleCsv: lessonPlanCsvTemplate,
            prefilledFileBase: 'lesson-plans-$classSlug-from-scheme',
            prefilledCsv: lessonPrefilled != lessonPlanCsvTemplate
                ? lessonPrefilled
                : null,
          ),
          _TemplateSpec(
            id: 'assessments',
            title: 'CBE Assessment Book Score Sheet',
            description:
                'Bulk record learner mastery (EE/ME/AE/BE) and percentage scores per substrand. Pre-filled sheet includes enrolled learners for the selected class.',
            columnCountLabel: '7 Columns',
            requiredColumns: 'Required: admission_no, substrand_code, date, score',
            sampleFileBase: 'assessment-scores-template',
            sampleCsv: assessmentCsvTemplate,
            prefilledFileBase:
                'assessment-sheet-$classSlug-${_fileSlug(activeSub?.code ?? 'substrand')}',
            prefilledCsv: assessmentPrefilled != assessmentCsvTemplate
                ? assessmentPrefilled
                : null,
          ),
          _TemplateSpec(
            id: 'learners',
            title: 'Learners Enrollment Roster',
            description:
                'Batch enroll or update learners with guardian contact records and classroom placement.',
            columnCountLabel: '8 Columns',
            requiredColumns: 'Required: admission_no, name (classroom optional if selected in dialog)',
            sampleFileBase: 'learners-roster-template',
            sampleCsv: learnerCsvTemplate,
            prefilledFileBase: 'learners-$classSlug-template',
            prefilledCsv: learnerPrefilled != learnerCsvTemplate
                ? learnerPrefilled
                : null,
          ),
          _TemplateSpec(
            id: 'staff',
            title: 'Teachers & Staff Directory',
            description:
                'Import teaching staff accounts and link multiple learning areas separated by semicolons (;).',
            columnCountLabel: '3 Columns',
            requiredColumns: 'Required: name, email (optional: subjects)',
            sampleFileBase: 'teachers-template',
            sampleCsv: staffCsvTemplate,
            prefilledFileBase: 'teachers-school-subjects-template',
            prefilledCsv: staffPrefilled != staffCsvTemplate
                ? staffPrefilled
                : null,
          ),
        ];

        return AlertDialog(
          title: const Text('Downloadable Data Entry Templates'),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 740, maxHeight: 620),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Download ready-to-fill Excel CSV (UTF-8) or Tab-Separated (TSV) sheets. Pre-filled downloads pull live classrooms, subject codes, Scheme substrands, and learner admission numbers from your school workspace.',
                    style: TextStyle(fontSize: 12.5, color: p.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.surfaceSubtle,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.border),
                    ),
                    child: Wrap(
                      spacing: 12,
                      runSpacing: 10,
                      children: [
                        SizedBox(
                          width: 240,
                          child: DropdownButtonFormField<String>(
                            key: ValueKey(('tpl_cls', selectedClassroomId)),
                            initialValue: selectedClassroomId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Pre-fill Classroom Context',
                            ),
                            items: [
                              const DropdownMenuItem(
                                value: 'ALL',
                                child: Text('First Available Class'),
                              ),
                              ...ecs.classrooms.map(
                                (c) => DropdownMenuItem(
                                  value: c.id,
                                  child: Text(
                                    '${c.name} (${c.gradeLevel})',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                setModalState(() => selectedClassroomId = v);
                              }
                            },
                          ),
                        ),
                        SizedBox(
                          width: 240,
                          child: DropdownButtonFormField<String>(
                            key: ValueKey(('tpl_sub', selectedSubjectId)),
                            initialValue: selectedSubjectId,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Filter Learning Area / Subject',
                            ),
                            items: [
                              const DropdownMenuItem(
                                value: 'ALL',
                                child: Text('All Subjects'),
                              ),
                              ...ecs.subjects.map(
                                (s) => DropdownMenuItem(
                                  value: s.id,
                                  child: Text(
                                    '${s.code} · ${s.name}',
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ],
                            onChanged: (v) {
                              if (v != null) {
                                setModalState(() => selectedSubjectId = v);
                              }
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  ...specs.map(
                    (spec) => ScholaCard(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            spacing: 8,
                            runSpacing: 6,
                            children: [
                              Text(
                                spec.title,
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                              ScholaBadge(
                                label: spec.columnCountLabel,
                                foreground: p.primary,
                                background: p.primarySoftBg,
                                borderColor: p.primarySoftBorder,
                              ),
                            ],
                          ),
                          const SizedBox(height: 4),
                          Text(
                            spec.description,
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textSecondary,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            spec.requiredColumns,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: p.textMuted,
                            ),
                          ),
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: () => triggerDownload(
                                  '${spec.sampleFileBase}.csv',
                                  spec.sampleCsv,
                                ),
                                icon: const Icon(
                                  Icons.download_outlined,
                                  size: 15,
                                ),
                                label: const Text('Blank Template (.csv)'),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => triggerDownload(
                                  '${spec.sampleFileBase}.tsv',
                                  spec.prefilledCsv ?? spec.sampleCsv,
                                  tsv: true,
                                ),
                                icon: const Icon(
                                  Icons.grid_on_outlined,
                                  size: 15,
                                ),
                                label: const Text('Excel TSV (.tsv)'),
                              ),
                              if (spec.prefilledCsv != null &&
                                  spec.prefilledFileBase != null)
                                FilledButton.tonalIcon(
                                  onPressed: () => triggerDownload(
                                    '${spec.prefilledFileBase}.csv',
                                    spec.prefilledCsv!,
                                  ),
                                  icon: const Icon(
                                    Icons.table_view_outlined,
                                    size: 15,
                                  ),
                                  label: const Text('Pre-filled School Sheet (.csv)'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.of(dialogCtx).pop(),
              child: const Text('Close'),
            ),
          ],
        );
      },
    ),
  );
}
