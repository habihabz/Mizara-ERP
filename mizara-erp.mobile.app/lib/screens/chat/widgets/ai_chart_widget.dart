import 'dart:math';
import 'package:flutter/material.dart';
import '../../../core/theme/app_theme.dart';
import '../../../models/chat_model.dart';

class AiChartWidget extends StatefulWidget {
  final AiVisualConfig config;

  const AiChartWidget({
    super.key,
    required this.config,
  });

  @override
  State<AiChartWidget> createState() => _AiChartWidgetState();
}

class _AiChartWidgetState extends State<AiChartWidget> {
  int? _selectedPointIndex;

  @override
  Widget build(BuildContext context) {
    final graph = widget.config.graph;
    if (graph == null || graph.data.isEmpty) {
      return const SizedBox.shrink();
    }

    final points = graph.data;
    final chartType = graph.type.toLowerCase();

    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppTheme.border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Chart Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      chartType == 'pie'
                          ? Icons.pie_chart_rounded
                          : (chartType == 'line'
                              ? Icons.show_chart_rounded
                              : Icons.bar_chart_rounded),
                      size: 16,
                      color: AppTheme.primary,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${chartType.toUpperCase()} VISUALIZATION',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: const Color(0xFFF1F5F9),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '${points.length} categories',
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: AppTheme.textSecondary,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Custom Painted Chart Area
          SizedBox(
            height: 200,
            child: LayoutBuilder(
              builder: (context, constraints) {
                if (chartType == 'pie') {
                  return CustomPaint(
                    size: Size(constraints.maxWidth, 200),
                    painter: _PieChartPainter(
                      points: points,
                      selectedIndex: _selectedPointIndex,
                    ),
                  );
                } else if (chartType == 'line') {
                  return CustomPaint(
                    size: Size(constraints.maxWidth, 200),
                    painter: _LineChartPainter(
                      points: points,
                    ),
                  );
                } else {
                  return CustomPaint(
                    size: Size(constraints.maxWidth, 200),
                    painter: _BarChartPainter(
                      points: points,
                    ),
                  );
                }
              },
            ),
          ),

          const SizedBox(height: 14),

          // Chart Legends
          Wrap(
            spacing: 12,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: points.take(6).map((p) {
              final color = _getColorForIndex(points.indexOf(p));
              return Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: color,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '${p.label}: ${p.value.toStringAsFixed(p.value.truncateToDouble() == p.value ? 0 : 2)}',
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                      color: AppTheme.textSecondary,
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ],
      ),
    );
  }
}

Color _getColorForIndex(int idx) {
  const palette = [
    Color(0xFF0F766E), // Teal
    Color(0xFF0284C7), // Sky
    Color(0xFF059669), // Emerald
    Color(0xFFD97706), // Amber
    Color(0xFF7C3AED), // Violet
    Color(0xFFE11D48), // Rose
    Color(0xFF2563EB), // Blue
    Color(0xFF475569), // Slate
  ];
  return palette[idx % palette.length];
}

class _BarChartPainter extends CustomPainter {
  final List<GraphDataPoint> points;

  _BarChartPainter({required this.points});

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    final maxVal = points.map((p) => p.value).reduce(max);
    final effectiveMax = maxVal <= 0 ? 1.0 : maxVal;

    final paintAxis = Paint()
      ..color = const Color(0xFFE2E8F0)
      ..strokeWidth = 1.0;

    // Draw baseline
    final bottomY = size.height - 24;
    canvas.drawLine(Offset(0, bottomY), Offset(size.width, bottomY), paintAxis);

    final double availableWidth = size.width - 20;
    final double barSlotWidth = availableWidth / points.length;
    final double barWidth = min(barSlotWidth * 0.65, 36.0);

    final textPainter = TextPainter(textDirection: TextDirection.ltr);

    for (int i = 0; i < points.length; i++) {
      final p = points[i];
      final double normalized = (p.value / effectiveMax).clamp(0.0, 1.0);
      final double barHeight = normalized * (bottomY - 20);

      final double centerX = 10 + (i * barSlotWidth) + (barSlotWidth / 2);
      final double left = centerX - (barWidth / 2);
      final double top = bottomY - barHeight;

      final barColor = _getColorForIndex(i);

      final barRect = RRect.fromRectAndCorners(
        Rect.fromLTWH(left, top, barWidth, barHeight),
        topLeft: const Radius.circular(5),
        topRight: const Radius.circular(5),
      );

      final barPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            barColor,
            barColor.withValues(alpha: 0.75),
          ],
        ).createShader(Rect.fromLTWH(left, top, barWidth, barHeight));

      canvas.drawRRect(barRect, barPaint);

      // Value label on top of bar
      if (barHeight > 16) {
        final valText = p.value >= 1000
            ? '${(p.value / 1000).toStringAsFixed(1)}k'
            : p.value.toStringAsFixed(p.value.truncateToDouble() == p.value ? 0 : 1);

        textPainter.text = TextSpan(
          text: valText,
          style: const TextStyle(
            fontSize: 9,
            fontWeight: FontWeight.w700,
            color: AppTheme.textPrimary,
          ),
        );
        textPainter.layout();
        textPainter.paint(
          canvas,
          Offset(centerX - (textPainter.width / 2), top - 14),
        );
      }

      // X Label below baseline
      final labelText = p.label.length > 7 ? '${p.label.substring(0, 6)}…' : p.label;
      textPainter.text = TextSpan(
        text: labelText,
        style: const TextStyle(
          fontSize: 9,
          fontWeight: FontWeight.w500,
          color: AppTheme.textSecondary,
        ),
      );
      textPainter.layout();
      textPainter.paint(
        canvas,
        Offset(centerX - (textPainter.width / 2), bottomY + 6),
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class _LineChartPainter extends CustomPainter {
  final List<GraphDataPoint> points;

  _LineChartPainter({required this.points});

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    final maxVal = points.map((p) => p.value).reduce(max);
    final minVal = points.map((p) => p.value).reduce(min);
    final range = (maxVal - minVal) <= 0 ? 1.0 : (maxVal - minVal);

    final bottomY = size.height - 24;
    final topY = 20.0;
    final heightRange = bottomY - topY;

    final paintLine = Paint()
      ..color = AppTheme.primary
      ..strokeWidth = 2.5
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final paintDot = Paint()..color = AppTheme.primaryLight;
    final paintDotCenter = Paint()..color = Colors.white;

    final path = Path();
    final fillPath = Path();

    final stepX = (size.width - 40) / (points.length - 1 <= 0 ? 1 : points.length - 1);
    final pointOffsets = <Offset>[];

    for (int i = 0; i < points.length; i++) {
      final p = points[i];
      final double normalized = (p.value - minVal) / range;
      final double x = 20 + (i * stepX);
      final double y = bottomY - (normalized * heightRange);
      pointOffsets.add(Offset(x, y));

      if (i == 0) {
        path.moveTo(x, y);
        fillPath.moveTo(x, bottomY);
        fillPath.lineTo(x, y);
      } else {
        path.lineTo(x, y);
        fillPath.lineTo(x, y);
      }
    }

    fillPath.lineTo(pointOffsets.last.dx, bottomY);
    fillPath.close();

    // Fill Gradient
    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          AppTheme.primary.withValues(alpha: 0.25),
          AppTheme.primary.withValues(alpha: 0.0),
        ],
      ).createShader(Rect.fromLTRB(0, topY, size.width, bottomY))
      ..style = PaintingStyle.fill;

    canvas.drawPath(fillPath, fillPaint);
    canvas.drawPath(path, paintLine);

    // Draw dots
    for (final offset in pointOffsets) {
      canvas.drawCircle(offset, 4.5, paintDot);
      canvas.drawCircle(offset, 2.5, paintDotCenter);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class _PieChartPainter extends CustomPainter {
  final List<GraphDataPoint> points;
  final int? selectedIndex;

  _PieChartPainter({required this.points, this.selectedIndex});

  @override
  void paint(Canvas canvas, Size size) {
    if (points.isEmpty) return;

    final total = points.fold(0.0, (sum, p) => sum + p.value);
    if (total <= 0) return;

    final center = Offset(size.width / 2, size.height / 2);
    final radius = min(size.width / 2, size.height / 2) - 16;

    double startAngle = -pi / 2;

    for (int i = 0; i < points.length; i++) {
      final p = points[i];
      final sweepAngle = (p.value / total) * (2 * pi);

      final paint = Paint()
        ..color = _getColorForIndex(i)
        ..style = PaintingStyle.fill;

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        sweepAngle,
        true,
        paint,
      );

      startAngle += sweepAngle;
    }

    // Inner cutout for sleek modern donut look
    final holePaint = Paint()..color = Colors.white;
    canvas.drawCircle(center, radius * 0.52, holePaint);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}
