import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../../../app/app_theme.dart';
import '../../../../core/ecs/dynamic_field_factory.dart';
import '../../../../core/ecs/ecs_providers.dart';
import '../../../../core/ecs/school_entity.dart';
import '../../../../core/ecs/teacher_scope.dart';
import '../../../../core/widgets/action_feedback.dart';
import '../../../../core/widgets/analytics_charts.dart';
import '../../../admin_dashboard/domain/syllabus_coverage_system.dart';
import '../../../assessment_books/domain/assessment_entry.dart';
import '../../../assessment_books/domain/cbe_assessment_book_system.dart';
import '../../../assessment_books/presentation/assessment_entry_dialog.dart';
import '../../../class_register/domain/attendance_record.dart';
import '../../../school_diary/presentation/diary_dialogs.dart';
import '../../domain/learner_longitudinal_system.dart';

Widget buildLearnerProfileSectionWidget(
  BuildContext context,
  WidgetRef ref,
  PageWidgetId widgetId,
  SchoolEcsState ecs,
  LearnerLongitudinalReport report,
  PortalRole role,
  TeacherScope scope,
  String teacherId,
  List<DynamicFieldDefinition> learnerFields,
  ScholaPalette p, {
  required String timelineFilter,
  required ValueChanged<String> onTimelineFilterChanged,
  required bool isBusy,
  required Future<void> Function(Future<void> Function() task) onRunLocked,
  required String Function(String en) tr,
  VoidCallback? onEditLearner,
}) {
  final canLog = role == PortalRole.admin ||
      (role == PortalRole.teacher && scope.hasTeacherProfile);
  final canAssess = role == PortalRole.admin ||
      (role == PortalRole.teacher &&
          scope.hasTeacherProfile &&
          scope.assignedSubjects.isNotEmpty);
  final allowedSubjectIds =
      role == PortalRole.teacher ? scope.assignedSubjectIds : null;
  final diaryFields = ecs.dynamicFields
      .where(
        (f) =>
            f.targetEntityType == EntityType.diaryEntry && f.isVisibleTo(role),
      )
      .toList();
  final assessFields = ecs.dynamicFields
      .where(
        (f) =>
            f.targetEntityType == EntityType.assessmentEntry &&
            f.isVisibleTo(role),
      )
      .toList();

  return ScholaCard(
    margin: const EdgeInsets.only(bottom: 14),
    padding: const EdgeInsets.all(20),
    child: switch (widgetId) {
      PageWidgetId.learnerOverview => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (ctx, constraints) {
                final cols = constraints.maxWidth >= 680
                    ? 4
                    : (constraints.maxWidth >= 380 ? 2 : 1);
                final width = (constraints.maxWidth - (cols - 1) * 12) / cols;
                return Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  children: [
                    SizedBox(
                      width: width,
                      child: _profileKpi('Registered', report.learner.registeredAt, p),
                    ),
                    SizedBox(
                      width: width,
                      child: _profileKpi(
                        'Avg Assessment',
                        report.averageScore != null
                            ? '${report.averageScore}%'
                            : '—',
                        p,
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: _profileKpi(
                        'Attendance Rate',
                        report.attendanceRate != null
                            ? '${report.attendanceRate}%'
                            : '—',
                        p,
                      ),
                    ),
                    SizedBox(
                      width: width,
                      child: _profileKpi(
                        'Awards / Logs',
                        '${report.awardsCount} / ${report.diary.length}',
                        p,
                      ),
                    ),
                  ],
                );
              },
            ),
            DynamicFieldReadout(
              fields: learnerFields,
              values: report.learner.customFields,
              role: role,
            ),
          ],
        ),
      PageWidgetId.learnerTimeline => Builder(
          builder: (context) {
            final filteredTimeline = report.timeline
                .where(
                  (e) =>
                      timelineFilter == 'all' ||
                      e.category == timelineFilter,
                )
                .toList();
            final learnerLogs = ecs.activeYearAuditLogs
                .where((log) => log.learnerId == report.learner.id)
                .toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Text(
                      'Unified Longitudinal Timeline (${filteredTimeline.length} events)',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: p.textPrimary,
                      ),
                    ),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: ScholaSegmentedSwitch<String>(
                        compact: true,
                        selected: timelineFilter,
                        onChanged: (cat) =>
                            onTimelineFilterChanged(cat),
                        options: const [
                          ScholaSegmentOption(value: 'all', label: 'All'),
                          ScholaSegmentOption(
                            value: 'assessment',
                            label: 'Assessments',
                          ),
                          ScholaSegmentOption(value: 'diary', label: 'Diary'),
                          ScholaSegmentOption(
                            value: 'attendance',
                            label: 'Attendance',
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Divider(height: 1, color: p.divider),
                const SizedBox(height: 12),
                if (filteredTimeline.isEmpty)
                  ScholaEmptyState(
                    icon: Icons.timeline_outlined,
                    title: 'No timeline events in range',
                    message: timelineFilter == 'all'
                        ? 'Try expanding the selected time period above.'
                        : 'No $timelineFilter events recorded for this period.',
                    action: timelineFilter != 'all'
                        ? OutlinedButton.icon(
                            onPressed: () =>
                                onTimelineFilterChanged('all'),
                            icon: const Icon(
                              Icons.filter_alt_off_outlined,
                              size: 15,
                            ),
                            label: const Text('Show All Events'),
                          )
                        : null,
                  )
                else
                  ...filteredTimeline.map(
                    (ev) => Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${ev.date} · ${ev.category.toUpperCase()}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: p.textMuted,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                Text(
                                  ev.title,
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                    color: p.textPrimary,
                                  ),
                                ),
                                if (ev.detail.isNotEmpty)
                                  Text(
                                    ev.detail,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: p.textSecondary,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Flexible(
                            flex: 0,
                            child: Text(
                              ev.meta,
                              textAlign: TextAlign.end,
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                if (role != PortalRole.parent) ...[
                  const SizedBox(height: 12),
                  ScholaCollapsibleSection(
                    icon: Icons.history_edu_outlined,
                    title: 'Audit Events (Learner Scope)',
                    subtitle:
                        'Tracked staff and parent actions for this learner.',
                    badgeText: '${learnerLogs.length} Logs',
                    initiallyExpanded: false,
                    child: learnerLogs.isEmpty
                        ? Text(
                            'No tracked learner-specific audit events yet.',
                            style: TextStyle(fontSize: 12, color: p.textMuted),
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: learnerLogs
                                .take(12)
                                .map(
                                  (log) => Padding(
                                    padding: const EdgeInsets.only(bottom: 8),
                                    child: Wrap(
                                      spacing: 8,
                                      runSpacing: 4,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        AuditAttributionPill(
                                          who:
                                              '${log.actorName} (${log.actorRole})',
                                          when: log.timestamp
                                              .replaceFirst('T', ' '),
                                        ),
                                        Text(
                                          '${log.action} ${log.entityType.replaceAll('_', ' ')}: ${log.detail}',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: p.textSecondary,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                                .toList(),
                          ),
                  ),
                ],
              ],
            );
          },
        ),
      PageWidgetId.learnerAssessments => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Assessment Book & Subject Progression',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                ),
                if (canAssess) ...[
                  const SizedBox(width: 8),
                  FilledButton.tonalIcon(
                    onPressed: () => showAssessmentEntryDialog(
                      context: context,
                      ref: ref,
                      role: role,
                      teacherId: teacherId,
                      initialLearnerId: report.learner.id,
                    ),
                    icon: const Icon(Icons.add, size: 15),
                    label: const Text('Record Assessment'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 12),
            if (report.assessments.isEmpty)
              ScholaEmptyState(
                icon: Icons.assessment_outlined,
                title: 'No assessments in selected timeframe',
                message: canAssess
                    ? 'Record an evaluation or adjust the time period above to inspect subject progression.'
                    : 'No assessment records match this time period yet.',
                action: canAssess
                    ? OutlinedButton.icon(
                        onPressed: () => showAssessmentEntryDialog(
                          context: context,
                          ref: ref,
                          role: role,
                          teacherId: teacherId,
                          initialLearnerId: report.learner.id,
                        ),
                        icon: const Icon(Icons.add, size: 15),
                        label: const Text('Record Assessment'),
                      )
                    : null,
              )
            else ...[
              Builder(
                builder: (context) {
                  final progression =
                      LearnerLongitudinalSystem.computeSubjectProgression(
                    ecs,
                    report.learner.id,
                    report.fromDate,
                    report.toDate,
                    allowedSubjectIds: allowedSubjectIds,
                  );
                  final candles =
                      SyllabusCoverageSystem.buildScoreCandlesticks(
                    ecs,
                    report.assessments,
                  );
                  final chronoAssessments = [...report.assessments]
                    ..sort((a, b) => a.date.compareTo(b.date));
                  final trendPoints = chronoAssessments
                      .map(
                        (a) => TrendPoint(
                          label: a.date.length >= 10
                              ? a.date.substring(5)
                              : a.date,
                          value: a.scorePercent.toDouble(),
                        ),
                      )
                      .toList();
                  final barData = progression
                      .map(
                        (series) => MetricBarDatum(
                          label: series.subjectName.split(' ').first,
                          primaryValue: series.latestScore.toDouble(),
                          secondaryValue:
                              series.points.first.scorePercent.toDouble(),
                        ),
                      )
                      .toList();

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      LayoutBuilder(
                        builder: (ctx, c) {
                          final wide = c.maxWidth >= 820;
                          final pie = MasteryBreakdownChart(
                            title: 'Mastery Distribution (Pie Chart)',
                            exceedingCount: report.assessments
                                .where(
                                    (a) => a.mastery == MasteryLevel.exceeding)
                                .length,
                            meetingCount: report.assessments
                                .where(
                                    (a) => a.mastery == MasteryLevel.meeting)
                                .length,
                            approachingCount: report.assessments
                                .where((a) =>
                                    a.mastery == MasteryLevel.approaching)
                                .length,
                            developingCount: report.assessments
                                .where((a) =>
                                    a.mastery == MasteryLevel.developing)
                                .length,
                          );
                          final bar = GranularBarChart(
                            title:
                                'Subject Baseline vs Latest Score (Bar Chart)',
                            primaryLabel: 'Latest %',
                            secondaryLabel: 'Baseline %',
                            primaryColor: p.primary,
                            secondaryColor: p.textMuted,
                            maxY: 100,
                            unitSuffix: '%',
                            data: barData,
                          );
                          if (wide) {
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: pie),
                                const SizedBox(width: 14),
                                Expanded(child: bar),
                              ],
                            );
                          }
                          return Column(
                            children: [pie, const SizedBox(height: 14), bar],
                          );
                        },
                      ),
                      const SizedBox(height: 14),
                      LayoutBuilder(
                        builder: (ctx, c) {
                          final wide = c.maxWidth >= 820;
                          final candle = ScoreCandlestickChart(
                            title:
                                'Subject Open-Close & Score Range (Candlestick)',
                            candles: candles,
                          );
                          final line = MetricTrendLineChart(
                            title: 'Score Progression Timeline (Line Chart)',
                            points: trendPoints,
                            lineColor: const Color(0xFF7C3AED),
                          );
                          if (wide) {
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: candle),
                                const SizedBox(width: 14),
                                Expanded(child: line),
                              ],
                            );
                          }
                          return Column(
                            children: [
                              candle,
                              const SizedBox(height: 14),
                              line,
                            ],
                          );
                        },
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 14),
              ...LearnerLongitudinalSystem.computeSubjectProgression(
                ecs,
                report.learner.id,
                report.fromDate,
                report.toDate,
                allowedSubjectIds: allowedSubjectIds,
              ).map((series) {
                final deltaText = series.delta == 0
                    ? 'Steady'
                    : (series.delta > 0
                        ? '+${series.delta}%'
                        : '${series.delta}%');
                return Container(
                  margin: const EdgeInsets.only(bottom: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: p.surfaceSubtle,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: p.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              series.subjectName,
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: p.textPrimary,
                              ),
                            ),
                          ),
                          Text(
                            'Latest ${series.latestScore}% · $deltaText',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: series.delta >= 0 ? p.success : p.warning,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      ...series.points.map(
                        (pt) => Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 84,
                                child: Text(
                                  pt.date,
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: p.textMuted,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(4),
                                  child: LinearProgressIndicator(
                                    value: (pt.scorePercent / 100)
                                        .clamp(0.0, 1.0),
                                    minHeight: 8,
                                    backgroundColor: p.surfaceMuted,
                                    color: p.primary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              SizedBox(
                                width: 42,
                                child: Text(
                                  '${pt.scorePercent}%',
                                  textAlign: TextAlign.end,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: p.textPrimary,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              }),
              const SizedBox(height: 4),
              ...report.assessments.map((a) {
                final sub = ecs.substrands
                    .where((s) => s.id == a.substrandId)
                    .firstOrNull;
                final assessor =
                    ecs.teachers.where((t) => t.id == a.teacherId).firstOrNull;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            '${sub?.code ?? ''} ${sub?.title ?? ''} · ${a.mastery.label} (${a.scorePercent}%)',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: p.textPrimary,
                            ),
                          ),
                          AuditAttributionPill(
                            who: assessor?.name ?? a.teacherId,
                            when: a.date,
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        a.performanceComment,
                        style: TextStyle(fontSize: 12, color: p.textSecondary),
                      ),
                      DynamicFieldReadout(
                        fields: assessFields,
                        values: a.customFields,
                        role: role,
                      ),
                    ],
                  ),
                );
              }),
            ],
            Builder(
              builder: (context) {
                final cbeReport = buildLearnerCbeReport(
                  ecs,
                  report.learner.id,
                  allowedSubjectIds: allowedSubjectIds,
                );
                if (cbeReport == null ||
                    !cbeReport.subjects.any((s) => s.strands.isNotEmpty)) {
                  return const SizedBox.shrink();
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: ScholaCollapsibleSection(
                    icon: Icons.menu_book_outlined,
                    title: 'CBE Scheme Portfolio',
                    subtitle:
                        '${cbeReport.proficientRate}% Proficient across assessed substrands',
                    badgeText:
                        '${cbeReport.assessedCount}/${cbeReport.totalSubstrands}',
                    initiallyExpanded: false,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: cbeReport.subjects
                          .where((s) => s.strands.isNotEmpty)
                          .map((subj) {
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                '${subj.subjectName} (${subj.assessedCount}/${subj.totalSubstrands})',
                                style: TextStyle(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 4),
                              ...subj.strands.expand(
                                (st) => st.substrands.map((sub) {
                                  final asm = sub.assessment;
                                  return Padding(
                                    padding: const EdgeInsets.only(bottom: 3),
                                    child: Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            '${st.strandCode} · ${sub.substrandCode} ${sub.substrandTitle}',
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: p.textSecondary,
                                            ),
                                          ),
                                        ),
                                        Text(
                                          asm != null
                                              ? '${asm.mastery.shortCode} (${asm.scorePercent}%)'
                                              : 'Pending',
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w700,
                                            color: asm != null
                                                ? p.primary
                                                : p.textMuted,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),
                              ),
                            ],
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                );
              },
            ),
          ],
        ),
      PageWidgetId.learnerDiary => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'School Diary & Dynamic Awards',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                ),
                if (canLog) ...[
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () => showDiaryEntryDialog(
                      context: context,
                      ref: ref,
                      role: role,
                      teacherId: teacherId,
                      initialLearnerId: report.learner.id,
                    ),
                    icon: const Icon(Icons.add, size: 15),
                    label: const Text('Add Diary Entry'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 10),
            if (report.diary.isEmpty)
              ScholaEmptyState(
                icon: Icons.book_outlined,
                title: 'No diary entries in this timeframe',
                message: canLog
                    ? 'Log a homework task, reading log, or observation for this learner.'
                    : 'No diary notes have been recorded for this period yet.',
                action: canLog
                    ? OutlinedButton.icon(
                        onPressed: () => showDiaryEntryDialog(
                          context: context,
                          ref: ref,
                          role: role,
                          teacherId: teacherId,
                          initialLearnerId: report.learner.id,
                        ),
                        icon: const Icon(Icons.add, size: 15),
                        label: const Text('Add Diary Entry'),
                      )
                    : null,
              )
            else ...[
              if (report.diary
                  .any((d) => d.customFields['reading_minutes'] is num)) ...[
                GranularBarChart(
                  title: 'Home Reading Minutes Trend (Bar Chart)',
                  primaryLabel: 'Reading Minutes',
                  primaryColor: const Color(0xFF10B981),
                  unitSuffix: 'm',
                  data: ([...report.diary]
                        ..sort((a, b) => a.date.compareTo(b.date)))
                      .map(
                        (d) => MetricBarDatum(
                          label: d.date.length >= 10
                              ? d.date.substring(5)
                              : d.date,
                          primaryValue:
                              ((d.customFields['reading_minutes'] as num?) ?? 0)
                                  .toDouble(),
                        ),
                      )
                      .toList(),
                ),
                const SizedBox(height: 12),
              ],
              ...report.diary.map(
                (d) {
                  final logger = ecs.teachers
                      .where((t) => t.id == d.teacherId)
                      .firstOrNull;
                  final subj = ecs.subjects
                      .where((s) => s.id == d.subjectId)
                      .firstOrNull;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  Text(
                                    d.homeworkSummary,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: FontWeight.w600,
                                      color: p.textPrimary,
                                    ),
                                  ),
                                  AuditAttributionPill(
                                    who: logger?.name ?? d.teacherId,
                                    when: d.date,
                                  ),
                                ],
                              ),
                            ),
                            if (role == PortalRole.parent) ...[
                              const SizedBox(width: 8),
                              FilledButton.tonal(
                                onPressed: isBusy
                                    ? null
                                    : () => onRunLocked(() async {
                                          final wasSigned =
                                              d.parentAcknowledged;
                                          await ref
                                              .read(schoolEcsProvider.notifier)
                                              .toggleDiaryAcknowledgment(d.id);
                                          if (!context.mounted) return;
                                          showActionSnackBar(
                                            context,
                                            kind: wasSigned
                                                ? ActionFeedbackKind.info
                                                : ActionFeedbackKind.success,
                                            message: wasSigned
                                                ? tr('Diary sign-off reopened.')
                                                : tr('Diary signed off.'),
                                          );
                                        }),
                                child: Text(
                                  isBusy
                                      ? tr('Saving...')
                                      : (d.parentAcknowledged
                                          ? tr('Signed')
                                          : tr('Sign Off')),
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                            ],
                          ],
                        ),
                        if (subj != null ||
                            (d.coreCompetency?.isNotEmpty ?? false) ||
                            (d.coreValue?.isNotEmpty ?? false) ||
                            (d.pciFocus?.isNotEmpty ?? false)) ...[
                          const SizedBox(height: 4),
                          Text(
                            [
                              if (subj != null) subj.name,
                              if (d.coreCompetency?.isNotEmpty ?? false)
                                'Competency: ${formatCurriculumTagName(d.coreCompetency, ecs.curriculumTags, CurriculumTagKind.competency)}',
                              if (d.coreValue?.isNotEmpty ?? false)
                                'Value: ${formatCurriculumTagName(d.coreValue, ecs.curriculumTags, CurriculumTagKind.coreValue)}',
                              if (d.pciFocus?.isNotEmpty ?? false)
                                'PCI: ${formatCurriculumTagName(d.pciFocus, ecs.curriculumTags, CurriculumTagKind.pci)}',
                            ].join(' · '),
                            style: TextStyle(
                              fontSize: 11,
                              color: p.indigo,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                        if (d.cslActivity != null && d.cslActivity!.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              'CSL Home Activity: ${d.cslActivity}',
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textSecondary,
                              ),
                            ),
                          ),
                        if (d.teacherNote.isNotEmpty)
                          Text(
                            d.teacherNote,
                            style: TextStyle(
                              fontSize: 12,
                              color: p.textSecondary,
                            ),
                          ),
                        if (d.parentComment != null &&
                            d.parentComment!.isNotEmpty)
                          Padding(
                            padding: const EdgeInsets.only(top: 3),
                            child: Text(
                              'Parent Note: ${d.parentComment}',
                              style: TextStyle(fontSize: 12, color: p.success),
                            ),
                          ),
                        DynamicFieldReadout(
                          fields: diaryFields,
                          values: d.customFields,
                          role: role,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      PageWidgetId.learnerAttendance => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Class Register History',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 10),
            if (report.attendance.isEmpty)
              const ScholaEmptyState(
                icon: Icons.fact_check_outlined,
                title: 'No attendance records in timeframe',
                message:
                    'Try expanding the selected time period or recording attendance in Class Register.',
              )
            else ...[
              GranularBarChart(
                title: 'Attendance Status Breakdown (Bar Chart)',
                primaryLabel: 'Days Recorded',
                primaryColor: const Color(0xFF0284C7),
                data: AttendanceStatus.values
                    .map(
                      (st) => MetricBarDatum(
                        label: st.label,
                        primaryValue: report.attendance
                            .where((r) => r.status == st)
                            .length
                            .toDouble(),
                      ),
                    )
                    .toList(),
              ),
              const SizedBox(height: 12),
              ...report.attendance.map(
                (r) {
                  final marker = ecs.teachers
                      .where((t) => t.id == r.teacherId)
                      .firstOrNull;
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${r.status.label} · ${r.remark.isEmpty ? 'Daily roll' : r.remark}',
                          style: TextStyle(fontSize: 12, color: p.textPrimary),
                        ),
                        AuditAttributionPill(
                          who: marker?.name ?? r.teacherId,
                          when: r.date,
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ],
        ),
      PageWidgetId.learnerTimetable => Builder(
          builder: (context) {
            final dayOrder = {
              for (final d in ecs.scheduleDays)
                d.code.toLowerCase(): d.order,
            };
            final sortedSlots = ecs.activeYearTimetableSlots
                .where((s) => s.classroomId == report.learner.classroomId)
                .toList()
              ..sort((a, b) {
                final da = dayOrder[a.day.toLowerCase()] ?? 99;
                final db = dayOrder[b.day.toLowerCase()] ?? 99;
                return da != db
                    ? da.compareTo(db)
                    : a.period.compareTo(b.period);
              });
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Weekly Class Timetable',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: p.textPrimary,
                  ),
                ),
                const SizedBox(height: 8),
                if (sortedSlots.isEmpty)
                  const ScholaEmptyState(
                    icon: Icons.schedule_outlined,
                    title: 'No timetable slots scheduled',
                    message:
                        'Assign weekly periods to this classroom from the Timetable module.',
                  )
                else
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: sortedSlots.map((slot) {
                      final subj = ecs.subjects
                          .where((s) => s.id == slot.subjectId)
                          .firstOrNull;
                      final labelText = slot.isTeachingBlock
                          ? (subj?.name ?? slot.subjectId)
                          : slot.displayTitle;
                      final roomSuffix = slot.room.trim().isNotEmpty
                          ? ' · ${slot.room.trim()}'
                          : '';
                      return ScholaBadge(
                        label:
                            '${slot.day} P${slot.period} (${slot.timeRange}): $labelText$roomSuffix',
                        foreground:
                            slot.isTeachingBlock ? p.textPrimary : p.warning,
                        background: slot.isTeachingBlock
                            ? p.surfaceSubtle
                            : p.warningSoftBg,
                        borderColor: slot.isTeachingBlock
                            ? p.border
                            : p.warningBorder,
                      );
                    }).toList(),
                  ),
              ],
            );
          },
        ),
      PageWidgetId.learnerEnrollment => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(
                  child: Text(
                    'Learner & Parent Details',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: p.textPrimary,
                    ),
                  ),
                ),
                if (role == PortalRole.admin && onEditLearner != null)
                  OutlinedButton.icon(
                    onPressed: isBusy ? null : onEditLearner,
                    icon: const Icon(Icons.edit_outlined, size: 15),
                    label: const Text('Edit Details'),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Status: ${report.learner.enrollmentStatus} · Adm No: ${report.learner.admissionNo}',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: p.textPrimary,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Parent / Guardian: ${report.learner.parentName.trim().isEmpty ? 'Not set' : report.learner.parentName}',
              style: TextStyle(fontSize: 13, color: p.textPrimary),
            ),
            const SizedBox(height: 4),
            SelectableText(
              'Parent Email: ${report.learner.parentEmail.trim().isEmpty ? 'Not set' : report.learner.parentEmail}',
              style: TextStyle(fontSize: 13, color: p.textPrimary),
            ),
            const SizedBox(height: 4),
            SelectableText(
              'Parent Phone: ${report.learner.guardianPhone.trim().isEmpty ? 'Not set' : report.learner.guardianPhone}',
              style: TextStyle(fontSize: 13, color: p.textPrimary),
            ),
            const SizedBox(height: 8),
            Text(
              'Staff Health Note: ${report.learner.internalHealthNote.trim().isEmpty ? 'None' : report.learner.internalHealthNote}',
              style: TextStyle(fontSize: 12.5, color: p.textSecondary),
            ),
            DynamicFieldReadout(
              fields: learnerFields,
              values: report.learner.customFields,
              role: role,
            ),
          ],
        ),
    },
  );
}

Widget _profileKpi(String label, String value, ScholaPalette p) {
  return Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: p.surfaceSubtle,
      borderRadius: BorderRadius.circular(8),
      border: Border.all(color: p.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 11, color: p.textMuted)),
        const SizedBox(height: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 17,
            fontWeight: FontWeight.w700,
            color: p.textPrimary,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    ),
  );
}
