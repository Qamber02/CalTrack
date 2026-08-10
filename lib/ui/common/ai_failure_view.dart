import 'package:flutter/material.dart';
import '../../ai/errors.dart';
import '../../core/theme/tokens.dart';

class AiFailureView extends StatelessWidget {
  const AiFailureView({
    super.key,
    required this.failure,
    required this.onPrimaryAction,
    required this.onSecondaryAction,
  });

  final AiFailure failure;
  final VoidCallback onPrimaryAction;
  final VoidCallback onSecondaryAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final textTheme = context.text;

    final IconData icon = switch (failure.kind) {
      AiFailureKind.noNetwork => Icons.wifi_off_rounded,
      // A timeout is a slow server, not a lost connection — don't show wifi-off.
      AiFailureKind.timeout => Icons.timer_off_rounded,
      AiFailureKind.missingApiKey || AiFailureKind.invalidApiKey => Icons.key_off_rounded,
      AiFailureKind.rateLimited => Icons.hourglass_top_rounded,
      AiFailureKind.imageTooBlurry => Icons.blur_on_rounded,
      AiFailureKind.imageEmpty || AiFailureKind.unidentifiableFood => Icons.help_outline_rounded,
      _ => Icons.error_outline_rounded,
    };

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(Space.xl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(Space.md),
              decoration: BoxDecoration(
                color: colors.danger.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: colors.danger, size: 36),
            ),
            const SizedBox(height: Space.lg),
            Text(
              failure.title,
              style: textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: Space.sm),
            Text(
              failure.message,
              style: textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            if (failure.detail != null && failure.detail!.isNotEmpty) ...[
              const SizedBox(height: Space.sm),
              Text(
                failure.redact(),
                style: textTheme.bodySmall?.copyWith(
                  fontFamily: 'monospace',
                  color: colors.textTertiary,
                ),
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: Space.xl),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: onSecondaryAction,
                    child: Text(failure.secondaryAction),
                  ),
                ),
                const SizedBox(width: Space.md),
                Expanded(
                  child: FilledButton(
                    onPressed: onPrimaryAction,
                    child: Text(failure.primaryAction),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
