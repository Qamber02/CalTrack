import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens.dart';
import '../../data/models/log_entries.dart';
import '../../data/models/nutrition.dart';
import '../../providers/providers.dart';
import '../widgets/app_widgets.dart';
import '../widgets/skeleton_loader.dart';

/// Modal sheet for searching and adding foods from the Food Library.
class FoodLibrarySheet extends ConsumerStatefulWidget {
  const FoodLibrarySheet({super.key, required this.slot});

  final MealSlot slot;

  static Future<void> show(BuildContext context, MealSlot slot) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (BuildContext context) => FoodLibrarySheet(slot: slot),
    );
  }

  @override
  ConsumerState<FoodLibrarySheet> createState() => _FoodLibrarySheetState();
}

class _FoodLibrarySheetState extends ConsumerState<FoodLibrarySheet> {
  final TextEditingController _searchController = TextEditingController();
  Timer? _debounceTimer;

  @override
  void dispose() {
    _debounceTimer?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 250), () {
      if (mounted) {
        ref.read(foodLibraryProvider.notifier).search(query);
      }
    });
  }

  void _showAddCustomItemDialog() {
    final TextEditingController nameCtrl = TextEditingController();
    final TextEditingController calCtrl = TextEditingController();
    final TextEditingController protCtrl = TextEditingController();
    final TextEditingController carbCtrl = TextEditingController();
    final TextEditingController fatCtrl = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: const Text('Add Custom Food (per 100g)'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Food Name'),
                ),
                const SizedBox(height: Space.xs),
                TextField(
                  controller: calCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Calories (kcal)'),
                ),
                const SizedBox(height: Space.xs),
                TextField(
                  controller: protCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Protein (g)'),
                ),
                const SizedBox(height: Space.xs),
                TextField(
                  controller: carbCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Carbs (g)'),
                ),
                const SizedBox(height: Space.xs),
                TextField(
                  controller: fatCtrl,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(labelText: 'Fat (g)'),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final String name = nameCtrl.text.trim();
                final double? cal = double.tryParse(calCtrl.text.trim());
                final double? p = double.tryParse(protCtrl.text.trim());
                final double? c = double.tryParse(carbCtrl.text.trim());
                final double? f = double.tryParse(fatCtrl.text.trim());

                if (name.isNotEmpty && cal != null) {
                  final FoodItem item = FoodItem(
                    name: name,
                    per100g: Nutrition(
                      calories: cal,
                      proteinG: p ?? 0,
                      carbsG: c ?? 0,
                      fatG: f ?? 0,
                    ),
                    isCustom: true,
                    lastUsedAt: DateTime.now(),
                  );
                  ref.read(foodLibraryProvider.notifier).addFoodItem(item);
                  Navigator.pop(context);
                }
              },
              child: const Text('Save to Library'),
            ),
          ],
        );
      },
    );
  }

  void _logFoodItem(FoodItem item) {
    final TextEditingController gramsCtrl =
        TextEditingController(text: '100');

    showDialog<void>(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          title: Text('Log ${item.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                'Per 100g: ${item.per100g.calories.round()} kcal · P ${item.per100g.proteinG.round()}g · C ${item.per100g.carbsG.round()}g · F ${item.per100g.fatG.round()}g',
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: Space.md),
              TextField(
                controller: gramsCtrl,
                keyboardType: TextInputType.number,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: 'Serving size (grams)',
                  suffixText: 'g',
                ),
              ),
            ],
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () {
                final double? grams = double.tryParse(gramsCtrl.text.trim());
                if (grams != null && grams > 0) {
                  final double factor = grams / 100.0;
                  final Nutrition scaled = Nutrition(
                    calories: item.per100g.calories * factor,
                    proteinG: item.per100g.proteinG * factor,
                    carbsG: item.per100g.carbsG * factor,
                    fatG: item.per100g.fatG * factor,
                  );

                  ref.read(dailyEntriesProvider.notifier).addFoodEntry(
                        slot: widget.slot,
                        name: item.name,
                        grams: grams,
                        nutrition: scaled,
                      );

                  // Update last used timestamp
                  ref.read(foodLibraryProvider.notifier).addFoodItem(
                        FoodItem(
                          id: item.id,
                          name: item.name,
                          per100g: item.per100g,
                          isCustom: item.isCustom,
                          lastUsedAt: DateTime.now(),
                        ),
                      );

                  Navigator.pop(context); // Close dialog
                  Navigator.pop(this.context); // Close sheet
                }
              },
              child: const Text('Add to Diary'),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;
    final AsyncValue<List<FoodItem>> libraryAsync =
        ref.watch(foodLibraryProvider);

    return Container(
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(Radii.xl)),
      ),
      padding: EdgeInsets.only(
        top: Space.md,
        bottom: MediaQuery.viewInsetsOf(context).bottom + Space.md,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: colors.border,
              borderRadius: BorderRadius.circular(Radii.pill),
            ),
          ),
          const SizedBox(height: Space.md),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg),
            child: Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    'Food Library · ${widget.slot.label}',
                    style: textTheme.titleMedium,
                  ),
                ),
                TextButton.icon(
                  onPressed: _showAddCustomItemDialog,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('New Custom Food'),
                ),
              ],
            ),
          ),
          const SizedBox(height: Space.sm),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.lg),
            child: TextField(
              controller: _searchController,
              decoration: const InputDecoration(
                hintText: 'Search food library…',
                prefixIcon: Icon(Icons.search_rounded),
                contentPadding: EdgeInsets.symmetric(vertical: Space.xs),
              ),
              onChanged: _onSearchChanged,
            ),
          ),
          const SizedBox(height: Space.md),
          Expanded(
            child: libraryAsync.when(
              loading: () => const Padding(
                padding: EdgeInsets.symmetric(horizontal: Space.lg),
                child: Column(
                  children: <Widget>[
                    SkeletonCard(height: 48),
                    SizedBox(height: Space.xs),
                    SkeletonCard(height: 48),
                    SizedBox(height: Space.xs),
                    SkeletonCard(height: 48),
                  ],
                ),
              ),
              error: (Object e, StackTrace s) => const EmptyState(
                icon: Icons.error_outline_rounded,
                message: 'Failed to load food items.',
                compact: true,
              ),
              data: (List<FoodItem> items) {
                if (items.isEmpty) {
                  return const EmptyState(
                    icon: Icons.restaurant_rounded,
                    message: 'No foods found. Add a custom food item to start.',
                    compact: true,
                  );
                }

                return ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: Space.lg),
                  itemCount: items.length,
                  separatorBuilder: (BuildContext _, int __) =>
                      Divider(height: 1, color: colors.border),
                  itemBuilder: (BuildContext context, int index) {
                    final FoodItem item = items[index];
                    return ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(item.name, style: textTheme.titleMedium),
                      subtitle: Text(
                        '100g: ${item.per100g.calories.round()} kcal · P ${item.per100g.proteinG.round()}g · C ${item.per100g.carbsG.round()}g · F ${item.per100g.fatG.round()}g',
                        style: textTheme.bodySmall,
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline_rounded, size: 20),
                        tooltip: 'Delete',
                        onPressed: () {
                          if (item.id != null) {
                            ref
                                .read(foodLibraryProvider.notifier)
                                .deleteFoodItem(item.id!);
                          }
                        },
                      ),
                      onTap: () => _logFoodItem(item),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
