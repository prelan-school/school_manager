import 'dart:math' as math;
import 'package:fl_chart/fl_chart.dart';
import 'package:material_ui/material_ui.dart';
import '../../app/app_theme.dart';
import '../../features/admin_dashboard/domain/syllabus_coverage_system.dart';

class ProgressBarChart extends StatelessWidget {
  const ProgressBarChart({
    super.key,
    required this.title,
    required this.value,
    required this.label,
    this.color = const Color(0xFF2563EB),
    this.backgroundColor,
  });

  final String title;
  final double value;
  final String label;
  final Color color;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final clamped = value.clamp(0.0, 1.0);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: p.textPrimary,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(6),
          child: LinearProgressIndicator(
            value: clamped,
            minHeight: 8,
            backgroundColor: backgroundColor ?? p.surfaceMuted,
            valueColor: AlwaysStoppedAnimation<Color>(color),
          ),
        ),
      ],
    );
  }
}

class MasteryBreakdownChart extends StatefulWidget {
  const MasteryBreakdownChart({
    super.key,
    required this.exceedingCount,
    required this.meetingCount,
    required this.approachingCount,
    required this.developingCount,
    this.title = 'Mastery Level Distribution',
  });

  final int exceedingCount;
  final int meetingCount;
  final int approachingCount;
  final int developingCount;
  final String title;

  @override
  State<MasteryBreakdownChart> createState() => _MasteryBreakdownChartState();
}

class _MasteryBreakdownChartState extends State<MasteryBreakdownChart> {
  int? touchedIndex;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    final total = widget.exceedingCount +
        widget.meetingCount +
        widget.approachingCount +
        widget.developingCount;

    if (total == 0) {
      return ScholaCard(
        padding: const EdgeInsets.all(16),
        child: Text(
          'No assessment data recorded yet.',
          style: TextStyle(fontSize: 12, color: p.textMuted),
        ),
      );
    }

    return ScholaCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 180,
            child: PieChart(
              PieChartData(
                pieTouchData: PieTouchData(
                  touchCallback: (FlTouchEvent event, pieTouchResponse) {
                    setState(() {
                      if (pieTouchResponse == null ||
                          pieTouchResponse.touchedSection == null) {
                        touchedIndex = null;
                        return;
                      }
                      touchedIndex =
                          pieTouchResponse.touchedSection!.touchedSectionIndex;
                    });
                  },
                ),
                borderData: FlBorderData(show: false),
                sectionsSpace: 3,
                centerSpaceRadius: 42,
                sections: [
                  if (widget.exceedingCount > 0)
                    PieChartSectionData(
                      color: const Color(0xFF10B981),
                      value: widget.exceedingCount.toDouble(),
                      title: '${widget.exceedingCount}',
                      radius: touchedIndex == 0 ? 54 : 46,
                      titleStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  if (widget.meetingCount > 0)
                    PieChartSectionData(
                      color: const Color(0xFF3B82F6),
                      value: widget.meetingCount.toDouble(),
                      title: '${widget.meetingCount}',
                      radius: touchedIndex == 1 ? 54 : 46,
                      titleStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  if (widget.approachingCount > 0)
                    PieChartSectionData(
                      color: const Color(0xFFF59E0B),
                      value: widget.approachingCount.toDouble(),
                      title: '${widget.approachingCount}',
                      radius: touchedIndex == 2 ? 54 : 46,
                      titleStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  if (widget.developingCount > 0)
                    PieChartSectionData(
                      color: const Color(0xFFEF4444),
                      value: widget.developingCount.toDouble(),
                      title: '${widget.developingCount}',
                      radius: touchedIndex == 3 ? 54 : 46,
                      titleStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 16,
            runSpacing: 8,
            alignment: WrapAlignment.center,
            children: [
              _LegendItem(
                color: const Color(0xFF10B981),
                label: 'Exceeding (${widget.exceedingCount})',
              ),
              _LegendItem(
                color: const Color(0xFF3B82F6),
                label: 'Meeting (${widget.meetingCount})',
              ),
              _LegendItem(
                color: const Color(0xFFF59E0B),
                label: 'Approaching (${widget.approachingCount})',
              ),
              _LegendItem(
                color: const Color(0xFFEF4444),
                label: 'Developing (${widget.developingCount})',
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class MetricBarDatum {
  const MetricBarDatum({
    required this.label,
    required this.primaryValue,
    this.secondaryValue,
  });

  final String label;
  final double primaryValue;
  final double? secondaryValue;
}

class GranularBarChart extends StatelessWidget {
  const GranularBarChart({
    super.key,
    required this.title,
    this.subtitle,
    required this.data,
    required this.primaryLabel,
    this.secondaryLabel,
    this.primaryColor = const Color(0xFF2563EB),
    this.secondaryColor = const Color(0xFF94A3B8),
    this.maxY,
    this.unitSuffix = '',
  });

  final String title;
  final String? subtitle;
  final List<MetricBarDatum> data;
  final String primaryLabel;
  final String? secondaryLabel;
  final Color primaryColor;
  final Color secondaryColor;
  final double? maxY;
  final String unitSuffix;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    if (data.isEmpty) {
      return ScholaCard(
        padding: const EdgeInsets.all(16),
        child: Text(
          '$title — No records available yet.',
          style: TextStyle(fontSize: 12, color: p.textMuted),
        ),
      );
    }

    var computedMax = 5.0;
    for (final d in data) {
      computedMax = math.max(computedMax, d.primaryValue);
      if (d.secondaryValue != null) {
        computedMax = math.max(computedMax, d.secondaryValue!);
      }
    }
    final topY = maxY ?? (computedMax * 1.2).ceilToDouble();

    return ScholaCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              style: TextStyle(fontSize: 11.5, color: p.textMuted),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            height: 200,
            child: BarChart(
              BarChartData(
                maxY: topY <= 0 ? 10 : topY,
                alignment: BarChartAlignment.spaceAround,
                barTouchData: BarTouchData(enabled: true),
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: p.border,
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 38,
                      getTitlesWidget: (value, meta) => Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Text(
                          '${value.toInt()}$unitSuffix',
                          style: TextStyle(
                            fontSize: 10,
                            color: p.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 34,
                      getTitlesWidget: (value, meta) {
                        final idx = value.toInt();
                        if (idx < 0 || idx >= data.length) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            data[idx].label,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                              color: p.textSecondary,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      },
                    ),
                  ),
                ),
                barGroups: [
                  for (var i = 0; i < data.length; i++)
                    BarChartGroupData(
                      x: i,
                      barsSpace: 4,
                      barRods: [
                        BarChartRodData(
                          toY: data[i].primaryValue,
                          color: primaryColor,
                          width: data[i].secondaryValue != null ? 13 : 20,
                          borderRadius: const BorderRadius.vertical(
                            top: Radius.circular(4),
                          ),
                        ),
                        if (data[i].secondaryValue != null)
                          BarChartRodData(
                            toY: data[i].secondaryValue!,
                            color: secondaryColor,
                            width: 13,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(4),
                            ),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 16,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              _LegendItem(color: primaryColor, label: primaryLabel),
              if (secondaryLabel != null)
                _LegendItem(color: secondaryColor, label: secondaryLabel!),
            ],
          ),
        ],
      ),
    );
  }
}

class TrendPoint {
  const TrendPoint({
    required this.label,
    required this.value,
  });

  final String label;
  final double value;
}

class MetricTrendLineChart extends StatelessWidget {
  const MetricTrendLineChart({
    super.key,
    required this.title,
    this.subtitle,
    required this.points,
    this.lineColor = const Color(0xFF2563EB),
    this.maxY = 100,
    this.unitSuffix = '%',
  });

  final String title;
  final String? subtitle;
  final List<TrendPoint> points;
  final Color lineColor;
  final double maxY;
  final String unitSuffix;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    if (points.isEmpty) {
      return ScholaCard(
        padding: const EdgeInsets.all(16),
        child: Text(
          '$title — Not enough timestamped records yet.',
          style: TextStyle(fontSize: 12, color: p.textMuted),
        ),
      );
    }

    return ScholaCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              style: TextStyle(fontSize: 11.5, color: p.textMuted),
            ),
          ],
          const SizedBox(height: 16),
          SizedBox(
            height: 190,
            child: LineChart(
              LineChartData(
                minY: 0,
                maxY: maxY,
                gridData: FlGridData(
                  show: true,
                  drawVerticalLine: false,
                  getDrawingHorizontalLine: (_) => FlLine(
                    color: p.border,
                    strokeWidth: 1,
                  ),
                ),
                borderData: FlBorderData(show: false),
                titlesData: FlTitlesData(
                  topTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  rightTitles: const AxisTitles(
                    sideTitles: SideTitles(showTitles: false),
                  ),
                  leftTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 38,
                      interval: maxY >= 100 ? 25 : null,
                      getTitlesWidget: (value, meta) => Padding(
                        padding: const EdgeInsets.only(right: 4),
                        child: Text(
                          '${value.toInt()}$unitSuffix',
                          style: TextStyle(
                            fontSize: 10,
                            color: p.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
                  bottomTitles: AxisTitles(
                    sideTitles: SideTitles(
                      showTitles: true,
                      reservedSize: 30,
                      interval: 1,
                      getTitlesWidget: (value, meta) {
                        final idx = value.toInt();
                        if (idx < 0 || idx >= points.length) {
                          return const SizedBox.shrink();
                        }
                        return Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(
                            points[idx].label,
                            style: TextStyle(
                              fontSize: 10,
                              color: p.textSecondary,
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                lineBarsData: [
                  LineChartBarData(
                    spots: [
                      for (var i = 0; i < points.length; i++)
                        FlSpot(i.toDouble(), points[i].value),
                    ],
                    isCurved: points.length > 2,
                    color: lineColor,
                    barWidth: 3,
                    dotData: const FlDotData(show: true),
                    belowBarData: BarAreaData(
                      show: true,
                      color: lineColor.withValues(alpha: 0.12),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ScoreCandlestickChart extends StatelessWidget {
  const ScoreCandlestickChart({
    super.key,
    required this.title,
    this.subtitle,
    required this.candles,
  });

  final String title;
  final String? subtitle;
  final List<ScoreCandlestickDatum> candles;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    if (candles.isEmpty) {
      return ScholaCard(
        padding: const EdgeInsets.all(16),
        child: Text(
          '$title — No score candles available yet.',
          style: TextStyle(fontSize: 12, color: p.textMuted),
        ),
      );
    }

    return ScholaCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: p.textPrimary,
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(
              subtitle!,
              style: TextStyle(fontSize: 11.5, color: p.textMuted),
            ),
          ],
          const SizedBox(height: 14),
          SizedBox(
            height: 195,
            child: CustomPaint(
              painter: _CandlestickPainter(candles, p),
              child: const SizedBox.expand(),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              const _LegendItem(
                color: Color(0xFF10B981),
                label: 'Gain / Steady (Open -> Latest Close)',
              ),
              const _LegendItem(
                color: Color(0xFFEF4444),
                label: 'Decline (Latest < Open)',
              ),
              _LegendItem(
                color: p.textMuted,
                label: 'Wick = Min to Max Score',
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: candles.map((c) {
              final gain = c.closeScore >= c.openScore;
              return Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: p.surfaceSubtle,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: p.border),
                ),
                child: Text(
                  '${c.label}: Open ${c.openScore.round()}% -> Close ${c.closeScore.round()}% (Range ${c.lowScore.round()}-${c.highScore.round()}%, n=${c.sampleCount})',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: gain ? p.success : p.danger,
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

class _CandlestickPainter extends CustomPainter {
  _CandlestickPainter(this.candles, this.palette);

  final List<ScoreCandlestickDatum> candles;
  final ScholaPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 36.0;
    const rightPad = 12.0;
    const topPad = 12.0;
    const bottomPad = 26.0;

    final chartWidth = size.width - leftPad - rightPad;
    final chartHeight = size.height - topPad - bottomPad;
    if (chartWidth <= 0 || chartHeight <= 0 || candles.isEmpty) {
      return;
    }

    double yForScore(double score) {
      final clamped = score.clamp(0.0, 100.0);
      return topPad + chartHeight * (1 - clamped / 100.0);
    }

    final gridPaint = Paint()
      ..color = palette.border
      ..strokeWidth = 1;

    for (final tick in [0, 25, 50, 75, 100]) {
      final y = yForScore(tick.toDouble());
      canvas.drawLine(
        Offset(leftPad, y),
        Offset(size.width - rightPad, y),
        gridPaint,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: '$tick%',
          style: TextStyle(fontSize: 10, color: palette.textMuted),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(leftPad - tp.width - 6, y - tp.height / 2));
    }

    final slotWidth = chartWidth / candles.length;
    final bodyWidth = math.min(28.0, slotWidth * 0.42);

    for (var i = 0; i < candles.length; i++) {
      final c = candles[i];
      final cx = leftPad + slotWidth * (i + 0.5);
      final yHigh = yForScore(c.highScore);
      final yLow = yForScore(c.lowScore);
      final yOpen = yForScore(c.openScore);
      final yClose = yForScore(c.closeScore);

      final isBull = c.closeScore >= c.openScore;
      final candleColor =
          isBull ? const Color(0xFF10B981) : const Color(0xFFEF4444);

      final wickPaint = Paint()
        ..color = palette.textSecondary
        ..strokeWidth = 2;
      canvas.drawLine(Offset(cx, yHigh), Offset(cx, yLow), wickPaint);

      final bodyTop = math.min(yOpen, yClose);
      final bodyBottom = math.max(yOpen, yClose);
      final rect = Rect.fromLTRB(
        cx - bodyWidth / 2,
        bodyTop,
        cx + bodyWidth / 2,
        math.max(bodyTop + 6, bodyBottom),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(3)),
        Paint()..color = candleColor,
      );

      final labelPainter = TextPainter(
        text: TextSpan(
          text: c.label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            color: palette.textPrimary,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      labelPainter.paint(
        canvas,
        Offset(cx - labelPainter.width / 2, size.height - bottomPad + 6),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CandlestickPainter oldDelegate) =>
      oldDelegate.candles != candles ||
      oldDelegate.palette.isDark != palette.isDark;
}

class AuditAttributionPill extends StatelessWidget {
  const AuditAttributionPill({
    super.key,
    required this.who,
    required this.when,
  });

  final String who;
  final String when;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: p.surfaceMuted,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: p.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.history, size: 12, color: p.textSecondary),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              '$who · $when',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w600,
                color: p.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LegendItem extends StatelessWidget {
  const _LegendItem({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = context.schola;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          label,
          style: TextStyle(
            fontSize: 11,
            color: p.textSecondary,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}
