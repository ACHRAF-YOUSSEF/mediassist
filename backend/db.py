"""SQLite persistence layer for MediAssist users and consultations."""

from __future__ import annotations

import json
import os
import sqlite3
import time
from collections.abc import Iterator
from contextlib import contextmanager
from pathlib import Path

_ROLE_USER = "user"
_ROLE_ASSISTANT = "assistant"


def get_db_path() -> str:
    """Return the SQLite database file path from DB_PATH or default next to this file."""
    return os.getenv("DB_PATH") or str(Path(__file__).resolve().parent / "mediassist.db")


@contextmanager
def _connect() -> Iterator[sqlite3.Connection]:
    """Open a thread-safe SQLite connection with row factory and foreign keys enabled."""
    db_path = get_db_path()
    if db_path != ":memory:":
        Path(db_path).parent.mkdir(parents=True, exist_ok=True)
    conn = sqlite3.connect(db_path, timeout=30.0, check_same_thread=False)
    conn.row_factory = sqlite3.Row
    try:
        conn.execute("PRAGMA foreign_keys = ON;")
        yield conn
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


def _create_tables(conn: sqlite3.Connection) -> None:
    """Create application tables and indexes if they do not already exist."""
    conn.execute(
        """
        CREATE TABLE IF NOT EXISTS users (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            username TEXT UNIQUE NOT NULL,
            email TEXT,
            password_hash TEXT NOT NULL,
            created_at REAL NOT NULL
        );
        """
    )
    conn.execute(
        """
        CREATE TABLE IF NOT EXISTS consultations (
            id TEXT PRIMARY KEY,
            user_id INTEGER,
            language TEXT NOT NULL,
            dialect TEXT,
            translation_mode TEXT DEFAULT 'dual',
            finished INTEGER DEFAULT 0,
            messages_json TEXT NOT NULL,
            transcript_json TEXT NOT NULL,
            created_at REAL NOT NULL,
            updated_at REAL NOT NULL
        );
        """
    )
    conn.execute(
        """
        CREATE INDEX IF NOT EXISTS idx_consultations_user_updated
        ON consultations (user_id, updated_at DESC);
        """
    )


def init_db() -> None:
    """Initialize the database schema if tables do not exist."""
    with _connect() as conn:
        _create_tables(conn)


def create_user(username: str, password_hash: str, email: str | None = None) -> dict:
    """Create a new user and return public user fields; raise ValueError on duplicate username."""
    now = time.time()
    with _connect() as conn:
        _create_tables(conn)
        try:
            cur = conn.execute(
                """
                INSERT INTO users (username, email, password_hash, created_at)
                VALUES (?, ?, ?, ?);
                """,
                (username, email, password_hash, now),
            )
        except sqlite3.IntegrityError as exc:
            raise ValueError("Username already exists") from exc
        user_id = cur.lastrowid
    return {
        "id": user_id,
        "username": username,
        "email": email,
        "created_at": now,
    }


def get_user_by_username(username: str) -> dict | None:
    """Fetch a user record (including password_hash) by username, or None if not found."""
    with _connect() as conn:
        _create_tables(conn)
        row = conn.execute(
            """
            SELECT id, username, email, password_hash, created_at
            FROM users
            WHERE username = ?;
            """,
            (username,),
        ).fetchone()
    if row is None:
        return None
    return {
        "id": row["id"],
        "username": row["username"],
        "email": row["email"],
        "password_hash": row["password_hash"],
        "created_at": row["created_at"],
    }


def get_user_by_id(user_id: int) -> dict | None:
    """Fetch public user fields (without password_hash) by user id, or None if not found."""
    with _connect() as conn:
        _create_tables(conn)
        row = conn.execute(
            """
            SELECT id, username, email, created_at
            FROM users
            WHERE id = ?;
            """,
            (user_id,),
        ).fetchone()
    if row is None:
        return None
    return {
        "id": row["id"],
        "username": row["username"],
        "email": row["email"],
        "created_at": row["created_at"],
    }


def save_consultation(
    cid: str,
    user_id: int | None,
    language: str,
    dialect: str | None,
    translation_mode: str,
    finished: bool,
    messages: list,
    transcript: list,
    created_at: float | None = None,
) -> None:
    """Insert or update a consultation row in SQLite."""
    now = time.time()
    created = created_at if created_at is not None else now
    messages_json = json.dumps(messages, ensure_ascii=False)
    transcript_json = json.dumps(transcript, ensure_ascii=False)
    finished_int = 1 if finished else 0

    with _connect() as conn:
        _create_tables(conn)
        conn.execute(
            """
            INSERT INTO consultations (
                id, user_id, language, dialect, translation_mode,
                finished, messages_json, transcript_json, created_at, updated_at
            )
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                user_id = COALESCE(excluded.user_id, consultations.user_id),
                language = excluded.language,
                dialect = excluded.dialect,
                translation_mode = excluded.translation_mode,
                finished = excluded.finished,
                messages_json = excluded.messages_json,
                transcript_json = excluded.transcript_json,
                updated_at = excluded.updated_at;
            """,
            (
                cid,
                user_id,
                language,
                dialect,
                translation_mode,
                finished_int,
                messages_json,
                transcript_json,
                created,
                now,
            ),
        )


def get_consultation(cid: str) -> dict | None:
    """Retrieve a full consultation record by ID, or None if not found."""
    with _connect() as conn:
        _create_tables(conn)
        row = conn.execute(
            """
            SELECT id, user_id, language, dialect, translation_mode,
                   finished, messages_json, transcript_json, created_at, updated_at
            FROM consultations
            WHERE id = ?;
            """,
            (cid,),
        ).fetchone()
    if row is None:
        return None
    return {
        "id": row["id"],
        "user_id": row["user_id"],
        "language": row["language"],
        "dialect": row["dialect"],
        "translation_mode": row["translation_mode"],
        "finished": bool(row["finished"]),
        "messages": json.loads(row["messages_json"]),
        "transcript": json.loads(row["transcript_json"]),
        "created_at": row["created_at"],
        "updated_at": row["updated_at"],
    }


def _first_user_text(items: list, keys: tuple[str, ...]) -> str:
    """Return the first non-empty user text field (truncated to 80 chars) from items."""
    for item in items:
        if not isinstance(item, dict) or item.get("role") != _ROLE_USER:
            continue
        for key in keys:
            value = item.get(key)
            if value:
                return str(value)[:80]
    return ""


def _extract_preview(messages: list, transcript: list) -> str:
    """Return the first user message text truncated to 80 characters."""
    return _first_user_text(transcript, ("text", "text_en")) or _first_user_text(messages, ("content",))


def _count_turns(messages: list, transcript: list) -> int:
    """Count assistant turns in the consultation."""
    source = messages or transcript
    return sum(1 for item in source if isinstance(item, dict) and item.get("role") == _ROLE_ASSISTANT)


def list_user_consultations(user_id: int, limit: int = 50) -> list[dict]:
    """List consultation summaries for a user ordered by most recently updated."""
    with _connect() as conn:
        _create_tables(conn)
        rows = conn.execute(
            """
            SELECT id, user_id, language, dialect, translation_mode,
                   finished, messages_json, transcript_json, created_at, updated_at
            FROM consultations
            WHERE user_id = ?
            ORDER BY updated_at DESC
            LIMIT ?;
            """,
            (user_id, limit),
        ).fetchall()

    results: list[dict] = []
    for row in rows:
        messages = json.loads(row["messages_json"])
        transcript = json.loads(row["transcript_json"])
        results.append(
            {
                "id": row["id"],
                "user_id": row["user_id"],
                "language": row["language"],
                "dialect": row["dialect"],
                "translation_mode": row["translation_mode"],
                "finished": bool(row["finished"]),
                "turn_count": _count_turns(messages, transcript),
                "preview": _extract_preview(messages, transcript),
                "created_at": row["created_at"],
                "updated_at": row["updated_at"],
            }
        )
    return results


def delete_consultation(cid: str, user_id: int | None = None) -> bool:
    """Delete a consultation by ID (scoped to user_id when provided and non-zero)."""
    with _connect() as conn:
        _create_tables(conn)
        if user_id is not None and user_id != 0:
            cur = conn.execute(
                "DELETE FROM consultations WHERE id = ? AND user_id = ?;",
                (cid, user_id),
            )
        else:
            cur = conn.execute(
                "DELETE FROM consultations WHERE id = ?;",
                (cid,),
            )
        return cur.rowcount > 0
