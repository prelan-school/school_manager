import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/ecs/ecs_providers.dart';
import '../../../../core/ecs/school_entity.dart';
import '../../../../core/ecs/teacher_scope.dart';
import '../../../../core/platform/web_io.dart';
import '../../../../core/utils/print_report.dart';
import '../../../../core/widgets/lottie_loading_widgets.dart';
import '../../domain/cbe_assessment_book_system.dart';
import 'assessment_mastery_style.dart';
import 'assessment_report_dialog.dart';

class AssessmentStudentBookTab extends StatelessWidget {
  const AssessmentStudentBookTab({
    super.key,
    required this.p,
    required this.ecs,
    required this.scope,
    required this.isParent,
    required this.parentLearners,
    required this.selectedStudentId,
    required this.onStudentSelected,
  });

  final ScholaPalette p;
  final SchoolEcsState ecs;
  final TeacherScope scope;
  final bool isParent;
  final List<dynamic> parentLearners;
  final String selectedStudentId;
  final ValueChanged<String> onStudentSelected;

    @override
    Widget build(BuildContext context) {
    final report = selectedStudentId.isEmpty
        ? null
        : buildLearnerCbeReport(
            ecs,
            selectedStudentId,
            allowedSubjectIds: scope.isTeacher ? scope.assignedSubjectIds : null,
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ScholaCard(
          padding: const EdgeInsets.all(14),
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: 300,
                child: isParent && parentLearners.length <= 1
                    ? Text(
                        parentLearners.firstOrNull?.name ?? 'No linked learner',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: p.textPrimary,
                        ),
                      )
                    : ScholaLottieDropdownField(
                        isLoading:
                            ecs.hasAnyLoadingScope && parentLearners.isEmpty,
                        labelText: 'Learner Portfolio',
                        loadingMessage: 'Loading learner portfolios...',
                        child: DropdownButtonFormField<String>(
                          key: ValueKey((
                            'dd_8',
                            selectedStudentId.isEmpty
                                ? null
                                : selectedStudentId,
                          )),
                          initialValue: selectedStudentId.isEmpty
                              ? null
                              : selectedStudentId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: 'Learner Portfolio',
                          ),
                          items: parentLearners.map((l) {
                            final cls = ecs.classrooms
                                .where((c) => c.id == l.classroomId)
                                .firstOrNull;
                            return DropdownMenuItem<String>(
                              value: l.id as String,
                              child: Text(
                                '${l.name} (${cls?.name ?? 'Class'})',
                                overflow: TextOverflow.ellipsis,
                              ),
                            );
                          }).toList(),
                          onChanged: (v) {
                            if (v != null) {
                              onStudentSelected(v);
                            }
                          },
                        ),
                      ),
              ),
              if (report != null)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: () => showOfficialCbeReportDialog(
                        context,
                        ecs,
                        report,
                        allowedSubjectIds:
                            scope.isTeacher ? scope.assignedSubjectIds : null,
                      ),
                      icon: const Icon(Icons.assignment_outlined, size: 16),
                      label: const Text('Official CBE Report Card'),
                    ),
                    FilledButton.icon(
                      onPressed: () => printHtml(
                        buildCbeTermReportHtml(
                          ecs,
                          report,
                          allowedSubjectIds: scope.isTeacher
                              ? scope.assignedSubjectIds
                              : null,
                        ),
                      ),
                      icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
                      label: const Text('Print / Save PDF'),
                    ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        if (report == null)
          ScholaEmptyState(
            icon: Icons.menu_book_outlined,
            title: 'No learner selected',
            message: isParent
                ? 'No children are linked to this guardian account yet.'
                : (scope.isTeacher && parentLearners.isEmpty)
                    ? 'No homeroom learners assigned to your teacher profile yet.'
                    : 'Select a learner above to view their CBE Portfolio Book.',
          )
        else ...[
          ScholaCard(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          report.learnerName,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        Text(
                          'Adm: ${report.admissionNo} · ${report.classroomName}',
                          style: TextStyle(fontSize: 12, color: p.textMuted),
                        ),
                      ],
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          '${report.proficientRate}% Proficient',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: p.success,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          'Avg Score: ${report.overallAverageScore}%',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: p.primary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ScholaBadge(
                      label: 'EE (Exceeding): ${report.exceedingCount}',
                      foreground: p.success,
                      background: p.successSoftBg,
                      borderColor: p.successBorder,
                    ),
                    ScholaBadge(
                      label: 'ME (Meeting): ${report.meetingCount}',
                      foreground: p.primary,
                      background: p.primarySoftBg,
                      borderColor: p.primarySoftBorder,
                    ),
                    ScholaBadge(
                      label: 'AE (Approaching): ${report.approachingCount}',
                      foreground: p.warning,
                      background: p.warningSoftBg,
                      borderColor: p.warningBorder,
                    ),
                    ScholaBadge(
                      label: 'BE (Developing): ${report.developingCount}',
                      foreground: p.danger,
                      background: p.dangerSoftBg,
                      borderColor: p.dangerBorder,
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          ...report.subjects.map((subj) {
            return ScholaCard(
              margin: const EdgeInsets.only(bottom: 14),
              padding: EdgeInsets.zero,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: p.surfaceSubtle,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(12),
                      ),
                      border: Border(bottom: BorderSide(color: p.border)),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${subj.subjectName} (${subj.subjectCode})',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        Text(
                          '${subj.assessedCount}/${subj.totalSubstrands} assessed${subj.assessedCount > 0 ? ' · Avg ${subj.averageScore}%' : ''}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: p.primary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(14),
                    child: subj.strands.isEmpty
                        ? Text(
                            'No strands configured in Scheme of Work.',
                            style: TextStyle(fontSize: 12, color: p.textMuted),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: subj.strands.map((st) {
                              return Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${st.strandCode}: ${st.strandTitle} (${st.term})',
                                      style: TextStyle(
                                        fontSize: 13,
                                        fontWeight: FontWeight.w700,
                                        color: p.textPrimary,
                                      ),
                                    ),
                                    const SizedBox(height: 6),
                                    ...st.substrands.map((sub) {
                                      final asm = sub.assessment;
                                      return Container(
                                        margin: const EdgeInsets.only(
                                          bottom: 6,
                                        ),
                                        padding: const EdgeInsets.all(10),
                                        decoration: BoxDecoration(
                                          color: p.surfaceSubtle,
                                          borderRadius: BorderRadius.circular(
                                            8,
                                          ),
                                          border: Border.all(color: p.border),
                                        ),
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    '${sub.substrandCode} ${sub.substrandTitle}',
                                                    style: TextStyle(
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                      color: p.textPrimary,
                                                    ),
                                                  ),
                                                  Text(
                                                    sub.learningOutcome,
                                                    style: TextStyle(
                                                      fontSize: 11,
                                                      color: p.textMuted,
                                                    ),
                                                  ),
                                                  if (sub.assessmentMethods
                                                          .isNotEmpty ||
                                                      sub.indicators
                                                          .isNotEmpty) ...[
                                                    const SizedBox(height: 3),
                                                    Text(
                                                      [
                                                        if (sub.assessmentMethods
                                                            .isNotEmpty)
                                                          'Tools: ${sub.assessmentMethods.map((m) => formatAssessmentMethodName(m, ecs.assessmentMethods)).join(', ')}',
                                                        if (sub.indicators
                                                            .isNotEmpty)
                                                          'Indicators: ${sub.indicators.take(2).join(' · ')}',
                                                      ].join(' · '),
                                                      style: TextStyle(
                                                        fontSize: 10.5,
                                                        color: p.textMuted,
                                                      ),
                                                    ),
                                                  ],
                                                  if (asm != null &&
                                                      (sub.resolvedRubricFor(
                                                            asm.mastery
                                                                .shortCode,
                                                            ecs.rubricDescriptors,
                                                          ) !=
                                                          null)) ...[
                                                    const SizedBox(height: 3),
                                                    Text(
                                                      '${asm.mastery.shortCode} Rubric: ${sub.resolvedRubricFor(asm.mastery.shortCode, ecs.rubricDescriptors)!}',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        color: p.textSecondary,
                                                      ),
                                                    ),
                                                  ],
                                                  if (asm != null &&
                                                      asm
                                                          .performanceComment
                                                          .isNotEmpty) ...[
                                                    const SizedBox(height: 4),
                                                    Text(
                                                      '"${asm.performanceComment}"',
                                                      style: TextStyle(
                                                        fontSize: 11,
                                                        fontStyle:
                                                            FontStyle.italic,
                                                        color: p.textSecondary,
                                                      ),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            if (asm != null)
                                              Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.end,
                                                children: [
                                                  ScholaBadge(
                                                    label:
                                                        '${asm.mastery.label} · ${asm.scorePercent}%',
                                                    foreground: assessmentMasteryFg(
                                                      p,
                                                      asm.mastery,
                                                    ),
                                                    background: assessmentMasteryBg(
                                                      p,
                                                      asm.mastery,
                                                    ),
                                                    borderColor: assessmentMasteryBorder(
                                                      p,
                                                      asm.mastery,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 3),
                                                  Text(
                                                    '${asm.assessmentType.key.toUpperCase()} · ${asm.date}',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      color: p.textMuted,
                                                    ),
                                                  ),
                                                ],
                                              )
                                            else
                                              Text(
                                                'Pending',
                                                style: TextStyle(
                                                  fontSize: 11,
                                                  color: p.textMuted,
                                                  fontStyle: FontStyle.italic,
                                                ),
                                              ),
                                          ],
                                        ),
                                      );
                                    }),
                                  ],
                                ),
                              );
                            }).toList(),
                          ),
                  ),
                ],
              ),
            );
          }),
        ],
      ],
    );
  }
}
