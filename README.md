# CalTrack

[![Flutter](https://img.shields.io/badge/Flutter-v3.29.0-02569B?logo=flutter)](https://flutter.dev)
[![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Platform](https://img.shields.io/badge/Platform-Android%20%7C%20iOS-blue.svg)](https://flutter.dev)

CalTrack is a privacy-focused AI calorie and macro tracking application built with Flutter. It combines computer vision food scanning, interactive portion adjustment, grounded AI nutrition coaching, and multi-provider failover support out of the box.

---

## Key Features

- **AI Food Vision Scanning**: Instant photo analysis of meals using multi-modal AI vision models (Groq, Gemini, OpenRouter).
- **Interactive Portion Tuning**: Visual macro breakdowns (Protein, Carbs, Fat) with real-time sliders and quick `0.5x`, `1.0x`, `1.5x`, `2.0x` portion multiplier chips.
- **Grounded AI Assistant**: Streamed nutrition coaching with rich Markdown rendering (bolding, bullet points, macro summaries) and prompt suggestion chips.
- **Multi-Provider Failover (Avoid Usage Limits)**: Seamlessly routes requests across Groq, Google Gemini, and OpenRouter. If one provider hits rate limits or quota caps, CalTrack automatically falls back to the next provider in the chain.
- **Local Privacy & Secure Key Management**: Custom API keys are encrypted locally on-device using OS Keyring / Keystore (`flutter_secure_storage`). Zero hardcoded secrets in source code.
- **Weekly Insights & Water Tracking**: Interactive calorie trends, water intake logger, and meal slot breakdown (Breakfast, Lunch, Dinner, Snacks).

---

## Architecture & Tech Stack

- **Frontend**: Flutter (v3.29+), Material 3 design system, `flutter_animate`, `flutter_markdown`.
- **State Management**: Riverpod (`flutter_riverpod`).
- **Database & Storage**: `sqflite` (SQLite), `flutter_secure_storage` (encrypted key storage).
- **Networking**: `dio` (with custom SSE streaming adapter and retry handlers).

---

## Getting Started

### Prerequisites

- [Flutter SDK](https://docs.flutter.dev/get-started/install) (v3.29.0 or higher)
- Android Studio / VS Code with Flutter extension
- Java JDK 17 (for Android release builds)

### Installation

1. **Clone the repository**:
   ```bash
   git clone https://github.com/your-username/CalTrack.git
   cd CalTrack
   ```

2. **Install dependencies**:
   ```bash
   flutter pub get
   ```

3. **Configure Environment Variables**:
   Copy `.env.example` to `.env` (note: `.env` is git-ignored for security):
   ```bash
   cp .env.example .env
   ```
   Add your API keys to `.env`:
   ```env
   GROQ_API_KEY=gsk_your_groq_key_here
   GEMINI_API_KEY=your_gemini_key_here
   OPENROUTER_API_KEY=sk-or-v1-your_openrouter_key_here
   ```

4. **Run the App**:
   - **Debug mode with `.env` keys injected**:
     ```bash
     flutter run --dart-define=GROQ_API_KEY=your_groq_key --dart-define=GEMINI_API_KEY=your_gemini_key --dart-define=OPENROUTER_API_KEY=your_openrouter_key
     ```
   - Alternatively, launch the app directly and configure your preferred keys in **Settings** inside the app.

---

## Avoiding AI Usage Limits

CalTrack is designed to circumvent single-provider quota caps and rate limits:

1. **Multi-Provider Fallback Chain**: In **Settings**, you can enable multiple providers (**Groq**, **Gemini**, **OpenRouter**).
2. **Automatic Retry & Failover**: When any provider returns HTTP `429 Too Many Requests`, a quota error, or a server timeout, `AiRouter` immediately switches to the next provider in your configured chain.
3. **OpenRouter Aggregation**: OpenRouter acts as an umbrella provider supporting dozens of open and commercial models, ensuring continuous availability even during high usage.

---

## Testing & Verification

Run the automated test suite and static analyzer:

```bash
flutter analyze
flutter test
```

Build a production release APK:

```bash
flutter build apk --release
```

---

## License

Distributed under the MIT License. See `LICENSE` for details.
