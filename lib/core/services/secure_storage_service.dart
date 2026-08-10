import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../ai/provider_config.dart';

/// Keystore-backed storage for API keys and app preferences.
///
/// Keys are per-provider. Nothing here is ever logged or rendered back in full —
/// [getMaskedApiKey] is the only read path the UI is allowed to display.
class SecureStorageService {
  static const FlutterSecureStorage _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(
      encryptedSharedPreferences: true,
    ),
  );

  /// Pre-multi-provider key slot. Read once during [migrateLegacyKeys], then
  /// deleted. Kept as a constant so the migration is greppable.
  static const String _legacyApiKey = 'groq_api_key';
  static const String _legacyVisionModel = 'vision_model_id';
  static const String _legacyChatModel = 'chat_model_id';

  static const String _keyRetainImage = 'retain_image';
  static const String _keyBiometricEnabled = 'biometric_enabled';
  static const String _keyThemeMode = 'theme_mode'; // system, light, dark
  static const String _keyPreferredProvider = 'preferred_provider';
  static const String _keyProviderChain = 'provider_chain';

  static String _apiKeySlot(AiProvider p) => 'api_key_${p.id}';
  static String _visionModelSlot(AiProvider p) => 'vision_model_${p.id}';
  static String _chatModelSlot(AiProvider p) => 'chat_model_${p.id}';

  /// Moves a pre-multi-provider Groq key into the per-provider slot.
  ///
  /// Runs before the first settings read. Losing a stored key on upgrade would
  /// silently break scanning with a "no key set" error the user cannot explain,
  /// so this is not optional.
  static Future<void> migrateLegacyKeys() async {
    final String? legacyKey = await _storage.read(key: _legacyApiKey);
    if (legacyKey != null && legacyKey.trim().isNotEmpty) {
      final String slot = _apiKeySlot(AiProvider.groq);
      // Never clobber a key already saved under the new scheme.
      final String? existing = await _storage.read(key: slot);
      if (existing == null || existing.trim().isEmpty) {
        await _storage.write(key: slot, value: legacyKey.trim());
      }
    }
    if (legacyKey != null) {
      await _storage.delete(key: _legacyApiKey);
    }

    final String? legacyVision = await _storage.read(key: _legacyVisionModel);
    if (legacyVision != null) {
      final String slot = _visionModelSlot(AiProvider.groq);
      if (await _storage.read(key: slot) == null) {
        await _storage.write(key: slot, value: legacyVision);
      }
      await _storage.delete(key: _legacyVisionModel);
    }

    final String? legacyChat = await _storage.read(key: _legacyChatModel);
    if (legacyChat != null) {
      final String slot = _chatModelSlot(AiProvider.groq);
      if (await _storage.read(key: slot) == null) {
        await _storage.write(key: slot, value: legacyChat);
      }
      await _storage.delete(key: _legacyChatModel);
    }
  }

  // ── API keys ──

  static const String _clearedKeySentinel = 'CLEAR_KEY';

  /// Environment API keys injected at compile time via --dart-define.
  static String? defaultApiKeyFor(AiProvider p) {
    final String envKey = switch (p) {
      AiProvider.groq => const String.fromEnvironment('GROQ_API_KEY'),
      AiProvider.gemini => const String.fromEnvironment('GEMINI_API_KEY'),
      AiProvider.openRouter => const String.fromEnvironment('OPENROUTER_API_KEY'),
    };
    return envKey.trim().isEmpty ? null : envKey.trim();
  }

  static Future<void> saveApiKey(AiProvider provider, String key) async {
    final String trimmed = key.trim();
    if (trimmed.isEmpty) {
      await _storage.write(key: _apiKeySlot(provider), value: _clearedKeySentinel);
    } else {
      await _storage.write(key: _apiKeySlot(provider), value: trimmed);
    }
  }

  static Future<void> clearApiKey(AiProvider provider) async {
    await _storage.write(key: _apiKeySlot(provider), value: _clearedKeySentinel);
  }

  static Future<String?> getApiKey(AiProvider provider) async {
    final String? stored = await _storage.read(key: _apiKeySlot(provider));
    if (stored == _clearedKeySentinel) {
      return null;
    }
    if (stored != null && stored.trim().isNotEmpty) {
      return stored.trim();
    }
    return defaultApiKeyFor(provider);
  }

  /// The only representation of a key the UI may render.
  static Future<String?> getMaskedApiKey(AiProvider provider) async {
    final String? key = await getApiKey(provider);
    if (key == null || key.isEmpty) return null;
    if (key.length <= 8) return '••••••••';
    return '${key.substring(0, 4)}••••••••${key.substring(key.length - 4)}';
  }

  static Future<Map<AiProvider, String?>> getAllApiKeys() async {
    final Map<AiProvider, String?> result = <AiProvider, String?>{};
    for (final AiProvider provider in AiProvider.values) {
      result[provider] = await getApiKey(provider);
    }
    return result;
  }

  static Future<Map<AiProvider, String?>> getAllMaskedApiKeys() async {
    final Map<AiProvider, String?> result = <AiProvider, String?>{};
    for (final AiProvider provider in AiProvider.values) {
      result[provider] = await getMaskedApiKey(provider);
    }
    return result;
  }

  // ── Model selection ──

  static Future<void> saveVisionModel(AiProvider provider, String modelId) async {
    await _storage.write(key: _visionModelSlot(provider), value: modelId);
  }

  static Future<String> getVisionModel(AiProvider provider) async {
    final String? model = await _storage.read(key: _visionModelSlot(provider));
    return model ?? provider.config.defaultVisionModel;
  }

  static Future<void> saveChatModel(AiProvider provider, String modelId) async {
    await _storage.write(key: _chatModelSlot(provider), value: modelId);
  }

  static Future<String> getChatModel(AiProvider provider) async {
    final String? model = await _storage.read(key: _chatModelSlot(provider));
    return model ?? provider.config.defaultChatModel;
  }

  static Future<Map<AiProvider, String>> getAllVisionModels() async {
    final Map<AiProvider, String> result = <AiProvider, String>{};
    for (final AiProvider provider in AiProvider.values) {
      result[provider] = await getVisionModel(provider);
    }
    return result;
  }

  static Future<Map<AiProvider, String>> getAllChatModels() async {
    final Map<AiProvider, String> result = <AiProvider, String>{};
    for (final AiProvider provider in AiProvider.values) {
      result[provider] = await getChatModel(provider);
    }
    return result;
  }

  // ── Provider preference and fallback order ──

  static Future<void> savePreferredProvider(AiProvider provider) async {
    await _storage.write(key: _keyPreferredProvider, value: provider.id);
  }

  static Future<AiProvider> getPreferredProvider() async {
    final String? raw = await _storage.read(key: _keyPreferredProvider);
    return AiProviderX.fromId(raw) ?? AiProvider.groq;
  }

  static Future<void> saveProviderChain(List<AiProvider> chain) async {
    await _storage.write(
      key: _keyProviderChain,
      value: chain.map((AiProvider p) => p.id).join(','),
    );
  }

  /// The fallback order, always covering every provider exactly once.
  ///
  /// A stored chain that predates a newly added provider would otherwise leave
  /// it permanently unreachable, so missing entries are appended.
  static Future<List<AiProvider>> getProviderChain() async {
    final String? raw = await _storage.read(key: _keyProviderChain);
    final AiProvider preferred = await getPreferredProvider();

    final List<AiProvider> chain = <AiProvider>[];
    if (raw != null && raw.isNotEmpty) {
      for (final String id in raw.split(',')) {
        final AiProvider? provider = AiProviderX.fromId(id.trim());
        if (provider != null && !chain.contains(provider)) chain.add(provider);
      }
    }

    // The preferred provider always leads, whatever the stored order says.
    chain.remove(preferred);
    chain.insert(0, preferred);

    for (final AiProvider provider in AiProvider.values) {
      if (!chain.contains(provider)) chain.add(provider);
    }
    return chain;
  }

  // ── Preferences ──

  static Future<void> saveRetainImage(bool retain) async {
    await _storage.write(key: _keyRetainImage, value: retain ? 'true' : 'false');
  }

  static Future<bool> getRetainImage() async {
    return await _storage.read(key: _keyRetainImage) == 'true';
  }

  static Future<void> saveBiometricEnabled(bool enabled) async {
    await _storage.write(
      key: _keyBiometricEnabled,
      value: enabled ? 'true' : 'false',
    );
  }

  static Future<bool> getBiometricEnabled() async {
    return await _storage.read(key: _keyBiometricEnabled) == 'true';
  }

  static Future<void> saveThemeMode(String mode) async {
    await _storage.write(key: _keyThemeMode, value: mode);
  }

  static Future<String> getThemeMode() async {
    return await _storage.read(key: _keyThemeMode) ?? 'system';
  }
}
