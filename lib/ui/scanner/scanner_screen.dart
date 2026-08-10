import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../ai/errors.dart';
import '../../ai/provider_config.dart';
import '../../core/theme/tokens.dart';
import '../../data/models/nutrition.dart';
import '../../data/models/scan_result.dart';
import '../../providers/providers.dart';
import '../common/ai_failure_view.dart';
import 'analyzing_view.dart';
import 'capture_sheet.dart';
import 'scan_editor_sheet.dart';
import 'scan_result_card.dart';

class ScannerScreen extends ConsumerStatefulWidget {
  const ScannerScreen({super.key, this.onOpenSettings});

  /// Invoked when a failure's recovery action is "Open Settings".
  ///
  /// The scanner is pushed as a full-screen route, so it cannot reach the tab
  /// shell directly. The previous code called
  /// `DefaultTabController.of(context).animateTo(3)` — there is no
  /// DefaultTabController anywhere in this app, so that threw on the most
  /// common first-run failure (no API key set).
  final VoidCallback? onOpenSettings;

  @override
  ConsumerState<ScannerScreen> createState() => _ScannerScreenState();
}

class _ScannerScreenState extends ConsumerState<ScannerScreen> {
  File? _activeFile;

  @override
  void initState() {
    super.initState();
    // Prompt capture sheet on load if idle
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (ref.read(scannerNotifierProvider) is ScanStateIdle) {
        _showCaptureSheet();
      }
    });
  }

  void _showCaptureSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => CaptureSheet(
        onFileCaptured: (file) {
          setState(() {
            _activeFile = file;
          });
          ref.read(scannerNotifierProvider.notifier).processImageFile(file);
        },
        onManualEntrySelected: () {
          _showManualEntryDialog();
        },
      ),
    );
  }

  void _showManualEntryDialog() {
    // Owned by the dialog's own State so they are disposed when it closes.
    // Previously six controllers were created per invocation and never freed.
    showDialog<void>(
      context: context,
      builder: (BuildContext context) => _ManualEntryDialog(
        onSubmit: (
          MealSlot slot,
          String name,
          double grams,
          Nutrition nutrition,
        ) async {
          await ref.read(dailyEntriesProvider.notifier).addFoodEntry(
                slot: slot,
                name: name,
                grams: grams,
                nutrition: nutrition,
              );
          if (!context.mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Added "$name" to ${slot.label}')),
          );
          ref.read(scannerNotifierProvider.notifier).reset();
        },
      ),
    );
  }

  void _saveScanResultToDiary(ScanResult scanResult, MealSlot slot, int? scanId) async {
    for (final food in scanResult.foods) {
      await ref.read(dailyEntriesProvider.notifier).addFoodEntry(
            slot: slot,
            name: food.name,
            grams: food.estimatedGrams,
            serving: food.servingDescription,
            nutrition: food.nutrition,
            aiEstimateJson: food.toJson().toString(),
            scanId: scanId,
          );
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Saved ${scanResult.foods.length} items to ${slot.label}')),
      );
      ref.read(scannerNotifierProvider.notifier).reset();
    }
  }

  void _showEditor(ScanResult currentResult, int? scanId) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      // No `backgroundColor: Colors.transparent` override — that hid the
      // theme's rounded sheet shape and let the child paint square corners.
      builder: (BuildContext context) => ScanEditorSheet(
        initialResult: currentResult,
        onSaveToDiary: (ScanResult finalResult, MealSlot slot) {
          _saveScanResultToDiary(finalResult, slot, scanId);
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scanState = ref.watch(scannerNotifierProvider);
    final colors = context.colors;

    return Scaffold(
      appBar: AppBar(
        title: const Text('AI meal scanner'),
        actions: <Widget>[
          IconButton(
            icon: const Icon(Icons.center_focus_strong_rounded),
            tooltip: 'New scan',
            onPressed: _showCaptureSheet,
          ),
        ],
      ),
      body: switch (scanState) {
        ScanStateIdle() => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(Space.lg),
              child: Column(
                children: <Widget>[
                  const SizedBox(height: Space.lg),
                  Container(
                    padding: const EdgeInsets.all(Space.xl),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(Radii.xxl),
                      border: Border.all(color: colors.border),
                    ),
                    child: Column(
                      children: <Widget>[
                        Container(
                          width: 80,
                          height: 80,
                          decoration: BoxDecoration(
                            color: colors.accentSoft,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            Icons.center_focus_strong_rounded,
                            size: 40,
                            color: colors.accent,
                          ),
                        ),
                        const SizedBox(height: Space.lg),
                        Text(
                          'AI Meal & Portion Scanner',
                          style: context.text.titleLarge,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: Space.sm),
                        Text(
                          'Snap your plate or upload a photo to instantly identify foods, estimated weights, and full macro breakdowns.',
                          style: context.text.bodyMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: Space.xl),
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.icon(
                            style: FilledButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: Space.md + 2),
                            ),
                            onPressed: _showCaptureSheet,
                            icon: const Icon(Icons.camera_alt_rounded),
                            label: const Text('Start AI Scan'),
                          ),
                        ),
                        const SizedBox(height: Space.md),
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            style: OutlinedButton.styleFrom(
                              padding: const EdgeInsets.symmetric(vertical: Space.md + 2),
                            ),
                            onPressed: _showManualEntryDialog,
                            icon: const Icon(Icons.edit_note_rounded),
                            label: const Text('Add Food Manually'),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ScanStateAnalyzing(
          :final stage,
          :final provider,
          :final isFallback,
        ) =>
          AnalyzingView(
            stage: stage,
            imageFile: _activeFile,
            providerName: provider?.displayName,
            isFallback: isFallback,
            onCancel: () {
              ref.read(scannerNotifierProvider.notifier).cancelScan();
            },
          ),
        ScanStateSuccess(:final result, :final scanId) => ScanResultCard(
            result: result,
            onAddToDiary: () {
              if (result.needsReview) {
                showDialog<void>(
                  context: context,
                  builder: (BuildContext context) => AlertDialog(
                    title: const Text('Review suggested'),
                    content: const Text(
                      'Some items were low confidence or had unclear portions. '
                      'Review and adjust before saving?',
                    ),
                    actions: <Widget>[
                      TextButton(
                        onPressed: () {
                          Navigator.pop(context);
                          _saveScanResultToDiary(
                            result,
                            MealSlotX.forHour(DateTime.now().hour),
                            scanId,
                          );
                        },
                        child: const Text('Save anyway'),
                      ),
                      FilledButton(
                        onPressed: () {
                          Navigator.pop(context);
                          _showEditor(result, scanId);
                        },
                        child: const Text('Edit results'),
                      ),
                    ],
                  ),
                );
              } else {
                _saveScanResultToDiary(
                  result,
                  MealSlotX.forHour(DateTime.now().hour),
                  scanId,
                );
              }
            },
            onEditResults: () => _showEditor(result, scanId),
          ),
        ScanStateError(:final failure) => SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(Space.lg),
              child: AiFailureView(
                failure: failure,
                onPrimaryAction: () {
                  if (failure.kind == AiFailureKind.missingApiKey ||
                      failure.kind == AiFailureKind.invalidApiKey ||
                      failure.kind == AiFailureKind.modelUnavailable) {
                    // Pop back to the shell, then let it switch tabs. Calling
                    // DefaultTabController.of here used to throw outright.
                    Navigator.of(context).pop();
                    widget.onOpenSettings?.call();
                  } else {
                    _showCaptureSheet();
                  }
                },
                onSecondaryAction: _showManualEntryDialog,
              ),
            ),
          ),
      },
    );
  }
}

/// Manual food entry — the universal escape hatch from any scan failure.
///
/// A real StatefulWidget rather than a `StatefulBuilder` closure so its six
/// controllers have a `dispose` to live in.
class _ManualEntryDialog extends StatefulWidget {
  const _ManualEntryDialog({required this.onSubmit});

  final Future<void> Function(
    MealSlot slot,
    String name,
    double grams,
    Nutrition nutrition,
  ) onSubmit;

  @override
  State<_ManualEntryDialog> createState() => _ManualEntryDialogState();
}

class _ManualEntryDialogState extends State<_ManualEntryDialog> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _grams = TextEditingController(text: '150');
  final TextEditingController _calories = TextEditingController();
  final TextEditingController _protein = TextEditingController();
  final TextEditingController _carbs = TextEditingController();
  final TextEditingController _fat = TextEditingController();

  late MealSlot _slot = MealSlotX.forHour(DateTime.now().hour);
  String? _nameError;

  @override
  void dispose() {
    _name.dispose();
    _grams.dispose();
    _calories.dispose();
    _protein.dispose();
    _carbs.dispose();
    _fat.dispose();
    super.dispose();
  }

  /// Parses a field as a non-negative finite double, treating junk as zero.
  static double _parse(TextEditingController c, {double fallback = 0}) {
    final double? value = double.tryParse(c.text.trim());
    if (value == null || !value.isFinite || value < 0) return fallback;
    return value;
  }

  Future<void> _submit() async {
    final String name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Enter a food name');
      return;
    }

    final Nutrition nutrition = Nutrition(
      calories: _parse(_calories),
      proteinG: _parse(_protein),
      carbsG: _parse(_carbs),
      fatG: _parse(_fat),
    );

    Navigator.pop(context);
    await widget.onSubmit(_slot, name, _parse(_grams, fallback: 100), nutrition);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Add food manually'),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              TextField(
                controller: _name,
                autofocus: true,
                textCapitalization: TextCapitalization.sentences,
                decoration: InputDecoration(
                  labelText: 'Food name',
                  errorText: _nameError,
                ),
                onChanged: (String _) {
                  if (_nameError != null) setState(() => _nameError = null);
                },
              ),
              const SizedBox(height: Space.md),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _grams,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'Grams'),
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: TextField(
                      controller: _calories,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'kcal'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.md),
              Row(
                children: <Widget>[
                  Expanded(
                    child: TextField(
                      controller: _protein,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'P (g)'),
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: TextField(
                      controller: _carbs,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'C (g)'),
                    ),
                  ),
                  const SizedBox(width: Space.sm),
                  Expanded(
                    child: TextField(
                      controller: _fat,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'F (g)'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: Space.lg),
              DropdownButtonFormField<MealSlot>(
                initialValue: _slot,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Meal'),
                items: <DropdownMenuItem<MealSlot>>[
                  for (final MealSlot slot in MealSlot.values)
                    DropdownMenuItem<MealSlot>(
                      value: slot,
                      child: Text(slot.label),
                    ),
                ],
                onChanged: (MealSlot? value) {
                  if (value != null) setState(() => _slot = value);
                },
              ),
            ],
          ),
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Add to diary')),
      ],
    );
  }
}
