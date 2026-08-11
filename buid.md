# CalTrack — Production Roadmap

Client-side only, all the way through. No backend gets added anywhere in this plan — every feature below either lives in SQLite, secure storage, or talks straight to the AI provider using the user's own key. That's already your architecture's biggest strength, so the plan protects it instead of "fixing" it into a server app.

## 1. Where you actually stand

The core loop (scan → validate → log → dashboard) is solid and the AI layer already has things most personal projects skip: fallback chains, prompt-injection sanitization, EXIF stripping, physical plausibility checks on AI output. That's rare for a v0.1.0.

The gaps are the boring-but-critical kind: no DB migration path, no tests, biometric lock is a toggle that doesn't lock anything, and a chunk of the DB (food library, weight log, macro trends) has no UI. None of that's a redesign. It's finishing what's already scaffolded.

## 2. The "friends" question, settled

You don't need multi-tenancy. Each friend installs the app, drops in their own Groq/Gemini/OpenRouter key, gets their own on-device SQLite file. Zero shared infra, zero data leaving anyone's phone except the direct provider call they already control. This is the correct answer for "personal project, client-side, a few friends" — resist the urge to build account/sync systems, that's a different (and much bigger) app.

If down the line you want one phone to be used by two people (say, you and a partner), that's a local **profile switcher** — a `profile_id` column threaded through the existing tables, no network involved. Listed below as P2 since it's real work for a "maybe" use case. Don't build it speculatively.

## 3. Feature roadmap

| Feature | Priority | Effort | Why |
|---|---|---|---|
| DB migration system (`_onUpgrade` implemented) | P0 | S | Every feature below adds columns/tables. Ship this first or you'll be rewriting it under pressure later. |
| Water target wired to `daily_goal.waterMl` | P0 | XS | It's a known TODO, data already exists, just isn't read. Free win. |
| Weight log UI + chart | P0 | M | Table + DAO already exist, unused. Biggest "wait, this isn't built?" gap. |
| Biometric lock enforcement on resume | P0 | S | Right now the toggle lies to the user. Either enforce it or pull the setting until it's real. |
| Food library / search UI | P1 | M | `food` table + `FoodItem` model exist. Turns every manual entry into "search once, tap forever." |
| Chat model picker in Settings | P1 | XS | Storage/logic already there, just no UI control. |
| Local backup/restore (export exists, import doesn't) | P1 | S | Pairs with the JSON export you already have. Matters more once friends are using it — nobody wants to lose a month of logs on a phone swap. |
| Weekly macro trend chart (protein/carb/fat, not just calories) | P1 | S | DAO already aggregates it, Insights screen just doesn't render it. |
| OCR nutrition-label scan mode | P1 | M | New AI capability, not just UI — see §4. |
| Streak / adherence tracking | P2 | S | Cheap dopamine, computed from existing `food_entry` dates. |
| Local multi-profile switcher | P2 | M | Only if the shared-device use case actually comes up. |
| Home-screen widget (quick log / ring) | P2 | L | Platform-specific (Android App Widgets / iOS WidgetKit), real lift, worth it only once the core app is stable. |

## 4. AI layer upgrades

Your fallback chain and validator are already doing the hard part. These are the next-tier improvements:

- **Cost/usage tracking.** `promptTokens` in `ai_scan` is defined but never populated — wire it from the API response, then show a running "scans this month / rough cost" in Settings. With BYO keys this matters more for friends than for you.
- **Duplicate-image caching.** You already compute `imageSha256`. Before calling any provider, check if that hash was scanned before and offer "same photo — reuse last result?" Saves cost and latency on retakes.
- **Fallback transparency.** Right now a fallback happens silently mid-analysis. A one-line "Groq timed out, trying Gemini" toast costs nothing and kills a lot of "why did this take so long" confusion.
- **OCR nutrition-label mode.** Second scan mode alongside the plate photo: point camera at a packaged label, vision model reads the panel directly instead of estimating. Higher accuracy than plate-estimation for anything boxed, and it's the same pipeline (`analyzeFoodImage` variant with a different system prompt + stricter schema, since labels give you exact numbers instead of estimates).
- **Batch/meal-prep scan.** Let a user queue 3-4 photos (a week of pre-made meals) and run them through the router sequentially with one review screen at the end, instead of one-scan-one-review each time.
- **Assistant grounding upgrade.** The assistant already pulls real diary data into context. Extend the context block with the weekly trend and goal deltas so it can proactively say things like "you're under protein most days this week" instead of only answering direct questions.
- **Local dietary preference memory.** A small `user_preference` table (vegetarian, allergies, dislikes) that gets folded into both the scan system prompt and the assistant context — still 100% local, just better-grounded AI output.
- **Provider health mini-dashboard.** You already have `testConnection()` per provider — persist a rolling pass/fail count locally and surface it in Settings so a user can see "Groq's been flaky today" instead of guessing.

## 5. UI/UX pass

- Skeleton loaders instead of spinners on Dashboard/Diary/Insights — the data's local and fast, skeletons make it *feel* even faster.
- Bounded, honest empty states everywhere data's missing (you already do this right on the macro pie chart — no fake equal thirds — extend that principle to weight log and food library once they exist).
- Haptic feedback on log-success, scan-success, and swipe-delete — you're already using `flutter_animate`, haptics are the same-effort next step.
- Onboarding: add a short, honest "estimates, not a medical device" disclaimer card. Costs one screen, saves you from someone treating AI-estimated macros as clinical-grade.
- Settings: collapse each provider card by default, expand on tap — three provider cards fully open at once is a lot of scroll for something most people set once and forget.
- Accessibility: you've already solved this well in a couple of spots (`StatRow` bounded value column, text-scaler-aware chart sizing) — do a pass to apply that same discipline everywhere large system fonts could clip text.

## 6. Production-readiness checklist

**Data integrity**
- [ ] `_onUpgrade` migration path implemented and tested against a v1 → v2 DB
- [ ] JSON import/restore to match existing export
- [ ] Optional: SQLCipher for at-rest encryption, since scan photos/thumbnails and diary data are sensitive-ish

**Testing** (currently zero test files despite `flutter_test` being a dependency)
- [ ] Unit tests: `TargetCalculator` (BMR/TDEE math), `NutritionValidator` (Atwater + mass checks)
- [ ] Widget tests: scan flow state machine (idle → analyzing → success/error), diary swipe-delete
- [ ] Golden tests: light/dark theme on the calorie ring and macro bars, since those are hand-painted rather than stock widgets

**Security**
- [ ] Confirm biometric lock actually blocks app resume, not just the toggle
- [ ] Audit `secure_storage_service` key migration path for edge cases (partial migration, missing legacy key)

**Distribution** (since there's no store backend needed for a few friends)
- [ ] Signed release APK via GitHub Actions (same pattern you already use for Karwan) — friends sideload from a GitHub Release
- [ ] Or: Play Store internal testing track if you want auto-update convenience later
- [ ] App icon, splash screen, versioning scheme locked before first friend-facing build

**Privacy** (this is the easy part given your architecture)
- [ ] One-paragraph privacy note: all data stored on-device, AI photos sent only to the provider the user configured with their own key, nothing touches a server you control. True and short beats long and vague.

**Observability**
- [ ] Skip third-party crash reporting (keeps the client-side promise intact) — if you want visibility, do an opt-in "export local crash log" button instead of auto-uploading anywhere

## 7. Suggested build order (phase-gated, matches your usual workflow)

1. **Foundation** — migrations + test harness. Nothing else should land on an untested, unmigrated DB.
2. **Data completeness** — water target wiring, weight log UI, food library UI. These are mostly "build the missing screen for data that already exists."
3. **AI upgrades** — cost tracking, duplicate-image caching, fallback transparency toast.
4. **New AI capability** — OCR label scan mode (bigger, isolate it in its own phase).
5. **UI polish pass** — skeletons, haptics, settings reorganization, accessibility sweep.
6. **Production/distribution** — backup/restore, biometric enforcement, signed release pipeline, privacy note.

## 8. Sample phase-gate prompts (Claude Code)

Since you're running these through Claude Code, every prompt should open by telling it to check for and use relevant skills before touching code — don't let it freehand a migration or a test suite when a skill already encodes the right pattern. One phase at a time, diagnose-then-fix style:

**Phase 1 prompt:**
> Before doing anything else, check for and use any relevant skills for this task (database migrations, Dart/Flutter conventions, testing). Diagnose CalTrack's `database_helper.dart` `_onUpgrade` method — it's currently a stub at schema version 1. Report what a safe migration path looks like for adding new columns/tables without data loss, then implement `_onUpgrade` to support incremental version bumps. Don't touch any other file yet. One commit.

**Phase 2 prompt:**
> Before doing anything else, check for and use any relevant skills for this task. Diagnose why `daily_goal.waterMl` isn't read anywhere in the water tracking flow — `waterProvider` currently uses a hardcoded `kDefaultWaterTargetMl`. Report the fix, then wire `waterProvider` to read/write the real value from `daily_goal`. Don't touch UI files. One commit.

**Phase 4 prompt (OCR mode):**
> Before doing anything else, check for and use any relevant skills for this task (AI/prompt work, schema validation). Add a second scan mode to `ai_client.dart`: `analyzeNutritionLabel(jpegBytes)`, parallel to `analyzeFoodImage` but with a system prompt instructing the model to read a printed nutrition panel directly instead of estimating portions from a plate photo, and a stricter schema since label values are exact, not estimates. Reuse the existing JSON-extraction and validator pipeline. Report the plan before writing code. One commit, no UI changes yet.

**General rule for every phase prompt you write from here on:** lead with "check for and use any relevant skills for this task" before the diagnose-then-fix instruction. If Claude Code has a testing skill, a Flutter style skill, or anything else relevant sitting unused, that line is what makes it actually reach for it instead of improvising.

## 9. Bottom line

Nothing here needs a backend, an account system, or a rewrite. It's: finish the screens for data you already store, make the AI layer a bit smarter about cost and caching, add the missing safety net (migrations + tests), then ship a signed APK to your friends. That's a real production app, still fully yours, still fully local.