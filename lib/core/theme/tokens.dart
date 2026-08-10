import 'package:flutter/material.dart';
export 'app_theme.dart';

/// Design tokens for calTracker.
///
/// One accent, earned: the canvas is near-neutral so the single accent colour
/// can be spent on exactly two things — the scan action and today's progress.
/// Macro hues are semantic and fixed: protein is the same colour in the ring,
/// the bar and the chart, on every screen, in both themes.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.bg,
    required this.surface,
    required this.surfaceElevated,
    required this.border,
    required this.textPrimary,
    required this.textSecondary,
    required this.textTertiary,
    required this.accent,
    required this.onAccent,
    required this.accentSoft,
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.fiber,
    required this.water,
    required this.weight,
    required this.danger,
    required this.warning,
    required this.success,
    required this.scrim,
  });

  final Color bg;
  final Color surface;
  final Color surfaceElevated;
  final Color border;

  final Color textPrimary;
  final Color textSecondary;
  final Color textTertiary;

  /// Reserved for the scan action and the calorie ring. Nothing else.
  final Color accent;
  final Color onAccent;
  final Color accentSoft;

  // Macro hues — semantic, never reused for decoration.
  final Color protein;
  final Color carbs;
  final Color fat;
  final Color fiber;

  final Color water;
  final Color weight;

  final Color danger;
  final Color warning;
  final Color success;

  final Color scrim;

  static const AppColors dark = AppColors(
    bg: Color(0xFF0B0D0C),
    surface: Color(0xFF141817),
    surfaceElevated: Color(0xFF1C2120),
    border: Color(0xFF272D2B),
    textPrimary: Color(0xFFF3F6F4),
    textSecondary: Color(0xFF9AA5A0),
    textTertiary: Color(0xFF697470),
    accent: Color(0xFFC8F24E),
    onAccent: Color(0xFF12180A),
    accentSoft: Color(0xFF2A3315),
    protein: Color(0xFFF4636B),
    carbs: Color(0xFF4EA3FF),
    fat: Color(0xFFFFB627),
    fiber: Color(0xFF8B7BE8),
    water: Color(0xFF38BDF8),
    weight: Color(0xFFA78BFA),
    danger: Color(0xFFFF6B6B),
    warning: Color(0xFFFFB627),
    success: Color(0xFF5DD39E),
    scrim: Color(0xCC000000),
  );

  static const AppColors light = AppColors(
    bg: Color(0xFFF2F4F1),
    surface: Color(0xFFFFFFFF),
    // Must differ from [surface], or every "elevated" card is indistinguishable
    // from a plain one and the light theme reads completely flat.
    surfaceElevated: Color(0xFFFAFBF8),
    border: Color(0xFFE0E5E1),
    textPrimary: Color(0xFF0F1413),
    textSecondary: Color(0xFF5B6661),
    textTertiary: Color(0xFF8A948F),
    // Deeper lime on light so text and strokes still clear 4.5:1.
    accent: Color(0xFF7FA80B),
    onAccent: Color(0xFFFFFFFF),
    accentSoft: Color(0xFFEFF8D4),
    protein: Color(0xFFD9303C),
    carbs: Color(0xFF1B72D4),
    fat: Color(0xFFB77400),
    fiber: Color(0xFF6152C4),
    water: Color(0xFF0284C7),
    weight: Color(0xFF7C3AED),
    danger: Color(0xFFD92D20),
    warning: Color(0xFFB54708),
    success: Color(0xFF067647),
    scrim: Color(0x99000000),
  );

  /// Colour for a macro by name, so charts and bars cannot drift apart.
  Color macro(MacroKind kind) => switch (kind) {
        MacroKind.protein => protein,
        MacroKind.carbs => carbs,
        MacroKind.fat => fat,
        MacroKind.fiber => fiber,
      };

  @override
  AppColors copyWith({
    Color? bg,
    Color? surface,
    Color? surfaceElevated,
    Color? border,
    Color? textPrimary,
    Color? textSecondary,
    Color? textTertiary,
    Color? accent,
    Color? onAccent,
    Color? accentSoft,
    Color? protein,
    Color? carbs,
    Color? fat,
    Color? fiber,
    Color? water,
    Color? weight,
    Color? danger,
    Color? warning,
    Color? success,
    Color? scrim,
  }) {
    return AppColors(
      bg: bg ?? this.bg,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      border: border ?? this.border,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      textTertiary: textTertiary ?? this.textTertiary,
      accent: accent ?? this.accent,
      onAccent: onAccent ?? this.onAccent,
      accentSoft: accentSoft ?? this.accentSoft,
      protein: protein ?? this.protein,
      carbs: carbs ?? this.carbs,
      fat: fat ?? this.fat,
      fiber: fiber ?? this.fiber,
      water: water ?? this.water,
      weight: weight ?? this.weight,
      danger: danger ?? this.danger,
      warning: warning ?? this.warning,
      success: success ?? this.success,
      scrim: scrim ?? this.scrim,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    Color mix(Color a, Color b) => Color.lerp(a, b, t) ?? a;
    return AppColors(
      bg: mix(bg, other.bg),
      surface: mix(surface, other.surface),
      surfaceElevated: mix(surfaceElevated, other.surfaceElevated),
      border: mix(border, other.border),
      textPrimary: mix(textPrimary, other.textPrimary),
      textSecondary: mix(textSecondary, other.textSecondary),
      textTertiary: mix(textTertiary, other.textTertiary),
      accent: mix(accent, other.accent),
      onAccent: mix(onAccent, other.onAccent),
      accentSoft: mix(accentSoft, other.accentSoft),
      protein: mix(protein, other.protein),
      carbs: mix(carbs, other.carbs),
      fat: mix(fat, other.fat),
      fiber: mix(fiber, other.fiber),
      water: mix(water, other.water),
      weight: mix(weight, other.weight),
      danger: mix(danger, other.danger),
      warning: mix(warning, other.warning),
      success: mix(success, other.success),
      scrim: mix(scrim, other.scrim),
    );
  }
}

enum MacroKind { protein, carbs, fat, fiber }

extension MacroKindLabel on MacroKind {
  String get label => switch (this) {
        MacroKind.protein => 'Protein',
        MacroKind.carbs => 'Carbs',
        MacroKind.fat => 'Fat',
        MacroKind.fiber => 'Fiber',
      };

  String get shortLabel => switch (this) {
        MacroKind.protein => 'P',
        MacroKind.carbs => 'C',
        MacroKind.fat => 'F',
        MacroKind.fiber => 'Fb',
      };
}

/// 4pt spacing scale. Using named steps keeps padding consistent across
/// screens without every widget inventing its own numbers.
abstract final class Space {
  static const double xxs = 2;
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 24;
  static const double xxxl = 32;
  static const double huge = 48;
}

abstract final class Radii {
  static const double sm = 8;
  static const double md = 12;
  static const double lg = 16;
  static const double xl = 20;
  static const double xxl = 28;
  static const double pill = 999;
}

abstract final class Motion {
  static const Duration instant = Duration(milliseconds: 120);
  static const Duration fast = Duration(milliseconds: 220);
  static const Duration normal = Duration(milliseconds: 340);
  static const Duration slow = Duration(milliseconds: 560);

  static const Curve enter = Curves.easeOutCubic;
  static const Curve exit = Curves.easeInCubic;
  static const Curve spring = Curves.easeOutBack;
}

/// Minimum interactive target. Anything tappable must meet this.
const double kMinTapTarget = 48;
