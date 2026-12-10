# MediAssist — Multilingual Medical Consultation Assistant

**MediAssist** is a full-stack clinical history-taking and differential diagnosis decision-support system supporting **English**, **French**, **Modern Standard Arabic (MSA)**, **Tunisian Derja**, and **Arabizi** (Arabic written in Latin letters + digits). It combines a fine-tuned medical LLM (`mediassist`) and multilingual translator (`google/gemma-4-e2b`) served via **LM Studio**, a **FastAPI** backend with multi-layer medical guardrails, JWT auth, SQLite persistence, SSE streaming, and CPU/neural voice pipelines, and a cross-platform **Flutter** client targeting Web, Linux Desktop, and Android.

---

## Architecture Overview

```mermaid
flowchart LR
    Client["Flutter Client<br/>(Web · Linux · Android)"] -->|HTTP / SSE / Multipart| API["FastAPI Backend<br/>backend/ (:8000)"]
    subgraph Backend Services
        API --> Auth["JWT & API-Key Auth<br/>(auth.py)"]
        API --> DB["SQLite Persistence<br/>(db.py)"]
        API --> Guard["4-Layer Guardrails<br/>(guardrails.py)"]
        API --> Lang["Language & Dialect Layer<br/>(lang_layer.py)"]
        API --> Voice["Whisper STT + Edge-TTS/gTTS<br/>(voice.py)"]
    end
    Lang -->|OpenAI-compatible API| LMS["LM Studio (:1234)<br/>• mediassist (diagnosis)<br/>• google/gemma-4-e2b (translation)"]
```

```text
Flutter (Web / Linux / Android)
        │
        ▼  REST + SSE + Multipart (:8000)
FastAPI Backend (backend/)
  ├── auth.py        → PBKDF2-SHA256 + HS256 JWT / X-API-Key
  ├── db.py          → SQLite (users, consultations)
  ├── guardrails.py  → Medical-only system prompt, 4-layer input & output guardrails
  ├── lang_layer.py  → EN / FR / AR (MSA + Derja) / Arabizi detection & prompts
  ├── voice.py       → faster-whisper STT (CPU int8) + edge-tts / gTTS TTS
  └── server.py      → Consultation orchestration & SSE streaming
        │
        ▼  OpenAI-compatible API (:1234)
LM Studio
  ├── mediassist          (LoRA-merged GGUF, English clinical diagnosis)
  └── google/gemma-4-e2b  (base GGUF, multilingual translation in dual mode)
```

---

## Repository Structure

```text
mediassist/
├── backend/
│   ├── server.py                        # FastAPI app, SSE streaming, consultation & health routes
│   ├── auth.py                          # User registration/login, PBKDF2 hashing, JWT & X-API-Key auth
│   ├── db.py                            # SQLite schema & CRUD for users and consultations
│   ├── lang_layer.py                    # Language/dialect detection, glossaries, translation prompts, parser
│   ├── guardrails.py                    # Medical system prompts, 4-layer input & output safety checks
│   ├── voice.py                         # /v1/audio/{tts,stt,voices} via faster-whisper, edge-tts & gTTS
│   ├── client_cli.py                    # Interactive terminal client for quick API testing
│   ├── merge_lora.py                    # Merge PEFT LoRA adapter into base Gemma 4 in bf16
│   ├── kaggle_consult_multilingual.py   # Kaggle notebook helper for multilingual evaluation
│   ├── test_backend.py                  # Pytest suite (auth, guardrails, SSE, voice, SQLite, fallback)
│   ├── pyproject.toml                   # Python 3.13 dependencies & Ruff configuration
│   ├── .env                             # Backend environment configuration
│   ├── sonar-project.properties         # Backend-only SonarQube configuration
│   └── README.md                        # Detailed backend setup, API reference, & GGUF guide
├── frontend/
│   ├── lib/                             # Flutter MVVM + Repository source (Web, Linux, Android)
│   ├── test/widget_test.dart            # Unit, widget, & WCAG accessibility guideline tests
│   ├── android/                         # Android platform runner
│   ├── linux/                           # Linux desktop runner
│   ├── web/                             # Web runner & manifest
│   ├── pubspec.yaml                     # Dart ^3.12.2 / Flutter dependencies
│   ├── analysis_options.yaml            # Strict analyzer & lint rules
│   └── README.md                        # Frontend architecture, features, & run guide
├── sonar-project.properties             # Unified full-stack SonarQube configuration
└── README.md                            # Project overview & quickstart (this file)
```

---

## Prerequisites

- **LM Studio** running its local OpenAI-compatible server on port `1234`:
  - `mediassist` (merged & quantized diagnostic LoRA — required; see [backend/README.md](backend/README.md) for LoRA merge and GGUF conversion instructions).
  - `google/gemma-4-e2b` (recommended for `dual` translation mode; if unavailable, the backend can run in `single` mode or automatically fall back to `mediassist`).
- **Python 3.13+** and **[uv](https://docs.astral.sh/uv/)** for backend dependency management.
- **Flutter SDK** (Dart SDK `^3.12.2`) with Chrome/Linux/Android toolchain enabled for your target platform.

---

## Quickstart

### 1. Start LM Studio

1. Load `mediassist` (and optionally `google/gemma-4-e2b` for `dual` translation mode, with **Just-in-Time model loading** enabled).
2. Turn **thinking off** for the models in LM Studio and set diagnosis temperature to `0`.
3. Start the LM Studio local server on port `1234` (`http://localhost:1234/v1`).

### 2. Start the Backend

```bash
cd backend
uv sync
.venv/bin/uvicorn server:app --host 0.0.0.0 --port 8000 --reload
```

- Swagger UI: `http://localhost:8000/docs`
- Health check: `GET http://localhost:8000/health`

### 3. Launch the Frontend

```bash
cd frontend
flutter pub get
flutter run -d chrome   # Web
# or:
flutter run -d linux    # Linux Desktop
```

> **Android Emulator note:** In the app's Server URL field, use `http://10.0.2.2:8000` instead of `http://localhost:8000`.

---

## Testing, Code Quality & SonarQube

### Backend Checks

Run from `mediassist/backend/`:

```bash
.venv/bin/ruff check .
.venv/bin/bandit -r server.py auth.py db.py lang_layer.py voice.py guardrails.py
.venv/bin/radon cc server.py auth.py db.py lang_layer.py voice.py guardrails.py -a
.venv/bin/pytest --cov=. --cov-report=xml:coverage.xml test_backend.py
```

### Frontend Checks

Run from `mediassist/frontend/`:

```bash
flutter analyze --fatal-infos
flutter test --coverage
```

This produces `frontend/coverage/lcov.info` and runs unit tests, widget tests, and automated WCAG accessibility guideline checks in both light and dark themes.

### Unified SonarQube Scan

From the `mediassist/` root directory, after generating `backend/coverage.xml` and `frontend/coverage/lcov.info`, run:

```bash
sonar-scanner
```

The root [sonar-project.properties](sonar-project.properties) configures `mediassist-fullstack` across both `backend` and `frontend/lib` with Python 3.13 coverage (`backend/coverage.xml`) and Dart/Flutter LCOV (`frontend/coverage/lcov.info`).

---

## Contributing

Contributions to **MediAssist** are welcome across the FastAPI backend, medical safety guardrails, Tunisian Derja/Arabizi language layer, and Flutter client.

### 1. Fork & Clone

1. Fork the repository on GitHub (or request collaborator access).
2. Clone your fork and configure the upstream remote:
   ```bash
   git clone https://github.com/<your-username>/mediassist.git
   cd mediassist
   git remote add upstream https://github.com/<upstream-org>/mediassist.git
   ```

### 2. Create a Feature Branch

Always sync with `main` before creating a new branch:

```bash
git checkout main
git pull upstream main
git checkout -b <type>/<short-description>
```

Use clear branch prefixes:
- `feat/` — New features (e.g., `feat/derja-symptom-glossary`, `feat/flutter-offline-cache`)
- `fix/` — Bug fixes (e.g., `fix/sse-stream-timeout`)
- `guardrails/` — Safety prompt or input/output validation updates
- `docs/` — Documentation updates
- `test/` — Unit, widget, or integration tests

### 3. Code & Commit Guidelines

- **Commit style:** Follow [Conventional Commits](https://www.conventionalcommits.org/):
  - `feat(backend): add Arabizi respiratory symptom mappings`
  - `fix(frontend): resolve dark theme contrast on diagnosis cards`
  - `test(guardrails): add emergency red-flag trigger test cases`
- **Secrets & Local State:** Never commit `.env` files with real secrets, SQLite database files (`*.db`), GGUF model weights, or coverage artifacts.
- **Safety & Accessibility:**
  - Any changes to `backend/guardrails.py` or `backend/lang_layer.py` must preserve emergency escalation behavior and medical disclaimer enforcement.
  - Any UI changes in `frontend/lib/` must pass the automated WCAG contrast and accessibility checks in `frontend/test/widget_test.dart`.

### 4. Pre-Pull Request Checklist

Before opening a Pull Request, verify that all checks pass locally:

1. **Backend:** `ruff check .`, `bandit` security scan, and `pytest test_backend.py` pass with no errors.
2. **Frontend:** `flutter analyze --fatal-infos` and `flutter test` pass with zero warnings or infos.
3. **Tests:** New functionality or bug fixes include corresponding tests in `backend/test_backend.py` or `frontend/test/`.

### 5. Submit a Pull Request

Push your branch and open a Pull Request against `main`:

```bash
git push -u origin <type>/<short-description>
```

Include a concise summary of the changes, linked issues (if any), and screenshots or API response examples for UI/endpoint updates.

---

## Medical Safety & Disclaimer

> **Important: ** MediAssist is a **clinical decision-support prototype**, **not** a substitute for professional medical diagnosis or emergency care. Always consult a qualified physician. In case of a medical emergency (such as chest pain with shortness of breath, stroke symptoms, severe bleeding, loss of consciousness, or self-harm risk), **call SAMU `190` (Tunisia) or your local emergency number immediately**.
