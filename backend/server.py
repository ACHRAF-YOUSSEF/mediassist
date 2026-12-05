"""
MediAssist backend: FastAPI in front of LM Studio, with the Arabic/French language layer,
SQLite persistence, JWT/API-Key auth, SSE streaming, and voice STT/TTS routes.

    uvicorn server:app --host 0.0.0.0 --port 8000

Env vars: LMSTUDIO_URL, DIAG_MODEL, TRANSLATOR_MODEL, TRANSLATION_MODE,
          TRANSLATOR_EXTRA_BODY, TRANSLATOR_MAX_TOKENS, API_KEY, JWT_SECRET, CORS_ORIGINS
"""

from __future__ import annotations

import asyncio
import json
import logging
import os
import re
import time
import uuid
from collections.abc import AsyncIterator, Callable
from contextlib import asynccontextmanager
from dataclasses import dataclass, field
from pathlib import Path
from typing import Annotated, Any, Literal, NoReturn

import httpx
from dotenv import load_dotenv
from fastapi import APIRouter, Depends, FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import StreamingResponse
from pydantic import BaseModel, Field

load_dotenv(Path(__file__).resolve().parent / ".env")

import db  # noqa: E402
from auth import get_current_user  # noqa: E402
from auth import router as auth_router  # noqa: E402
from guardrails import (  # noqa: E402
    MEDICAL_SYSTEM_PROMPT,
    TRANSLATOR_SYSTEM_PROMPT,
    GuardrailResult,
    check_input_guardrail,
    check_output_guardrail,
)
from lang_layer import (  # noqa: E402
    Lang,
    build_diagnosis_report,
    detect_language,
    from_english_prompt,
    get_starter_suggestions,
    infer_question_ui,
    parse_diagnoses,
    parse_final_diagnosis,
    parse_terms_json,
    render_final,
    terms_prompt,
    to_english_prompt,
)
from voice import router as voice_router  # noqa: E402

MODE_DUAL = "dual"
MODE_SINGLE = "single"
STAGE_TRANSLATING_INPUT = "translating_input"
STAGE_DIAGNOSING = "diagnosing"
STAGE_TRANSLATING_REPLY = "translating_reply"

_ROLE_USER = "user"
_ROLE_ASSISTANT = "assistant"
_ROLE_SYSTEM = "system"
_OFF_TOPIC_MARKER = "[off_topic_refusal]"
_OFF_TOPIC_PREFIX_LIMIT = 22
_CHAT_COMPLETIONS_PATH = "/chat/completions"
_LMSTUDIO_ERROR_PREFIX = "LM Studio error: "
_WARN_TRANSLATOR_FALLBACK = "translator_fallback_to_diag"
_WARN_TRANSLATION_FAILED_PREFIX = "translation_failed: "
_ERR_NOT_AUTHORIZED = "Not authorized to access this consultation"
_ERR_UNKNOWN_SESSION = "Unknown or expired session"
_SSE_MEDIA_TYPE = "text/event-stream"
_SSE_HEADERS = {"Cache-Control": "no-cache", "X-Accel-Buffering": "no"}
_DIAG_MAX_TOKENS = 200

LMSTUDIO_URL = os.getenv("LMSTUDIO_URL", "http://127.0.0.1:1234/v1")
DIAG_MODEL = os.getenv("DIAG_MODEL", "mediassist")
TRANSLATOR_MODEL = os.getenv("TRANSLATOR_MODEL", "google/gemma-4-e2b")
_raw_translation_mode = os.getenv("TRANSLATION_MODE", MODE_DUAL).strip().lower()
DEFAULT_TRANSLATION_MODE = _raw_translation_mode if _raw_translation_mode in (MODE_DUAL, MODE_SINGLE) else MODE_DUAL
# Extra JSON body fields for translator calls, e.g. '{"chat_template_kwargs":{"enable_thinking":false}}'
TRANSLATOR_EXTRA = json.loads(os.getenv("TRANSLATOR_EXTRA_BODY", "").strip() or "{}")
# Token budget per translation call; raise only as a stopgap while the translator still "thinks".
TRANSLATOR_MAX_TOKENS = int(os.getenv("TRANSLATOR_MAX_TOKENS", "300"))
_raw_cors = os.getenv("CORS_ORIGINS", "http://localhost:3000,http://localhost:5173").strip()
CORS_ORIGINS = ["*"] if _raw_cors == "*" else [o.strip() for o in _raw_cors.split(",") if o.strip()]
MAX_TURNS = 40
SESSION_TTL = 2 * 3600
ENABLE_SYSTEM_PROMPT = os.getenv("ENABLE_SYSTEM_PROMPT", "1").strip().lower() not in ("0", "false", "no")

log = logging.getLogger("uvicorn.error")
THINK_RE = re.compile(r"<\|channel>.*?<channel\|>", re.DOTALL)  # leaked Gemma 4 thinking blocks
_THINK_OPEN = "<|channel>"
_THINK_CLOSE = "<channel|>"

http: httpx.AsyncClient
sem: asyncio.Semaphore


@asynccontextmanager
async def lifespan(_app: FastAPI):
    """Initialize SQLite schema and shared HTTP client / semaphore for the app lifecycle."""
    global http, sem
    db.init_db()
    http = httpx.AsyncClient(base_url=LMSTUDIO_URL, timeout=180)
    sem = asyncio.Semaphore(2)
    yield
    await http.aclose()


app = FastAPI(title="MediAssist API", version="1.0", lifespan=lifespan)
app.add_middleware(
    CORSMiddleware,
    allow_origins=CORS_ORIGINS,
    allow_methods=["*"],
    allow_headers=["*"],
    expose_headers=["X-TTS-Voice", "X-TTS-Engine"],
)

router = APIRouter(prefix="/v1", dependencies=[Depends(get_current_user)])


# ----------------------------------------------------------------------------- LM Studio calls
async def llm(model: str, messages: list, max_tokens: int = _DIAG_MAX_TOKENS, extra: dict | None = None) -> str:
    """Call LM Studio chat completions synchronously and return stripped assistant content."""
    async with sem:
        try:
            r = await http.post(
                _CHAT_COMPLETIONS_PATH,
                json={
                    "model": model,
                    "messages": messages,
                    "max_tokens": max_tokens,
                    "temperature": 0,
                    **(extra or {}),
                },
            )
            r.raise_for_status()
        except httpx.HTTPError as exc:
            raise HTTPException(502, f"{_LMSTUDIO_ERROR_PREFIX}{exc}") from exc
    choice = r.json()["choices"][0]
    msg = choice.get("message", {})
    text = THINK_RE.sub("", msg.get("content") or "").strip()
    if not text:
        if msg.get("reasoning_content"):
            detail = (
                f"'{model}' spent all {max_tokens} tokens on reasoning (thinking is ON) and returned no answer. "
                "Turn thinking off for this model in LM Studio."
            )
        else:
            detail = (
                f"Empty reply from '{model}' (finish_reason={choice.get('finish_reason')}, "
                f"message fields={sorted(msg)}). Check the model id."
            )
        log.warning(detail)
        raise HTTPException(502, detail)
    return text


def _trailing_tag_prefix_len(text: str, tag: str) -> int:
    """Return length of the longest suffix of `text` that is a non-empty prefix of `tag`."""
    limit = min(len(text), len(tag) - 1)
    for k in range(limit, 0, -1):
        if tag.startswith(text[-k:]):
            return k
    return 0


class _ThinkBlockFilter:
    """Stateful stream filter stripping `<|channel>...<channel|>` reasoning blocks across chunks."""

    def __init__(self) -> None:
        self._buf = ""
        self._in_think = False
        self.yielded_any = False
        self.saw_reasoning = False

    def _emit_visible(self, visible: str, pieces: list[str]) -> None:
        if not self.yielded_any:
            visible = visible.lstrip()
        if visible:
            self.yielded_any = True
            pieces.append(visible)

    def _consume_outside_think(self, pieces: list[str]) -> bool:
        idx = self._buf.find(_THINK_OPEN)
        if idx != -1:
            self._emit_visible(self._buf[:idx], pieces)
            self._buf = self._buf[idx + len(_THINK_OPEN) :]
            self._in_think = True
            self.saw_reasoning = True
            return True
        hold = _trailing_tag_prefix_len(self._buf, _THINK_OPEN)
        visible = self._buf[:-hold] if hold else self._buf
        self._buf = self._buf[-hold:] if hold else ""
        self._emit_visible(visible, pieces)
        return False

    def _consume_inside_think(self) -> bool:
        idx = self._buf.find(_THINK_CLOSE)
        if idx != -1:
            self._buf = self._buf[idx + len(_THINK_CLOSE) :]
            self._in_think = False
            return True
        keep = len(_THINK_CLOSE) - 1
        if len(self._buf) > keep:
            self._buf = self._buf[-keep:]
        return False

    def feed(self, chunk: str) -> str:
        """Consume a delta chunk and return any visible text ready to stream."""
        self._buf += chunk
        pieces: list[str] = []
        while self._buf:
            keep_going = (
                self._consume_inside_think()
                if self._in_think
                else self._consume_outside_think(pieces)
            )
            if not keep_going:
                break
        return "".join(pieces)

    def flush(self) -> str:
        """Flush any trailing buffered characters once the upstream stream ends."""
        if self._in_think or not self._buf:
            return ""
        visible = self._buf.lstrip() if not self.yielded_any else self._buf
        self._buf = ""
        if visible:
            self.yielded_any = True
            return visible
        return ""


def _parse_sse_data_line(line: str) -> tuple[bool, dict | None]:
    """Parse an SSE data line into `(is_done, payload_dict)`."""
    if not line or not line.startswith("data:"):
        return False, None
    raw = line[5:].strip()
    if raw == "[DONE]":
        return True, None
    try:
        return False, json.loads(raw)
    except json.JSONDecodeError:
        return False, None


def _process_sse_payload(payload: dict, think_filter: _ThinkBlockFilter) -> tuple[str | None, str]:
    """Extract finish_reason and filtered delta content from a decoded SSE chunk."""
    choices = payload.get("choices") or []
    if not choices:
        return None, ""
    choice = choices[0]
    finish_reason = choice.get("finish_reason")
    delta = choice.get("delta") or {}
    if delta.get("reasoning_content"):
        think_filter.saw_reasoning = True
    content = delta.get("content") or ""
    visible = think_filter.feed(content) if content else ""
    return finish_reason, visible


def _raise_empty_stream_error(
    model: str,
    max_tokens: int,
    saw_reasoning: bool,
    finish_reason: str | None,
) -> NoReturn:
    """Log and raise HTTP 502 when a streaming call produced no visible tokens."""
    if saw_reasoning:
        detail = (
            f"'{model}' spent all {max_tokens} tokens on reasoning (thinking is ON) and returned no answer. "
            "Turn thinking off for this model in LM Studio."
        )
    else:
        detail = f"Empty reply from '{model}' (finish_reason={finish_reason}). Check the model id."
    log.warning(detail)
    raise HTTPException(502, detail)


async def _iter_sse_deltas(
    response: httpx.Response,
    think_filter: _ThinkBlockFilter,
    meta: dict[str, str | None],
) -> AsyncIterator[str]:
    """Read SSE lines from an upstream httpx response and yield filtered visible chunks."""
    if response.is_error:
        await response.aread()
        response.raise_for_status()

    async for line in response.aiter_lines():
        is_done, payload = _parse_sse_data_line(line)
        if is_done:
            break
        if payload is None:
            continue
        chunk_finish, visible = _process_sse_payload(payload, think_filter)
        if chunk_finish is not None:
            meta["finish_reason"] = chunk_finish
        if visible:
            yield visible


async def llm_stream(
    model: str,
    messages: list,
    max_tokens: int = _DIAG_MAX_TOKENS,
    extra: dict | None = None,
) -> AsyncIterator[str]:
    """Stream text deltas from LM Studio while stripping `<|channel>...<channel|>` blocks."""
    think_filter = _ThinkBlockFilter()
    meta: dict[str, str | None] = {"finish_reason": None}

    async with sem:
        try:
            async with http.stream(
                "POST",
                _CHAT_COMPLETIONS_PATH,
                json={
                    "model": model,
                    "messages": messages,
                    "max_tokens": max_tokens,
                    "temperature": 0,
                    "stream": True,
                    **(extra or {}),
                },
            ) as response:
                async for visible in _iter_sse_deltas(response, think_filter, meta):
                    yield visible
        except httpx.HTTPError as exc:
            raise HTTPException(502, f"{_LMSTUDIO_ERROR_PREFIX}{exc}") from exc

    trailing = think_filter.flush()
    if trailing:
        yield trailing

    if not think_filter.yielded_any:
        _raise_empty_stream_error(model, max_tokens, think_filter.saw_reasoning, meta["finish_reason"])


def _build_diag_messages(history: list[dict]) -> list[dict]:
    """Prepend the medical system prompt to conversation history when enabled."""
    if ENABLE_SYSTEM_PROMPT:
        return [{"role": _ROLE_SYSTEM, "content": MEDICAL_SYSTEM_PROMPT}, *history]
    return list(history)


def _build_translator_messages(prompt: str) -> list[dict]:
    """Build chat messages for translator calls, prepending the translator system prompt when enabled."""
    messages: list[dict] = []
    if ENABLE_SYSTEM_PROMPT:
        messages.append({"role": _ROLE_SYSTEM, "content": TRANSLATOR_SYSTEM_PROMPT})
    messages.append({"role": _ROLE_USER, "content": prompt})
    return messages


async def _translate_with_mode(
    prompt_fn: Callable[..., str],
    *args,
    mode: str,
    max_tokens: int = TRANSLATOR_MAX_TOKENS,
    warnings: list[str] | None = None,
) -> str:
    """Translate using single (`DIAG_MODEL`) or dual (`TRANSLATOR_MODEL` with `DIAG_MODEL` fallback) mode."""
    if mode == MODE_SINGLE:
        return await llm(
            DIAG_MODEL,
            _build_translator_messages(prompt_fn(*args, single_model=True)),
            max_tokens=max_tokens,
        )
    try:
        return await llm(
            TRANSLATOR_MODEL,
            _build_translator_messages(prompt_fn(*args, single_model=False)),
            max_tokens=max_tokens,
            extra=TRANSLATOR_EXTRA,
        )
    except HTTPException as exc:
        if TRANSLATOR_MODEL != DIAG_MODEL:
            log.warning("Translator '%s' failed (%s); falling back to '%s'", TRANSLATOR_MODEL, exc.detail, DIAG_MODEL)
            if warnings is not None:
                warnings.append(_WARN_TRANSLATOR_FALLBACK)
            return await llm(
                DIAG_MODEL,
                _build_translator_messages(prompt_fn(*args, single_model=True)),
                max_tokens=max_tokens,
            )
        raise


async def _safe_translate_with_mode(
    prompt_fn: Callable[..., str],
    *args,
    fallback: str,
    mode: str,
    max_tokens: int = TRANSLATOR_MAX_TOKENS,
    warnings: list[str],
) -> str:
    """Output-side translation: on failure show the fallback text rather than failing the consultation."""
    try:
        return await _translate_with_mode(prompt_fn, *args, mode=mode, max_tokens=max_tokens, warnings=warnings)
    except HTTPException as exc:
        log.warning("translation failed, falling back to English: %s", exc.detail)
        warnings.append(_WARN_TRANSLATION_FAILED_PREFIX + str(exc.detail))
        return fallback


async def _stream_translate_with_mode(
    prompt_fn: Callable[..., str],
    *args,
    mode: str,
    max_tokens: int = TRANSLATOR_MAX_TOKENS,
    warnings: list[str] | None = None,
) -> AsyncIterator[str]:
    """Stream translation chunks using `single` or `dual` mode with pre-token fallback to `DIAG_MODEL`."""
    if mode == MODE_SINGLE:
        async for chunk in llm_stream(
            DIAG_MODEL,
            _build_translator_messages(prompt_fn(*args, single_model=True)),
            max_tokens=max_tokens,
        ):
            yield chunk
        return

    yielded_any = False
    try:
        async for chunk in llm_stream(
            TRANSLATOR_MODEL,
            _build_translator_messages(prompt_fn(*args, single_model=False)),
            max_tokens=max_tokens,
            extra=TRANSLATOR_EXTRA,
        ):
            yielded_any = True
            yield chunk
    except HTTPException as exc:
        if not yielded_any and TRANSLATOR_MODEL != DIAG_MODEL:
            log.warning(
                "Streaming translator '%s' failed (%s); falling back to '%s'",
                TRANSLATOR_MODEL,
                exc.detail,
                DIAG_MODEL,
            )
            if warnings is not None:
                warnings.append(_WARN_TRANSLATOR_FALLBACK)
            async for chunk in llm_stream(
                DIAG_MODEL,
                _build_translator_messages(prompt_fn(*args, single_model=True)),
                max_tokens=max_tokens,
            ):
                yield chunk
            return
        raise


# ----------------------------------------------------------------------------- sessions
@dataclass
class Session:
    """In-memory state for an active patient consultation."""

    lang: Lang
    messages: list = field(default_factory=list)  # ENGLISH history, exactly what the model sees
    transcript: list = field(default_factory=list)  # what the client saw (original language + English)
    finished: bool = False
    created: float = field(default_factory=time.time)
    user_id: int | None = None
    translation_mode: str = MODE_DUAL


SESSIONS: dict[str, Session] = {}


def purge_old() -> None:
    """Evict expired ephemeral sessions from the in-memory cache (SQLite rows stay persisted)."""
    now = time.time()
    for sid in [k for k, s in SESSIONS.items() if s.user_id in (None, 0) and now - s.created > SESSION_TTL]:
        del SESSIONS[sid]


def persist_session(sid: str, s: Session) -> None:
    """Save or update a consultation session in SQLite."""
    db.save_consultation(
        cid=sid,
        user_id=s.user_id,
        language=s.lang.code,
        dialect=s.lang.dialect,
        translation_mode=s.translation_mode,
        finished=s.finished,
        messages=s.messages,
        transcript=s.transcript,
        created_at=s.created,
    )


def get_session(sid: str, user: dict) -> Session:
    """Load a session from memory or SQLite and enforce ownership."""
    s = SESSIONS.get(sid)
    if s is None:
        row = db.get_consultation(sid)
        if row is not None:
            s = Session(
                lang=Lang(code=row["language"], dialect=row["dialect"]),
                messages=row["messages"],
                transcript=row["transcript"],
                finished=row["finished"],
                created=row["created_at"],
                user_id=row["user_id"],
                translation_mode=row.get("translation_mode") or DEFAULT_TRANSLATION_MODE,
            )
            SESSIONS[sid] = s
    if not s:
        raise HTTPException(404, _ERR_UNKNOWN_SESSION)
    if user["id"] != 0 and s.user_id not in (None, 0, user["id"]):
        raise HTTPException(403, _ERR_NOT_AUTHORIZED)
    return s


# ----------------------------------------------------------------------------- schemas
class StartRequest(BaseModel):
    """Request payload for starting a new consultation."""

    message: str = Field(
        min_length=1,
        max_length=2000,
        description="age, sex, main complaint - in any supported language",
    )
    language: Literal["auto", "en", "fr", "ar", "arabizi"] = "auto"
    dialect: Literal["tn", "ma", "eg", "lev", "gulf", "msa"] | None = None
    translation_mode: Literal["dual", "single"] | None = None


class MessageRequest(BaseModel):
    """Request payload for sending a follow-up answer in a consultation."""

    message: str = Field(min_length=1, max_length=2000)
    translation_mode: Literal["dual", "single"] | None = None


class TranslateTestRequest(BaseModel):
    """Request payload for testing round-trip medical translation."""

    text: str = Field(min_length=1, max_length=2000)
    language: Literal["auto", "en", "fr", "ar", "arabizi"] = "auto"
    dialect: Literal["tn", "ma", "eg", "lev", "gulf", "msa"] | None = None
    translation_mode: Literal["dual", "single"] | None = None


class Diagnosis(BaseModel):
    """Ranked differential diagnosis item."""

    rank: int
    name_en: str
    name_local: str
    probability: float | None = None


class QuestionUIHint(BaseModel):
    """Interactive UI hint for rendering a follow-up question."""

    kind: Literal["none", "yes_no", "choice", "slider"] = "none"
    min_val: int = 0
    max_val: int = 10
    step: int = 1
    initial: int = 5
    label: str | None = None
    min_label: str | None = None
    max_label: str | None = None


class DiagnosisReport(BaseModel):
    """Structured clinical summary report generated at consultation conclusion."""

    report_id: str
    generated_at: float
    patient_summary: str
    reported_symptoms: list[str] = []
    primary_diagnosis: Diagnosis
    top_diagnoses: list[Diagnosis] = []
    recommendations: list[str] = []
    disclaimer: str
    markdown_text: str


class ConsultResponse(BaseModel):
    """Response payload for a consultation turn."""

    session_id: str
    status: Literal["question", "final"]
    language: str
    dialect: str | None = None
    translation_mode: str = MODE_DUAL
    text: str  # show this to the user (already in their language)
    text_en: str  # model's raw English output (for clinicians / debugging)
    diagnoses: list[Diagnosis] = []
    primary_diagnosis: Diagnosis | None = None
    report: DiagnosisReport | None = None
    suggestions: list[str] = []
    ui_hint: QuestionUIHint | None = None
    turn: int
    warnings: list[str] = []  # e.g. reply is in English because translation failed


# ----------------------------------------------------------------------------- core
def _resolve_mode(override: str | None, session_mode: str | None = None) -> str:
    return override or session_mode or DEFAULT_TRANSLATION_MODE


def _validate_turn_preconditions(s: Session) -> None:
    if s.finished:
        raise HTTPException(409, "Consultation finished. Start a new one.")
    if sum(m["role"] == _ROLE_ASSISTANT for m in s.messages) >= MAX_TURNS:
        raise HTTPException(409, "Too many questions. Start a new consultation.")


def _build_diagnoses_out(diagnoses: list[dict], names: list[str]) -> list[Diagnosis]:
    return [
        Diagnosis(rank=d["rank"], name_en=d["name"], name_local=n, probability=d["probability"])
        for d, n in zip(diagnoses, names, strict=True)
    ]


def _resolve_primary_diagnosis(
    primary_en: str | None,
    primary_local: str | None,
    diag_out: list[Diagnosis],
) -> Diagnosis:
    """Resolve the primary Diagnosis object from translated differentials or explicit final line."""
    if primary_en:
        target = primary_en.strip().lower()
        for item in diag_out:
            if item.name_en.strip().lower() == target:
                return item
        return Diagnosis(
            rank=1,
            name_en=primary_en,
            name_local=primary_local or primary_en,
            probability=diag_out[0].probability if diag_out else None,
        )
    return diag_out[0]


async def _handle_final_diagnoses(
    diagnoses: list[dict],
    answer_en: str,
    s: Session,
    mode: str,
    warnings: list[str],
) -> tuple[str, list[Diagnosis], Diagnosis]:
    """Translate diagnosis names (plus explicit primary if distinct) and render the final text."""
    top_diags = diagnoses[:3]
    names_en = [d["name"] for d in top_diags]
    primary_en = parse_final_diagnosis(answer_en, top_diags)
    extra_primary = bool(primary_en and primary_en.strip().lower() not in {n.strip().lower() for n in names_en})
    terms_to_translate = [*names_en, primary_en] if extra_primary and primary_en else names_en

    if s.lang.code == "en":
        translated = terms_to_translate
    else:
        raw_terms = await _safe_translate_with_mode(
            terms_prompt,
            terms_to_translate,
            s.lang,
            fallback="[]",
            mode=mode,
            warnings=warnings,
        )
        translated = parse_terms_json(raw_terms, terms_to_translate)

    names = translated[: len(top_diags)]
    primary_local = translated[-1] if extra_primary else None
    diag_out = _build_diagnoses_out(top_diags, names)
    primary_diag = _resolve_primary_diagnosis(primary_en, primary_local, diag_out)
    shown = render_final(
        top_diags,
        names,
        s.lang,
        primary_en=primary_diag.name_en,
        primary_local=primary_diag.name_local,
    )
    return shown, diag_out, primary_diag


def _finalize_turn(
    sid: str,
    s: Session,
    mode: str,
    text: str,
    english: str,
    answer: str,
    shown: str,
    diagnoses: list[dict],
    diag_out: list[Diagnosis],
    warnings: list[str],
    primary_diag: Diagnosis | None = None,
) -> ConsultResponse:
    s.messages.append({"role": _ROLE_ASSISTANT, "content": answer})
    s.transcript.append({"role": _ROLE_USER, "text": text, "text_en": english})
    assistant_entry: dict[str, Any] = {"role": _ROLE_ASSISTANT, "text": shown, "text_en": answer}
    report: DiagnosisReport | None = None
    suggestions: list[str] = []
    ui_hint: QuestionUIHint | None = None
    resolved_primary: Diagnosis | None = None

    if diagnoses:
        s.finished = True
        resolved_primary = primary_diag or diag_out[0]
        report_dict = build_diagnosis_report(
            sid,
            s.lang,
            [d.model_dump() for d in diag_out],
            resolved_primary.model_dump(),
            s.transcript,
            s.messages,
        )
        report = DiagnosisReport(**report_dict)
        assistant_entry["diagnoses"] = [d.model_dump() for d in diag_out]
        assistant_entry["primary_diagnosis"] = resolved_primary.model_dump()
        assistant_entry["report"] = report_dict
    else:
        ui_dict, suggestions = infer_question_ui(answer, s.lang)
        ui_hint = QuestionUIHint(**ui_dict)
        assistant_entry["suggestions"] = suggestions
        assistant_entry["ui_hint"] = ui_hint.model_dump()

    s.transcript.append(assistant_entry)
    persist_session(sid, s)
    return ConsultResponse(
        session_id=sid,
        status="final" if diagnoses else "question",
        language=s.lang.code,
        dialect=s.lang.dialect,
        translation_mode=mode,
        text=shown,
        text_en=answer,
        diagnoses=diag_out,
        primary_diagnosis=resolved_primary,
        report=report,
        suggestions=suggestions,
        ui_hint=ui_hint,
        warnings=warnings,
        turn=sum(m["role"] == _ROLE_ASSISTANT for m in s.messages),
    )


def _append_unique_warning(warnings: list[str], warning: str | None) -> None:
    """Append a non-empty warning to `warnings` if not already present."""
    if warning and warning not in warnings:
        warnings.append(warning)


def _guardrail_refusal_response(
    sid: str,
    s: Session,
    mode: str,
    text: str,
    english: str,
    guard: GuardrailResult,
    warnings: list[str],
) -> ConsultResponse:
    """Record a guardrail refusal in transcript/SQLite without adding to model history."""
    _append_unique_warning(warnings, f"guardrail_blocked: {guard.reason}")
    refusal = guard.refusal_message or ""
    refusal_en = guard.refusal_message_en or ""
    suggestions = get_starter_suggestions(s.lang)
    ui_hint = QuestionUIHint(kind="choice")
    s.transcript.append({"role": _ROLE_USER, "text": text, "text_en": english})
    s.transcript.append(
        {
            "role": _ROLE_ASSISTANT,
            "text": refusal,
            "text_en": refusal_en,
            "refusal": True,
            "suggestions": suggestions,
            "ui_hint": ui_hint.model_dump(),
        }
    )
    persist_session(sid, s)
    return ConsultResponse(
        session_id=sid,
        status="question",
        language=s.lang.code,
        dialect=s.lang.dialect,
        translation_mode=mode,
        text=refusal,
        text_en=refusal_en,
        diagnoses=[],
        suggestions=suggestions,
        ui_hint=ui_hint,
        warnings=warnings,
        turn=sum(m["role"] == _ROLE_ASSISTANT for m in s.messages),
    )


async def _evaluate_turn_input(
    s: Session,
    text: str,
    mode: str,
    warnings: list[str],
) -> tuple[str, GuardrailResult]:
    """Run pre-translation check, translate if non-English, and run post-translation guardrail."""
    is_follow_up = bool(s.messages)
    if s.lang.code == "en":
        guard = check_input_guardrail(text, text, s.lang, is_follow_up=is_follow_up, check_relevance=True)
        return text, guard

    pre_guard = check_input_guardrail(text, text, s.lang, is_follow_up=is_follow_up, check_relevance=False)
    if not pre_guard.allowed:
        return text, pre_guard

    english = await _translate_with_mode(to_english_prompt, text, s.lang, mode=mode, warnings=warnings)
    guard = check_input_guardrail(text, english, s.lang, is_follow_up=is_follow_up, check_relevance=True)
    return english, guard


async def run_turn(sid: str, s: Session, text: str, mode_override: str | None = None) -> ConsultResponse:
    """Execute one non-streaming consultation turn."""
    _validate_turn_preconditions(s)
    mode = _resolve_mode(mode_override, s.translation_mode)
    is_en = s.lang.code == "en"
    warnings: list[str] = []

    english, in_guard = await _evaluate_turn_input(s, text, mode, warnings)
    if not in_guard.allowed:
        return _guardrail_refusal_response(sid, s, mode, text, english, in_guard, warnings)
    _append_unique_warning(warnings, in_guard.red_flag_warning)

    s.messages.append({"role": _ROLE_USER, "content": english})
    try:
        answer = await llm(DIAG_MODEL, _build_diag_messages(s.messages), _DIAG_MAX_TOKENS)
    except HTTPException:
        s.messages.pop()  # keep history consistent so the client can retry
        raise

    out_guard = check_output_guardrail(answer, s.lang)
    if not out_guard.allowed:
        s.messages.pop()
        return _guardrail_refusal_response(sid, s, mode, text, english, out_guard, warnings)

    diagnoses = parse_diagnoses(answer)[:3]
    primary_diag: Diagnosis | None = None
    if diagnoses:
        shown, diag_out, primary_diag = await _handle_final_diagnoses(diagnoses, answer, s, mode, warnings)
    else:
        shown = (
            answer
            if is_en
            else await _safe_translate_with_mode(
                from_english_prompt,
                answer,
                s.lang,
                fallback=answer,
                mode=mode,
                warnings=warnings,
            )
        )
        diag_out = []

    return _finalize_turn(
        sid,
        s,
        mode,
        text,
        english,
        answer,
        shown,
        diagnoses,
        diag_out,
        warnings,
        primary_diag=primary_diag,
    )


def _sse(event: str, data: dict) -> str:
    return f"event: {event}\ndata: {json.dumps(data, ensure_ascii=False)}\n\n"


@dataclass
class _StreamTurnState:
    """Mutable result container populated by streaming turn sub-generators."""

    answer: str = ""
    shown: str = ""
    diagnoses: list[dict] = field(default_factory=list)
    diag_out: list[Diagnosis] = field(default_factory=list)
    primary_diag: Diagnosis | None = None
    blocked_guard: GuardrailResult | None = None


@dataclass
class _StreamInputState:
    """Mutable container for translated input and input-guardrail outcome during streaming."""

    english: str = ""
    guard: GuardrailResult = field(default_factory=lambda: GuardrailResult(allowed=True))


class _OffTopicPrefixGuard:
    """Buffer initial streaming chunks only while they could form `[OFF_TOPIC_REFUSAL]`."""

    def __init__(self) -> None:
        self._buf = ""
        self._diverged = False
        self.streamed_any = False

    def feed(self, chunk: str) -> str:
        """Return text safe to stream immediately, or empty string while buffering."""
        if self._diverged:
            if chunk:
                self.streamed_any = True
            return chunk

        self._buf += chunk
        stripped = self._buf.lstrip().lower()
        is_prefix = _OFF_TOPIC_MARKER.startswith(stripped) and len(self._buf) <= _OFF_TOPIC_PREFIX_LIMIT
        if is_prefix or stripped.startswith(_OFF_TOPIC_MARKER):
            return ""

        self._diverged = True
        out = self._buf
        self._buf = ""
        if out:
            self.streamed_any = True
        return out

    def flush(self) -> str:
        """Flush any remaining buffered text once the output guardrail approves the stream."""
        if not self._buf:
            return ""
        out = self._buf
        self._buf = ""
        self._diverged = True
        self.streamed_any = True
        return out


def _apply_stream_output_refusal(
    s: Session,
    out_guard: GuardrailResult,
    warnings: list[str],
    state: _StreamTurnState,
) -> None:
    """Pop triggering user message and populate stream state with an output-guardrail refusal."""
    s.messages.pop()
    _append_unique_warning(warnings, f"guardrail_blocked: {out_guard.reason}")
    state.blocked_guard = out_guard
    state.shown = out_guard.refusal_message or ""
    state.answer = out_guard.refusal_message_en or ""
    state.diagnoses = []
    state.diag_out = []


async def _stream_english_turn(
    s: Session,
    warnings: list[str],
    state: _StreamTurnState,
) -> AsyncIterator[str]:
    """Stream an English-language turn directly from the diagnosis model."""
    answer_parts: list[str] = []
    prefix_guard = _OffTopicPrefixGuard()
    async for chunk in llm_stream(DIAG_MODEL, _build_diag_messages(s.messages), max_tokens=_DIAG_MAX_TOKENS):
        answer_parts.append(chunk)
        safe_chunk = prefix_guard.feed(chunk)
        if safe_chunk:
            yield _sse("token", {"delta": safe_chunk})

    state.answer = "".join(answer_parts).strip()
    out_guard = check_output_guardrail(state.answer, s.lang)
    if not out_guard.allowed:
        _apply_stream_output_refusal(s, out_guard, warnings, state)
        if not prefix_guard.streamed_any:
            yield _sse("token", {"delta": state.shown})
        return

    trailing = prefix_guard.flush()
    if trailing:
        yield _sse("token", {"delta": trailing})

    state.diagnoses = parse_diagnoses(state.answer)[:3]
    if state.diagnoses:
        state.shown, state.diag_out, state.primary_diag = await _handle_final_diagnoses(
            state.diagnoses, state.answer, s, MODE_SINGLE, warnings
        )
    else:
        state.shown = state.answer
        state.diag_out = []
        state.primary_diag = None


async def _stream_translated_reply(
    s: Session,
    answer: str,
    mode: str,
    warnings: list[str],
    state: _StreamTurnState,
) -> AsyncIterator[str]:
    """Stream the translated doctor reply, falling back to English on failure."""
    yield _sse("stage", {"stage": STAGE_TRANSLATING_REPLY})
    shown_parts: list[str] = []
    try:
        async for chunk in _stream_translate_with_mode(
            from_english_prompt,
            answer,
            s.lang,
            mode=mode,
            max_tokens=TRANSLATOR_MAX_TOKENS,
            warnings=warnings,
        ):
            shown_parts.append(chunk)
            yield _sse("token", {"delta": chunk})
    except HTTPException as exc:
        log.warning("streaming translation failed, falling back to English: %s", exc.detail)
        warnings.append(_WARN_TRANSLATION_FAILED_PREFIX + str(exc.detail))
        state.shown = "".join(shown_parts).strip() or answer
        if not shown_parts:
            yield _sse("token", {"delta": state.shown})
        return

    shown = "".join(shown_parts).strip()
    if not shown:
        log.warning("streaming translation failed, falling back to English: Empty translated reply")
        warnings.append(_WARN_TRANSLATION_FAILED_PREFIX + "Empty translated reply")
        state.shown = answer
        yield _sse("token", {"delta": state.shown})
        return
    state.shown = shown


async def _stream_translated_turn(
    s: Session,
    mode: str,
    warnings: list[str],
    state: _StreamTurnState,
) -> AsyncIterator[str]:
    """Run diagnosis for a non-English session and stream the translated response or final list."""
    state.answer = await llm(DIAG_MODEL, _build_diag_messages(s.messages), _DIAG_MAX_TOKENS)
    out_guard = check_output_guardrail(state.answer, s.lang)
    if not out_guard.allowed:
        _apply_stream_output_refusal(s, out_guard, warnings, state)
        yield _sse("token", {"delta": state.shown})
        return

    yield _sse("diagnosis_raw", {"text_en": state.answer})
    state.diagnoses = parse_diagnoses(state.answer)[:3]
    if state.diagnoses:
        state.shown, state.diag_out, state.primary_diag = await _handle_final_diagnoses(
            state.diagnoses, state.answer, s, mode, warnings
        )
        yield _sse("token", {"delta": state.shown})
        return

    state.diag_out = []
    async for event in _stream_translated_reply(s, state.answer, mode, warnings, state):
        yield event


def _rollback_stream_session(
    sid: str,
    s: Session,
    msg_len: int,
    tr_len: int,
    finished_before: bool,
    is_new_session: bool,
) -> None:
    """Restore session state after a failed streaming turn."""
    del s.messages[msg_len:]
    del s.transcript[tr_len:]
    s.finished = finished_before
    if is_new_session:
        SESSIONS.pop(sid, None)


async def _prepare_stream_input(
    s: Session,
    text: str,
    mode: str,
    warnings: list[str],
    in_state: _StreamInputState,
) -> AsyncIterator[str]:
    """Run pre/post-translation input guardrails and emit translation SSE events."""
    is_follow_up = bool(s.messages)
    if s.lang.code == "en":
        in_state.english = text
        in_state.guard = check_input_guardrail(text, text, s.lang, is_follow_up=is_follow_up, check_relevance=True)
        return

    pre_guard = check_input_guardrail(text, text, s.lang, is_follow_up=is_follow_up, check_relevance=False)
    if not pre_guard.allowed:
        in_state.english = text
        in_state.guard = pre_guard
        return

    yield _sse("stage", {"stage": STAGE_TRANSLATING_INPUT})
    english = await _translate_with_mode(
        to_english_prompt,
        text,
        s.lang,
        mode=mode,
        warnings=warnings,
    )
    yield _sse("input_translated", {"text_en": english})
    in_state.english = english
    in_state.guard = check_input_guardrail(text, english, s.lang, is_follow_up=is_follow_up, check_relevance=True)


async def stream_turn(
    sid: str,
    s: Session,
    text: str,
    mode: str,
    is_new_session: bool = False,
) -> AsyncIterator[str]:
    """Run one consultation turn and yield SSE events."""
    msg_len_before = len(s.messages)
    tr_len_before = len(s.transcript)
    finished_before = s.finished

    try:
        yield _sse(
            "session",
            {
                "session_id": sid,
                "language": s.lang.code,
                "dialect": s.lang.dialect,
                "translation_mode": mode,
            },
        )

        warnings: list[str] = []
        in_state = _StreamInputState()
        async for event in _prepare_stream_input(s, text, mode, warnings, in_state):
            yield event

        if not in_state.guard.allowed:
            resp = _guardrail_refusal_response(sid, s, mode, text, in_state.english, in_state.guard, warnings)
            yield _sse("token", {"delta": resp.text})
            yield _sse("done", resp.model_dump())
            return

        _append_unique_warning(warnings, in_state.guard.red_flag_warning)
        yield _sse("stage", {"stage": STAGE_DIAGNOSING})
        s.messages.append({"role": _ROLE_USER, "content": in_state.english})

        state = _StreamTurnState()
        stream_gen = (
            _stream_english_turn(s, warnings, state)
            if s.lang.code == "en"
            else _stream_translated_turn(s, mode, warnings, state)
        )
        async for event in stream_gen:
            yield event

        if state.blocked_guard is not None:
            resp = _guardrail_refusal_response(sid, s, mode, text, in_state.english, state.blocked_guard, warnings)
        else:
            resp = _finalize_turn(
                sid,
                s,
                mode,
                text,
                in_state.english,
                state.answer,
                state.shown,
                state.diagnoses,
                state.diag_out,
                warnings,
                primary_diag=state.primary_diag,
            )
        yield _sse("done", resp.model_dump())
    except HTTPException as exc:
        _rollback_stream_session(sid, s, msg_len_before, tr_len_before, finished_before, is_new_session)
        yield _sse("error", {"detail": exc.detail, "status_code": exc.status_code})
    except Exception as exc:
        _rollback_stream_session(sid, s, msg_len_before, tr_len_before, finished_before, is_new_session)
        log.exception("Unexpected error during streaming turn")
        yield _sse("error", {"detail": str(exc), "status_code": 500})


# ----------------------------------------------------------------------------- endpoints
def _create_session(req: StartRequest, user: dict) -> tuple[str, Session, str]:
    """Create and register a new Session from a start-consultation request."""
    purge_old()
    sid = uuid.uuid4().hex
    mode = _resolve_mode(req.translation_mode)
    session = Session(
        lang=detect_language(req.message, req.language, req.dialect),
        user_id=user["id"],
        translation_mode=mode,
    )
    SESSIONS[sid] = session
    return sid, session, mode


@router.post("/consult", response_model=ConsultResponse)
async def start_consult(req: StartRequest, user: Annotated[dict, Depends(get_current_user)]):
    """Start a new consultation and return the first question or diagnosis."""
    sid, s, mode = _create_session(req, user)
    try:
        return await run_turn(sid, s, req.message, mode_override=mode)
    except HTTPException:
        SESSIONS.pop(sid, None)
        raise


@router.post("/consult/stream")
async def start_consult_stream(req: StartRequest, user: Annotated[dict, Depends(get_current_user)]):
    """Start a new consultation and stream progress and tokens as Server-Sent Events."""
    sid, s, mode = _create_session(req, user)
    return StreamingResponse(
        stream_turn(sid, s, req.message, mode=mode, is_new_session=True),
        media_type=_SSE_MEDIA_TYPE,
        headers=_SSE_HEADERS,
    )


@router.post("/consult/{sid}/messages", response_model=ConsultResponse)
async def send_message(sid: str, req: MessageRequest, user: Annotated[dict, Depends(get_current_user)]):
    """Submit a patient reply to an existing consultation."""
    return await run_turn(sid, get_session(sid, user), req.message, mode_override=req.translation_mode)


@router.post("/consult/{sid}/messages/stream")
async def send_message_stream(sid: str, req: MessageRequest, user: Annotated[dict, Depends(get_current_user)]):
    """Submit a patient reply to an existing consultation and stream the response via SSE."""
    s = get_session(sid, user)
    _validate_turn_preconditions(s)
    mode = _resolve_mode(req.translation_mode, s.translation_mode)
    return StreamingResponse(
        stream_turn(sid, s, req.message, mode=mode, is_new_session=False),
        media_type=_SSE_MEDIA_TYPE,
        headers=_SSE_HEADERS,
    )


@router.get("/consult/{sid}")
async def get_consult(sid: str, user: Annotated[dict, Depends(get_current_user)]):
    """Fetch consultation metadata and transcript by session ID."""
    s = get_session(sid, user)
    return {
        "session_id": sid,
        "language": s.lang.code,
        "dialect": s.lang.dialect,
        "translation_mode": s.translation_mode,
        "finished": s.finished,
        "transcript": s.transcript,
        "created_at": s.created,
    }


def _extract_last_answer_en(s: Session, last_assistant: dict) -> str:
    """Return the English diagnosis text from the last assistant transcript or message entry."""
    answer_en = str(last_assistant.get("text_en") or "")
    if answer_en:
        return answer_en
    for msg in reversed(s.messages):
        if msg.get("role") == _ROLE_ASSISTANT:
            return str(msg.get("content") or "")
    return ""


def _extract_session_diagnoses(last_assistant: dict, answer_en: str) -> list[Diagnosis]:
    """Resolve top-3 Diagnosis models from transcript metadata or raw English diagnosis text."""
    stored_diags = last_assistant.get("diagnoses")
    if isinstance(stored_diags, list) and stored_diags:
        return [Diagnosis(**d) for d in stored_diags[:3]]
    raw_diags = parse_diagnoses(answer_en)[:3]
    return _build_diagnoses_out(raw_diags, [d["name"] for d in raw_diags])


def _rebuild_report_for_session(sid: str, s: Session) -> DiagnosisReport:
    """Reconstruct a DiagnosisReport from session transcript/messages when not stored on transcript[-1]."""
    last_assistant = next((item for item in reversed(s.transcript) if item.get("role") == _ROLE_ASSISTANT), {})
    answer_en = _extract_last_answer_en(s, last_assistant)
    diag_out = _extract_session_diagnoses(last_assistant, answer_en)

    stored_primary = last_assistant.get("primary_diagnosis")
    if isinstance(stored_primary, dict):
        primary_diag = Diagnosis(**stored_primary)
    else:
        primary_en = parse_final_diagnosis(answer_en, [{"name": d.name_en} for d in diag_out])
        primary_diag = _resolve_primary_diagnosis(primary_en, primary_en, diag_out)

    report_dict = build_diagnosis_report(
        sid,
        s.lang,
        [d.model_dump() for d in diag_out],
        primary_diag.model_dump(),
        s.transcript,
        s.messages,
    )
    return DiagnosisReport(**report_dict)


@router.get("/consult/{sid}/report", response_model=DiagnosisReport)
async def get_consult_report(sid: str, user: Annotated[dict, Depends(get_current_user)]):
    """Return the structured DiagnosisReport for a finished consultation."""
    s = get_session(sid, user)
    if not s.finished:
        raise HTTPException(409, "Consultation is not finished yet.")
    for entry in reversed(s.transcript):
        stored = entry.get("report") if isinstance(entry, dict) else None
        if isinstance(stored, dict):
            return DiagnosisReport(**stored)
    return _rebuild_report_for_session(sid, s)


@router.delete("/consult/{sid}", status_code=204)
async def delete_consult(sid: str, user: Annotated[dict, Depends(get_current_user)]):
    """Delete a consultation owned by the authenticated user."""
    existing = SESSIONS.get(sid)
    if existing is not None:
        owner_id = existing.user_id
    else:
        row = db.get_consultation(sid)
        owner_id = row["user_id"] if row else None
    if user["id"] != 0 and owner_id not in (None, 0, user["id"]):
        raise HTTPException(403, _ERR_NOT_AUTHORIZED)
    SESSIONS.pop(sid, None)
    db.delete_consultation(sid, user["id"])


@router.get("/consultations")
async def list_consultations(user: Annotated[dict, Depends(get_current_user)]):
    """List saved consultations for the authenticated user."""
    return {"consultations": db.list_user_consultations(user["id"])}


@router.post("/translate/test")
async def translate_test(req: TranslateTestRequest, _user: Annotated[dict, Depends(get_current_user)]):
    """Run a diagnostic round-trip translation without creating a consultation session."""
    mode = _resolve_mode(req.translation_mode)
    lang = detect_language(req.text, req.language, req.dialect)
    warnings: list[str] = []
    if lang.code == "en":
        text_en = req.text
        roundtrip_local = None
    else:
        text_en = await _translate_with_mode(
            to_english_prompt,
            req.text,
            lang,
            mode=mode,
            warnings=warnings,
        )
        roundtrip_local = await _safe_translate_with_mode(
            from_english_prompt,
            text_en,
            lang,
            fallback=text_en,
            mode=mode,
            warnings=warnings,
        )
    return {
        "language": lang.code,
        "dialect": lang.dialect,
        "translation_mode": mode,
        "text_en": text_en,
        "roundtrip_local": roundtrip_local,
        "warnings": warnings,
    }


app.include_router(auth_router)
app.include_router(voice_router)
app.include_router(router)


@app.get("/health")
async def health():
    """Check LM Studio connectivity and whether configured models are loaded."""
    try:
        r = await http.get("/models")
        r.raise_for_status()
        ids = [m["id"] for m in r.json().get("data", [])]
    except (httpx.HTTPError, ValueError, KeyError, TypeError) as exc:
        return {
            "ok": False,
            "error": str(exc),
            "diag_model": DIAG_MODEL,
            "translator_model": TRANSLATOR_MODEL,
            "diag_loaded": False,
            "translator_loaded": False,
            "default_translation_mode": DEFAULT_TRANSLATION_MODE,
            "system_prompt_enabled": ENABLE_SYSTEM_PROMPT,
            "guardrails_enabled": True,
        }
    return {
        "ok": DIAG_MODEL in ids,
        "lmstudio_models": ids,
        "diag_model": DIAG_MODEL,
        "translator_model": TRANSLATOR_MODEL,
        "diag_loaded": DIAG_MODEL in ids,
        "translator_loaded": TRANSLATOR_MODEL in ids,
        "default_translation_mode": DEFAULT_TRANSLATION_MODE,
        "system_prompt_enabled": ENABLE_SYSTEM_PROMPT,
        "guardrails_enabled": True,
    }
