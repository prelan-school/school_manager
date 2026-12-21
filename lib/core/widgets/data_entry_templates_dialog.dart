import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../app/app_theme.dart';
import '../ecs/csv_imports.dart';
import '../ecs/ecs_providers.dart';
import '../ecs/school_entity.dart';
import '../ecs/teacher_scope.dart';
import '../ecs/upload_reference_guide.dart';
import '../platform/web_io.dart';
import '../utils/csv_parse.dart';
import 'action_feedback.dart';
import 'csv_import_dialog.dart';
import 'lottie_loading_widgets.dart';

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
/// Excel/Sheets TSV, school-contextualized pre-filled CSV downloads, and the
/// downloadable Upload Support Guide & Live School Reference Handbook across
/// Schemes, Lesson Plans, Assessment Books, Learners, and Staff.
Future<void> showDataEntryTemplatesDialog({
  required BuildContext context,
  required SchoolEcsState ecs,
  String? initialClassroomId,
  String? initialSubjectId,
  String? initialSubstrandId,
  TeacherScope? teacherScope,
}) {
  return showDialog<void>(
    context: context,
    builder: (dialogCtx) => _DataEntryTemplatesDialog(
      fallbackEcs: ecs,
      initialClassroomId: initialClassroomId,
      initialSubjectId: initialSubjectId,
      initialSubstrandId: initialSubstrandId,
      teacherScope: teacherScope,
    ),
  );
}

class _DataEntryTemplatesDialog extends ConsumerStatefulWidget {
  const _DataEntryTemplatesDialog({
    required this.fallbackEcs,
    this.initialClassroomId,
    this.initialSubjectId,
    this.initialSubstrandId,
    this.teacherScope,
  });

  final SchoolEcsState fallbackEcs;
  final String? initialClassroomId;
  final String? initialSubjectId;
  final String? initialSubstrandId;
  final TeacherScope? teacherScope;

  @override
  ConsumerState<_DataEntryTemplatesDialog> createState() =>
      _DataEntryTemplatesDialogState();
}

class _DataEntryTemplatesDialogState
    extends ConsumerState<_DataEntryTemplatesDialog> {
  late String _selectedClassroomId;
  late String _selectedSubjectId;
  bool _scopeGuideToFilter = false;

  @override
  void initState() {
    super.initState();
    final scope = widget.teacherScope;
    final isTeacherScoped = scope != null && scope.isTeacher;
    final sortedClasses = isTeacherScoped
        ? scope.visibleTeachingClassrooms(widget.fallbackEcs)
        : sortClassroomsByGrade(widget.fallbackEcs.classrooms);
    final allowedSubjects = isTeacherScoped
        ? scope.visibleSubjects(widget.fallbackEcs)
        : widget.fallbackEcs.subjects;
    _selectedClassroomId = (widget.initialClassroomId != null &&
            sortedClasses.any((c) => c.id == widget.initialClassroomId))
        ? widget.initialClassroomId!
        : (sortedClasses.firstOrNull?.id ?? 'ALL');
    _selectedSubjectId = (widget.initialSubjectId != null &&
            allowedSubjects.any((s) => s.id == widget.initialSubjectId))
        ? widget.initialSubjectId!
        : 'ALL';

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final live = ref.read(schoolEcsProvider);
      if (!live.isLiveSynced) return;
      final notifier = ref.read(schoolEcsProvider.notifier);
      unawaited(notifier.ensureCatalogLoaded());
      unawaited(notifier.ensureSchemesLoaded());
      unawaited(notifier.ensureLearnersLoaded());
    });
  }

  void _triggerDownload(
    String filename,
    String content, {
    String mime = 'text/csv;charset=utf-8',
    bool addBom = true,
  }) {
    downloadTextFile(
      filename,
      addBom ? withUtf8Bom(content) : content,
      mime: mime,
    );
    showActionSnackBar(
      context,
      kind: ActionFeedbackKind.info,
      message: 'Downloaded $filename.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final liveEcs = ref.watch(schoolEcsProvider);
    final rawEcs =
        liveEcs.classrooms.isEmpty && widget.fallbackEcs.classrooms.isNotEmpty
            ? widget.fallbackEcs
            : liveEcs;
    final scope = widget.teacherScope;
    final isTeacherScoped = scope != null && scope.isTeacher;
    final ecs = isTeacherScoped
        ? rawEcs.copyWith(
            subjects: scope.visibleSubjects(rawEcs),
            classrooms: scope.visibleTeachingClassrooms(rawEcs),
            teachers: scope.visibleTeachers(rawEcs),
            learners: scope.visibleTeachingLearners(rawEcs.learners),
            strands:
                rawEcs.strands.where(scope.canViewSchemeStrand).toList(),
            substrands:
                rawEcs.substrands.where(scope.canViewSchemeSubstrand).toList(),
            lessonPlans:
                rawEcs.lessonPlans.where(scope.canViewLessonPlan).toList(),
            assessments: rawEcs.assessments
                .where((a) => scope.canViewAssessment(a, rawEcs))
                .toList(),
          )
        : rawEcs;
    final pastoralEcs = isTeacherScoped
        ? ecs.copyWith(
            classrooms: scope.visibleClassrooms(rawEcs),
            learners: scope.visibleLearners(rawEcs.learners),
          )
        : rawEcs;
    final p = context.schola;
    final sortedClasses = sortClassroomsByGrade(ecs.classrooms);

    if (_selectedClassroomId != 'ALL' &&
        !sortedClasses.any((c) => c.id == _selectedClassroomId)) {
      _selectedClassroomId = sortedClasses.firstOrNull?.id ?? 'ALL';
    }
    if (_selectedSubjectId != 'ALL' &&
        !ecs.subjects.any((s) => s.id == _selectedSubjectId)) {
      _selectedSubjectId = 'ALL';
    }

    final activeClass = _selectedClassroomId == 'ALL'
        ? sortedClasses.firstOrNull
        : sortedClasses
            .where((c) => c.id == _selectedClassroomId)
            .firstOrNull;
    final activeGradeLabel = activeClass != null
        ? normalizeGradeLevel(activeClass.gradeLevel)
        : 'Grade 5';
    final classSlug = _fileSlug(activeClass?.name ?? 'all-classes');
    final schemeSlug = _fileSlug(activeGradeLabel);
    final allSubstrands = ecs.substrands;
    final activeSub = (widget.initialSubstrandId != null &&
            allSubstrands.any((s) => s.id == widget.initialSubstrandId))
        ? allSubstrands.firstWhere((s) => s.id == widget.initialSubstrandId)
        : allSubstrands
            .where(
              (sub) =>
                  _selectedSubjectId == 'ALL' ||
                  sub.subjectId == _selectedSubjectId,
            )
            .firstOrNull;

    final schemePrefilled = buildSchemeEntryTemplateCsv(
      ecs,
      gradeLevel: activeGradeLabel,
      subjectId: _selectedSubjectId,
    );
    final lessonPrefilled = buildLessonPlanEntryTemplateCsv(
      ecs,
      classroomId: _selectedClassroomId,
      subjectId: _selectedSubjectId,
    );
    final assessmentPrefilled = buildAssessmentEntryTemplateCsv(
      ecs,
      classroomId: _selectedClassroomId,
      substrandId: activeSub?.id,
    );
    final learnerPrefilled = isTeacherScoped && pastoralEcs.classrooms.isEmpty
        ? learnerCsvTemplate
        : buildLearnerEntryTemplateCsv(
            pastoralEcs,
            classroomId: isTeacherScoped &&
                    !pastoralEcs.classrooms
                        .any((c) => c.id == _selectedClassroomId)
                ? 'ALL'
                : _selectedClassroomId,
          );
    final staffPrefilled =
        isTeacherScoped ? staffCsvTemplate : buildStaffEntryTemplateCsv(ecs);

    final guideClassroomId =
        _scopeGuideToFilter ? _selectedClassroomId : null;
    final guideSubjectId = _scopeGuideToFilter ? _selectedSubjectId : null;
    final guideScopeSlug = _scopeGuideToFilter
        ? _fileSlug(
            '${activeClass?.name ?? 'all'}-${_selectedSubjectId == 'ALL' ? 'all-subjects' : (ecs.subjects.where((s) => s.id == _selectedSubjectId).firstOrNull?.code ?? _selectedSubjectId)}',
          )
        : (isTeacherScoped ? 'my-scope' : 'all-school');

    final guideClass = (guideClassroomId != null && guideClassroomId != 'ALL')
        ? ecs.classrooms.where((c) => c.id == guideClassroomId).firstOrNull
        : null;
    final guideStrandIds = ecs.strands
        .where(
          (st) =>
              guideClass == null ||
              st.appliesToClassroom(guideClass, allClassrooms: ecs.classrooms),
        )
        .map((st) => st.id)
        .toSet();
    final guideSubstrandCount = ecs.substrands.where((sub) {
      if (guideClassroomId != null &&
          guideClassroomId != 'ALL' &&
          !guideStrandIds.contains(sub.strandId)) {
        return false;
      }
      if (guideSubjectId != null &&
          guideSubjectId != 'ALL' &&
          sub.subjectId != guideSubjectId) {
        return false;
      }
      return true;
    }).length;
    final guideLearnerCount = ecs.activeLearners.where((l) {
      if (guideClassroomId != null &&
          guideClassroomId != 'ALL' &&
          l.classroomId != guideClassroomId) {
        return false;
      }
      return true;
    }).length;
    final resourceCatalogCount = ecs.learningResources.isNotEmpty
        ? ecs.learningResources.length
        : defaultLearningResources.length;
    final methodCatalogCount = ecs.assessmentMethods.isNotEmpty
        ? ecs.assessmentMethods.length
        : defaultAssessmentMethods.length;
    final rubricCatalogCount = ecs.rubricDescriptors.isNotEmpty
        ? ecs.rubricDescriptors.length
        : defaultRubricDescriptors.length;
    final isSyncingFullCatalog = ecs.isLiveSynced &&
        ecs.hasAnyLoadingScope &&
        (!ecs.isScopeLoaded('schemes:ALL') ||
            !ecs.isScopeLoaded('learners:ALL'));

    final specs = <_TemplateSpec>[
      _TemplateSpec(
        id: 'schemes',
        title: 'Schemes of Work & CBE Rubrics',
        description:
            'Upload whole-grade Strands, Substrands, Learning Outcomes, Inquiry Questions, Experiences, comma-separated Resources/Method codes (e.g. "LR-FRC, LR-PVG" & "OBS, ORL, WRT"), Competencies, and registered EE/ME/AE/BE Rubric codes (e.g. "RUB-EE-NUM"). Schemes are shared automatically across all streams of each grade.',
        columnCountLabel: '23 Columns',
        requiredColumns:
            'Required: grade, subject_code, strand_code, strand_title, substrand_code, substrand_title, learning_outcome · Term: Term 1-3 (or 1-3) · Week: Week 1 / Weeks 1-2',
        sampleFileBase: 'schemes-of-work-template',
        sampleCsv: schemeCsvTemplate,
        prefilledFileBase: 'schemes-$schemeSlug-template',
        prefilledCsv:
            schemePrefilled != schemeCsvTemplate ? schemePrefilled : null,
      ),
      _TemplateSpec(
        id: 'lessons',
        title: 'Lesson Plans (Scheme-Linked · ${ecs.activeAcademicYear})',
        description:
            'Import lesson rows linked by substrand_code with comma-separated learning_resources & assessment_methods codes. Blank instructional columns automatically inherit from your Scheme.',
        columnCountLabel: '17 Columns',
        requiredColumns:
            'Required: classroom, subject_code, substrand_code, lesson_title, scheduled_date',
        sampleFileBase: 'lesson-plans-template',
        sampleCsv: lessonPlanCsvTemplate,
        prefilledFileBase:
            'lesson-plans-${ecs.activeAcademicYear}-$classSlug-from-scheme',
        prefilledCsv:
            lessonPrefilled != lessonPlanCsvTemplate ? lessonPrefilled : null,
      ),
      _TemplateSpec(
        id: 'assessments',
        title: 'CBE Assessment Book Score Sheet (${ecs.activeAcademicYear})',
        description:
            'Bulk record learner mastery (EE/ME/AE/BE) and percentage scores per substrand. Pre-filled sheet includes enrolled learners for the selected class.',
        columnCountLabel: '7 Columns',
        requiredColumns: 'Required: admission_no, substrand_code, date, score',
        sampleFileBase: 'assessment-scores-template',
        sampleCsv: assessmentCsvTemplate,
        prefilledFileBase:
            'assessment-sheet-${ecs.activeAcademicYear}-$classSlug-${_fileSlug(activeSub?.code ?? 'substrand')}',
        prefilledCsv: assessmentPrefilled != assessmentCsvTemplate
            ? assessmentPrefilled
            : null,
      ),
      if (!isTeacherScoped || sortedClasses.isNotEmpty)
        _TemplateSpec(
          id: 'learners',
          title: 'Learners Enrollment Roster',
          description:
              'Batch enroll or update learners with guardian contact records and classroom placement.',
          columnCountLabel: '8 Columns',
          requiredColumns:
              'Required: admission_no, name (classroom optional if selected in dialog)',
          sampleFileBase: 'learners-roster-template',
          sampleCsv: learnerCsvTemplate,
          prefilledFileBase: 'learners-$classSlug-template',
          prefilledCsv:
              learnerPrefilled != learnerCsvTemplate ? learnerPrefilled : null,
        ),
      if (!isTeacherScoped)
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
          prefilledCsv:
              staffPrefilled != staffCsvTemplate ? staffPrefilled : null,
        ),
    ];

    return AlertDialog(
      title: Row(
        children: [
          const Expanded(child: Text('Downloadable Data Entry Templates')),
          ScholaBadge(
            label: 'Year ${ecs.activeAcademicYear}',
            foreground: p.primary,
            background: p.primarySoftBg,
            borderColor: p.primarySoftBorder,
          ),
        ],
      ),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760, maxHeight: 640),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Download ready-to-fill Excel CSV (UTF-8) or Tab-Separated (TSV) sheets, plus the Upload Support Guide containing live Subject codes, Classrooms, Strand & Substrand codes, Resources, Methods, Teachers, and Learners.',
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
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 240,
                      child: ScholaLottieDropdownField(
                        isLoading:
                            isSyncingFullCatalog && sortedClasses.isEmpty,
                        loadingMessage: 'Loading classrooms...',
                        labelText: 'Pre-fill Classroom Context',
                        child: DropdownButtonFormField<String>(
                          key: ValueKey(('tpl_cls', _selectedClassroomId)),
                          initialValue: _selectedClassroomId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Pre-fill Classroom Context',
                          ),
                          items: [
                            DropdownMenuItem(
                              value: 'ALL',
                              child: Text(
                                isTeacherScoped
                                    ? (sortedClasses.isEmpty
                                        ? 'No Homeroom Assigned'
                                        : 'My Homeroom Classes')
                                    : 'First Available Class',
                              ),
                            ),
                            ...sortedClasses.map(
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
                              setState(() => _selectedClassroomId = v);
                            }
                          },
                        ),
                      ),
                    ),
                    SizedBox(
                      width: 240,
                      child: ScholaLottieDropdownField(
                        isLoading: isSyncingFullCatalog && ecs.subjects.isEmpty,
                        loadingMessage: 'Loading subjects...',
                        labelText: 'Filter Learning Area / Subject',
                        child: DropdownButtonFormField<String>(
                          key: ValueKey(('tpl_sub', _selectedSubjectId)),
                          initialValue: _selectedSubjectId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Filter Learning Area / Subject',
                          ),
                          items: [
                            DropdownMenuItem(
                              value: 'ALL',
                              child: Text(
                                isTeacherScoped
                                    ? 'All Assigned Subjects'
                                    : 'All Subjects',
                              ),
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
                              setState(() => _selectedSubjectId = v);
                            }
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              ScholaCard(
                margin: const EdgeInsets.only(bottom: 14),
                padding: const EdgeInsets.all(14),
                borderColor: p.primarySoftBorder,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      alignment: WrapAlignment.spaceBetween,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.menu_book_outlined,
                              size: 18,
                              color: p.primary,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              isTeacherScoped
                                  ? 'Upload Support Guide & My Reference Codes'
                                  : 'Upload Support Guide & School Reference Codes',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                          ],
                        ),
                        ScholaSegmentedSwitch<bool>(
                          compact: true,
                          selected: _scopeGuideToFilter,
                          onChanged: (scoped) =>
                              setState(() => _scopeGuideToFilter = scoped),
                          options: [
                            ScholaSegmentOption(
                              value: false,
                              label: isTeacherScoped
                                  ? 'All My Assigned Codes'
                                  : 'All School Codes',
                            ),
                            const ScholaSegmentOption(
                              value: true,
                              label: 'Filtered Context',
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Export a companion guidance document listing expected upload fields, aliases, formatting rules, and your live Subject codes, Classrooms, Active Strand & Substrand codes, Resources, Methods, Teachers, and Learners for offline spreadsheet editing.',
                      style: TextStyle(fontSize: 12, color: p.textSecondary),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        ScholaBadge(
                          label: '${ecs.subjects.length} Subjects',
                          foreground: p.primary,
                          background: p.primarySoftBg,
                          borderColor: p.primarySoftBorder,
                        ),
                        ScholaBadge(
                          label: '$guideSubstrandCount Substrands',
                          foreground: p.primary,
                          background: p.primarySoftBg,
                          borderColor: p.primarySoftBorder,
                        ),
                        ScholaBadge(
                          label:
                              '$resourceCatalogCount Resources · $methodCatalogCount Methods · $rubricCatalogCount Rubrics',
                          foreground: p.textSecondary,
                          background: p.surfaceMuted,
                          borderColor: p.border,
                        ),
                        ScholaBadge(
                          label:
                              '${ecs.teachers.length} Teachers · $guideLearnerCount Learners',
                          foreground: p.textSecondary,
                          background: p.surfaceMuted,
                          borderColor: p.border,
                        ),
                        if (isSyncingFullCatalog)
                          ScholaBadge(
                            label: 'Syncing full school codes...',
                            foreground: p.warning,
                            background: p.warningSoftBg,
                            borderColor: p.warningBorder,
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.tonalIcon(
                          onPressed: () {
                            final html = buildUploadSupportGuideHtml(
                              ecs,
                              classroomId: guideClassroomId,
                              subjectId: guideSubjectId,
                            );
                            _triggerDownload(
                              'schola-upload-guide-${ecs.activeAcademicYear}-$guideScopeSlug.html',
                              html,
                              mime: 'text/html;charset=utf-8',
                              addBom: false,
                            );
                          },
                          icon: const Icon(Icons.description_outlined, size: 15),
                          label: const Text('Upload Field & Code Guide (.html)'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () {
                            final refCsv = buildUploadReferenceCodesCsv(
                              ecs,
                              classroomId: guideClassroomId,
                              subjectId: guideSubjectId,
                            );
                            _triggerDownload(
                              'schola-reference-codes-${ecs.activeAcademicYear}-$guideScopeSlug.csv',
                              refCsv,
                            );
                          },
                          icon: const Icon(Icons.table_chart_outlined, size: 15),
                          label: const Text('School Reference Codes (.csv)'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () {
                            final refCsv = buildUploadReferenceCodesCsv(
                              ecs,
                              classroomId: guideClassroomId,
                              subjectId: guideSubjectId,
                            );
                            _triggerDownload(
                              'schola-reference-codes-${ecs.activeAcademicYear}-$guideScopeSlug.tsv',
                              convertCsvToTsv(refCsv),
                              mime: 'text/tab-separated-values;charset=utf-8',
                            );
                          },
                          icon: const Icon(Icons.grid_on_outlined, size: 15),
                          label: const Text('Reference TSV (.tsv)'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () {
                            final html = buildUploadSupportGuideHtml(
                              ecs,
                              classroomId: guideClassroomId,
                              subjectId: guideSubjectId,
                            );
                            printHtml(html);
                          },
                          icon: const Icon(Icons.print_outlined, size: 15),
                          label: const Text('Print / Save PDF'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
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
                            onPressed: () => _triggerDownload(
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
                            onPressed: () => _triggerDownload(
                              '${spec.sampleFileBase}.tsv',
                              convertCsvToTsv(
                                spec.prefilledCsv ?? spec.sampleCsv,
                              ),
                              mime: 'text/tab-separated-values;charset=utf-8',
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
                              onPressed: () => _triggerDownload(
                                '${spec.prefilledFileBase}.csv',
                                spec.prefilledCsv!,
                              ),
                              icon: const Icon(
                                Icons.table_view_outlined,
                                size: 15,
                              ),
                              label:
                                  const Text('Pre-filled School Sheet (.csv)'),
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
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
