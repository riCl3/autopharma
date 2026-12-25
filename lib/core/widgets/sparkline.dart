import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import 'package:autopharma/core/theme/app_tokens.dart';
import 'package:autopharma/core/widgets/chart_animation.dart';

/// Axis-less mini trend line for KPI cells: one primary number, one
/// comparison, one visual. Drawn with [CustomPainter] — no chart chrome.
class Sparkline extends StatelessWidget {
  const Sparkline({
    super.key,
    required this.values,
    this.height = 34,
    this.color,
    this.showArea = true,
  });

  /// Series values (oldest first). Needs at least 2 points to draw.
  final List<double> values;
  final double height;
  final Color? color;
  final bool showArea;

  @override
  Widget build(BuildContext context) {
    if (values.length < 2) return SizedBox(height: height);
    final tokens = context.tokens;
    return SizedBox(
      height: height,
      width: double.infinity,
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: chartAnimationDuration,
        curve: chartAnimationCurve,
        builder: (context, progress, _) => CustomPaint(
          painter: _SparklinePainter(
            values: values,
            color: color ?? tokens.primary,
            showArea: showArea,
            progress: progress,
          ),
        ),
      ),
    );
  }
}

class _SparklinePainter extends CustomPainter {
  _SparklinePainter({
    required this.values,
    required this.color,
    required this.showArea,
    required this.progress,
  });

  final List<double> values;
  final Color color;
  final bool showArea;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final maxValue = values.reduce(math.max);
    final minValue = values.reduce(math.min);
    final range = (maxValue - minValue).abs() < 1e-9
        ? 1.0
        : maxValue - minValue;
    final pad = 2.0;
    final usableHeight = size.height - pad * 2;

    Offset pointAt(int i) {
      final x = values.length == 1
          ? size.width / 2
          : i / (values.length - 1) * size.width;
      final normalized = (values[i] - minValue) / range;
      final targetY = pad + (1 - normalized) * usableHeight;
      final y = size.height + (targetY - size.height) * progress;
      return Offset(x, y);
    }

    final path = Path();
    for (var i = 0; i < values.length; i++) {
      final p = pointAt(i);
      if (i == 0) {
        path.moveTo(p.dx, p.dy);
      } else {
        // Simple midpoint smoothing avoids angular template-chart look.
        final prev = pointAt(i - 1);
        final mid = Offset((prev.dx + p.dx) / 2, (prev.dy + p.dy) / 2);
        path.quadraticBezierTo(prev.dx, prev.dy, mid.dx, mid.dy);
        if (i == values.length - 1) path.lineTo(p.dx, p.dy);
      }
    }

    if (showArea) {
      final area = Path.from(path)
        ..lineTo(size.width, size.height)
        ..lineTo(0, size.height)
        ..close();
      final fillPaint = Paint()
        ..shader = ui.Gradient.linear(Offset(0, 0), Offset(0, size.height), [
          color.withValues(alpha: 0.16),
          color.withValues(alpha: 0.0),
        ]);
      canvas.drawPath(area, fillPaint);
    }

    final stroke = Paint()
      ..color = color
      ..strokeWidth = 1.8
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(path, stroke);

    final end = pointAt(values.length - 1);
    canvas.drawCircle(end, 2.6, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _SparklinePainter old) =>
      old.values != values ||
      old.color != color ||
      old.showArea != showArea ||
      old.progress != progress;
}
