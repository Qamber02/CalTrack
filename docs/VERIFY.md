# Verification checklist — run these first

`flutter analyze` and `flutter test` could **not be run** during implementation (the
sandbox's command tool was unavailable for the whole session). Everything below is
written but **unverified by a compiler**. Expect to fix a handful of analyzer errors
on the first run — that is normal for a refactor this size, not a sign something is
deeply wrong.

## 1. Delete two stubbed files

Both were emptied in place because file deletion needs the shell:

```bash
cd ~/calTracker
rm lib/ai/groq_client.dart test/groq_client_test.dart
```

`lib/ai/groq_client.dart` is replaced by `ai_client.dart` + `ai_router.dart` +
`provider_config.dart`. `test/groq_client_test.dart` is replaced by
`test/ai_client_test.dart` + `test/ai_router_test.dart`.

## 2. Analyze and test

```bash
flutter pub get
flutter analyze          # strict-casts + strict-raw-types; expect some fixes
flutter test
```

Most likely classes of leftover error, in rough order of probability:

- **Unused locals/imports** in rewritten screens (`final colors = context.colors;`
  left behind after a layout change). Analyzer names the exact line.
- **`prefer_const_constructors`** on the new shared widgets.
- **`require_trailing_commas`** in the longer new argument lists.
- **fl_chart API drift** in `insights_screen.dart` — `BarTouchTooltipData`,
  `TitleMeta`, and `ExtraLinesData` signatures vary across 0.69.x. Check against the
  installed version if the trend chart fails to compile.
- **`AppSettings` call sites** — the shape changed from single-key to per-provider
  maps. Any missed reference to `settings.apiKey` / `.visionModel` / `.maskedApiKey`
  will surface here.

## 3. Prove the connectivity fix in the built artifact

This is the one that matters — the bug was **release-only**, so a debug run does not
test it:

```bash
flutter build apk --release
grep -A20 '<uses-permission' \
  build/app/intermediates/packaged_manifests/release/*/AndroidManifest.xml
```

`android.permission.INTERNET` must appear. Before the fix the packaged manifest
listed only CAMERA, RECORD_AUDIO, storage, and biometric permissions. Then install
the release APK and run a real scan.

## 4. Manual passes

**Core flow:** onboarding → dashboard → photograph a meal → correct a portion → add
to Lunch → ring animates → ask the assistant "how much protein today?" → the number
matches the diary exactly.

**Provider fallback:**
- Each provider scans with only its own key saved.
- With a deliberately bad preferred key, the scan falls through and the result card
  names the provider that actually answered.
- Airplane mode → "You're offline" appears once, fast, without cycling all three
  providers.
- An ambiguous photo returns `unidentifiable` and is **not** re-rolled to another
  provider.

**Layout:** set system font size to maximum, then walk every tab. Nothing should
overflow, and nothing should sit under the bottom bar.

## 5. Provider endpoints to confirm

Two values in `lib/ai/provider_config.dart` were written from knowledge, not from
fetched documentation (the web tool was also unavailable):

- Gemini OpenAI-compat base: `https://generativelanguage.googleapis.com/v1beta/openai`
- OpenRouter base: `https://openrouter.ai/api/v1`

Settings → each provider → **Test** exercises both. If a base URL is wrong the test
reports it specifically rather than failing silently. Default model IDs
(`gemini-2.5-flash`, `meta-llama/llama-4-scout-17b-16e-instruct`,
`google/gemini-2.5-flash`) may also need updating — the live `/models` probe
populates the dropdown, so the defaults only matter before the first successful
probe.
