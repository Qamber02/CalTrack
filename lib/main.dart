import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/theme/app_theme.dart';
import 'providers/providers.dart';
import 'ui/onboarding/onboarding_screen.dart';
import 'ui/shell_screen.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const ProviderScope(
      child: CalTrackApp(),
    ),
  );
}

class CalTrackApp extends ConsumerWidget {
  const CalTrackApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final profileAsync = ref.watch(profileProvider);

    return MaterialApp(
      title: 'CalTrack',
      debugShowCheckedModeBanner: false,
      // Rebuilt on every settings change; cached so a theme-mode toggle does
      // not reconstruct both ThemeData trees from scratch.
      theme: _lightTheme,
      darkTheme: _darkTheme,
      themeMode: settings.themeModeEnum,
      home: profileAsync.when(
        data: (profile) {
          if (profile == null) {
            return OnboardingScreen(
              onCompleted: () => ref.invalidate(profileProvider),
            );
          }
          return const ShellScreen();
        },
        loading: () => const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        ),
        // A database read failure is not the same as "not yet onboarded".
        // Sending the user back through setup would silently discard their
        // existing profile, so surface it instead.
        error: (Object error, StackTrace stack) => _StartupErrorScreen(
          onRetry: () => ref.invalidate(profileProvider),
        ),
      ),
    );
  }
}

final ThemeData _lightTheme = AppTheme.light();
final ThemeData _darkTheme = AppTheme.dark();

class _StartupErrorScreen extends StatelessWidget {
  const _StartupErrorScreen({required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Icon(Icons.storage_rounded, size: 40),
              const SizedBox(height: 16),
              Text(
                "Couldn't open your data",
                style: Theme.of(context).textTheme.titleLarge,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 8),
              Text(
                'Your diary is stored locally and could not be read. Retrying '
                'usually works.',
                style: Theme.of(context).textTheme.bodyMedium,
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              FilledButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ),
        ),
      ),
    );
  }
}
