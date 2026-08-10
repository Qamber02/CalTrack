import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';

import '../../ai/ai_client.dart';
import '../../core/theme/tokens.dart';

/// The staged analysis view.
///
/// Stages advance on real pipeline progress reported by `onStageChange`, not on
/// a timer — a fake progress animation that finishes before the request does is
/// exactly the kind of dishonesty this app is built to avoid.
class AnalyzingView extends StatelessWidget {
  const AnalyzingView({
    super.key,
    required this.stage,
    required this.onCancel,
    this.imageFile,
    this.providerName,
    this.isFallback = false,
  });

  final String stage;
  final VoidCallback onCancel;
  final File? imageFile;

  /// Provider currently handling the request.
  final String? providerName;

  /// True when the preferred provider failed and this is a retry elsewhere.
  final bool isFallback;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;
    final bool reduceMotion = context.reduceMotion;

    // -1 for pre-request work (compression), which precedes the named stages.
    final int currentIndex = kScanStages.indexOf(stage);

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        if (imageFile != null) ...<Widget>[
          Image.file(imageFile!, fit: BoxFit.cover),
          BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
            child: ColoredBox(color: colors.bg.withValues(alpha: 0.82)),
          ),
        ] else
          ColoredBox(color: colors.bg),

        SafeArea(
          // Scrollable: at large text scales this content exceeds a short
          // screen, and a centred Column would hard-overflow.
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(Space.xl),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: MediaQuery.sizeOf(context).height -
                    MediaQuery.viewPaddingOf(context).vertical -
                    Space.xl * 2,
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.all(Space.xl),
                    decoration: BoxDecoration(
                      color: colors.surface.withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(Radii.xxl),
                      border: Border.all(color: colors.border),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: <Widget>[
                            // Every animation needs a static fallback under
                            // "reduce motion".
                            if (reduceMotion)
                              Icon(
                                Icons.auto_awesome_rounded,
                                color: colors.accent,
                                size: 32,
                              )
                            else
                              Icon(
                                Icons.auto_awesome_rounded,
                                color: colors.accent,
                                size: 32,
                              )
                                  .animate(
                                    onPlay: (AnimationController c) =>
                                        c.repeat(reverse: true),
                                  )
                                  .scaleXY(
                                    begin: 0.92,
                                    end: 1.08,
                                    duration: Motion.slow,
                                  ),
                            const SizedBox(width: Space.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: <Widget>[
                                  Text(
                                    'Analysing your meal',
                                    style: textTheme.titleLarge,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (providerName != null)
                                    Text(
                                      isFallback
                                          ? 'Retrying with $providerName'
                                          : 'Using $providerName',
                                      style: textTheme.bodySmall,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: Space.xl),
                        for (int i = 0; i < kScanStages.length; i++) ...<Widget>[
                          if (i > 0) const SizedBox(height: Space.md),
                          _StageRow(
                            label: kScanStages[i],
                            isDone: currentIndex > i,
                            isActive: currentIndex == i,
                          ),
                        ],
                        if (currentIndex < 0) ...<Widget>[
                          const SizedBox(height: Space.md),
                          Text(stage, style: textTheme.bodySmall),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: Space.xl),
                  OutlinedButton.icon(
                    onPressed: onCancel,
                    icon: const Icon(Icons.close_rounded),
                    label: const Text('Cancel scan'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _StageRow extends StatelessWidget {
  const _StageRow({
    required this.label,
    required this.isDone,
    required this.isActive,
  });

  final String label;
  final bool isDone;
  final bool isActive;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;

    final Color color = isDone
        ? colors.success
        : isActive
            ? colors.accent
            : colors.textTertiary;

    return Row(
      children: <Widget>[
        SizedBox(
          width: 20,
          height: 20,
          child: isDone
              ? Icon(Icons.check_circle_rounded, size: 20, color: color)
              : isActive
                  ? CircularProgressIndicator(strokeWidth: 2, color: color)
                  : Icon(Icons.circle_outlined, size: 20, color: color),
        ),
        const SizedBox(width: Space.md),
        Expanded(
          child: Text(
            label,
            style: (isActive ? textTheme.labelLarge : textTheme.bodyMedium)
                ?.copyWith(color: isDone || isActive ? color : colors.textTertiary),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}
