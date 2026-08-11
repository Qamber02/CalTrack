import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:local_auth/local_auth.dart';

import '../../ai/ai_router.dart';
import '../../ai/provider_config.dart';
import '../../core/services/backup_service.dart';
import '../../core/services/image_processing_service.dart';
import '../../core/theme/tokens.dart';
import '../../data/db/daos.dart';
import '../../data/models/profile.dart';
import '../../data/models/scan_result.dart';
import '../../providers/providers.dart';
import '../widgets/app_widgets.dart';

class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({super.key});

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  /// One controller per provider, disposed together.
  final Map<AiProvider, TextEditingController> _keyControllers =
      <AiProvider, TextEditingController>{
    for (final AiProvider p in AiProvider.values) p: TextEditingController(),
  };

  AiProvider? _testingProvider;

  @override
  void dispose() {
    for (final TextEditingController controller in _keyControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _saveApiKey(AiProvider provider) async {
    final String key = _keyControllers[provider]!.text.trim();
    if (key.isEmpty) return;

    await ref.read(settingsProvider.notifier).setApiKey(provider, key);
    _keyControllers[provider]!.clear();
    // The model listing is per-account, so a new key invalidates the cache.
    ref.invalidate(availableModelsProvider(provider));

    if (!mounted) return;
    FocusScope.of(context).unfocus();
    _snack('${provider.displayName} key saved securely.');
  }

  Future<void> _clearApiKey(AiProvider provider) async {
    await ref.read(settingsProvider.notifier).clearApiKey(provider);
    ref.invalidate(availableModelsProvider(provider));
    if (!mounted) return;
    _snack('${provider.displayName} key cleared.');
  }

  /// Probes the provider and reports a specific verdict.
  Future<void> _testConnection(AiProvider provider) async {
    setState(() => _testingProvider = provider);
    try {
      final AiConnectionTestResult result =
          await ref.read(aiRouterProvider).testConnection(provider);
      if (!mounted) return;
      _snack(
        '${provider.displayName}: ${result.summary}',
        isError: !result.ok,
      );
    } finally {
      if (mounted) setState(() => _testingProvider = null);
    }
  }

  void _snack(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          backgroundColor: isError ? context.colors.danger : null,
          duration: Duration(seconds: isError ? 6 : 3),
        ),
      );
  }

  Future<void> _purgeThumbnailsNow() async {
    final int count = await ImageProcessingService.purgeOldThumbnails(0);
    if (!mounted) return;
    _snack('Purged $count cached thumbnails.');
  }

  Future<void> _exportDataAsJson() async {
    try {
      final String jsonStr = await BackupService.exportToJson();

      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: const Text('Exported JSON'),
          content: SizedBox(
            width: double.maxFinite,
            child: SingleChildScrollView(child: SelectableText(jsonStr)),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    } on Exception catch (e) {
      if (!mounted) return;
      _snack('Export failed: $e', isError: true);
    }
  }

  Future<void> _importDataFromJson() async {
    final TextEditingController controller = TextEditingController();
    await showDialog<void>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: const Text('Import JSON Backup'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              'Paste a valid CalTrack JSON backup string below to restore data.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            const SizedBox(height: Space.sm),
            TextField(
              controller: controller,
              maxLines: 8,
              decoration: const InputDecoration(
                hintText: '{\n  "version": 1,\n  "profile": [...]\n}',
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
            onPressed: () async {
              try {
                final NavigatorState nav = Navigator.of(context);
                final String jsonStr = controller.text.trim();
                final int count = await BackupService.importFromJson(jsonStr);
                if (!mounted) return;
                ref.invalidate(profileProvider);
                ref.invalidate(dailyEntriesProvider);
                ref.invalidate(dailyGoalProvider);
                ref.invalidate(weightLogsProvider);
                nav.pop();
                _snack('Successfully imported $count records.');
              } catch (e) {
                if (!mounted) return;
                _snack('Import failed: $e', isError: true);
              }
            },
            child: const Text('Import'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final AppSettings settings = ref.watch(settingsProvider);

    return ScreenScaffold(
      title: 'Settings',
      slivers: <Widget>[
        SliverPageSection(
          children: <Widget>[
            AppCard(
              glass: true,
              child: Row(
                children: <Widget>[
                  ClipRRect(
                    borderRadius: BorderRadius.circular(Radii.md),
                    child: Image.asset(
                      'assets/icon/app_logo.png',
                      width: 52,
                      height: 52,
                      fit: BoxFit.cover,
                    ),
                  ),
                  const SizedBox(width: Space.lg),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text('CalTrack', style: context.text.headlineSmall),
                        const SizedBox(height: Space.xxs),
                        Text(
                          'Personal AI Calorie & Nutrition Tracker',
                          style: context.text.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SectionHeader(label: 'Profile & body metrics'),
            const _ProfileMetricsCard(),
            const SectionHeader(label: 'AI providers'),
            _ProviderOrderCard(settings: settings),
            for (final AiProvider provider in AiProvider.values)
              _ProviderCard(
                provider: provider,
                settings: settings,
                controller: _keyControllers[provider]!,
                isTesting: _testingProvider == provider,
                onSave: () => _saveApiKey(provider),
                onClear: () => _clearApiKey(provider),
                onTest: () => _testConnection(provider),
              ),
            const SectionHeader(label: 'AI usage'),
            const _UsageCard(),
            const SectionHeader(label: 'Preferences'),
            _PreferencesCard(
              settings: settings,
              onPurge: _purgeThumbnailsNow,
              onNotify: _snack,
            ),
            const SectionHeader(label: 'Data'),
            AppCard(
              padding: EdgeInsets.zero,
              child: Column(
                children: <Widget>[
                  ListTile(
                    leading: const Icon(Icons.download_rounded),
                    title: const Text('Export data as JSON'),
                    subtitle: const Text('Local export of diary and profile'),
                    onTap: _exportDataAsJson,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.upload_rounded),
                    title: const Text('Import data from JSON'),
                    subtitle: const Text('Restore diary and profile from backup'),
                    onTap: _importDataFromJson,
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Scans and tokens spent this calendar month, per provider.
///
/// Reports tokens rather than a currency figure. Per-token prices differ by
/// model, change without notice, and are not available to the app — a hardcoded
/// rate table would print a confidently wrong number next to the user's health
/// data. Tokens are what we actually observed, so tokens are what this shows.
class _UsageCard extends ConsumerWidget {
  const _UsageCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<AiUsageSummary> async = ref.watch(aiUsageSummaryProvider);

    return AppCard(
      child: switch (async) {
        AsyncData<AiUsageSummary>(:final AiUsageSummary value) =>
          _body(context, value),
        AsyncError<AiUsageSummary>() => Text(
            'Usage could not be read.',
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        _ => const Padding(
            padding: EdgeInsets.symmetric(vertical: Space.md),
            child: Center(child: CircularProgressIndicator()),
          ),
      },
    );
  }

  Widget _body(BuildContext context, AiUsageSummary summary) {
    if (summary.scanCount == 0) {
      return Text(
        'No scans this month.',
        style: Theme.of(context).textTheme.bodyMedium,
      );
    }

    final TokenUsage usage = summary.usage;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        StatRow(
          label: 'Scans this month',
          value: '${summary.scanCount}',
        ),
        StatRow(
          label: 'Input tokens',
          value: _tokens(usage.promptTokens),
        ),
        StatRow(
          label: 'Output tokens',
          value: _tokens(usage.completionTokens),
        ),
        for (final AiProviderUsage p in summary.byProvider)
          StatRow(
            label: _providerLabel(p.providerId),
            value: '${p.scanCount} '
                '${p.scanCount == 1 ? 'scan' : 'scans'}',
            caption: _tokenCaption(p.usage),
          ),
        if (summary.isPartial) ...<Widget>[
          const SizedBox(height: Space.sm),
          Text(
            '${summary.scanCount - summary.scansWithUsage} of '
            '${summary.scanCount} scans reported no token counts, so these '
            'totals are a minimum.',
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: context.colors.textSecondary,
                ),
          ),
        ],
      ],
    );
  }

  /// Thousands-separated, or an explicit gap marker. Never "0" for an
  /// unreported figure — that would read as a measured zero.
  static String _tokens(int? count) {
    if (count == null) return 'Not reported';
    final String digits = count.toString();
    final StringBuffer out = StringBuffer();
    for (int i = 0; i < digits.length; i++) {
      if (i > 0 && (digits.length - i) % 3 == 0) out.write(',');
      out.write(digits[i]);
    }
    return out.toString();
  }

  static String? _tokenCaption(TokenUsage usage) {
    final int? total = usage.totalTokens;
    return total == null ? null : '${_tokens(total)} tokens';
  }

  /// Rows predating the `providerId` column group under a null key.
  static String _providerLabel(String? providerId) {
    if (providerId == null) return 'Earlier scans';
    return AiProviderX.fromId(providerId)?.displayName ?? providerId;
  }
}

/// Preferred provider and the resulting fallback order.
class _ProviderOrderCard extends ConsumerWidget {
  const _ProviderOrderCard({required this.settings});

  final AppSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TextTheme textTheme = context.text;
    final AppColors colors = context.colors;
    final List<AiProvider> configured = settings.configuredProviders;

    return AppCard(
      elevated: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text('Preferred provider', style: textTheme.titleMedium),
          const SizedBox(height: Space.xs),
          Text(
            'Scans try this provider first. If it fails, the next configured '
            'provider is tried automatically.',
            style: textTheme.bodySmall,
          ),
          const SizedBox(height: Space.md),
          DropdownButtonFormField<AiProvider>(
            initialValue: settings.preferredProvider,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'First choice'),
            items: <DropdownMenuItem<AiProvider>>[
              for (final AiProvider p in AiProvider.values)
                DropdownMenuItem<AiProvider>(
                  value: p,
                  child: Text(
                    settings.hasKeyFor(p)
                        ? p.displayName
                        : '${p.displayName} (no key)',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (AiProvider? value) {
              if (value != null) {
                ref.read(settingsProvider.notifier).setPreferredProvider(value);
              }
            },
          ),
          const SizedBox(height: Space.md),
          if (configured.isEmpty)
            Text(
              'No API keys saved yet. Add at least one below to enable AI '
              'scanning.',
              style: textTheme.bodySmall?.copyWith(color: colors.danger),
            )
          else
            Wrap(
              spacing: Space.xs,
              runSpacing: Space.xs,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[
                Text('Order:', style: textTheme.bodySmall),
                for (int i = 0; i < configured.length; i++) ...<Widget>[
                  if (i > 0)
                    Icon(
                      Icons.arrow_forward_rounded,
                      size: 14,
                      color: colors.textTertiary,
                    ),
                  Chip(
                    label: Text(configured[i].displayName),
                    visualDensity: VisualDensity.compact,
                    backgroundColor:
                        i == 0 ? colors.accentSoft : colors.surfaceElevated,
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}

/// Key entry, status, model picker, and connection test for one provider.
class _ProviderCard extends ConsumerWidget {
  const _ProviderCard({
    required this.provider,
    required this.settings,
    required this.controller,
    required this.isTesting,
    required this.onSave,
    required this.onClear,
    required this.onTest,
  });

  final AiProvider provider;
  final AppSettings settings;
  final TextEditingController controller;
  final bool isTesting;
  final VoidCallback onSave;
  final VoidCallback onClear;
  final VoidCallback onTest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;
    final bool hasKey = settings.hasKeyFor(provider);
    final String? masked = settings.maskedApiKeyFor(provider);

    return AppCard(
      accentBorder: settings.preferredProvider == provider && hasKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: Space.sm,
                height: Space.sm,
                decoration: BoxDecoration(
                  color: hasKey ? colors.success : colors.textTertiary,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      provider.displayName,
                      style: textTheme.titleMedium,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    if (hasKey)
                      Text(
                        'Active key configured',
                        style: textTheme.bodySmall?.copyWith(
                          color: colors.success,
                          fontSize: 11,
                        ),
                      ),
                  ],
                ),
              ),
              if (masked != null)
                Flexible(
                  child: Text(
                    masked,
                    style: textTheme.bodySmall?.copyWith(
                      fontFamily: 'monospace',
                      color: colors.textTertiary,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
          ),
          const SizedBox(height: Space.md),
          TextField(
            controller: controller,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              hintText: provider.config.keyHint,
              labelText: hasKey ? 'Replace key' : 'API key',
            ),
          ),
          const SizedBox(height: Space.md),
          Wrap(
            spacing: Space.sm,
            runSpacing: Space.sm,
            children: <Widget>[
              FilledButton(onPressed: onSave, child: const Text('Save')),
              OutlinedButton(
                onPressed: hasKey ? onClear : null,
                child: const Text('Clear'),
              ),
              OutlinedButton.icon(
                onPressed: hasKey && !isTesting ? onTest : null,
                icon: isTesting
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.wifi_tethering_rounded, size: 16),
                label: const Text('Test'),
              ),
            ],
          ),
          if (hasKey) ...<Widget>[
            const Divider(),
            _ModelPicker(provider: provider, settings: settings),
            const SizedBox(height: Space.md),
            _ChatModelPicker(provider: provider, settings: settings),
          ],
        ],
      ),
    );
  }
}

/// Vision model selector, populated from the provider's live listing.
class _ModelPicker extends ConsumerWidget {
  const _ModelPicker({required this.provider, required this.settings});

  final AiProvider provider;
  final AppSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TextTheme textTheme = context.text;
    final AppColors colors = context.colors;
    final String selected = settings.visionModelFor(provider);

    return ref.watch(availableModelsProvider(provider)).when(
          loading: () => Row(
            children: <Widget>[
              const SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
              const SizedBox(width: Space.sm),
              Text('Loading models…', style: textTheme.bodySmall),
            ],
          ),
          // Surfaced rather than swallowed: an empty dropdown with no
          // explanation was actively misleading while the app had no network.
          error: (Object error, StackTrace stack) => Row(
            children: <Widget>[
              Icon(Icons.error_outline_rounded, size: 16, color: colors.danger),
              const SizedBox(width: Space.sm),
              Expanded(
                child: Text(
                  "Couldn't load models. Using $selected.",
                  style: textTheme.bodySmall?.copyWith(color: colors.danger),
                ),
              ),
            ],
          ),
          data: (List<AiModelInfo> models) {
            final List<String> visionIds = models
                .where((AiModelInfo m) => m.isVision && m.active)
                .map((AiModelInfo m) => m.id)
                .toList();

            // Always include the stored selection so the dropdown has a valid
            // value even when the probe does not list it.
            if (!visionIds.contains(selected)) visionIds.insert(0, selected);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                DropdownButtonFormField<String>(
                  initialValue: selected,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Vision model'),
                  items: <DropdownMenuItem<String>>[
                    for (final String id in visionIds)
                      DropdownMenuItem<String>(
                        value: id,
                        child: Text(id, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (String? value) {
                    if (value != null) {
                      ref
                          .read(settingsProvider.notifier)
                          .setVisionModel(provider, value);
                    }
                  },
                ),
                const SizedBox(height: Space.xs),
                Text(
                  '${visionIds.length} image-capable model(s) available.',
                  style: textTheme.bodySmall,
                ),
              ],
            );
          },
        );
  }
}

/// Chat model selector, populated from the provider's live listing.
class _ChatModelPicker extends ConsumerWidget {
  const _ChatModelPicker({required this.provider, required this.settings});

  final AiProvider provider;
  final AppSettings settings;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final TextTheme textTheme = context.text;
    final String selected = settings.chatModelFor(provider);

    return ref.watch(availableModelsProvider(provider)).when(
          loading: () => const SizedBox.shrink(),
          error: (Object error, StackTrace stack) => const SizedBox.shrink(),
          data: (List<AiModelInfo> models) {
            final List<String> chatIds = models
                .where((AiModelInfo m) => m.active)
                .map((AiModelInfo m) => m.id)
                .toList();

            if (!chatIds.contains(selected)) chatIds.insert(0, selected);

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                DropdownButtonFormField<String>(
                  initialValue: selected,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Chat model'),
                  items: <DropdownMenuItem<String>>[
                    for (final String id in chatIds)
                      DropdownMenuItem<String>(
                        value: id,
                        child: Text(id, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (String? value) {
                    if (value != null) {
                      ref
                          .read(settingsProvider.notifier)
                          .setChatModel(provider, value);
                    }
                  },
                ),
                const SizedBox(height: Space.xs),
                Text(
                  '${chatIds.length} chat model(s) available.',
                  style: textTheme.bodySmall,
                ),
              ],
            );
          },
        );
  }
}

class _PreferencesCard extends ConsumerWidget {
  const _PreferencesCard({
    required this.settings,
    required this.onPurge,
    required this.onNotify,
  });

  final AppSettings settings;
  final VoidCallback onPurge;
  final void Function(String message, {bool isError}) onNotify;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AppCard(
      padding: EdgeInsets.zero,
      child: Column(
        children: <Widget>[
          ListTile(
            title: const Text('Theme'),
            trailing: DropdownButton<String>(
              value: settings.themeMode,
              underline: const SizedBox.shrink(),
              items: const <DropdownMenuItem<String>>[
                DropdownMenuItem<String>(value: 'system', child: Text('System')),
                DropdownMenuItem<String>(value: 'light', child: Text('Light')),
                DropdownMenuItem<String>(value: 'dark', child: Text('Dark')),
              ],
              onChanged: (String? value) {
                if (value != null) {
                  ref.read(settingsProvider.notifier).setThemeMode(value);
                }
              },
            ),
          ),
          const Divider(height: 1),
          SwitchListTile(
            title: const Text('Retain photo thumbnails'),
            subtitle: const Text('Stores 512px thumbnails locally for history'),
            value: settings.retainImage,
            onChanged: (bool value) {
              ref.read(settingsProvider.notifier).setRetainImage(value);
            },
          ),
          const Divider(height: 1),
          ListTile(
            title: const Text('Purge thumbnails'),
            subtitle: const Text('Deletes all stored image thumbnails'),
            trailing: OutlinedButton(
              onPressed: onPurge,
              child: const Text('Purge'),
            ),
          ),
          const Divider(height: 1),
          SwitchListTile(
            title: const Text('Biometric lock'),
            subtitle: const Text('Require fingerprint or face unlock on open'),
            value: settings.biometricEnabled,
            onChanged: (bool value) async {
              if (value) {
                final LocalAuthentication auth = LocalAuthentication();
                final bool canCheck = await auth.canCheckBiometrics;
                if (!canCheck) {
                  onNotify(
                    'Biometrics are not available on this device.',
                    isError: true,
                  );
                  return;
                }
              }
              await ref
                  .read(settingsProvider.notifier)
                  .setBiometricEnabled(value);
            },
          ),
        ],
      ),
    );
  }
}

/// Profile and physical body metrics card in Settings.
class _ProfileMetricsCard extends ConsumerWidget {
  const _ProfileMetricsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<Profile?> profileAsync = ref.watch(profileProvider);
    final AppColors colors = context.colors;
    final TextTheme textTheme = context.text;

    return AppCard(
      elevated: true,
      glass: true,
      child: profileAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (Object e, StackTrace st) => const Text('Could not load profile metrics'),
        data: (Profile? profile) {
          if (profile == null) {
            return const Text('No profile saved yet.');
          }

          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.person_outline_rounded, color: colors.accent),
                  const SizedBox(width: Space.xs),
                  Expanded(
                    child: Text('Body Metrics & Targets', style: textTheme.titleMedium),
                  ),
                  OutlinedButton.icon(
                    onPressed: () => _showEditProfileDialog(context, ref, profile),
                    icon: const Icon(Icons.edit_rounded, size: 16),
                    label: const Text('Edit'),
                  ),
                ],
              ),
              const SizedBox(height: Space.sm),
              StatRow(
                label: 'Height',
                value: '${profile.heightCm.round()} cm',
              ),
              StatRow(
                label: 'Current weight',
                value: '${profile.weightKg} kg',
              ),
              StatRow(
                label: 'Target weight',
                value: '${profile.targetWeightKg} kg',
              ),
              StatRow(
                label: 'Age / Sex',
                value: '${profile.age} yrs · ${profile.sex.name.toUpperCase()}',
              ),
              StatRow(
                label: 'Primary Goal',
                value: profile.goal.label,
              ),
              StatRow(
                label: 'Activity Level',
                value: profile.activityLevel.label,
              ),
            ],
          );
        },
      ),
    );
  }
}

Future<void> _showEditProfileDialog(
  BuildContext context,
  WidgetRef ref,
  Profile profile,
) async {
  final TextEditingController ageCtrl = TextEditingController(text: '${profile.age}');
  final TextEditingController heightCtrl = TextEditingController(text: '${profile.heightCm}');
  final TextEditingController weightCtrl = TextEditingController(text: '${profile.weightKg}');
  final TextEditingController targetWeightCtrl =
      TextEditingController(text: '${profile.targetWeightKg}');

  BiologicalSex selectedSex = profile.sex;
  ActivityLevel selectedActivity = profile.activityLevel;
  WeightGoal selectedGoal = profile.goal;

  await showDialog<void>(
    context: context,
    builder: (BuildContext context) => StatefulBuilder(
      builder: (BuildContext context, StateSetter setState) {
        return AlertDialog(
          title: const Text('Edit Profile & Body Metrics'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        controller: ageCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Age (years)'),
                      ),
                    ),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: DropdownButtonFormField<BiologicalSex>(
                        initialValue: selectedSex,
                        decoration: const InputDecoration(labelText: 'Sex'),
                        items: BiologicalSex.values.map((BiologicalSex s) {
                          return DropdownMenuItem<BiologicalSex>(
                            value: s,
                            child: Text(s.name.toUpperCase()),
                          );
                        }).toList(),
                        onChanged: (BiologicalSex? s) {
                          if (s != null) setState(() => selectedSex = s);
                        },
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Space.sm),
                TextField(
                  controller: heightCtrl,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Height (cm)'),
                ),
                const SizedBox(height: Space.sm),
                Row(
                  children: <Widget>[
                    Expanded(
                      child: TextField(
                        controller: weightCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Current Weight (kg)'),
                      ),
                    ),
                    const SizedBox(width: Space.md),
                    Expanded(
                      child: TextField(
                        controller: targetWeightCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: 'Target Weight (kg)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: Space.sm),
                DropdownButtonFormField<WeightGoal>(
                  initialValue: selectedGoal,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Primary Goal'),
                  items: WeightGoal.values.map((WeightGoal g) {
                    return DropdownMenuItem<WeightGoal>(
                      value: g,
                      child: Text(g.label),
                    );
                  }).toList(),
                  onChanged: (WeightGoal? g) {
                    if (g != null) setState(() => selectedGoal = g);
                  },
                ),
                const SizedBox(height: Space.sm),
                DropdownButtonFormField<ActivityLevel>(
                  initialValue: selectedActivity,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Activity Level'),
                  items: ActivityLevel.values.map((ActivityLevel a) {
                    return DropdownMenuItem<ActivityLevel>(
                      value: a,
                      child: Text(a.label, overflow: TextOverflow.ellipsis),
                    );
                  }).toList(),
                  onChanged: (ActivityLevel? a) {
                    if (a != null) setState(() => selectedActivity = a);
                  },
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
              onPressed: () async {
                final int? age = int.tryParse(ageCtrl.text.trim());
                final double? height = double.tryParse(heightCtrl.text.trim());
                final double? weight = double.tryParse(weightCtrl.text.trim());
                final double? targetWeight = double.tryParse(targetWeightCtrl.text.trim());

                if (age != null && height != null && weight != null && targetWeight != null) {
                  final Profile updated = profile.copyWith(
                    age: age,
                    sex: selectedSex,
                    heightCm: height,
                    weightKg: weight,
                    targetWeightKg: targetWeight,
                    activityLevel: selectedActivity,
                    goal: selectedGoal,
                  );

                  await ref.read(profileProvider.notifier).saveProfile(updated);

                  // Update weight log for today
                  final String today = DateFormat('yyyy-MM-dd').format(DateTime.now());
                  await ref.read(logsDaoProvider).logWeight(today, weight);

                  ref.invalidate(profileProvider);
                  ref.invalidate(dailyGoalProvider);
                  ref.invalidate(weightLogsProvider);

                  if (context.mounted) Navigator.pop(context);
                }
              },
              child: const Text('Save Profile'),
            ),
          ],
        );
      },
    ),
  );
}
