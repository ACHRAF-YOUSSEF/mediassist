"""
Voice STT & TTS router for the MediAssist FastAPI backend.

Endpoints:
    POST /v1/audio/tts    - Text-to-Speech via edge-tts with gTTS fallback (auth required)
    POST /v1/audio/stt    - Speech-to-Text via CPU int8 faster-whisper (auth required)
    GET  /v1/audio/voices - Public metadata of supported languages, dialects, and TTS voices
"""

from __future__ import annotations

import asyncio
import io
import logging
import os
import tempfile
import threading
from typing import Annotated, Literal

from fastapi import APIRouter, Depends, File, Form, HTTPException, Response, UploadFile
from pydantic import BaseModel, Field

import lang_layer
from lang_layer import Lang, detect_language

try:
    from auth import get_current_user
except ModuleNotFoundError as exc:
    if exc.name != "auth":
        raise

    async def get_current_user():  # pragma: no cover - only used if auth.py is absent
        raise HTTPException(status_code=503, detail="Authentication module unavailable")


try:
    import aiohttp
    from edge_tts.exceptions import EdgeTTSException

    _EDGE_TTS_LIB_ERRORS: tuple[type[Exception], ...] = (EdgeTTSException, aiohttp.ClientError)
except ImportError:  # pragma: no cover - edge_tts/aiohttp always installed in runtime env
    _EDGE_TTS_LIB_ERRORS = ()

_EDGE_TTS_ERRORS: tuple[type[Exception], ...] = (
    OSError,
    RuntimeError,
    TimeoutError,
    ValueError,
    *_EDGE_TTS_LIB_ERRORS,
)

log = logging.getLogger("uvicorn.error")

router = APIRouter(prefix="/v1/audio", tags=["audio"])

# --------------------------------------------------------------------------- constants & voice catalog
AUDIO_MPEG_MEDIA_TYPE = "audio/mpeg"
VALID_LANGUAGES = ("auto", "en", "fr", "ar", "arabizi")
VALID_DIALECTS = ("tn", "ma", "eg", "lev", "gulf", "msa")
ALLOWED_AUDIO_EXTENSIONS = {".wav", ".webm", ".ogg", ".mp3", ".m4a"}
_WHISPER_LANG_MAP: dict[str, str | None] = {
    "en": "en",
    "fr": "fr",
    "ar": "ar",
    "arabizi": "ar",
    "auto": None,
}
_BAD_AUDIO_KEYWORDS = ("invalid data", "decode", "format", "corrupt")

TUNISIAN_INITIAL_PROMPT = (
    "سخانة، وجيعة في راسي، كرشي توجعني، كحة، ضيق نفس، دوخة، "
    "برشا، توا، شنوة، دواء، طبيب، douleur، fièvre، toux."
)

_VOICE_TN_HEDI = "ar-TN-HediNeural"
_VOICE_SA_ZARIYAH = "ar-SA-ZariyahNeural"
_VOICE_SA_HAMED = "ar-SA-HamedNeural"
_VOICE_FR_DENISE = "fr-FR-DeniseNeural"
_VOICE_EN_JENNY = "en-US-JennyNeural"

DEFAULT_TTS_VOICES: dict[str, str] = {
    "en": _VOICE_EN_JENNY,
    "fr": _VOICE_FR_DENISE,
    "ar": _VOICE_SA_ZARIYAH,
    "arabizi": _VOICE_TN_HEDI,
    "tn": _VOICE_TN_HEDI,
    "ma": "ar-MA-MounaNeural",
    "eg": "ar-EG-SalmaNeural",
    "lev": "ar-LB-LaylaNeural",
    "gulf": _VOICE_SA_ZARIYAH,
    "msa": _VOICE_SA_ZARIYAH,
}


def _voice_entry(
    voice_id: str,
    language: str,
    dialect: str | None,
    gender: str,
    locale: str,
    label: str,
) -> dict[str, str | None]:
    """Build a voice catalog metadata entry."""
    return {
        "id": voice_id,
        "language": language,
        "dialect": dialect,
        "gender": gender,
        "locale": locale,
        "label": label,
    }


VOICE_CATALOG: list[dict[str, str | None]] = [
    # Tunisian Arabic (Derja)
    _voice_entry(_VOICE_TN_HEDI, "ar", "tn", "male", "ar-TN", "Tunisian Arabic — Hedi (Male)"),
    _voice_entry("ar-TN-ReemNeural", "ar", "tn", "female", "ar-TN", "Tunisian Arabic — Reem (Female)"),
    # Moroccan Arabic (Darija)
    _voice_entry("ar-MA-JamalNeural", "ar", "ma", "male", "ar-MA", "Moroccan Arabic — Jamal (Male)"),
    _voice_entry("ar-MA-MounaNeural", "ar", "ma", "female", "ar-MA", "Moroccan Arabic — Mouna (Female)"),
    # Egyptian Arabic
    _voice_entry("ar-EG-SalmaNeural", "ar", "eg", "female", "ar-EG", "Egyptian Arabic — Salma (Female)"),
    _voice_entry("ar-EG-ShakirNeural", "ar", "eg", "male", "ar-EG", "Egyptian Arabic — Shakir (Male)"),
    # Levantine Arabic
    _voice_entry("ar-LB-LaylaNeural", "ar", "lev", "female", "ar-LB", "Levantine Arabic (Lebanon) — Layla (Female)"),
    _voice_entry("ar-LB-RamiNeural", "ar", "lev", "male", "ar-LB", "Levantine Arabic (Lebanon) — Rami (Male)"),
    _voice_entry("ar-JO-SanaNeural", "ar", "lev", "female", "ar-JO", "Levantine Arabic (Jordan) — Sana (Female)"),
    _voice_entry("ar-JO-TaimNeural", "ar", "lev", "male", "ar-JO", "Levantine Arabic (Jordan) — Taim (Male)"),
    _voice_entry("ar-SY-AmanyNeural", "ar", "lev", "female", "ar-SY", "Levantine Arabic (Syria) — Amany (Female)"),
    _voice_entry("ar-SY-LaithNeural", "ar", "lev", "male", "ar-SY", "Levantine Arabic (Syria) — Laith (Male)"),
    # Gulf Arabic
    _voice_entry(_VOICE_SA_ZARIYAH, "ar", "gulf", "female", "ar-SA", "Gulf Arabic (Saudi Arabia) — Zariyah (Female)"),
    _voice_entry(_VOICE_SA_HAMED, "ar", "gulf", "male", "ar-SA", "Gulf Arabic (Saudi Arabia) — Hamed (Male)"),
    _voice_entry("ar-AE-FatimaNeural", "ar", "gulf", "female", "ar-AE", "Gulf Arabic (UAE) — Fatima (Female)"),
    _voice_entry("ar-AE-HamdanNeural", "ar", "gulf", "male", "ar-AE", "Gulf Arabic (UAE) — Hamdan (Male)"),
    # Modern Standard Arabic (MSA)
    _voice_entry(_VOICE_SA_ZARIYAH, "ar", "msa", "female", "ar-SA", "Modern Standard Arabic — Zariyah (Female)"),
    _voice_entry(_VOICE_SA_HAMED, "ar", "msa", "male", "ar-SA", "Modern Standard Arabic — Hamed (Male)"),
    # French
    _voice_entry(_VOICE_FR_DENISE, "fr", None, "female", "fr-FR", "French (France) — Denise (Female)"),
    _voice_entry("fr-FR-HenriNeural", "fr", None, "male", "fr-FR", "French (France) — Henri (Male)"),
    _voice_entry("fr-CA-SylvieNeural", "fr", None, "female", "fr-CA", "French (Canada) — Sylvie (Female)"),
    # English
    _voice_entry(_VOICE_EN_JENNY, "en", None, "female", "en-US", "English (US) — Jenny (Female)"),
    _voice_entry("en-US-AriaNeural", "en", None, "female", "en-US", "English (US) — Aria (Female)"),
    _voice_entry("en-US-GuyNeural", "en", None, "male", "en-US", "English (US) — Guy (Male)"),
    _voice_entry("en-GB-SoniaNeural", "en", None, "female", "en-GB", "English (UK) — Sonia (Female)"),
    _voice_entry("en-GB-RyanNeural", "en", None, "male", "en-GB", "English (UK) — Ryan (Male)"),
]

LANGUAGE_METADATA: list[dict[str, str]] = [
    {"code": "en", "name": "English"},
    {"code": "fr", "name": "French"},
    {"code": "ar", "name": "Arabic"},
    {"code": "arabizi", "name": "Arabizi (Latin-script Arabic)"},
]

DIALECT_METADATA: list[dict[str, str]] = [
    {"code": "tn", "name": "Tunisian Arabic (Derja)"},
    {"code": "ma", "name": "Moroccan/Algerian Arabic (Maghrebi Darija)"},
    {"code": "eg", "name": "Egyptian Arabic"},
    {"code": "lev", "name": "Levantine Arabic"},
    {"code": "gulf", "name": "Gulf Arabic"},
    {"code": "msa", "name": "Modern Standard Arabic (MSA)"},
]

# --------------------------------------------------------------------------- Whisper singleton
_whisper_model = None
_whisper_lock = threading.Lock()


class WhisperLoadError(RuntimeError):
    """Raised when the faster-whisper model fails to initialize."""


def _get_whisper_model():
    global _whisper_model
    if _whisper_model is None:
        with _whisper_lock:
            if _whisper_model is None:
                model_size = os.getenv("WHISPER_MODEL_SIZE", "base")
                try:
                    from faster_whisper import WhisperModel

                    _whisper_model = WhisperModel(model_size, device="cpu", compute_type="int8")
                except Exception as exc:
                    raise WhisperLoadError(f"Failed to load Whisper model '{model_size}': {exc}") from exc
    return _whisper_model


# --------------------------------------------------------------------------- helpers
def _get_tts_voices_map() -> dict:
    voices = getattr(lang_layer, "TTS_VOICES", None)
    return voices if isinstance(voices, dict) else DEFAULT_TTS_VOICES


def _resolve_tts_voice(lang: Lang, voice_override: str | None = None) -> str:
    layer_fn = getattr(lang_layer, "get_tts_voice", None)
    if callable(layer_fn):
        return layer_fn(lang, voice_override)

    if voice_override and voice_override.strip():
        return voice_override.strip()

    voices = _get_tts_voices_map()
    if lang.code in ("ar", "arabizi"):
        key = lang.dialect or ("tn" if lang.code == "arabizi" else "msa")
        if key in voices:
            return voices[key]
        if (lang.code, key) in voices:
            return voices[(lang.code, key)]
        return voices.get("ar", DEFAULT_TTS_VOICES.get(key, DEFAULT_TTS_VOICES["msa"]))
    return voices.get(lang.code, DEFAULT_TTS_VOICES.get(lang.code, DEFAULT_TTS_VOICES["en"]))


async def _synthesize_edge_tts(text: str, voice: str, timeout: float = 30.0) -> bytes:
    import edge_tts

    async def _collect() -> bytes:
        communicate = edge_tts.Communicate(text, voice)
        buf = io.BytesIO()
        async for chunk in communicate.stream():
            if chunk.get("type") == "audio" and chunk.get("data"):
                buf.write(chunk["data"])
        return buf.getvalue()

    return await asyncio.wait_for(_collect(), timeout=timeout)


def _synthesize_gtts_sync(text: str, gtts_lang: str) -> bytes:
    from gtts import gTTS

    buf = io.BytesIO()
    tts = gTTS(text=text, lang=gtts_lang)
    tts.write_to_fp(buf)
    return buf.getvalue()


def _ensure_pyav_compat() -> None:
    """Ensure faster-whisper works with PyAV >= 19 where av.open dropped metadata_errors."""
    import av

    current_open = av.open
    if getattr(current_open, "_mediassist_compat", False):
        return

    def _compat_av_open(file, mode: str = "r", **kwargs):
        try:
            return current_open(file, mode=mode, **kwargs)
        except TypeError as exc:
            if "metadata_errors" in kwargs and "metadata_errors" in str(exc):
                filtered = {k: v for k, v in kwargs.items() if k != "metadata_errors"}
                return current_open(file, mode=mode, **filtered)
            raise

    _compat_av_open._mediassist_compat = True  # type: ignore[attr-defined]
    av.open = _compat_av_open


def _iter_valid_audio_frames(container):
    """Yield decoded audio frames while skipping corrupted trailing packets."""
    import av

    iterator = iter(container.decode(audio=0))
    while True:
        try:
            yield next(iterator)
        except StopIteration:
            break
        except av.error.InvalidDataError:
            continue


def _decode_audio_16k(audio_path: str, sampling_rate: int = 16000):
    """Decode any supported audio container into a 16 kHz mono float32 numpy array."""
    import av
    import numpy as np

    _ensure_pyav_compat()
    resampler = av.AudioResampler(format="s16", layout="mono", rate=sampling_rate)
    raw_buffer = io.BytesIO()

    with av.open(audio_path, mode="r") as container:
        if not container.streams.audio:
            raise ValueError("No audio stream found in uploaded file")
        for frame in _iter_valid_audio_frames(container):
            frame.pts = None
            for resampled in resampler.resample(frame):
                raw_buffer.write(resampled.to_ndarray())
        for flushed in resampler.resample(None):
            raw_buffer.write(flushed.to_ndarray())

    pcm = np.frombuffer(raw_buffer.getbuffer(), dtype=np.int16)
    if pcm.size == 0:
        return np.zeros((0,), dtype=np.float32)
    return pcm.astype(np.float32) / 32768.0


def _run_model_transcribe(model, audio_input, whisper_lang: str | None, initial_prompt: str | None):
    """Invoke WhisperModel.transcribe with Silero VAD and safe fallback."""
    base_kwargs: dict[str, object] = {"language": whisper_lang}
    if initial_prompt is not None:
        base_kwargs["initial_prompt"] = initial_prompt

    vad_kwargs = {
        **base_kwargs,
        "vad_filter": True,
        "vad_parameters": {"min_silence_duration_ms": 500},
    }
    try:
        return model.transcribe(audio_input, **vad_kwargs)
    except (ImportError, RuntimeError, TypeError):
        return model.transcribe(audio_input, **base_kwargs)


def _transcribe_sync(
    audio_path: str,
    whisper_lang: str | None,
    initial_prompt: str | None,
) -> tuple[str, str | None, float]:
    audio_array = _decode_audio_16k(audio_path)
    if audio_array.size == 0:
        return "", None, 0.0

    model = _get_whisper_model()
    segments, info = _run_model_transcribe(model, audio_array, whisper_lang, initial_prompt)
    transcript = " ".join(seg.text.strip() for seg in segments if seg.text and seg.text.strip()).strip()
    detected_lang = getattr(info, "language", None)
    prob = float(getattr(info, "language_probability", 0.0) or 0.0)
    return transcript, detected_lang, prob


def _resolve_audio_extension(filename: str | None) -> str:
    """Return a safe audio file extension from an uploaded filename, defaulting to .wav."""
    _, raw_ext = os.path.splitext((filename or "").lower())
    return raw_ext if raw_ext in ALLOWED_AUDIO_EXTENSIONS else ".wav"


def _map_whisper_language(lang_hint: str) -> str | None:
    """Map an API language hint to a faster-whisper language code (or None for auto-detect)."""
    return _WHISPER_LANG_MAP.get(lang_hint)


async def _transcribe_temp_file(
    audio_bytes: bytes,
    ext: str,
    whisper_lang: str | None,
    initial_prompt: str | None,
) -> tuple[str, str | None, float]:
    """Write uploaded audio to a temp file, run Whisper transcription, and clean up safely."""
    tmp_path: str | None = None
    try:
        with tempfile.NamedTemporaryFile(suffix=ext, delete=False) as tmp:
            tmp.write(audio_bytes)
            tmp_path = tmp.name

        return await asyncio.to_thread(_transcribe_sync, tmp_path, whisper_lang, initial_prompt)
    except WhisperLoadError as exc:
        raise HTTPException(status_code=502, detail=str(exc)) from exc
    except ValueError as exc:
        raise HTTPException(status_code=400, detail=f"Invalid audio file: {exc}") from exc
    except Exception as exc:
        exc_msg = str(exc).lower()
        status = 400 if any(k in exc_msg for k in _BAD_AUDIO_KEYWORDS) else 502
        raise HTTPException(status_code=status, detail=f"STT transcription failed: {exc}") from exc
    finally:
        if tmp_path and os.path.exists(tmp_path):
            try:
                os.unlink(tmp_path)
            except OSError as exc:
                log.debug("Failed to remove temporary audio file %s: %s", tmp_path, exc)


def _audio_response(audio_bytes: bytes, voice_header: str, engine: str) -> Response:
    """Create an MP3 Response with TTS engine metadata headers."""
    return Response(
        content=audio_bytes,
        media_type=AUDIO_MPEG_MEDIA_TYPE,
        headers={
            "X-TTS-Voice": voice_header,
            "X-TTS-Engine": engine,
        },
    )


# --------------------------------------------------------------------------- schemas
class TTSRequest(BaseModel):
    """Request payload for text-to-speech synthesis."""

    text: str = Field(min_length=1, max_length=4000)
    language: Literal["auto", "en", "fr", "ar", "arabizi"] = "auto"
    dialect: Literal["tn", "ma", "eg", "lev", "gulf", "msa"] | None = None
    voice: str | None = None


# --------------------------------------------------------------------------- endpoints
@router.post("/tts")
async def text_to_speech(
    req: TTSRequest,
    _user: Annotated[dict, Depends(get_current_user)],
):
    """Synthesize speech audio via edge-tts with automatic gTTS fallback."""
    text = req.text.strip()
    if not text:
        raise HTTPException(status_code=400, detail="Text must not be empty")

    lang = detect_language(text, req.language, req.dialect)
    selected_voice = _resolve_tts_voice(lang, req.voice)

    edge_error: Exception | None = None
    try:
        audio_bytes = await _synthesize_edge_tts(text, selected_voice)
        if audio_bytes:
            return _audio_response(audio_bytes, selected_voice, "edge-tts")
        edge_error = RuntimeError("edge-tts returned empty audio")
    except _EDGE_TTS_ERRORS as exc:
        edge_error = exc

    log.warning("edge-tts failed (%s); falling back to gTTS", edge_error)

    gtts_lang = "ar" if lang.code in ("ar", "arabizi") else lang.code
    try:
        mp3_bytes = await asyncio.to_thread(_synthesize_gtts_sync, text, gtts_lang)
        if not mp3_bytes:
            raise RuntimeError("gTTS returned empty audio")
        return _audio_response(mp3_bytes, f"gtts-{gtts_lang}", "gtts")
    except Exception as gtts_error:
        raise HTTPException(
            status_code=502,
            detail=f"TTS synthesis failed: edge-tts ({edge_error}); gTTS ({gtts_error})",
        ) from gtts_error


@router.post("/stt")
async def speech_to_text(
    file: Annotated[UploadFile, File(...)],
    _user: Annotated[dict, Depends(get_current_user)],
    language: Annotated[str, Form()] = "auto",
    dialect: Annotated[str | None, Form()] = None,
):
    """Transcribe uploaded audio using faster-whisper and detect language/dialect."""
    audio_bytes = await file.read()
    if not audio_bytes:
        raise HTTPException(status_code=400, detail="Uploaded audio file is empty")

    lang_hint = (language or "auto").strip().lower()
    dialect_hint = dialect.strip().lower() if dialect and dialect.strip() else None

    whisper_lang = _map_whisper_language(lang_hint)
    initial_prompt = TUNISIAN_INITIAL_PROMPT if lang_hint in ("auto", "ar", "arabizi") else None
    ext = _resolve_audio_extension(file.filename)

    transcript_text, whisper_detected_lang, lang_prob = await _transcribe_temp_file(
        audio_bytes, ext, whisper_lang, initial_prompt
    )

    detect_hint = lang_hint if lang_hint in VALID_LANGUAGES else "auto"
    valid_dialect = dialect_hint if dialect_hint in VALID_DIALECTS else None
    detected = detect_language(transcript_text, hint=detect_hint, dialect=valid_dialect)

    return {
        "text": transcript_text,
        "language": detected.code,
        "dialect": detected.dialect,
        "whisper_language": whisper_detected_lang,
        "language_probability": round(float(lang_prob), 4),
    }


@router.get("/voices")
async def list_voices():
    """Return supported languages, dialects, defaults, and available neural TTS voices."""
    raw_defaults = _get_tts_voices_map()
    defaults = {
        "/".join(str(part) for part in k) if isinstance(k, tuple) else str(k): v
        for k, v in raw_defaults.items()
    }
    return {
        "languages": LANGUAGE_METADATA,
        "dialects": DIALECT_METADATA,
        "defaults": defaults,
        "voices": VOICE_CATALOG,
    }
