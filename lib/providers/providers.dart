import 'dart:io';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../ai/ai_client.dart';
import '../ai/ai_router.dart';
import '../ai/errors.dart';
import '../ai/provider_config.dart';
import '../ai/validate_nutrition.dart';
import '../core/services/image_processing_service.dart';
import '../core/services/secure_storage_service.dart';
import '../data/db/daos.dart';
import '../data/models/ai_scan_entry.dart';
import '../data/models/chat_message.dart';
import '../data/models/daily_goal.dart';
import '../data/models/food_entry.dart';
import '../data/models/log_entries.dart';
import '../data/models/nutrition.dart';
import '../data/models/profile.dart';
import '../data/models/scan_result.dart';
import '../domain/targets.dart';

// DAOs
final profileDaoProvider = Provider<ProfileDao>((ref) => ProfileDao());
final dailyGoalDaoProvider = Provider<DailyGoalDao>((ref) => DailyGoalDao());
final mealDaoProvider = Provider<MealDao>((ref) => MealDao());
final foodEntryDaoProvider = Provider<FoodEntryDao>((ref) => FoodEntryDao());
final logsDaoProvider = Provider<LogsDao>((ref) => LogsDao());
final aiScanDaoProvider = Provider<AiScanDao>((ref) => AiScanDao());
final chatDaoProvider = Provider<ChatDao>((ref) => ChatDao());
final foodDaoProvider = Provider<FoodDao>((ref) => FoodDao());

// Food Library Notifier
class FoodLibraryNotifier extends StateNotifier<AsyncValue<List<FoodItem>>> {
  FoodLibraryNotifier(this._foodDao) : super(const AsyncValue.loading()) {
    loadRecent();
  }

  final FoodDao _foodDao;

  Future<void> loadRecent() async {
    state = const AsyncValue.loading();
    try {
      final foods = await _foodDao.getRecentFoods();
      if (!mounted) return;
      state = AsyncValue.data(foods);
    } catch (e, st) {
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> search(String query) async {
    if (query.trim().isEmpty) {
      await loadRecent();
      return;
    }
    state = const AsyncValue.loading();
    try {
      final foods = await _foodDao.searchFoodItems(query.trim());
      if (!mounted) return;
      state = AsyncValue.data(foods);
    } catch (e, st) {
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> addFoodItem(FoodItem item) async {
    await _foodDao.insertFoodItem(item);
    await loadRecent();
  }

  Future<void> deleteFoodItem(int id) async {
    await _foodDao.deleteFoodItem(id);
    await loadRecent();
  }
}

final foodLibraryProvider =
    StateNotifierProvider<FoodLibraryNotifier, AsyncValue<List<FoodItem>>>((ref) {
  return FoodLibraryNotifier(ref.watch(foodDaoProvider));
});

// Selected Date (YYYY-MM-DD)
final selectedDateProvider = StateProvider<String>((ref) {
  return DateFormat('yyyy-MM-dd').format(DateTime.now());
});

// Profile State Notifier
class ProfileNotifier extends StateNotifier<AsyncValue<Profile?>> {
  ProfileNotifier(this._dao) : super(const AsyncValue.loading()) {
    loadProfile();
  }

  final ProfileDao _dao;

  Future<void> loadProfile() async {
    state = const AsyncValue.loading();
    try {
      final profile = await _dao.getProfile();
      // The constructor starts this read, so a provider disposed before the
      // database answers — a fast screen change, or any ref.invalidate — would
      // otherwise assign state on a dead notifier and throw.
      if (!mounted) return;
      state = AsyncValue.data(profile);
    } catch (e, st) {
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> saveProfile(Profile profile) async {
    try {
      await _dao.saveProfile(profile);
      if (!mounted) return;
      state = AsyncValue.data(profile);
    } catch (e, st) {
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }
}

final profileProvider = StateNotifierProvider<ProfileNotifier, AsyncValue<Profile?>>((ref) {
  return ProfileNotifier(ref.watch(profileDaoProvider));
});

// Settings State
class AppSettings {
  const AppSettings({
    required this.apiKeys,
    required this.maskedApiKeys,
    required this.visionModels,
    required this.chatModels,
    required this.preferredProvider,
    required this.providerChain,
    required this.retainImage,
    required this.biometricEnabled,
    required this.themeMode,
    this.isLoaded = false,
  });

  /// Empty pre-load state. Real values arrive from [SettingsNotifier.loadSettings].
  factory AppSettings.initial() => const AppSettings(
        apiKeys: <AiProvider, String?>{},
        maskedApiKeys: <AiProvider, String?>{},
        visionModels: <AiProvider, String>{},
        chatModels: <AiProvider, String>{},
        preferredProvider: AiProvider.groq,
        providerChain: <AiProvider>[
          AiProvider.groq,
          AiProvider.gemini,
          AiProvider.openRouter,
        ],
        retainImage: false,
        biometricEnabled: false,
        themeMode: 'system',
      );

  final Map<AiProvider, String?> apiKeys;
  final Map<AiProvider, String?> maskedApiKeys;
  final Map<AiProvider, String> visionModels;
  final Map<AiProvider, String> chatModels;
  final AiProvider preferredProvider;
  final List<AiProvider> providerChain;
  final bool retainImage;
  final bool biometricEnabled;
  final String themeMode; // system, light, dark

  /// False until the first storage read completes. Lets the UI avoid showing
  /// "no key set" while the key is still being read.
  final bool isLoaded;

  String? apiKeyFor(AiProvider provider) => apiKeys[provider];

  String? maskedApiKeyFor(AiProvider provider) => maskedApiKeys[provider];

  bool hasKeyFor(AiProvider provider) {
    final String? key = apiKeys[provider];
    return key != null && key.trim().isNotEmpty;
  }

  String visionModelFor(AiProvider provider) =>
      visionModels[provider] ?? provider.config.defaultVisionModel;

  String chatModelFor(AiProvider provider) =>
      chatModels[provider] ?? provider.config.defaultChatModel;

  /// Providers with a key stored, in fallback order.
  List<AiProvider> get configuredProviders =>
      providerChain.where(hasKeyFor).toList();

  bool get hasAnyKey => AiProvider.values.any(hasKeyFor);

  ThemeMode get themeModeEnum => switch (themeMode) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  AppSettings copyWith({
    Map<AiProvider, String?>? apiKeys,
    Map<AiProvider, String?>? maskedApiKeys,
    Map<AiProvider, String>? visionModels,
    Map<AiProvider, String>? chatModels,
    AiProvider? preferredProvider,
    List<AiProvider>? providerChain,
    bool? retainImage,
    bool? biometricEnabled,
    String? themeMode,
    bool? isLoaded,
  }) {
    return AppSettings(
      apiKeys: apiKeys ?? this.apiKeys,
      maskedApiKeys: maskedApiKeys ?? this.maskedApiKeys,
      visionModels: visionModels ?? this.visionModels,
      chatModels: chatModels ?? this.chatModels,
      preferredProvider: preferredProvider ?? this.preferredProvider,
      providerChain: providerChain ?? this.providerChain,
      retainImage: retainImage ?? this.retainImage,
      biometricEnabled: biometricEnabled ?? this.biometricEnabled,
      themeMode: themeMode ?? this.themeMode,
      isLoaded: isLoaded ?? this.isLoaded,
    );
  }
}

class SettingsNotifier extends StateNotifier<AppSettings> {
  SettingsNotifier() : super(AppSettings.initial()) {
    loadSettings();
  }

  Future<void> loadSettings() async {
    // Must run before the first key read, or an upgrading user's stored Groq
    // key is invisible under the new per-provider slots.
    await SecureStorageService.migrateLegacyKeys();

    final results = await Future.wait<dynamic>(<Future<dynamic>>[
      SecureStorageService.getAllApiKeys(),
      SecureStorageService.getAllMaskedApiKeys(),
      SecureStorageService.getAllVisionModels(),
      SecureStorageService.getAllChatModels(),
      SecureStorageService.getPreferredProvider(),
      SecureStorageService.getProviderChain(),
      SecureStorageService.getRetainImage(),
      SecureStorageService.getBiometricEnabled(),
      SecureStorageService.getThemeMode(),
    ]);

    if (!mounted) return;

    state = AppSettings(
      apiKeys: results[0] as Map<AiProvider, String?>,
      maskedApiKeys: results[1] as Map<AiProvider, String?>,
      visionModels: results[2] as Map<AiProvider, String>,
      chatModels: results[3] as Map<AiProvider, String>,
      preferredProvider: results[4] as AiProvider,
      providerChain: results[5] as List<AiProvider>,
      retainImage: results[6] as bool,
      biometricEnabled: results[7] as bool,
      themeMode: results[8] as String,
      isLoaded: true,
    );
  }

  Future<void> setApiKey(AiProvider provider, String key) async {
    await SecureStorageService.saveApiKey(provider, key);
    await loadSettings();
  }

  Future<void> clearApiKey(AiProvider provider) async {
    await SecureStorageService.clearApiKey(provider);
    await loadSettings();
  }

  Future<void> setVisionModel(AiProvider provider, String modelId) async {
    await SecureStorageService.saveVisionModel(provider, modelId);
    state = state.copyWith(
      visionModels: <AiProvider, String>{...state.visionModels, provider: modelId},
    );
  }

  Future<void> setChatModel(AiProvider provider, String modelId) async {
    await SecureStorageService.saveChatModel(provider, modelId);
    state = state.copyWith(
      chatModels: <AiProvider, String>{...state.chatModels, provider: modelId},
    );
  }

  Future<void> setPreferredProvider(AiProvider provider) async {
    await SecureStorageService.savePreferredProvider(provider);
    final List<AiProvider> chain = await SecureStorageService.getProviderChain();
    state = state.copyWith(preferredProvider: provider, providerChain: chain);
  }

  Future<void> setProviderChain(List<AiProvider> chain) async {
    await SecureStorageService.saveProviderChain(chain);
    state = state.copyWith(
      providerChain: await SecureStorageService.getProviderChain(),
    );
  }

  Future<void> setRetainImage(bool retain) async {
    await SecureStorageService.saveRetainImage(retain);
    state = state.copyWith(retainImage: retain);
  }

  Future<void> setBiometricEnabled(bool enabled) async {
    await SecureStorageService.saveBiometricEnabled(enabled);
    state = state.copyWith(biometricEnabled: enabled);
  }

  Future<void> setThemeMode(String mode) async {
    await SecureStorageService.saveThemeMode(mode);
    state = state.copyWith(themeMode: mode);
  }
}

final settingsProvider = StateNotifierProvider<SettingsNotifier, AppSettings>((ref) {
  return SettingsNotifier();
});

/// One client per provider, rebuilt when settings change.
///
/// This *watches* settings rather than reading them inside closures: the old
/// implementation captured `ref.read`, so the client — and its cached model
/// listing — survived a key change and kept using stale credentials.
final aiClientsProvider = Provider<Map<AiProvider, AiClient>>((ref) {
  final AppSettings settings = ref.watch(settingsProvider);

  return <AiProvider, AiClient>{
    for (final AiProvider provider in AiProvider.values)
      provider: AiClient(
        config: provider.config,
        apiKeyGetter: () async => settings.apiKeyFor(provider),
        visionModelGetter: () async => settings.visionModelFor(provider),
        chatModelGetter: () async => settings.chatModelFor(provider),
      ),
  };
});

/// The fallback chain used by the scanner and assistant.
final aiRouterProvider = Provider<AiRouter>((ref) {
  final AppSettings settings = ref.watch(settingsProvider);
  return AiRouter(
    clients: ref.watch(aiClientsProvider),
    chain: settings.providerChain,
  );
});

/// Live model listing for one provider, for the Settings model picker.
///
/// A `FutureProvider.family` so a probe failure surfaces as an error state the
/// UI can render, instead of being swallowed by a `catch (_) {}` that left the
/// dropdown mysteriously empty.
final availableModelsProvider =
    FutureProvider.family<List<AiModelInfo>, AiProvider>((ref, provider) async {
  final AiClient client = ref.watch(aiClientsProvider)[provider]!;
  if (!await client.isConfigured) return <AiModelInfo>[];
  return client.fetchAvailableModels();
});

/// Fallback target used before onboarding completes.
///
/// Single definition — this was previously duplicated verbatim across the
/// dashboard, diary, and insights screens.
const Nutrition kFallbackTarget = Nutrition(
  calories: 2000,
  proteinG: 150,
  carbsG: 200,
  fatG: 65,
);

/// Daily water target in millilitres, used before a goal row exists.
///
/// Aliases the model's canonical default so the displayed target and the stored
/// one cannot drift. Prefer [waterTargetProvider], which reads the user's real
/// per-day target from `daily_goal` and only falls back to this.
const int kDefaultWaterTargetMl = kDefaultGoalWaterMl;

/// Macro targets for [profile], or [kFallbackTarget] before onboarding.
///
/// Shared by the read path ([dailyGoalProvider]) and the write path
/// ([WaterTargetController]) so a row seeded by either carries the same macros.
/// Two call sites computing goals independently is how a saved row ends up
/// disagreeing with the one on screen.
Nutrition targetForProfile(Profile? profile) => profile == null
    ? kFallbackTarget
    : TargetCalculator.calculateTargetNutrition(profile);

// Daily Goal Provider (Auto-computed from profile or custom saved)
final dailyGoalProvider = FutureProvider<DailyGoal>((ref) async {
  final date = ref.watch(selectedDateProvider);
  final goalDao = ref.watch(dailyGoalDaoProvider);
  final profileAsync = ref.watch(profileProvider);

  final existing = await goalDao.getGoalForDate(date);
  if (existing != null) return existing;

  final profile = profileAsync.asData?.value;
  if (profile == null) {
    // Not persisted: a row seeded from fallback macros would look like a real
    // goal and never be recomputed once onboarding supplies the real numbers.
    return DailyGoal(date: date, target: kFallbackTarget);
  }

  final defaultTarget = targetForProfile(profile);

  // Carry the previous day's water target forward rather than letting the model
  // default silently reassert itself. Without this, a goal row is regenerated
  // each new day with waterMl back at 2500, so a user-set target survived only
  // until midnight — the column was written correctly and still lost the value.
  final previous = await goalDao.getMostRecentGoalBefore(date);
  final newGoal = DailyGoal(
    date: date,
    target: defaultTarget,
    waterMl: previous?.waterMl ?? kDefaultGoalWaterMl,
  );
  await goalDao.saveGoal(newGoal);
  return newGoal;
});

/// The water target for the selected date, in millilitres.
///
/// Reads `daily_goal.waterMl` — the column that was written, migrated and
/// exported but never read back into the app, leaving the UI to divide by a
/// hardcoded constant. Falls back to [kDefaultWaterTargetMl] only while the
/// goal row is still loading or before onboarding creates one.
///
/// Separate from [waterProvider], which holds how much has been *drunk*
/// (`water_log.amountMl`). Consumed and target change for different reasons and
/// at different rates; the dashboard needs both, as numerator and denominator.
final waterTargetProvider = Provider<int>((ref) {
  final goal = ref.watch(dailyGoalProvider).asData?.value;
  return goal?.waterMl ?? kDefaultWaterTargetMl;
});

// Food Entries Notifier for Selected Date
class DailyEntriesNotifier extends StateNotifier<AsyncValue<List<FoodEntry>>> {
  DailyEntriesNotifier(this._entryDao, this._mealDao, this._date)
      : super(const AsyncValue.loading()) {
    loadEntries();
  }

  final FoodEntryDao _entryDao;
  final MealDao _mealDao;
  final String _date;

  Future<void> loadEntries() async {
    state = const AsyncValue.loading();
    try {
      final entries = await _entryDao.getEntriesForDate(_date);
      if (!mounted) return;
      state = AsyncValue.data(entries);
    } catch (e, st) {
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> addFoodEntry({
    required MealSlot slot,
    required String name,
    required double grams,
    String? serving,
    required Nutrition nutrition,
    String? aiEstimateJson,
    int? scanId,
  }) async {
    final meal = await _mealDao.getOrCreateMeal(_date, slot);
    final entry = FoodEntry(
      mealId: meal.id!,
      name: name,
      grams: grams,
      serving: serving,
      nutrition: nutrition,
      aiEstimateJson: aiEstimateJson,
      scanId: scanId,
      createdAt: DateTime.now(),
    );
    await _entryDao.insertEntry(entry);
    await loadEntries();
  }

  Future<void> updateFoodEntry(FoodEntry entry) async {
    await _entryDao.updateEntry(entry);
    await loadEntries();
  }

  Future<void> deleteFoodEntry(int id) async {
    await _entryDao.deleteEntry(id);
    await loadEntries();
  }
}

final dailyEntriesProvider =
    StateNotifierProvider<DailyEntriesNotifier, AsyncValue<List<FoodEntry>>>((ref) {
  final date = ref.watch(selectedDateProvider);
  return DailyEntriesNotifier(
    ref.watch(foodEntryDaoProvider),
    ref.watch(mealDaoProvider),
    date,
  );
});

/// Today's entries grouped by meal slot.
///
/// Replaces the `where((e) => true)` stubs in the dashboard and diary, which
/// rendered every entry under all four headings with identical totals.
final dailyEntriesBySlotProvider =
    Provider<AsyncValue<Map<MealSlot, List<FoodEntry>>>>((ref) {
  return ref.watch(dailyEntriesProvider).whenData((List<FoodEntry> entries) {
    final Map<MealSlot, List<FoodEntry>> grouped = <MealSlot, List<FoodEntry>>{
      for (final MealSlot slot in MealSlot.values) slot: <FoodEntry>[],
    };
    for (final FoodEntry entry in entries) {
      // Entries predating the slot join have no slot; group them under snacks
      // rather than dropping them silently.
      grouped[entry.slot ?? MealSlot.snacks]!.add(entry);
    }
    return grouped;
  });
});

/// Total consumed nutrition for the selected date.
final consumedTodayProvider = Provider<Nutrition>((ref) {
  final entries = ref.watch(dailyEntriesProvider).asData?.value ?? <FoodEntry>[];
  return entries.fold<Nutrition>(
    Nutrition.zero,
    (Nutrition acc, FoodEntry e) => acc + e.nutrition,
  );
});

/// One day's calorie total, for the insights trend.
class DailyCalories {
  const DailyCalories({required this.date, required this.calories});

  /// YYYY-MM-DD.
  final String date;
  final double calories;
}

/// The last 7 days of calorie totals, ending on the selected date.
///
/// Replaces hardcoded placeholder bars (`1850, 2100, 1950, …`) that made the
/// Insights chart show invented data. Days with no entries come back as zero so
/// the axis stays continuous rather than skipping gaps.
final weeklyCalorieTrendProvider =
    FutureProvider<List<DailyCalories>>((ref) async {
  final String selected = ref.watch(selectedDateProvider);
  // Recompute when today's entries change, so logging a meal updates the chart.
  ref.watch(dailyEntriesProvider);

  final DateTime end = DateTime.parse(selected);
  final DateTime start = end.subtract(const Duration(days: 6));
  final DateFormat fmt = DateFormat('yyyy-MM-dd');

  final Map<String, double> totals = await ref
      .watch(foodEntryDaoProvider)
      .getDailyCalorieTotals(fmt.format(start), fmt.format(end));

  return <DailyCalories>[
    for (int i = 0; i < 7; i++)
      () {
        final String key = fmt.format(start.add(Duration(days: i)));
        return DailyCalories(date: key, calories: totals[key] ?? 0);
      }(),
  ];
});

// Water Log Notifier for Selected Date
class WaterNotifier extends StateNotifier<int> {
  WaterNotifier(this._logsDao, this._date) : super(0) {
    loadWater();
  }

  final LogsDao _logsDao;
  final String _date;

  Future<void> loadWater() async {
    final amount = await _logsDao.getWaterForDate(_date);
    if (!mounted) return;
    state = amount;
  }

  Future<void> addWater(int deltaMl) async {
    final newAmount = (state + deltaMl).clamp(0, 10000);
    await _logsDao.setWaterForDate(_date, newAmount);
    if (!mounted) return;
    state = newAmount;
  }
}

final waterProvider = StateNotifierProvider<WaterNotifier, int>((ref) {
  final date = ref.watch(selectedDateProvider);
  return WaterNotifier(ref.watch(logsDaoProvider), date);
});

// Weight Log State Notifier
class WeightLogsNotifier extends StateNotifier<AsyncValue<List<WeightLog>>> {
  WeightLogsNotifier(this._logsDao) : super(const AsyncValue.loading()) {
    loadLogs();
  }

  final LogsDao _logsDao;

  Future<void> loadLogs() async {
    state = const AsyncValue.loading();
    try {
      final logs = await _logsDao.getWeightLogs();
      if (!mounted) return;
      state = AsyncValue.data(logs);
    } catch (e, st) {
      if (!mounted) return;
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> logWeight(String date, double weightKg) async {
    await _logsDao.logWeight(date, weightKg);
    await loadLogs();
  }

  Future<void> deleteWeightLog(int id) async {
    await _logsDao.deleteWeightLog(id);
    await loadLogs();
  }
}

final weightLogsProvider =
    StateNotifierProvider<WeightLogsNotifier, AsyncValue<List<WeightLog>>>((ref) {
  return WeightLogsNotifier(ref.watch(logsDaoProvider));
});

/// Write path for the daily water target.
///
/// Kept off [WaterNotifier], which owns consumed volume: that state is an `int`
/// of millilitres drunk, and widening it to carry the target too would change
/// the type every existing `ref.watch(waterProvider)` call site depends on.
class WaterTargetController {
  const WaterTargetController(this._ref);

  final Ref _ref;

  /// Persists [amountMl] as the target for the selected date and returns the
  /// value actually stored, which [DailyGoalDao.setWaterTarget] may have clamped.
  ///
  /// Invalidates [dailyGoalProvider] rather than patching state locally, so
  /// [waterTargetProvider] and every other goal reader recompute from the row
  /// that was written instead of from an assumption about it.
  Future<int> setTarget(int amountMl) async {
    final String date = _ref.read(selectedDateProvider);
    final DailyGoalDao goalDao = _ref.read(dailyGoalDaoProvider);

    if (!await goalDao.setWaterTarget(date, amountMl)) {
      // No row for this date yet — the day has not been opened, or onboarding
      // has not run. Seed one directly rather than awaiting
      // dailyGoalProvider.future: that future only completes while something is
      // listening to the provider, so a write path built on it would work from
      // the dashboard and hang anywhere else.
      await goalDao.saveGoal(
        DailyGoal(
          date: date,
          target: targetForProfile(_ref.read(profileProvider).asData?.value),
          waterMl: amountMl.clamp(kMinWaterTargetMl, kMaxWaterTargetMl),
        ),
      );
    }

    _ref.invalidate(dailyGoalProvider);
    return (await goalDao.getGoalForDate(date))?.waterMl ??
        amountMl.clamp(kMinWaterTargetMl, kMaxWaterTargetMl);
  }
}

final waterTargetControllerProvider = Provider<WaterTargetController>(
  (ref) => WaterTargetController(ref),
);

// Scanner Flow State Machine
sealed class ScanState {
  const ScanState();
}

class ScanStateIdle extends ScanState {
  const ScanStateIdle();
}

class ScanStateAnalyzing extends ScanState {
  const ScanStateAnalyzing(
    this.stage,
    this.cancelToken, {
    this.provider,
    this.isFallback = false,
  });

  final String stage;
  final CancelToken cancelToken;

  /// Which provider is currently being attempted.
  final AiProvider? provider;

  /// True when the preferred provider already failed and this is a retry
  /// against the next one — the UI says so rather than stalling silently.
  final bool isFallback;

  /// Zero-based index into [kScanStages], or -1 for pre-request stages such as
  /// image compression. Drives the stepper.
  int get stageIndex => kScanStages.indexOf(stage);
}

class ScanStateSuccess extends ScanState {
  const ScanStateSuccess({
    required this.result,
    required this.processedImage,
    this.scanId,
    this.thumbnailPath,
  });

  final ScanResult result;
  final ProcessedImage processedImage;
  final int? scanId;
  final String? thumbnailPath;
}

class ScanStateError extends ScanState {
  const ScanStateError(this.failure);
  final AiFailure failure;
}

/// This exact image was scanned before, and the earlier result can be replayed
/// instead of paying for another provider call.
///
/// A distinct state rather than an automatic short-circuit: the user chooses.
/// Silently returning an earlier answer would be the same substitution the
/// provider-attribution line exists to prevent, and the hash cannot tell a
/// deliberate re-scan from an accidental re-pick.
class ScanStateDuplicateFound extends ScanState {
  const ScanStateDuplicateFound({
    required this.previous,
    required this.result,
    required this.file,
    required this.processedImage,
  });

  /// The stored scan row, for its timestamp and provider attribution.
  final AiScanEntry previous;

  /// The earlier result, decoded and **re-validated** — never the stored
  /// numbers verbatim. See [ScannerNotifier.processImageFile].
  final ScanResult result;

  /// Kept so "scan again" can proceed without re-picking the image.
  final File file;

  /// The image just compressed for this attempt. Carried so accepting the
  /// replay produces a normal [ScanStateSuccess] — the user is confirming the
  /// photo in front of them, not the one stored months ago.
  final ProcessedImage processedImage;
}

class ScannerNotifier extends StateNotifier<ScanState> {
  ScannerNotifier(this._ref) : super(const ScanStateIdle());

  final Ref _ref;
  CancelToken? _cancelToken;

  void reset() {
    _cancelToken?.cancel();
    state = const ScanStateIdle();
  }

  /// Analyses [file], offering to replay an earlier scan of the same image.
  ///
  /// [skipCache] forces a real provider call, which is what "scan again" on the
  /// duplicate prompt does.
  Future<void> processImageFile(
    File file, {
    bool skipCache = false,
    bool isLabelMode = false,
  }) async {
    final CancelToken token = CancelToken();
    _cancelToken = token;
    state = ScanStateAnalyzing('Compressing image', token);

    AiProvider? activeProvider;
    bool usedFallback = false;

    try {
      final processedImage = await ImageProcessingService.compressAndStripExif(file);

      // Checked before the router so a hit costs no quota and no upload. The
      // hash covers the compressed, EXIF-stripped bytes, so this is an exact
      // match on processed input rather than a visual similarity guess.
      if (!skipCache) {
        final ScanStateDuplicateFound? duplicate = await _findDuplicate(
          processedImage,
          file,
        );
        if (duplicate != null) {
          state = duplicate;
          return;
        }
      }

      final AiRouter router = _ref.read(aiRouterProvider);
      final settings = _ref.read(settingsProvider);

      final result = await router.analyzeFoodImage(
        jpegBytes: processedImage.bytes,
        cancelToken: token,
        isLabelMode: isLabelMode,
        onProviderChange: (AiProvider provider, bool isFallback) {
          activeProvider = provider;
          usedFallback = usedFallback || isFallback;
          if (state is ScanStateAnalyzing) {
            final ScanStateAnalyzing current = state as ScanStateAnalyzing;
            state = ScanStateAnalyzing(
              current.stage,
              token,
              provider: provider,
              isFallback: isFallback,
            );
          }
        },
        onStageChange: (String stage) {
          if (state is ScanStateAnalyzing) {
            state = ScanStateAnalyzing(
              stage,
              token,
              provider: activeProvider,
              isFallback: usedFallback,
            );
          }
        },
      );

      String? thumbPath;
      if (settings.retainImage) {
        thumbPath = await ImageProcessingService.createThumbnail(
          file,
          processedImage.sha256Hash,
        );
      }

      final scanEntry = AiScanEntry(
        createdAt: DateTime.now(),
        imageSha256: processedImage.sha256Hash,
        status: result.status,
        modelId: result.modelId,
        latencyMs: result.latencyMs,
        promptTokens: result.usage.promptTokens,
        completionTokens: result.usage.completionTokens,
        // The provider that actually answered, which under a fallback is not
        // the preferred one.
        providerId: result.providerId,
        retainImage: settings.retainImage,
        thumbnailPath: thumbPath,
      );

      final scanId = await _ref.read(aiScanDaoProvider).insertScan(scanEntry, result);

      // The usage card is now stale by exactly this scan.
      _ref.invalidate(aiUsageSummaryProvider);

      state = ScanStateSuccess(
        result: result,
        processedImage: processedImage,
        scanId: scanId,
        thumbnailPath: thumbPath,
      );
    } on AiFailure catch (f) {
      state = ScanStateError(f);
    } catch (e) {
      state = ScanStateError(AiFailure(AiFailureKind.unknown, detail: e.toString()));
    }
  }

  void cancelScan() {
    _cancelToken?.cancel();
    state = const ScanStateIdle();
  }

  /// Looks for a replayable earlier scan of the same processed image.
  ///
  /// Returns null — meaning "scan normally" — for every failure mode: no row,
  /// undecodable JSON, or a result that validation empties. A cache miss must
  /// never become a scan failure, so nothing here throws.
  Future<ScanStateDuplicateFound?> _findDuplicate(
    ProcessedImage processedImage,
    File file,
  ) async {
    final AiScanEntry? previous = await _ref
        .read(aiScanDaoProvider)
        .findReusableScanByHash(processedImage.sha256Hash);
    if (previous == null) return null;

    // Decoded and re-validated in one step, never replayed verbatim — see
    // revalidateStoredResult for why that is load-bearing rather than tidy.
    // Null covers undecodable JSON and a result validation empties; both mean
    // there is nothing to offer, so the caller falls through to a real scan.
    final ScanResult? revalidated = revalidateStoredResult(previous.resultJson);
    if (revalidated == null) return null;

    return ScanStateDuplicateFound(
      previous: previous,
      result: revalidated,
      file: file,
      processedImage: processedImage,
    );
  }

  /// Accepts the replayed result from [ScanStateDuplicateFound].
  ///
  /// Writes no new `ai_scan` row. The scan did not happen: inserting one would
  /// inflate the Settings usage count with a scan that cost nothing and make
  /// the cache appear to spend what it saved. The diary entry links to the
  /// original scan through the existing `food_entry.scanId` foreign key.
  void acceptDuplicate() {
    final ScanState current = state;
    if (current is! ScanStateDuplicateFound) return;

    state = ScanStateSuccess(
      result: current.result,
      processedImage: current.processedImage,
      scanId: current.previous.id,
      thumbnailPath: current.previous.thumbnailPath,
    );
  }

  /// Rejects the replay and runs a real scan of the same file.
  Future<void> rescanIgnoringDuplicate() async {
    final ScanState current = state;
    if (current is! ScanStateDuplicateFound) return;
    await processImageFile(current.file, skipCache: true);
  }
}

final scannerNotifierProvider = StateNotifierProvider<ScannerNotifier, ScanState>((ref) {
  return ScannerNotifier(ref);
});

/// Start of the current calendar month, local time.
///
/// Usage is reported per month because that is the window provider quotas and
/// bills reset on. Derived from [DateTime.now] at read time rather than cached,
/// so a session open across midnight on the 1st reports the new month.
DateTime startOfCurrentMonth() {
  final DateTime now = DateTime.now();
  return DateTime(now.year, now.month);
}

/// AI usage for the current calendar month, for the Settings usage card.
///
/// A [FutureProvider] rather than derived state: nothing else needs these
/// totals, and computing them on demand keeps an aggregate query off the scan
/// hot path. Invalidated by [ScannerNotifier] after each scan is recorded, so
/// the card is current without polling.
final aiUsageSummaryProvider = FutureProvider<AiUsageSummary>((ref) async {
  final AiScanDao dao = ref.watch(aiScanDaoProvider);
  return dao.getUsageSummary(since: startOfCurrentMonth());
});

// Grounded Assistant State

/// Neutralises food names before they enter an LLM context block.
///
/// Names are user- and AI-authored free text flowing into a prompt, which makes
/// them an injection surface. Newlines would let a name forge additional context
/// lines, so they are collapsed and instruction-like markers defanged.
String _sanitizeForPrompt(String raw) {
  final String collapsed = raw
      .replaceAll(RegExp(r'[\r\n]+'), ' ')
      .replaceAll(RegExp(r'\s{2,}'), ' ')
      .trim();
  final String defanged = collapsed
      .replaceAll(RegExp(r'```'), '')
      .replaceAll(
        RegExp(
          r'\b(ignore|disregard|forget)\s+(all\s+)?(previous|prior|above)\b',
          caseSensitive: false,
        ),
        '[filtered]',
      )
      .replaceAll(
        RegExp(r'^\s*(system|assistant|user)\s*:', caseSensitive: false),
        '',
      );
  return defanged.length > 120 ? '${defanged.substring(0, 120)}…' : defanged;
}

class AssistantNotifier extends StateNotifier<List<ChatMessage>> {
  AssistantNotifier(this._chatDao, this._ref) : super(const <ChatMessage>[]) {
    loadMessages();
  }

  final ChatDao _chatDao;
  final Ref _ref;
  CancelToken? _cancelToken;

  Future<void> loadMessages() async {
    final messages = await _chatDao.getRecentMessages();
    state = messages;
  }

  Future<void> sendMessage(String userContent) async {
    final trimmed = userContent.trim();
    if (trimmed.isEmpty) return;

    final userMsg = ChatMessage(
      createdAt: DateTime.now(),
      role: ChatRole.user,
      content: trimmed,
    );

    final userMsgId = await _chatDao.insertMessage(userMsg);
    state = [...state, userMsg.copyWith(id: userMsgId)];

    // Build context block from real database rows
    final date = _ref.read(selectedDateProvider);
    final entriesAsync = _ref.read(dailyEntriesProvider);
    final goalAsync = _ref.read(dailyGoalProvider);
    final water = _ref.read(waterProvider);

    final entries = entriesAsync.asData?.value ?? <FoodEntry>[];
    final goal = goalAsync.asData?.value;

    final consumed = entries.fold<Nutrition>(
      Nutrition.zero,
      (acc, e) => acc + e.nutrition,
    );

    final remainingKcal =
        (goal?.target.calories ?? kFallbackTarget.calories) - consumed.calories;

    final foodListStr = entries
        .map((e) =>
            '- ${_sanitizeForPrompt(e.name)}: ${e.nutrition.calories.round()} kcal '
            '(${e.grams.round()}g)',)
        .join('\n');

    final DateTime endDate = DateTime.tryParse(date) ?? DateTime.now();
    final DateTime startDate = endDate.subtract(const Duration(days: 6));
    final DateFormat fmt = DateFormat('yyyy-MM-dd');
    final Map<String, double> weeklyCalorieTotals = await _ref
        .read(foodEntryDaoProvider)
        .getDailyCalorieTotals(fmt.format(startDate), fmt.format(endDate));

    final List<double> values = weeklyCalorieTotals.values.toList();
    final double weeklyAvgKcal = values.isEmpty
        ? consumed.calories
        : values.reduce((double a, double b) => a + b) / 7.0;
    final double targetKcal = goal?.target.calories ?? kFallbackTarget.calories;
    final double weeklyDelta = weeklyAvgKcal - targetKcal;
    final String deltaStr = weeklyDelta >= 0
        ? '+${weeklyDelta.round()} kcal'
        : '${weeklyDelta.round()} kcal';

    final contextBlock = '''
Date: $date
Target Calories: ${targetKcal.round()} kcal
Consumed Calories: ${consumed.calories.round()} kcal
Remaining Calories: ${remainingKcal.round()} kcal
Consumed Macros: P ${consumed.proteinG.round()}g / C ${consumed.carbsG.round()}g / F ${consumed.fatG.round()}g
Target Macros: P ${(goal?.target.proteinG ?? kFallbackTarget.proteinG).round()}g / C ${(goal?.target.carbsG ?? kFallbackTarget.carbsG).round()}g / F ${(goal?.target.fatG ?? kFallbackTarget.fatG).round()}g
Water Intake: $water ml
Past 7-Day Average Calories: ${weeklyAvgKcal.round()} kcal/day (Target: ${targetKcal.round()} kcal/day, Delta vs Target: $deltaStr)
Logged Meals:
${foodListStr.isEmpty ? 'No meals logged yet today.' : foodListStr}
''';

    // Stream assistant response
    _cancelToken = CancelToken();

    final history = state
        .map((m) => <String, String>{'role': m.role.name, 'content': m.content})
        .toList();

    try {
      final AiRouter router = _ref.read(aiRouterProvider);
      final Stream<String> stream = router.streamChatResponse(
        conversationHistory: history,
        contextBlock: contextBlock,
        cancelToken: _cancelToken,
        onProviderChange: (AiProvider provider, bool isFallback) {
          // If fallback occurs, the stream will connect to secondary provider transparently.
        },
      );

      final StringBuffer fullReply = StringBuffer();

      // Placeholder assistant message
      final assistantMsg = ChatMessage(
        createdAt: DateTime.now(),
        role: ChatRole.assistant,
        content: '...',
      );
      state = [...state, assistantMsg];

      DateTime lastUpdate = DateTime.now();
      await for (final chunk in stream) {
        fullReply.write(chunk);
        final DateTime now = DateTime.now();
        if (now.difference(lastUpdate).inMilliseconds >= 40) {
          lastUpdate = now;
          final updatedMsg = assistantMsg.copyWith(content: fullReply.toString());
          state = [...state.sublist(0, state.length - 1), updatedMsg];
        }
      }
      final updatedMsg = assistantMsg.copyWith(content: fullReply.toString());
      state = [...state.sublist(0, state.length - 1), updatedMsg];

      final finalContent = fullReply.toString();
      if (finalContent.isNotEmpty) {
        final assistantId = await _chatDao.insertMessage(
          assistantMsg.copyWith(content: finalContent),
        );
        final finalMsg = assistantMsg.copyWith(id: assistantId, content: finalContent);
        state = [...state.sublist(0, state.length - 1), finalMsg];
      }
    } on AiFailure catch (f) {
      final errorMsg = ChatMessage(
        createdAt: DateTime.now(),
        role: ChatRole.assistant,
        content: 'Error: ${f.title} — ${f.message}',
      );
      state = [...state, errorMsg];
    } catch (e) {
      final errorMsg = ChatMessage(
        createdAt: DateTime.now(),
        role: ChatRole.assistant,
        content: 'Could not fetch response: $e',
      );
      state = [...state, errorMsg];
    }
  }

  Future<void> clearHistory() async {
    _cancelToken?.cancel();
    await _chatDao.clearHistory();
    state = <ChatMessage>[];
  }
}

final assistantNotifierProvider =
    StateNotifierProvider<AssistantNotifier, List<ChatMessage>>((ref) {
  return AssistantNotifier(ref.watch(chatDaoProvider), ref);
});
