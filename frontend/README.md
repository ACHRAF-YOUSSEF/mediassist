# MediAssist Frontend (Flutter)

Cross-platform Flutter client for **MediAssist** targeting **Web**, **Linux Desktop**, and **Android**. Built with a layered **MVVM + Repository** architecture, Material 3 Light/Dark themes, real-time SSE streaming, RTL Arabic/Derja rendering, voice STT/TTS, and automated WCAG accessibility verification.

---

## Project Structure (MVVM + Repository)

```text
frontend/
├── lib/
│   ├── main.dart                                      # App bootstrap, auth gating, DI wiring
│   ├── domain/
│   │   └── models/
│   │       └── models.dart                            # DTOs, LanguagePreset, TranslationModes, RTL & diagnosis parsers
│   ├── data/
│   │   ├── services/
│   │   │   ├── api_service.dart                       # REST, multipart STT, & chunk-safe parseSseStream
│   │   │   ├── audio_service.dart                     # Microphone recording, file picking, & MP3 playback
│   │   │   ├── audio_io_native.dart                   # Native temp-file audio I/O (Linux / Android)
│   │   │   └── audio_io_stub.dart                     # Web stub for conditional import
│   │   └── repositories/
│   │       ├── auth_repository.dart                   # Session, base URL, health, & auth state
│   │       ├── consultation_repository.dart           # Consultations, SSE streams, mode, & translateTest
│   │       └── voice_repository.dart                  # Mic/file STT & TTS playback coordination
│   ├── ui/
│   │   ├── core/
│   │   │   ├── theme/
│   │   │   │   └── app_theme.dart                     # Porcelain-Emerald & Obsidian-Teal M3 themes + MediAssistColors
│   │   │   └── widgets/
│   │   │       └── clinical_surfaces.dart             # Ambient aurora backdrop, brand mark, & ThemeModeCycleButton
│   │   └── features/
│   │       ├── auth/
│   │       │   ├── view_models/auth_view_model.dart   # Form validation, server /health test, login/register
│   │       │   └── views/auth_screen.dart             # Split-screen Clinical AI Portal & LM Studio telemetry UI
│   │       └── chat/
│   │           ├── view_models/chat_view_model.dart   # SSE event state machine, history, presets, voice, report
│   │           └── views/
│   │               ├── chat_screen.dart               # Adaptive workspace, status pills, & 2×2 Bento starter grid
│   │               └── widgets/
│   │                   ├── chat_composer.dart         # Floating capsule dock (mic, upload, RTL input, send)
│   │                   ├── chat_sidebar.dart          # Clinical control rail, AI/Voice settings & history cards
│   │                   ├── final_diagnosis_card.dart  # Primary diagnosis gauge, Top-3 differentials, EHR dossier
│   │                   ├── message_bubble.dart        # Asymmetric patient/AI clinical cards, [EN] & TTS pills
│   │                   ├── question_interaction_bar.dart # 11-segment pain slider (0–10) & quick-reply chips
│   │                   └── translation_test_dialog.dart # 2-stage Derja & multilingual translation lab modal
│   ├── models/models.dart                             # Barrel re-export → domain/models/models.dart
│   ├── services/{api_service,audio_service}.dart      # Barrel re-exports → data/services/*
│   └── screens/{auth_screen,chat_screen,translation_test_dialog}.dart  # Barrel re-exports → ui/features/*
└── test/
    └── widget_test.dart                               # SSE, repository, ViewModel, widget & WCAG a11y tests
```

---

## Key Features

- **JWT Auth & Live Health Status**:
  - Register (`POST /v1/auth/register`) and Sign In (`POST /v1/auth/login`) with persisted JWT tokens, user profile, server URL, translation mode, and Auto-TTS preferences via `SharedPreferences`.
  - Configurable backend Server URL (defaults to `http://localhost:8000`; use `http://10.0.2.2:8000` on the Android emulator) with a live **Test Connection** / top-bar health indicator showing `mediassist` and `google/gemma-4-e2b` load status via `GET /health`.
- **Real-Time SSE Streaming**:
  - Streams `/v1/consult/stream` and `/v1/consult/{sid}/messages/stream` via `parseSseStream`, handling arbitrary UTF-8 TCP chunk splits and showing live pipeline stages (`translating_input` → `diagnosing` → `translating_reply`) alongside incremental tokens.
- **Multilingual Presets, Bento Starter Grid & Translation Lab**:
  - Language/Dialect selector: `Auto`, `Tunisian Derja (تونسية)`, `Arabic MSA (فصحى)`, `Arabizi (3andi wja3...)`, `French (Français)`, and `English`.
  - 2×2 clinical Bento starter cards (`Derja (AR)`, `Arabizi`, `Français`, `English`), contextual quick-reply suggestion chips, and a `Dual` / `Single` translation mode switcher.
  - `TranslationTestDialog` visualizes the 2-stage round-trip medical translation pipeline against `POST /v1/translate/test`.
- **Interactive Triage Controls, RTL Support & EHR Diagnostic Dashboard**:
  - `QuestionInteractionBar` renders an 11-segment visual `0–10` pain/severity slider (`emerald → teal → amber → coral`) and RTL-aware quick-reply chips when prompted by the clinician model.
  - `containsArabic(...)` automatically switches text direction to `TextDirection.rtl` across the composer, clinical message cards, `TranslationTestDialog`, and `FinalDiagnosisCard`.
  - Per-message `[EN]` debug pill reveals `text_en` (raw English translation/model output) and backend `warnings`; `FinalDiagnosisCard` showcases the **Most Likely** diagnosis with a circular confidence gauge, ranked **Top-3** differentials, expandable **Consultation Report** dossier (`GET /v1/consult/{sid}/report`), and a **SAMU 190** emergency notice.
- **Voice Input (STT) & Neural Speech Playback (TTS)**:
  - Microphone recording (`record`: Opus on Web, 16 kHz mono WAV on Linux/Android) and audio file upload (`file_picker`: `.wav`, `.mp3`, `.ogg`, `.m4a`, `.webm`) transcribed via `POST /v1/audio/stt`.
  - Per-message speaker toggle and **Auto-TTS** switch (`audioplayers`) playing MP3 audio from `POST /v1/audio/tts` and displaying the active neural voice label.
- **Bespoke Clinical M3 Design System & WCAG Accessibility**:
  - Curated **Porcelain-Emerald** (Light) and **Obsidian-Teal** (Dark) Material 3 themes with `MediAssistColors` `ThemeExtension`, `ClinicalAmbientBackdrop`, and a live `ThemeModeCycleButton` (`System` → `Light` → `Dark`).
  - Explicit `Semantics` containers, `liveRegion` announcements for recording/transcribing/emergency notices, ≥ 48×48 dp interactive tap targets, and 14 automated unit/widget/a11y tests verifying `androidTapTargetGuideline`, `iOSTapTargetGuideline`, `labeledTapTargetGuideline`, and `textContrastGuideline`.

---

## Setup & Run Commands

Ensure the FastAPI backend is running on port `8000` (see [../backend/README.md](../backend/README.md)).

### Install Dependencies

```bash
cd frontend
flutter pub get
```

### Run on Target Platforms

```bash
# Web (Chrome)
flutter run -d chrome

# Linux Desktop
flutter run -d linux

# Android (set Server URL to http://10.0.2.2:8000 on emulator, or LAN IP on physical device)
flutter run -d android
```

### Static Analysis & Tests

```bash
flutter analyze --fatal-infos
flutter test --coverage
```

- `analysis_options.yaml` enables `strict-casts`, `strict-inference`, `strict-raw-types`, and `unawaited_futures`.
- `flutter test --coverage` writes `coverage/lcov.info`, which is consumed by the root [../sonar-project.properties](../sonar-project.properties) SonarQube scan.
