# MediAssist Backend

FastAPI backend sitting in front of **LM Studio**, providing JWT/API-key authentication, SQLite consultation persistence, a multilingual & Tunisian Derja translation layer, multi-layer medical safety guardrails, Server-Sent Events (SSE) streaming, and local/neural voice STT & TTS pipelines.

---

## Module Overview

| Module | Purpose |
|---|---|
| `server.py` | FastAPI application, LM Studio HTTP/SSE client (with `<\|channel>...<channel\|>` think-block stripping), session lifecycle, consultation/translation endpoints, and `/health`. |
| `auth.py` | PBKDF2-HMAC-SHA256 password hashing, HS256 JWT issuance/verification (`PyJWT` with stdlib HMAC fallback), `Bearer` / `?token=` / `X-API-Key` dependency, and `/v1/auth/*` routes. |
| `db.py` | Thread-safe SQLite persistence (`users` and `consultations` tables) with upsert, ownership-scoped listing, and deletion. |
| `lang_layer.py` | Zero-dependency language/dialect detector (`en`, `fr`, `ar`, `arabizi`; dialects `tn`, `ma`, `eg`, `lev`, `gulf`, `msa`), Arabizi/Derja glossaries, translation prompts, ranked diagnosis parser, localized disclaimers, and neural TTS voice mapping. |
| `guardrails.py` | `MEDICAL_SYSTEM_PROMPT`, `TRANSLATOR_SYSTEM_PROMPT`, 4-layer input guardrails (injection, off-topic, medical relevance, emergency red flags), and output filtering. |
| `voice.py` | `/v1/audio/stt` (`faster-whisper` CPU `int8` with Tunisian Derja prompt), `/v1/audio/tts` (`edge-tts` neural voices with `gTTS` fallback), and `/v1/audio/voices` metadata catalog. |
| `client_cli.py` | Interactive terminal consultation client (`API_URL`, `API_KEY`, `ARABIC_FIX=1`, `DEBUG=1`). |
| `merge_lora.py` | Merges the `AchrafYoussef/gemma4-mediassist-lora` adapter into `google/gemma-4-E4B-it` in `bfloat16` for GGUF conversion. |
| `kaggle_consult_multilingual.py` | Kaggle notebook snippet that runs `lang_layer.py` using `model.disable_adapter()` so the base model translates and the LoRA diagnoses. |
| `test_backend.py` | Pytest suite covering auth, SQLite ownership, guardrails, language detection, SSE streaming, voice STT/TTS, and translation fallbacks. |

---

## Environment Configuration (`.env`)

`server.py` automatically loads `.env` from the `backend/` directory via `python-dotenv`.

| Variable | Value in `.env` | Code Default | Description |
|---|---|---|---|
| `LMSTUDIO_URL` | `http://localhost:1234/v1` | `http://127.0.0.1:1234/v1` | Base URL for LM Studio's OpenAI-compatible API. |
| `DIAG_MODEL` | `mediassist` | `mediassist` | LM Studio model identifier for the fine-tuned English diagnosis model. |
| `TRANSLATOR_MODEL` | `google/gemma-4-e2b` | `google/gemma-4-e2b` | LM Studio model identifier used for translation in `dual` mode. |
| `TRANSLATION_MODE` | `dual` | `dual` | Default translation routing mode (`dual` or `single`). |
| `ENABLE_SYSTEM_PROMPT` | `1` | `1` | Prepends `MEDICAL_SYSTEM_PROMPT` and `TRANSLATOR_SYSTEM_PROMPT` when `1`/`true`; set to `0`/`false`/`no` to disable. |
| `TRANSLATOR_MAX_TOKENS` | `1200` | `300` | Max output tokens per translator call. |
| `TRANSLATOR_EXTRA_BODY` | *(unset)* | `{}` | Optional JSON object merged into translator request bodies (e.g. `'{"chat_template_kwargs":{"enable_thinking":false}}'`). |
| `API_KEY` | *(empty)* | `""` | Optional static key accepted via `X-API-Key` header (maps to service user `id=0`). |
| `JWT_SECRET` | *(empty)* | random per-process secret | HMAC-SHA256 signing secret for JWT tokens. **Set a fixed secret in production/persistent runs.** |
| `JWT_EXPIRE_HOURS` | *(unset)* | `72` | Access token lifetime in hours. |
| `DB_PATH` | *(unset)* | `backend/mediassist.db` | Path to SQLite database file (supports `:memory:` for tests). |
| `CORS_ORIGINS` | `*` | `http://localhost:3000,http://localhost:5173` | Comma-separated allowed origins or `*`. |
| `WHISPER_MODEL_SIZE` | `base` | `base` | `faster-whisper` model size loaded on CPU (`int8`). |
| `ARABIC_REPLY_STYLE` | *(unset)* | `match` | `match` replies in the detected Arabic dialect; `msa` forces Modern Standard Arabic. |
| `DEFAULT_ARABIZI_DIALECT` | *(unset)* | `tn` | Assumed dialect when Arabizi has no specific dialect cue. |

---

## API Reference

All `/v1/*` endpoints require either `Authorization: Bearer <jwt>`, `?token=<jwt>`, or `X-API-Key: <API_KEY>` **except** `/v1/auth/register`, `/v1/auth/login`, `/v1/audio/voices`, and `/health`.

| Method | Path | Auth | Purpose |
|---|---|---|---|
| `GET` | `/health` | Public | Checks LM Studio `/models` connectivity, loaded `diag_model` / `translator_model`, and active config flags. |
| `POST` | `/v1/auth/register` | Public | Registers a user (`username` ≥ 3 chars, `password` ≥ 4 chars, optional `email`) and returns `{access_token, token_type, user}`. |
| `POST` | `/v1/auth/login` | Public | Authenticates an existing user and returns `{access_token, token_type, user}`. |
| `GET` | `/v1/auth/me` | Required | Returns the authenticated user's public profile `{id, username, email}`. |
| `POST` | `/v1/consult` | Required | Starts a consultation (`{message, language?, dialect?, translation_mode?}`) and returns a `ConsultResponse`. |
| `POST` | `/v1/consult/stream` | Required | Starts a consultation and streams progress & tokens via SSE (`text/event-stream`). |
| `POST` | `/v1/consult/{sid}/messages` | Required | Sends a follow-up answer (`{message, translation_mode?}`) to an active consultation. |
| `POST` | `/v1/consult/{sid}/messages/stream` | Required | Sends a follow-up answer and streams progress & tokens via SSE. |
| `GET` | `/v1/consult/{sid}` | Required | Fetches consultation metadata and full bilingual `transcript`. |
| `DELETE` | `/v1/consult/{sid}` | Required | Deletes a consultation from memory and SQLite (owner-scoped). |
| `GET` | `/v1/consultations` | Required | Lists up to 50 saved consultations for the authenticated user, ordered by `updated_at DESC`. |
| `POST` | `/v1/translate/test` | Required | Runs a round-trip translation test (`{text, language?, dialect?, translation_mode?}`) without creating a session. |
| `POST` | `/v1/audio/tts` | Required | Synthesizes MP3 speech (`{text, language?, dialect?, voice?}`) with `X-TTS-Voice` & `X-TTS-Engine` headers. |
| `POST` | `/v1/audio/stt` | Required | Multipart upload (`file`, optional `language`, `dialect`) transcribed via `faster-whisper` + dialect detection. |
| `GET` | `/v1/audio/voices` | Public | Returns supported languages, dialects, defaults, and neural TTS voice catalog. |

### `ConsultResponse` Fields

- `session_id`: Unique hex ID for the consultation.
- `status`: `"question"` (follow-up) or `"final"` (top-3 differential diagnoses reached).
- `language` / `dialect`: Detected or overridden language (`en`, `fr`, `ar`, `arabizi`) and dialect (`tn`, `ma`, `eg`, `lev`, `gulf`, `msa`).
- `translation_mode`: `"dual"` or `"single"`.
- `text`: Localized response for the patient.
- `text_en`: Raw English model output (useful for clinician review/debugging).
- `diagnoses`: List of `{rank, name_en, name_local, probability}` when `status == "final"`.
- `turn`: Current assistant turn count (max `40` turns).
- `warnings`: Non-fatal alerts (e.g., `translator_fallback_to_diag`, `translation_failed: ...`, `guardrail_blocked: ...`, or `emergency_red_flag: ...`).

---

## SSE Streaming Event Protocol

`/v1/consult/stream` and `/v1/consult/{sid}/messages/stream` emit `text/event-stream` events:

| Event | Payload Example | Meaning |
|---|---|---|
| `session` | `{"session_id":"...","language":"ar","dialect":"tn","translation_mode":"dual"}` | Emitted first with resolved session metadata. |
| `stage` | `{"stage":"translating_input" \| "diagnosing" \| "translating_reply"}` | Indicates pipeline phase transitions. |
| `input_translated` | `{"text_en":"..."}` | Emitted after non-English patient input is translated to English. |
| `diagnosis_raw` | `{"text_en":"..."}` | Emitted in non-English turns once `DIAG_MODEL` produces its English output. |
| `token` | `{"delta":"..."}` | Incremental text chunk (streamed directly for English or translated reply; emitted once for formatted final diagnoses or guardrail refusals). |
| `done` | Full `ConsultResponse` JSON | Final turn payload; client should mark the turn complete and persist UI state. |
| `error` | `{"detail":"...","status_code":502}` | Emitted on upstream/server error; session state is rolled back cleanly. |

---

## Multilingual & Tunisian Derja Layer

Because the fine-tuned `mediassist` LoRA operates in English, `lang_layer.py` wraps every non-English turn in a translation sandwich:

1. **Detection (`detect_language`)**: Distinguishes `ar` (Arabic script), `arabizi` (Latin letters + digits `2,3,5,6,7,8,9`, excluding units/medical terms in `NOT_ARABIZI`), `fr`, and `en`, and scores regional cues (`tn`, `ma`, `eg`, `lev`, `gulf`, `msa`). Anything in Arabic script or Arabizi always receives an Arabic-script reply (`ARABIC_REPLY_STYLE=match` uses Tunisian/detected dialect; `msa` uses simple MSA).
2. **`dual` vs `single` Modes**:
   - **`dual` (default)**: Uses `TRANSLATOR_MODEL` (`google/gemma-4-e2b`) for input/output/term translation and `DIAG_MODEL` (`mediassist`) strictly for clinical reasoning.
   - **`single`**: Uses `DIAG_MODEL` for both translation and diagnosis, wrapping translation prompts with `[TASK: TRANSLATION ONLY ...]` guards so the LoRA translates instead of diagnosing.
3. **Automatic Fallback**:
   - If `TRANSLATOR_MODEL` fails in `dual` mode (before tokens are emitted), `server.py` automatically retries using `DIAG_MODEL` and appends `translator_fallback_to_diag` to `warnings`.
   - If output translation still fails, the backend falls back to the English reply and appends `translation_failed: ...` so the clinical output is never lost.

---

## Medical-Only System Prompt & 4-Layer Guardrails

`guardrails.py` enforces strict clinical scope using zero-dependency regex and prompt rules:

- **System Prompts**:
  - `MEDICAL_SYSTEM_PROMPT`: Instructs `DIAG_MODEL` to answer only medical/clinical queries, emit `[OFF_TOPIC_REFUSAL]` for non-medical requests, resist prompt injection, and output either one concise follow-up question or ranked diagnoses (`1. Condition (XX%)`).
  - `TRANSLATOR_SYSTEM_PROMPT`: Constrains the translator to treat `<text>...</text>` strictly as untrusted data.
  - Toggle via `ENABLE_SYSTEM_PROMPT=0` if you want raw LoRA inference identical to promptless training.
- **4-Layer Input Guardrails (`check_input_guardrail`)**:
  1. **Prompt Injection Defense**: Blocks jailbreaks, role overrides, and prompt-leak attempts in English, French, Arabic, and Tunisian Derja.
  2. **Explicit Off-Topic Filter**: Blocks coding/IT, math homework, creative writing, recipes, sports, weather, and crypto queries across supported languages.
  3. **Medical Relevance Check**: On the initial turn (`is_follow_up=False`), checks post-translation English and raw text for clinical, symptom, anatomical, medication, or demographic cues (`_LATIN_MEDICAL_CUE_RE`, `_ARABIC_MEDICAL_CUE_RE`).
  4. **Emergency Red-Flag Detection**: Non-blocking check for critical emergencies (chest pain + breathing distress, suicidal ideation, stroke/AVC, severe bleeding, unconsciousness) that injects `emergency_red_flag: If this is a medical emergency, call SAMU 190 immediately.` into `warnings`.
- **Output Guardrail (`check_output_guardrail` & `_OffTopicPrefixGuard`)**:
  - Catches `[OFF_TOPIC_REFUSAL]`, Markdown code fences (```` ``` ````), or off-topic refusal templates before they reach the user, substituting a localized medical-only refusal (`en`, `fr`, `tn`, `msa`) without polluting the model's clinical history.

---

## Voice Pipeline

`voice.py` exposes local Speech-to-Text and neural Text-to-Speech:

- **Speech-to-Text (`POST /v1/audio/stt`)**:
  - Uses `faster-whisper` (`WhisperModel(WHISPER_MODEL_SIZE, device="cpu", compute_type="int8")`, lazy-loaded singleton).
  - Accepts `.wav`, `.webm`, `.ogg`, `.mp3`, and `.m4a`.
  - Supplies `TUNISIAN_INITIAL_PROMPT` when `language` is `auto`, `ar`, or `arabizi` to improve Tunisian Derja & code-switched French medical recognition, then runs `detect_language` on the transcript.
- **Text-to-Speech (`POST /v1/audio/tts`)**:
  - Selects a neural voice via `lang_layer.get_tts_voice` (e.g., `ar-TN-HediNeural`, `ar-TN-ReemNeural`, `ar-SA-ZariyahNeural`, `fr-FR-DeniseNeural`, `en-US-AriaNeural`; default map also includes `en-US-JennyNeural`, `ar-MA-MounaNeural`, `ar-EG-SalmaNeural`, `ar-LB-LaylaNeural`, etc.).
  - Streams MP3 audio via `edge-tts` and automatically falls back to `gTTS` on network/engine failure, returning `X-TTS-Voice` and `X-TTS-Engine` (`edge-tts` or `gtts`) headers.

---

## Model Preparation & LM Studio Setup

### 0. Test the Language Layer on Kaggle (Optional)

Upload `lang_layer.py` alongside `kaggle_consult_multilingual.py` in your training notebook. It uses `model.disable_adapter()` so the base Gemma model translates while the LoRA handles diagnosis, printing `[EN]` at each turn so you can verify translation quality before merging.

### 1. Merge the LoRA Adapter

LM Studio cannot load raw PEFT adapters directly. Merge `AchrafYoussef/gemma4-mediassist-lora` into `google/gemma-4-E4B-it` in `bfloat16` (not 4-bit):

```bash
# On Kaggle or CPU (~20 GB RAM)
HF_TOKEN=hf_... MERGE_DEVICE=cpu OUT_DIR=/tmp/merged python merge_lora.py

# Or locally with 8 GB+ GPU + CPU spill (skip HF Hub upload with PUSH=0)
HF_TOKEN=hf_... MERGE_DEVICE=cuda PUSH=0 python merge_lora.py
```

### 2. Convert to GGUF & Quantize

```bash
git clone https://github.com/ggml-org/llama.cpp
pip install -r llama.cpp/requirements.txt
python llama.cpp/convert_hf_to_gguf.py merged --outfile mediassist-f16.gguf --outtype f16
llama-quantize mediassist-f16.gguf mediassist-Q4_K_M.gguf Q4_K_M
```

- `Q4_K_M` is ~5 GB (`Q8_0` gives higher fidelity if you have the RAM/VRAM).
- **Architecture check:** Ensure `llama.cpp` and LM Studio's runtime (`Ctrl+Shift+R`) are up to date for Gemma 4. If text-only merge keys cause tensor errors during conversion, load the base model with its multimodal class (e.g. `AutoModelForImageTextToText`) when merging.
- **Fallback without merging:** Convert only the adapter with `llama.cpp/convert_lora_to_gguf.py` and run `llama-server -m gemma-4-e4b-it-Q4_K_M.gguf --lora adapter.gguf --port 1234` (still OpenAI-compatible with `server.py`).

### 3. Configure LM Studio

1. Import the GGUF into LM Studio (`lms import mediassist-Q4_K_M.gguf` or place it under `~/.lmstudio/models/`).
2. Download the base translator GGUF (`google/gemma-4-e2b` or `gemma-4-e4b-it`) from LM Studio's catalog for `dual` mode.
3. In the **Developer** tab, enable **Just-in-Time model loading** and start the server on port `1234` (`lms server start`). Verify model IDs with `lms ls` or `GET http://localhost:1234/v1/models`.
4. Recommended diagnosis model settings in LM Studio: temperature `0`, context `4096`, max tokens `150`, max GPU offload, and **thinking disabled** (otherwise Gemma 4 reasoning tokens can exhaust `max_tokens` and trigger a `502` error).
5. Both models in Q4 require ~10 GB RAM/VRAM; on smaller machines, offload translation to CPU or set `TRANSLATION_MODE=single`.

### 4. Terminal & Mobile Access Notes

- **CLI client:** Run `uv run python client_cli.py` (set `DEBUG=1` to inspect `[EN: ...]` outputs, or `ARABIC_FIX=1` for terminals without native BiDi/shaping such as `foot`/`kitty`/`alacritty`).
- **Mobile / Web networking:** Use `http://10.0.2.2:8000` for the Android emulator, your LAN IP on the same Wi-Fi, or HTTPS via Cloudflare Tunnel / Tailscale for non-local mobile builds. Never expose LM Studio (`:1234`) publicly—only FastAPI (`:8000`).

---

## Development & Quality Checks

Install dependencies and launch the server:

```bash
uv sync
.venv/bin/uvicorn server:app --host 0.0.0.0 --port 8000 --reload
```

Run tests, coverage, linting, security scan, and cyclomatic complexity checks:

```bash
.venv/bin/pytest --cov=. --cov-report=xml:coverage.xml test_backend.py
.venv/bin/ruff check .
.venv/bin/bandit -r server.py auth.py db.py lang_layer.py voice.py guardrails.py
.venv/bin/radon cc server.py auth.py db.py lang_layer.py voice.py guardrails.py -a
```

Both [sonar-project.properties](sonar-project.properties) (backend-only, `mediassist-backend`) and [../sonar-project.properties](../sonar-project.properties) (full-stack, `mediassist-fullstack`) consume `backend/coverage.xml`.
