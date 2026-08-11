import 'package:flutter/material.dart';
import '../../core/theme/tokens.dart';

/// A pulsing skeleton box for loading states.
class SkeletonBox extends StatefulWidget {
  const SkeletonBox({
    super.key,
    required this.width,
    required this.height,
    this.borderRadius,
  });

  final double width;
  final double height;
  final BorderRadius? borderRadius;

  @override
  State<SkeletonBox> createState() => _SkeletonBoxState();
}

class _SkeletonBoxState extends State<SkeletonBox>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _animation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    )..repeat(reverse: true);

    _animation = Tween<double>(begin: 0.35, end: 0.85).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeInOut),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return FadeTransition(
      opacity: _animation,
      child: Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: colors.border,
          borderRadius: widget.borderRadius ?? BorderRadius.circular(Radii.sm),
        ),
      ),
    );
  }
}

/// Skeleton line of text placeholder.
class SkeletonText extends StatelessWidget {
  const SkeletonText({
    super.key,
    required this.width,
    this.height = 14,
  });

  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    return SkeletonBox(
      width: width,
      height: height,
      borderRadius: BorderRadius.circular(Radii.sm),
    );
  }
}

/// A card skeleton simulating a list row or slot item.
class SkeletonCard extends StatelessWidget {
  const SkeletonCard({
    super.key,
    this.height = 56,
    this.padding = const EdgeInsets.all(Space.lg),
  });

  final double height;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    return Container(
      height: height,
      padding: padding,
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(Radii.lg),
        border: Border.all(color: colors.border.withAlpha(128)),
      ),
      child: const Row(
        children: <Widget>[
          SkeletonBox(width: 32, height: 32),
          SizedBox(width: Space.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                SkeletonText(width: 120, height: 14),
                SizedBox(height: Space.xs),
                SkeletonText(width: 70, height: 10),
              ],
            ),
          ),
          SkeletonText(width: 50, height: 16),
        ],
      ),
    );
  }
}
