import 'package:flutter/material.dart';

import '../../core/theme/tokens.dart';
import '../../data/models/nutrition.dart';
import '../../data/models/scan_result.dart';
import '../widgets/app_widgets.dart';

/// Portion editor for a scan result.
///
/// The AI's original value stays visible beside every correction — that diff is
/// what reveals model drift over time and keeps the estimate honest.
class ScanEditorSheet extends StatefulWidget {
  const ScanEditorSheet({
    super.key,
    required this.initialResult,
    required this.onSaveToDiary,
  });

  final ScanResult initialResult;
  final void Function(ScanResult finalResult, MealSlot selectedSlot)
      onSaveToDiary;

  @override
  State<ScanEditorSheet> createState() => _ScanEditorSheetState();
}

class _ScanEditorSheetState extends State<ScanEditorSheet> {
  late List<DetectedFood> _foods;
  late MealSlot _selectedSlot;

  /// The untouched AI estimate for each item, keyed by identity at open time.
  /// Used to render the struck-through "was" value.
  late List<DetectedFood> _original;

  final Map<int, TextEditingController> _nameControllers =
      <int, TextEditingController>{};

  @override
  void initState() {
    super.initState();
    _foods = List<DetectedFood>.from(widget.initialResult.foods);
    _original = List<DetectedFood>.from(widget.initialResult.foods);
    _selectedSlot = MealSlotX.forHour(DateTime.now().hour);
  }

  @override
  void dispose() {
    for (final TextEditingController c in _nameControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _nameController(int index) {
    return _nameControllers.putIfAbsent(
      index,
      () => TextEditingController(text: _foods[index].name),
    );
  }

  ScanResult get _currentResult =>
      widget.initialResult.copyWith(foods: _foods).recomputed();

  void _updateFoodGrams(int index, double newGrams) {
    setState(() => _foods[index] = _foods[index].withGrams(newGrams));
  }

  void _deleteFood(int index) {
    setState(() {
      _foods.removeAt(index);
      if (index < _original.length) _original.removeAt(index);
      // Controllers are keyed by index, so drop them all and let them rebuild
      // rather than leaving stale text attached to shifted rows.
      for (final TextEditingController c in _nameControllers.values) {
        c.dispose();
      }
      _nameControllers.clear();
    });
  }

  void _addNewItem() {
    setState(() {
      const DetectedFood blank = DetectedFood(
        name: 'Custom food',
        estimatedGrams: 100,
        nutrition: Nutrition(calories: 0, proteinG: 0, carbsG: 0, fatG: 0),
        // Manually added, so not an AI estimate.
        confidence: 1.0,
        wasAdjusted: true,
      );
      _foods.add(blank);
      _original.add(blank);
    });
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;
    final ScanResult currentResult = _currentResult;

    return DraggableScrollableSheet(
      initialChildSize: 0.9,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      expand: false,
      builder: (BuildContext context, ScrollController scrollController) {
        // A plain Column, not a Scaffold: an inner Scaffold painted square
        // corners straight through the sheet's rounded shape.
        return Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.fromLTRB(
                Space.lg,
                Space.sm,
                Space.sm,
                Space.sm,
              ),
              child: Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      'Edit portions',
                      style: textTheme.titleLarge,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.add_rounded),
                    tooltip: 'Add item',
                    onPressed: _addNewItem,
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: colors.border),
            Expanded(
              child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.all(Space.lg),
                children: <Widget>[
                  const SectionHeader(label: 'Meal'),
                  // A wrapping chip row: SegmentedButton neither wraps nor
                  // scrolls, and four labels plus the selection check exceed
                  // the available width on a standard phone.
                  Wrap(
                    spacing: Space.sm,
                    runSpacing: Space.sm,
                    children: <Widget>[
                      for (final MealSlot slot in MealSlot.values)
                        ChoiceChip(
                          label: Text(slot.label),
                          selected: _selectedSlot == slot,
                          onSelected: (bool _) =>
                              setState(() => _selectedSlot = slot),
                        ),
                    ],
                  ),
                  const SizedBox(height: Space.lg),
                  const SectionHeader(label: 'Items and portions'),
                  if (_foods.isEmpty)
                    const EmptyState(
                      icon: Icons.add_circle_outline_rounded,
                      message: 'No items left. Tap + to add one.',
                      compact: true,
                    )
                  else
                    for (int i = 0; i < _foods.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: Space.md),
                        child: _FoodEditorCard(
                          food: _foods[i],
                          original: i < _original.length ? _original[i] : null,
                          nameController: _nameController(i),
                          onNameChanged: (String value) {
                            _foods[i] = _foods[i].copyWith(name: value);
                          },
                          onGramsChanged: (double grams) =>
                              _updateFoodGrams(i, grams),
                          onDelete: () => _deleteFood(i),
                        ),
                      ),
                  const SizedBox(height: Space.md),
                  AppCard(
                    elevated: true,
                    child: StatRow(
                      label: 'Updated total',
                      caption: 'P ${currentResult.total.proteinG.round()}g · '
                          'C ${currentResult.total.carbsG.round()}g · '
                          'F ${currentResult.total.fatG.round()}g',
                      value: '${currentResult.total.calories.round()} kcal',
                      valueStyle: textTheme.headlineSmall,
                      valueColor: colors.accent,
                    ),
                  ),
                  const SizedBox(height: Space.md),
                  const EstimateDisclaimer(),
                ],
              ),
            ),
            Container(
              padding: EdgeInsets.fromLTRB(
                Space.lg,
                Space.md,
                Space.lg,
                Space.md + MediaQuery.viewPaddingOf(context).bottom,
              ),
              decoration: BoxDecoration(
                color: colors.surface,
                border: Border(top: BorderSide(color: colors.border)),
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _foods.isEmpty
                      ? null
                      : () {
                          Navigator.pop(context);
                          widget.onSaveToDiary(_currentResult, _selectedSlot);
                        },
                  icon: const Icon(Icons.check_rounded, size: 18),
                  label: Text('Save to ${_selectedSlot.label}'),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _FoodEditorCard extends StatelessWidget {
  const _FoodEditorCard({
    required this.food,
    required this.original,
    required this.nameController,
    required this.onNameChanged,
    required this.onGramsChanged,
    required this.onDelete,
  });

  final DetectedFood food;
  final DetectedFood? original;
  final TextEditingController nameController;
  final ValueChanged<String> onNameChanged;
  final ValueChanged<double> onGramsChanged;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;

    final bool gramsChanged = original != null &&
        (original!.estimatedGrams - food.estimatedGrams).abs() > 0.5;

    return AppCard(
      elevated: true,
      padding: const EdgeInsets.all(Space.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: TextField(
                  controller: nameController,
                  decoration: const InputDecoration(
                    labelText: 'Food name',
                    isDense: true,
                  ),
                  onChanged: onNameChanged,
                ),
              ),
              const SizedBox(width: Space.xs),
              IconButton(
                icon: Icon(Icons.delete_outline_rounded, color: colors.danger),
                tooltip: 'Remove ${food.name}',
                onPressed: onDelete,
              ),
            ],
          ),
          const SizedBox(height: Space.md),
          Row(
            children: <Widget>[
              Expanded(
                child: Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: Space.xs,
                  children: <Widget>[
                    Text(
                      '${food.estimatedGrams.round()}g',
                      style: textTheme.labelMedium,
                    ),
                    // The AI's original figure, struck through beside the
                    // correction.
                    if (gramsChanged)
                      Text(
                        '${original!.estimatedGrams.round()}g',
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.textTertiary,
                          decoration: TextDecoration.lineThrough,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: Space.sm),
              Text(
                '${food.nutrition.calories.round()} kcal',
                style: textTheme.labelLarge?.copyWith(color: colors.accent),
                maxLines: 1,
              ),
            ],
          ),
          Slider(
            value: food.estimatedGrams.clamp(10.0, 1000.0),
            min: 10,
            max: 1000,
            divisions: 198,
            label: '${food.estimatedGrams.round()}g',
            onChanged: onGramsChanged,
          ),
          if (original != null)
            Padding(
              padding: const EdgeInsets.only(bottom: Space.xs),
              child: Row(
                children: <Widget>[
                  Text('Quick set: ', style: textTheme.bodySmall),
                  for (final double mult in <double>[0.5, 1.0, 1.5, 2.0]) ...<Widget>[
                    InkWell(
                      onTap: () => onGramsChanged(
                        (original!.estimatedGrams * mult).clamp(10.0, 1000.0),
                      ),
                      borderRadius: BorderRadius.circular(Radii.pill),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: Space.xs + 2,
                          vertical: 2,
                        ),
                        margin: const EdgeInsets.only(right: Space.xs),
                        decoration: BoxDecoration(
                          color: (food.estimatedGrams -
                                      (original!.estimatedGrams * mult))
                                  .abs() <
                              2.0
                              ? colors.accentSoft
                              : colors.surfaceElevated,
                          borderRadius: BorderRadius.circular(Radii.pill),
                          border: Border.all(color: colors.border),
                        ),
                        child: Text(
                          '${mult}x',
                          style: textTheme.bodySmall?.copyWith(
                            color: (food.estimatedGrams -
                                        (original!.estimatedGrams * mult))
                                    .abs() <
                                2.0
                                ? colors.accent
                                : colors.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          Wrap(
            spacing: Space.md,
            runSpacing: Space.xs,
            children: <Widget>[
              _MacroLabel(
                kind: MacroKind.protein,
                grams: food.nutrition.proteinG,
              ),
              _MacroLabel(kind: MacroKind.carbs, grams: food.nutrition.carbsG),
              _MacroLabel(kind: MacroKind.fat, grams: food.nutrition.fatG),
            ],
          ),
        ],
      ),
    );
  }
}

class _MacroLabel extends StatelessWidget {
  const _MacroLabel({required this.kind, required this.grams});

  final MacroKind kind;
  final double grams;

  @override
  Widget build(BuildContext context) {
    return Text(
      '${kind.shortLabel} ${grams.round()}g',
      style: context.text.bodySmall?.copyWith(color: context.colors.macro(kind)),
    );
  }
}
