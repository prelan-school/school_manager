import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../app/app_theme.dart';
import '../../app/router.dart';
import '../../features/auth/data/firebase_auth_repository.dart';
import '../ecs/admin_ai_insights.dart';
import '../ecs/ecs_seed_data.dart';
import '../ecs/school_entity.dart';
import '../services/admin_ai_service.dart';
import 'ai_draft_dialogs.dart';
import 'blocking_lottie_overlay.dart';

class AdminAiBriefingCard extends ConsumerStatefulWidget {
  const AdminAiBriefingCard({
    super.key,
    required this.ecsState,
    this.apiBaseUrl = '',
  });

  final SchoolEcsState ecsState;
  final String apiBaseUrl;

  @override
  ConsumerState<AdminAiBriefingCard> createState() =>
      _AdminAiBriefingCardState();
}

class _AdminAiBriefingCardState extends ConsumerState<AdminAiBriefingCard> {
  bool _loading = false;
  String? _statusNotice;
  String _categoryFilter = 'all';

  Future<void> _generateAiInsights() async {
    final user = ref.read(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    if (role != PortalRole.admin || _loading) {
      return;
    }

    setState(() {
      _loading = true;
      _statusNotice = null;
    });

    final year = widget.ecsState.activeAcademicYear;
    try {
      final report = await AdminAiService.generateAdminBriefing(
        widget.ecsState,
      );
      if (!mounted) return;
      final nextCache = Map<String, AdminBriefingReport>.from(
        ref.read(adminAiBriefingCacheProvider),
      );
      nextCache[year] = report;
      ref.read(adminAiBriefingCacheProvider.notifier).state = nextCache;
      setState(() {
        _loading = false;
        _statusNotice = null;
      });
    } catch (err) {
      if (!mounted) return;
      final fallback = buildDeterministicAdminBriefing(widget.ecsState);
      final nextCache = Map<String, AdminBriefingReport>.from(
        ref.read(adminAiBriefingCacheProvider),
      );
      nextCache[year] = fallback;
      ref.read(adminAiBriefingCacheProvider.notifier).state = nextCache;
      final rawMsg = err.toString().replaceFirst('Bad state: ', '').trim();
      setState(() {
        _loading = false;
        _statusNotice = rawMsg.isEmpty
            ? 'Firebase AI Logic is unavailable right now. Showing live local priority digest.'
            : '$rawMsg Showing live local priority digest.';
      });
    }
  }

  String _routeButtonLabel(String route) => switch (route) {
        '/register' => 'Open Register',
        '/learners' => 'Review Learners',
        '/coverage' => 'View Coverage',
        '/lessons' => 'Open Lesson Plans',
        '/diary' => 'Review Diary',
        '/assessments' => 'View Assessments',
        '/classrooms' => 'Inspect Classrooms',
        '/schemes' => 'Open Schemes',
        '/setup' => 'Open Setup',
        _ => 'Inspect',
      };

  (Color fg, Color bg, Color border) _severityStyle(
    ScholaPalette p,
    AdminInsightSeverity severity,
  ) =>
      switch (severity) {
        AdminInsightSeverity.critical => (p.danger, p.dangerSoftBg, p.dangerBorder),
        AdminInsightSeverity.high => (p.warning, p.warningSoftBg, p.warningBorder),
        AdminInsightSeverity.medium => (
            p.primary,
            p.primarySoftBg,
            p.primarySoftBorder,
          ),
        AdminInsightSeverity.low => (p.textSecondary, p.surfaceMuted, p.border),
      };

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(currentUserProvider).value;
    final role = user?.role ?? PortalRole.admin;
    if (role != PortalRole.admin) {
      return const SizedBox.shrink();
    }

    final p = context.schola;
    final cache = ref.watch(adminAiBriefingCacheProvider);
    final activeYear = widget.ecsState.activeAcademicYear;
    final cachedReport = cache[activeYear];
    final report =
        cachedReport ?? buildDeterministicAdminBriefing(widget.ecsState);

    final filteredAlerts = _categoryFilter == 'all'
        ? report.urgentAlerts
        : report.urgentAlerts
            .where((a) => a.category.key == _categoryFilter)
            .toList();

    final healthColor = report.schoolHealthScore >= 85
        ? p.success
        : (report.schoolHealthScore >= 68 ? p.warning : p.danger);
    final healthSoftBg = report.schoolHealthScore >= 85
        ? p.successSoftBg
        : (report.schoolHealthScore >= 68 ? p.warningSoftBg : p.dangerSoftBg);
    final healthBorder = report.schoolHealthScore >= 85
        ? p.successBorder
        : (report.schoolHealthScore >= 68 ? p.warningBorder : p.dangerBorder);

    final formattedTime = report.generatedAt.length >= 16
        ? report.generatedAt.substring(11, 16)
        : TimeOfDay.now().format(context);

    return ScholaCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Top Header Row
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 12,
            runSpacing: 12,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: p.primarySoftBg,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: p.primarySoftBorder),
                    ),
                    child: Icon(
                      Icons.auto_awesome_outlined,
                      color: p.primary,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'School Priority Intelligence',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.2,
                                color: p.textPrimary,
                              ),
                            ),
                            ScholaBadge(
                              label: report.fromAiApi
                                  ? 'Gemini AI Insights'
                                  : 'Live Priority Digest',
                              foreground: report.fromAiApi
                                  ? p.primary
                                  : p.textSecondary,
                              background: report.fromAiApi
                                  ? p.primarySoftBg
                                  : p.surfaceMuted,
                              borderColor: report.fromAiApi
                                  ? p.primarySoftBorder
                                  : p.border,
                            ),
                            ScholaBadge(
                              label: 'Year $activeYear',
                              foreground: p.textSecondary,
                              background: p.surfaceMuted,
                              borderColor: p.border,
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          'Analyzes attendance, early-warning learners, lesson delivery, and diary follow-ups ranked from most urgent to least.',
                          style: TextStyle(
                            fontSize: 12,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _loading
                        ? null
                        : () => showAdminAiActionPlanDialog(
                              context: context,
                              ref: ref,
                              report: report,
                            ),
                    icon: const Icon(Icons.checklist_outlined, size: 16),
                    label: const Text('Action Plan & Cover'),
                  ),
                  FilledButton.icon(
                    onPressed: _loading ? null : _generateAiInsights,
                    icon: _loading
                        ? const ScholaLottieLoader(size: 18)
                        : const Icon(Icons.auto_awesome_outlined, size: 16),
                    label: Text(
                      _loading
                          ? 'Analyzing School Data...'
                          : (report.fromAiApi
                                ? 'Refresh AI Insights'
                                : 'Generate AI Insights'),
                    ),
                  ),
                ],
              ),
            ],
          ),

          if (_loading) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: p.surfaceSubtle,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.border),
              ),
              child: Row(
                children: [
                  const ScholaLottieLoader(size: 34),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Synthesizing school-wide priorities with Firebase AI Logic...',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Learner and staff names are pseudonymized before leaving this device.',
                          style: TextStyle(
                            fontSize: 11.5,
                            color: p.textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (_statusNotice != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: p.warningSoftBg,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: p.warningBorder),
              ),
              child: Row(
                children: [
                  Icon(Icons.info_outline, size: 16, color: p.warning),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _statusNotice!,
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
          ],

          const SizedBox(height: 16),
          Divider(height: 1, color: p.divider),
          const SizedBox(height: 16),

          // Health Score + Executive Summary Split Banner
          LayoutBuilder(
            builder: (context, constraints) {
              final wideSummary = constraints.maxWidth >= 680;
              final healthTile = Container(
                width: wideSummary ? 210 : double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: healthSoftBg,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: healthBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'ATTENTION INDEX',
                      style: TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: healthColor,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          '${report.schoolHealthScore}',
                          style: TextStyle(
                            fontSize: 30,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.8,
                            color: p.textPrimary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '/ 100',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: p.textSecondary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: LinearProgressIndicator(
                        value: report.schoolHealthScore / 100.0,
                        minHeight: 5,
                        backgroundColor: p.surface,
                        color: healthColor,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      report.healthStatusLabel,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: healthColor,
                      ),
                    ),
                  ],
                ),
              );

              final summaryTile = Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.surfaceSubtle,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            report.prioritySummary,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w700,
                              color: p.textPrimary,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formattedTime,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11,
                            color: p.textMuted,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      report.executiveOverview,
                      style: TextStyle(
                        fontSize: 13,
                        color: p.textSecondary,
                        height: 1.48,
                      ),
                    ),
                  ],
                ),
              );

              if (wideSummary) {
                return IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      healthTile,
                      const SizedBox(width: 14),
                      Expanded(child: summaryTile),
                    ],
                  ),
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  healthTile,
                  const SizedBox(height: 12),
                  summaryTile,
                ],
              );
            },
          ),

          const SizedBox(height: 16),

          // Category Filter Bar for Prioritized Issues
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 10,
            children: [
              Text(
                'Ranked Action Queue (Most Attention to Least)',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: p.textPrimary,
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: ScholaSegmentedSwitch<String>(
                  selected: _categoryFilter,
                  compact: true,
                  onChanged: (v) => setState(() => _categoryFilter = v),
                  options: [
                    ScholaSegmentOption(
                      value: 'all',
                      label: 'All (${report.urgentAlerts.length})',
                    ),
                    ...AdminInsightCategory.values.map((cat) {
                      final count = report.urgentAlerts
                          .where((a) => a.category == cat)
                          .length;
                      return ScholaSegmentOption(
                        value: cat.key,
                        label: '${cat.label} ($count)',
                      );
                    }),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Ranked Attention List + Positive Highlights Split
          LayoutBuilder(
            builder: (context, constraints) {
              final twoCols = constraints.maxWidth >= 780;

              final queuePane = Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (filteredAlerts.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        child: Text(
                          'No priority items in this category right now.',
                          style: TextStyle(
                            fontSize: 12.5,
                            color: p.textSecondary,
                          ),
                        ),
                      )
                    else
                      ...filteredAlerts.asMap().entries.map((entry) {
                        final rank = entry.key + 1;
                        final item = entry.value;
                        final (fg, bg, border) =
                            _severityStyle(p, item.severity);
                        return Container(
                          margin: EdgeInsets.only(
                            bottom: rank == filteredAlerts.length ? 0 : 10,
                          ),
                          padding: const EdgeInsets.all(13),
                          decoration: BoxDecoration(
                            color: p.surfaceSubtle,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: rank == 1 &&
                                      item.severity.rank >=
                                          AdminInsightSeverity.high.rank
                                  ? border
                                  : p.divider,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                alignment: WrapAlignment.spaceBetween,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                spacing: 8,
                                runSpacing: 6,
                                children: [
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    crossAxisAlignment:
                                        WrapCrossAlignment.center,
                                    children: [
                                      ScholaBadge(
                                        label: '#$rank',
                                        foreground: p.textPrimary,
                                        background: p.surface,
                                        borderColor: p.border,
                                      ),
                                      ScholaBadge(
                                        label:
                                            '${item.severity.label} · ${item.priorityScore}',
                                        foreground: fg,
                                        background: bg,
                                        borderColor: border,
                                      ),
                                      ScholaBadge(
                                        label: item.category.label,
                                        foreground: p.textSecondary,
                                        background: p.surfaceMuted,
                                        borderColor: p.border,
                                      ),
                                      if (item.affectedCount > 0)
                                        Text(
                                          '${item.affectedCount} affected',
                                          style: TextStyle(
                                            fontSize: 11,
                                            fontWeight: FontWeight.w600,
                                            color: p.textMuted,
                                          ),
                                        ),
                                    ],
                                  ),
                                  OutlinedButton(
                                    onPressed: () => PortalNavigator.go(
                                      context,
                                      item.targetRoute,
                                    ),
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 6,
                                      ),
                                      minimumSize: const Size(0, 28),
                                      textStyle: const TextStyle(
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    child: Text(
                                      _routeButtonLabel(item.targetRoute),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Text(
                                item.title,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: p.textPrimary,
                                ),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                item.summary,
                                style: TextStyle(
                                  fontSize: 12.2,
                                  color: p.textSecondary,
                                  height: 1.4,
                                ),
                              ),
                              if (item.recommendedAction.isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  'Next step: ${item.recommendedAction}',
                                  style: TextStyle(
                                    fontSize: 11.8,
                                    fontWeight: FontWeight.w600,
                                    color: p.primary,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        );
                      }),
                  ],
                ),
              );

              final highlightsPane = Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.check_circle_outline,
                          size: 16,
                          color: p.success,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Strengths & Milestones (${report.positiveHighlights.length})',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: p.textPrimary,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Divider(height: 1, color: p.divider),
                    const SizedBox(height: 10),
                    ...report.positiveHighlights.asMap().entries.map((entry) {
                      final h = entry.value;
                      final isLast =
                          entry.key == report.positiveHighlights.length - 1;
                      return Container(
                        width: double.infinity,
                        margin: EdgeInsets.only(bottom: isLast ? 0 : 8),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: p.successSoftBg,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: p.successBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              spacing: 6,
                              runSpacing: 4,
                              children: [
                                Text(
                                  h.area,
                                  style: TextStyle(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                    color: p.success,
                                  ),
                                ),
                                if (h.metric.isNotEmpty)
                                  Text(
                                    h.metric,
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                      color: p.textSecondary,
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              h.comment,
                              style: TextStyle(
                                fontSize: 12,
                                color: p.textPrimary,
                                height: 1.4,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              );

              if (twoCols) {
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 7, child: queuePane),
                    const SizedBox(width: 14),
                    Expanded(flex: 4, child: highlightsPane),
                  ],
                );
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  queuePane,
                  const SizedBox(height: 12),
                  highlightsPane,
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}
