# Build prompt — calTracker

Hand this entire file to a coding agent. It is self-contained.

---

## Mission

Build a **personal, offline-first Flutter app** for calorie and nutrition tracking whose signature
feature is an **AI food scanner**: photograph a meal → a Groq vision model identifies foods and
portions → the estimate is validated → the user corrects portions → it lands in the diary → daily
progress updates. That one flow must be fast, honest, and beautiful. Everything else supports it.

Target: `/home/qamber/calTracker` (partially started — see *Current state*).

---

## Current state — what already exists

Nine files are written but **nothing has been compiled or run**. Verify them before extending.

```
pubspec.yaml                      deps pinned, no codegen packages
analysis_options.yaml             strict-casts, strict-raw-types
.gitignore                        excludes .env, keystores, *.g.dart
lib/core/theme/tokens.dart        AppColors ThemeExtension, Space/Radii/Motion
lib/core/theme/app_theme.dart     light+dark ThemeData, context.colors extension
lib/data/models/nutrition.dart    Nutrition, MealSlot, Atwater maths
lib/data/models/scan_result.dart  DetectedFood, ScanResult, ScanStatus, coercion
lib/ai/errors.dart                AiFailure — 17 kinds, each with recovery copy
lib/ai/validate_nutrition.dart    NutritionValidator — the safety net
test/validate_nutrition_test.dart 25 cases over the validator
```

**First three commands, in order:**

```bash
cd /home/qamber/calTracker
flutter create . --platforms=android --project-name caltracker   # generates android/, main.dart
flutter pub get && flutter analyze && flutter test
```

`flutter create .` will overwrite `main.dart` if it exists — that is fine at this stage. Fix any
analyzer or test failures in the existing nine files **before writing anything new.**

---

## Non-negotiable constraints

1. **No backend.** No server, no auth, no accounts, no sync. The only outbound network host in the
   entire app is `api.groq.com`. All data lives in a local SQLite file.
2. **Never present AI nutrition numbers as exact.** Estimates are labelled as estimates everywhere
   they appear. The disclaimer is persistent and inline, never a dismissible toast.
3. **The AI must be allowed to refuse.** If the food or portion is unclear, it returns
   `unidentifiable` with a clarifying question instead of inventing values. Confident fabrication is
   the single worst failure mode in this app.
4. **Every AI number passes the validator before display or persistence.** No exceptions, no
   bypass path.
5. **Never log or display the API key.** Not in errors, not in debug output, not in Settings after
   entry (masked hint only).
6. **No `print`/`debugPrint` in shipped code.** `avoid_print` is already an enabled lint.

---

## Fixed decisions — do not relitigate

| Area | Choice |
|---|---|
| Framework | Flutter 3.x / Dart 3, Material 3 |
| State | `flutter_riverpod` — plain providers, **no codegen** |
| DB | `sqflite` with hand-written SQL and row mappers (no Drift, no `build_runner`) |
| Camera | `camera` for in-app capture, `image_picker` for gallery |
| Imaging | `flutter_image_compress` — downscale to ~1280 px longest edge |
| Secrets | `flutter_secure_storage` (Keystore / EncryptedSharedPreferences) |
| HTTP | `dio` — explicit timeouts, `CancelToken` on every AI call |
| Charts | `fl_chart` for trends; hand-painted `CustomPainter` for the hero ring |
| Motion | `flutter_animate` |
| Vision model | `qwen/qwen3.6-27b`, **overridable at runtime** |
| Chat model | `openai/gpt-oss-120b` |

Codegen is deliberately excluded: no `build_runner` step, no generated files to regenerate.

### The API key tradeoff — understand this before touching Settings

A local-only app means the Groq key lives on the device. That is an accepted trade for having no
backend, valid **only** because this is a personal sideloaded build. Mitigations that are required:
the user pastes the key into Settings at first run; it goes straight into `flutter_secure_storage`;
it is never in source, never in git, never logged, and never rendered back in full. Do not add a
`--dart-define` fallback to a committed default.

### The vision model is a Preview model — design for its removal

Groq's docs state Preview models "may be discontinued at short notice", and `qwen/qwen3.6-27b` is
the only image-capable chat model currently listed. Therefore:

- Model IDs are **runtime configuration**, never hard-coded string literals at call sites.
- On first AI use, probe `GET /openai/v1/models`, cache for ~1 hour, and confirm the configured
  vision model is present and `active`.
- In that listing, a chat model reporting a **max file size** is the practical signal that it accepts
  images. Use that to filter candidates.
- Keep an ordered fallback list. If no image-capable model is available, the scanner degrades to
  manual entry behind an honest banner — it must not throw a raw error.
- Settings exposes a model picker populated from the live probe.

**Verify this before building the scanner:**

```bash
curl -s https://api.groq.com/openai/v1/models -H "Authorization: Bearer $GROQ_API_KEY" \
  | python3 -m json.tool | grep -E '"id"|max_file_size'
```

---

## The AI contract

### Response schema

The vision model must return exactly this shape. Request JSON mode where supported, but **never
trust it** — parse defensively, assume prose wrapping and truncation are possible.

```json
{
  "status": "ok | low_confidence | unidentifiable",
  "foods": [
    {
      "name": "Grilled chicken",
      "estimated_grams": 150,
      "serving": "1 medium breast",
      "calories": 248,
      "protein_g": 46,
      "carbs_g": 0,
      "fat_g": 5,
      "fiber_g": 0,
      "confidence": 0.82
    }
  ],
  "notes": "Estimated from visible portion size.",
  "clarifying_question": "Only when status is unidentifiable."
}
```

Note there is **no `total` field**. The model's own totals routinely disagree with its own items;
`ScanResult.recomputed()` sums the validated items on-device instead.

### System prompt requirements

The scan system prompt must instruct the model to:

- Return only JSON matching the schema above.
- Estimate portions from visible cues (plate size, utensils, hand) and say so in `notes`.
- Set `confidence` per item honestly — low for occluded, mixed, or ambiguous dishes.
- Return `status: "unidentifiable"` with a `clarifying_question` when the food or portion cannot be
  read reliably, **instead of guessing**. The worked example from the spec:
  *"I can identify this as what appears to be chicken biryani, but the portion and ingredients aren't
  clear enough for a reliable estimate. Please adjust the serving size or add more details."*
- Account for likely invisible ingredients (cooking oil, butter, sauces, sugar in drinks) and
  mention them in `notes` when suspected.
- Never claim medical or scientific precision.

### Parse pipeline

`bytes → compress+EXIF strip → base64 data URL → prompt → Groq → extract JSON → parse → validate → UI`

- Extract the first balanced `{...}` block; models sometimes wrap JSON in prose or fences.
- On parse failure: **one** repair retry, feeding the parse error back to the model. Then fail with
  `AiFailureKind.malformedResponse`.
- Never retry more than once — a second failure means the model is not cooperating and the user
  should be offered manual entry.

### The validator is already written — use it, do not reimplement

`lib/ai/validate_nutrition.dart` runs on every response and enforces, in this order:

1. **Ranges** — finite, non-negative, ≤5000 kcal and ≤3000 g per item (runs first so later maths
   never sees NaN).
2. **Caloric density** — ≤9.5 kcal/g. Pure fat is 9.0; higher is physically impossible.
3. **Atwater** — kcal ≈ 4·protein + 4·carbs + 9·fat, within 25%; recompute from macros on drift.
4. **Mass conservation** — protein + carbs + fat ≤ grams × 1.05.
5. **Fiber ≤ carbs** — fiber is a subset of carbohydrate.
6. **Totals recomputed** on-device; empty result after cleaning ⇒ `unidentifiable`.

Every correction appends a `ValidationNote`. **Surface these in the UI** — silent correction of a
health number is dishonest. Extend the test suite when you touch this file.

---

## Data model (sqflite, hand-written SQL)

Single implicit user — no `userId` columns anywhere.

```
profile          id, age, sex, heightCm, weightKg, targetWeightKg,
                 activityLevel, goal, createdAt
daily_goal       date PK, calories, proteinG, carbsG, fatG, waterMl, isCustom
meal             id, date, slot(breakfast|lunch|dinner|snacks)
food_entry       id, mealId FK, foodId FK?, name, grams, serving,
                 calories, proteinG, carbsG, fatG, fiberG,
                 aiEstimateJson?, scanId FK?, createdAt
food             id, name, per100g macros, isCustom, lastUsedAt   -- recents/reuse
weight_log       id, date, weightKg
water_log        id, date, amountMl
ai_scan          id, createdAt, imageSha256, status, modelId,
                 latencyMs, promptTokens, retainImage, thumbnailPath?
ai_scan_result   id, scanId FK, resultJson
ai_chat_message  id, createdAt, role, content
```

Key points:

- `food_entry.aiEstimateJson` stores the **original AI estimate** alongside the user's final values.
  This powers the "AI Estimate vs. Your Adjustment" diff and reveals model drift over time.
- `ai_scan` stores a hash and metadata, **never the image**. `retainImage` defaults to `false`.
  Opt-in writes a 512 px thumbnail to app-private storage; a purge sweep on launch deletes those
  older than N days. Deleting a scan deletes its file.
- Index every `date` column — insights are date-range aggregates.
- Version the schema and write `onUpgrade` from the start.

---

## Screens

### Dashboard — the app's front door

- **Hero calorie ring**: custom `CustomPainter`, sweep gradient, animates from the previous value on
  every change. Over-target enters a warning arc rather than silently clamping. Centre shows
  consumed / target with remaining beneath.
- **Macro bars**: protein / carbs / fat, using the fixed semantic hues from `tokens.dart`.
- **`📷 Scan a Meal with AI`** — a large, unmissable primary action. This is the app's centre of
  gravity: it appears here *and* as the centre item of the bottom bar. Two taps from cold start to
  camera.
- Today's meals (four slots with running totals), water card, weight card.
- Quick actions: Add Food · Scan Meal · Add Water · Log Weight.

### Scanner — the signature flow

1. **Capture sheet**: Take Photo · Upload Photo · Choose from Gallery · Enter Food Manually.
2. **Analysing view** — four stages: *Identifying food → Estimating portions → Calculating
   nutrition → Preparing your results*. Stages advance on **real pipeline progress, not a timer**.
   Blurred photo behind a scanning sweep. Cancellable (wire the `CancelToken`).
3. **Result card**: items with confidence dots (filled / half / hollow), low-confidence rows visually
   distinct rather than hidden, recomputed totals, validation notes, persistent disclaimer.
   Actions: **Add to Diary** · **Edit Results**.
4. **Editor**: edit name, grams, serving, calories, each macro; delete an item; add an item. The
   AI's original value stays visible, struck through beside the correction. Totals re-animate live.
5. **Slot picker** pre-selected by time of day via `MealSlotX.forHour`, then insert.

When `needsReview` is true, *Add to Diary* requires explicit confirmation first.

### Diary
Grouped by meal slot with per-slot totals. Each entry shows food, serving, calories, macros.
`+ Add Food` and `📷 Scan Meal` per section. Swipe to delete with undo. Date navigation.

### Insights
Daily calorie trend, weekly average, protein consistency, macro distribution, weight trend, goal
adherence, water consistency. Clean charts, restrained — no chart junk, no gratuitous 3D.

### Onboarding
Age, sex, height, weight, target weight, activity level, goal (lose/maintain/gain).
Mifflin-St Jeor BMR → activity multiplier (1.2–1.9) → goal adjustment (−20% / 0 / +15%), floored at
1200 kcal (female) / 1500 kcal (male). Protein 1.6–2.2 g/kg, fat 25–30% of kcal, carbs the
remainder. **Show the reasoning, label every number an estimate, make all of them editable.**
Pure functions in `lib/domain/targets.dart` — unit-test them.

### Assistant
Grounded chat. Build the context block from **real database rows only** — today's totals, remaining
calories, recent meals, goals. The system prompt must forbid inventing user data; if the context
lacks an answer, it says so. Streamed responses. Contextual chips, e.g.
*"You have 680 kcal remaining — want a dinner suggestion under 600?"*

Sanitise food names before embedding them in prompts. Names are user- and AI-authored text flowing
into an LLM context — treat them as an injection surface.

### Settings
Masked API key entry + validation + clear. Model picker from the live probe. Units. Theme
(system/light/dark). Image retention toggle + purge-now. Optional biometric lock (`local_auth`,
off by default). Export data as JSON. Delete all data with confirmation.

---

## Design language

- **One accent, earned.** Near-neutral canvas; the single accent is spent on the scan action and
  today's progress. Nothing else.
- **Macro hues are semantic and fixed** — protein is the same colour in the ring, the bar, and the
  chart, on every screen, in both themes.
- Large numerals: heavy weight, tight tracking, tabular figures so digits don't jitter when
  animating.
- Generous spacing; use the `Space` scale rather than inventing padding.
- Subtle motion with intent. Honour `context.reduceMotion` (already wired) — every animation must
  have a static fallback.
- Full dark and light from the single token file. No hard-coded `Color(0x…)` in widgets.
- Accessibility is not optional: tap targets ≥48 dp, contrast ≥4.5:1, semantic labels on all icon
  buttons, respect text scaling without clipping.

**Do not produce a generic dashboard template.** The scanner should feel like the reason the app
exists.

---

## Error handling

`lib/ai/errors.dart` already defines 17 failure kinds, each with `title`, `message`,
`primaryAction`, and `secondaryAction`. **Render those** — never write bespoke error copy at a call
site, and never show "Something went wrong".

Every one of these must reach the user with a specific recovery action: invalid image, oversized
image, unsupported format, empty image, blurry image, no network, timeout, cancelled, missing key,
invalid key, rate limited, model unavailable, server error, malformed response, schema violation,
unidentifiable food, unknown.

Manual entry is the universal escape hatch — always reachable from a failure state.

Use `AiFailure.redact()` for any diagnostic output; it strips keys, base64 blobs, and long strings.

---

## Verification

Nothing is "done" until these pass:

```bash
flutter analyze          # zero issues
flutter test             # all green
flutter run              # launches on device/emulator
```

**Manual end-to-end** (the flow that matters):
onboarding → dashboard → photograph a real meal → correct a portion → add to Lunch → ring animates
to the new total → ask the assistant *"how much protein today?"* → the number matches the diary
exactly.

**Adversarial pass** — each must give a specific recovery action, never a crash or a generic error:
a 20 MB image · a PNG renamed `.jpg` · a photo of a blank wall · airplane mode mid-scan · a bad API
key · rapid repeat scans · a plate with six different foods · a very dark photo.

**Validator tests must keep passing.** If a change breaks one, the change is wrong until proven
otherwise — that file is what keeps the app honest.

---

## Build order

Each phase ends with a running app.

1. **Foundation** — `flutter create .`, verify existing nine files, sqflite schema + DAOs, router
   shell with four tabs, Settings with secure key entry.
2. **AI core** — `GroqClient` (dio, typed errors, `CancelToken`), model registry with live probe and
   fallback, prompt construction, defensive parse with one repair retry. Wire in the existing
   validator. Extend tests.
3. **Scanner** — capture sheet, compress + EXIF strip, staged analysis, result card, editor with
   AI-vs-yours diff, add to meal. *Signature flow complete.*
4. **Surfaces** — dashboard with hero ring, diary, insights, onboarding + targets maths.
5. **Assistant** — grounded context builder, streamed chat, suggestion chips.
6. **Hardening** — all 17 error states wired, a11y sweep, image purge job, README.

---

## Notes for whoever builds this

- Re-encoding through `flutter_image_compress` is what strips EXIF. Food photos carry GPS — that
  matters even in a local-only app, because the bytes are leaving the device for Groq.
- Cap the compressed payload well under the model's 20 MB limit; iterate quality downward if needed.
- Add an on-device rate guard (e.g. 20 scans/hour) so a stuck retry loop cannot burn the quota.
- `pubspec.lock` is gitignored; run `flutter pub get` after cloning.
- If the vision model probe finds nothing image-capable, ship the degraded manual-entry path rather
  than a broken scanner. An honest limitation beats a confident lie — which is the whole thesis of
  this app.

