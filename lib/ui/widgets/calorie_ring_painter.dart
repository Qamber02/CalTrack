import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../core/theme/tokens.dart';

/// Preferred ring diameter. Shrinks to fit narrow screens.
const double kRingDiameter = 240;

/// Arc thickness. Shared with the layout so the inner text area can be derived
/// from it rather than guessed.
const double kRingStrokeWidth = 18;

/// Padding between the ring's bounding box and the arc.
const double kRingInset = 24;

class CalorieRingPainter extends CustomPainter {
  CalorieRingPainter({
    required this.consumed,
    required this.target,
    required this.accentColor,
    required this.warningColor,
    required this.trackColor,
    required this.progress, // 0.0 to 1.0 animation
  });

  final double consumed;
  final double target;
  final Color accentColor;
  final Color warningColor;
  final Color trackColor;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - kRingInset) / 2;
    const strokeWidth = kRingStrokeWidth;

    // Track circle
    final trackPaint = Paint()
      ..color = trackColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;

    canvas.drawCircle(center, radius, trackPaint);

    if (target <= 0) return;

    final double ratio = (consumed / target).clamp(0.0, 2.0);
    const double startAngle = -math.pi / 2;
    const double totalSweep = 2 * math.pi;

    if (ratio <= 1.0) {
      // Normal target progress arc
      final double sweepAngle = totalSweep * ratio * progress;
      if (sweepAngle > 0) {
        final progressPaint = Paint()
          ..color = accentColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round;

        canvas.drawArc(
          Rect.fromCircle(center: center, radius: radius),
          startAngle,
          sweepAngle,
          false,
          progressPaint,
        );
      }
    } else {
      // Full target ring in accent color
      final fullTargetPaint = Paint()
        ..color = accentColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round;

      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle,
        totalSweep,
        false,
        fullTargetPaint,
      );

      // Over-target warning arc overlay
      final double excessRatio = ratio - 1.0;
      final double excessSweep = totalSweep * math.min(excessRatio, 1.0) * progress;

      if (excessSweep > 0) {
        final warningArcPaint = Paint()
          ..color = warningColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth + 2 // slightly thicker for emphasis
          ..strokeCap = StrokeCap.round;

        canvas.drawArc(
          Rect.fromCircle(center: center, radius: radius),
          startAngle,
          excessSweep,
          false,
          warningArcPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant CalorieRingPainter oldDelegate) {
    return oldDelegate.consumed != consumed ||
        oldDelegate.target != target ||
        oldDelegate.progress != progress ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.warningColor != warningColor ||
        oldDelegate.trackColor != trackColor;
  }
}

class HeroCalorieRing extends StatefulWidget {
  const HeroCalorieRing({
    super.key,
    required this.consumed,
    required this.target,
  });

  final double consumed;
  final double target;

  @override
  State<HeroCalorieRing> createState() => _HeroCalorieRingState();
}

class _HeroCalorieRingState extends State<HeroCalorieRing>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: Motion.normal,
      vsync: this,
    );
    _animation = CurvedAnimation(
      parent: _controller,
      curve: Motion.enter,
    );
    _controller.forward();
  }

  @override
  void didUpdateWidget(covariant HeroCalorieRing oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.consumed != widget.consumed || oldWidget.target != widget.target) {
      _controller.forward(from: 0.0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = context.text;
    final double remaining = widget.target - widget.consumed;
    final bool isOver = remaining < 0;

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        // Adapt to the available width so the ring shrinks on narrow phones
        // instead of forcing a fixed 240dp box.
        final double diameter = constraints.hasBoundedWidth
            ? constraints.maxWidth.clamp(180.0, kRingDiameter)
            : kRingDiameter;
        // The usable text area is the inner circle, inset by the stroke. Using
        // the full diameter is what let long labels render over the arc.
        final double innerWidth =
            diameter - (kRingStrokeWidth * 2) - kRingInset - Space.lg;

        return Semantics(
          label: isOver
              ? '${widget.consumed.round()} of ${widget.target.round()} '
                  'calories, ${remaining.abs().round()} over target'
              : '${widget.consumed.round()} of ${widget.target.round()} '
                  'calories, ${remaining.round()} remaining',
          child: AnimatedBuilder(
            animation: _animation,
            builder: (BuildContext context, Widget? child) {
              return SizedBox(
                width: diameter,
                height: diameter,
                child: Stack(
                  alignment: Alignment.center,
                  children: <Widget>[
                    CustomPaint(
                      size: Size.square(diameter),
                      painter: CalorieRingPainter(
                        consumed: widget.consumed,
                        target: widget.target,
                        accentColor: colors.accent,
                        warningColor: colors.danger,
                        trackColor: colors.border,
                        progress:
                            context.reduceMotion ? 1.0 : _animation.value,
                      ),
                    ),
                    // Bounded so the numeral and pill scale down rather than
                    // spilling across the stroke at large text sizes.
                    SizedBox(
                      width: innerWidth,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              widget.consumed.round().toString(),
                              maxLines: 1,
                              style: textTheme.displayLarge?.copyWith(
                                color: isOver
                                    ? colors.danger
                                    : colors.textPrimary,
                              ),
                            ),
                          ),
                          const SizedBox(height: Space.xxs),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'of ${widget.target.round()} kcal',
                              maxLines: 1,
                              style: textTheme.bodyMedium?.copyWith(
                                color: colors.textSecondary,
                              ),
                            ),
                          ),
                          const SizedBox(height: Space.xs),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: Space.sm,
                                vertical: Space.xxs,
                              ),
                              decoration: BoxDecoration(
                                color: isOver
                                    ? colors.danger.withValues(alpha: 0.15)
                                    : colors.accentSoft,
                                borderRadius:
                                    BorderRadius.circular(Radii.pill),
                              ),
                              child: Text(
                                isOver
                                    ? '${remaining.abs().round()} kcal over'
                                    : '${remaining.round()} kcal left',
                                maxLines: 1,
                                style: textTheme.labelSmall?.copyWith(
                                  color:
                                      isOver ? colors.danger : colors.accent,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }
}
