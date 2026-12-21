import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/ecs/ecs_providers.dart';
import '../../../../core/platform/web_io.dart';
import '../../../../core/utils/print_report.dart';
import '../../domain/cbe_assessment_book_system.dart';
import 'assessment_mastery_style.dart';

Future<void> showOfficialCbeReportDialog(
  BuildContext context,
  SchoolEcsState ecs,
  LearnerCbeReport report, {
  Set<String>? allowedSubjectIds,
}) async {
  await showDialog<void>(
    context: context,
    builder: (dialogCtx) {
      final dp = dialogCtx.schola;
      return AlertDialog(
        title: Text('CBE Progress Report Card · ${report.learnerName}'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640, maxHeight: 540),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Admission No: ${report.admissionNo} · Class: ${report.classroomName}',
                  style: TextStyle(fontSize: 12, color: dp.textSecondary),
                ),
                Text(
                  'Overall Mastery: ${report.proficientRate}% Proficient · Average: ${report.overallAverageScore}%',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: dp.primary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const Divider(height: 20),
                ...report.subjects.expand(
                  (subj) => subj.strands.expand(
                    (st) => st.substrands.map((sub) {
                      final asm = sub.assessment;
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${subj.subjectName} — ${sub.substrandCode} ${sub.substrandTitle}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: dp.textPrimary,
                          ),
                        ),
                        subtitle: Text(
                          asm != null
                              ? '${asm.performanceComment} (${asm.assessmentType.key})'
                              : 'Outcome: ${sub.learningOutcome}',
                          style: TextStyle(
                            fontSize: 11,
                            color: dp.textSecondary,
                          ),
                        ),
                        trailing: asm != null
                            ? ScholaBadge(
                                label:
                                    '${asm.mastery.shortCode} (${asm.scorePercent}%)',
                                foreground: assessmentMasteryFg(dp, asm.mastery),
                                background: assessmentMasteryBg(dp, asm.mastery),
                                borderColor: assessmentMasteryBorder(dp, asm.mastery),
                              )
                            : Text(
                                'Pending',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  color: dp.textMuted,
                                ),
                              ),
                      );
                    }),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          OutlinedButton.icon(
            onPressed: () => printHtml(
              buildCbeTermReportHtml(
                ecs,
                report,
                allowedSubjectIds: allowedSubjectIds,
              ),
            ),
            icon: const Icon(Icons.picture_as_pdf_outlined, size: 16),
            label: const Text('Print / Save PDF'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogCtx).pop(),
            child: const Text('Close'),
          ),
        ],
      );
    },
  );
}
