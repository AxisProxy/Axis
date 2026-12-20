import 'dart:math' as math;
import 'package:material_ui/material_ui.dart';

/// Compact live sparkline showing rolling download/upload throughput samples.
class AxisTrafficSparkline extends StatelessWidget {
  final List<int> downSamples;
  final List<int> upSamples;
  final bool isConnected;
  final double height;

  const AxisTrafficSparkline({
    super.key,
    required this.downSamples,
    required this.upSamples,
    required this.isConnected,
    this.height = 36,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return RepaintBoundary(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _TrafficSparklinePainter(
            downSamples: downSamples,
            upSamples: upSamples,
            isConnected: isConnected,
            downColor: cs.primary,
            upColor: cs.tertiary,
            baselineColor: cs.outlineVariant,
          ),
        ),
      ),
    );
  }
}

class _TrafficSparklinePainter extends CustomPainter {
  final List<int> downSamples;
  final List<int> upSamples;
  final bool isConnected;
  final Color downColor;
  final Color upColor;
  final Color baselineColor;

  _TrafficSparklinePainter({
    required this.downSamples,
    required this.upSamples,
    required this.isConnected,
    required this.downColor,
    required this.upColor,
    required this.baselineColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0) return;

    final baseY = size.height - 2;
    final baselinePaint = Paint()
      ..color = baselineColor.withValues(alpha: 0.65)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    int maxSample = 0;
    for (final v in downSamples) {
      if (v > maxSample) maxSample = v;
    }
    for (final v in upSamples) {
      if (v > maxSample) maxSample = v;
    }

    if (!isConnected || maxSample <= 0 || (downSamples.isEmpty && upSamples.isEmpty)) {
      canvas.drawLine(Offset(0, baseY), Offset(size.width, baseY), baselinePaint);
      return;
    }

    canvas.drawLine(
      Offset(0, baseY),
      Offset(size.width, baseY),
      baselinePaint..color = baselineColor.withValues(alpha: 0.35),
    );

    final effectiveMax = maxSample.toDouble();
    final drawableHeight = math.max(1.0, size.height - 6.0);

    _drawSeries(
      canvas: canvas,
      size: size,
      samples: downSamples,
      maxValue: effectiveMax,
      baseY: baseY,
      drawableHeight: drawableHeight,
      strokeColor: downColor,
      strokeWidth: 2.0,
      fill: true,
    );

    _drawSeries(
      canvas: canvas,
      size: size,
      samples: upSamples,
      maxValue: effectiveMax,
      baseY: baseY,
      drawableHeight: drawableHeight,
      strokeColor: upColor,
      strokeWidth: 1.4,
      fill: false,
    );
  }

  void _drawSeries({
    required Canvas canvas,
    required Size size,
    required List<int> samples,
    required double maxValue,
    required double baseY,
    required double drawableHeight,
    required Color strokeColor,
    required double strokeWidth,
    required bool fill,
  }) {
    if (samples.isEmpty) return;

    final points = <Offset>[];
    if (samples.length == 1) {
      final y = baseY - (samples.first.clamp(0, maxValue) / maxValue) * drawableHeight;
      points.add(Offset(0, y));
      points.add(Offset(size.width, y));
    } else {
      final stepX = size.width / (samples.length - 1);
      for (var i = 0; i < samples.length; i++) {
        final v = math.max(0, samples[i]).toDouble();
        final y = baseY - (v / maxValue).clamp(0.0, 1.0) * drawableHeight;
        points.add(Offset(i * stepX, y));
      }
    }

    final linePath = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 0; i < points.length - 1; i++) {
      final p0 = points[i];
      final p1 = points[i + 1];
      final midX = (p0.dx + p1.dx) / 2;
      linePath.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }

    if (fill) {
      final fillPath = Path.from(linePath)
        ..lineTo(points.last.dx, baseY)
        ..lineTo(points.first.dx, baseY)
        ..close();

      final fillPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            strokeColor.withValues(alpha: 0.26),
            strokeColor.withValues(alpha: 0.02),
          ],
        ).createShader(Rect.fromLTWH(0, 0, size.width, size.height))
        ..style = PaintingStyle.fill;

      canvas.drawPath(fillPath, fillPaint);
    }

    final strokePaint = Paint()
      ..color = strokeColor
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;

    canvas.drawPath(linePath, strokePaint);
  }

  @override
  bool shouldRepaint(covariant _TrafficSparklinePainter oldDelegate) {
    if (oldDelegate.isConnected != isConnected ||
        oldDelegate.downColor != downColor ||
        oldDelegate.upColor != upColor ||
        oldDelegate.baselineColor != baselineColor ||
        oldDelegate.downSamples.length != downSamples.length ||
        oldDelegate.upSamples.length != upSamples.length) {
      return true;
    }
    for (var i = 0; i < downSamples.length; i++) {
      if (oldDelegate.downSamples[i] != downSamples[i]) return true;
    }
    for (var i = 0; i < upSamples.length; i++) {
      if (oldDelegate.upSamples[i] != upSamples[i]) return true;
    }
    return false;
  }
}
