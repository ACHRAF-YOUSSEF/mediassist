"""Authentication, password hashing, JWT utilities, and FastAPI auth routes for MediAssist."""

from __future__ import annotations

import base64
import hashlib
import hmac
import json
import os
import secrets
import time
from typing import Annotated

from fastapi import APIRouter, Depends, Header, HTTPException, Query
from pydantic import BaseModel, Field

import db

try:
    import jwt as _pyjwt

    _HAS_PYJWT = hasattr(_pyjwt, "encode") and hasattr(_pyjwt, "decode")
except ImportError:
    _pyjwt = None
    _HAS_PYJWT = False

_FALLBACK_SECRET = secrets.token_urlsafe(32)
JWT_EXPIRE_HOURS = int(os.getenv("JWT_EXPIRE_HOURS", "72"))
_PBKDF2_ITERATIONS = 100_000
_JWT_ALGORITHM = "HS256"
_UTF8 = "utf-8"
_AUTH_SCHEME = "bearer"
_ERR_INVALID_CREDENTIALS = "Invalid or missing authentication credentials"

if _HAS_PYJWT:
    _JWT_ERRORS: tuple[type[Exception], ...] = (_pyjwt.PyJWTError, ValueError, TypeError)
else:
    _JWT_ERRORS = (ValueError, json.JSONDecodeError, UnicodeDecodeError, TypeError)


def _get_jwt_secret() -> str:
    """Return JWT_SECRET from the environment or the process-level fallback secret."""
    return os.getenv("JWT_SECRET", "") or _FALLBACK_SECRET


def hash_password(password: str) -> str:
    """Hash a password using PBKDF2-HMAC-SHA256 with a random 16-byte salt."""
    salt = os.urandom(16)
    dk = hashlib.pbkdf2_hmac("sha256", password.encode(_UTF8), salt, _PBKDF2_ITERATIONS)
    return f"{salt.hex()}${dk.hex()}"


def verify_password(password: str, stored_hash: str) -> bool:
    """Verify a password against a stored 'salt_hex$dk_hex' PBKDF2 hash."""
    try:
        salt_hex, dk_hex = stored_hash.split("$", 1)
        salt = bytes.fromhex(salt_hex)
        expected_dk = bytes.fromhex(dk_hex)
    except (ValueError, AttributeError):
        return False

    dk = hashlib.pbkdf2_hmac("sha256", password.encode(_UTF8), salt, _PBKDF2_ITERATIONS)
    return secrets.compare_digest(dk, expected_dk)


def _b64url_encode(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def _b64url_decode(segment: str) -> bytes:
    padding = "=" * (-len(segment) % 4)
    return base64.urlsafe_b64decode(segment + padding)


def _stdlib_jwt_encode(payload: dict, secret: str) -> str:
    header_json = json.dumps({"alg": _JWT_ALGORITHM, "typ": "JWT"}, separators=(",", ":"))
    header_b64 = _b64url_encode(header_json.encode(_UTF8))
    payload_b64 = _b64url_encode(json.dumps(payload, separators=(",", ":")).encode(_UTF8))
    signing_input = f"{header_b64}.{payload_b64}".encode("ascii")
    sig = hmac.new(secret.encode(_UTF8), signing_input, hashlib.sha256).digest()
    return f"{header_b64}.{payload_b64}.{_b64url_encode(sig)}"


def _stdlib_jwt_decode(token: str, secret: str) -> dict:
    parts = token.split(".")
    if len(parts) != 3:
        raise ValueError("Invalid token format")
    header_b64, payload_b64, sig_b64 = parts
    signing_input = f"{header_b64}.{payload_b64}".encode("ascii")
    expected_sig = hmac.new(secret.encode(_UTF8), signing_input, hashlib.sha256).digest()
    actual_sig = _b64url_decode(sig_b64)
    if not hmac.compare_digest(actual_sig, expected_sig):
        raise ValueError("Invalid token signature")
    header = json.loads(_b64url_decode(header_b64).decode(_UTF8))
    if header.get("alg") != _JWT_ALGORITHM:
        raise ValueError("Unsupported token algorithm")
    payload = json.loads(_b64url_decode(payload_b64).decode(_UTF8))
    exp = payload.get("exp")
    if exp is not None and time.time() > float(exp):
        raise ValueError("Token expired")
    return payload


def create_access_token(user: dict) -> str:
    """Create a signed HS256 JWT access token for the given user dict."""
    now = int(time.time())
    payload = {
        "sub": str(user["id"]),
        "username": user["username"],
        "iat": now,
        "exp": now + JWT_EXPIRE_HOURS * 3600,
    }
    secret = _get_jwt_secret()
    if _HAS_PYJWT:
        token = _pyjwt.encode(payload, secret, algorithm=_JWT_ALGORITHM)
        return token if isinstance(token, str) else token.decode(_UTF8)
    return _stdlib_jwt_encode(payload, secret)


def decode_access_token(token: str) -> dict:
    """Decode and validate an HS256 JWT access token, raising HTTP 401 on failure."""
    secret = _get_jwt_secret()
    try:
        if _HAS_PYJWT:
            return _pyjwt.decode(token, secret, algorithms=[_JWT_ALGORITHM])
        return _stdlib_jwt_decode(token, secret)
    except _JWT_ERRORS as exc:
        raise HTTPException(status_code=401, detail="Invalid or expired token") from exc


def _public_user(user: dict) -> dict:
    return {
        "id": user["id"],
        "username": user["username"],
        "email": user.get("email"),
    }


def _extract_bearer_token(authorization: str | None, query_token: str | None) -> str | None:
    """Extract a JWT from the Authorization Bearer header or query string."""
    if authorization:
        scheme, _, credentials = authorization.partition(" ")
        if scheme.lower() == _AUTH_SCHEME and credentials.strip():
            return credentials.strip()
    return query_token.strip() if query_token else None


def _authenticate_jwt(jwt_token: str) -> dict:
    """Validate a JWT string and resolve the corresponding user record."""
    payload = decode_access_token(jwt_token)
    try:
        user_id = int(payload["sub"])
    except (KeyError, TypeError, ValueError) as exc:
        raise HTTPException(status_code=401, detail="Invalid authentication token") from exc
    user = db.get_user_by_id(user_id)
    if not user:
        raise HTTPException(status_code=401, detail=_ERR_INVALID_CREDENTIALS)
    return _public_user(user)


def get_current_user(
    authorization: Annotated[str | None, Header()] = None,
    token: Annotated[str | None, Query()] = None,
    x_api_key: Annotated[str, Header(alias="X-API-Key")] = "",
) -> dict:
    """FastAPI dependency resolving the authenticated user via Bearer JWT, query token, or X-API-Key."""
    jwt_token = _extract_bearer_token(authorization, token)
    if jwt_token:
        return _authenticate_jwt(jwt_token)

    api_key = os.getenv("API_KEY", "")
    if api_key and x_api_key and secrets.compare_digest(x_api_key, api_key):
        return {"id": 0, "username": "api_key_user", "email": None}

    raise HTTPException(status_code=401, detail=_ERR_INVALID_CREDENTIALS)


def _auth_response(user: dict) -> dict:
    """Build the standard token response payload for login and registration."""
    return {
        "access_token": create_access_token(user),
        "token_type": _AUTH_SCHEME,
        "user": _public_user(user),
    }


class RegisterRequest(BaseModel):
    """Payload for registering a new user account."""

    username: str = Field(min_length=3, max_length=64)
    password: str = Field(min_length=4, max_length=128)
    email: str | None = None


class LoginRequest(BaseModel):
    """Payload for authenticating an existing user."""

    username: str
    password: str


router = APIRouter(prefix="/v1/auth", tags=["auth"])


@router.post("/register")
def register(req: RegisterRequest):
    """Register a new user account and return a bearer access token."""
    password_hash = hash_password(req.password)
    try:
        user = db.create_user(username=req.username, password_hash=password_hash, email=req.email)
    except ValueError as exc:
        raise HTTPException(status_code=409, detail=str(exc)) from exc
    return _auth_response(user)


@router.post("/login")
def login(req: LoginRequest):
    """Authenticate an existing user and return a bearer access token."""
    user = db.get_user_by_username(req.username)
    if not user or not verify_password(req.password, user["password_hash"]):
        raise HTTPException(status_code=401, detail="Invalid username or password")
    return _auth_response(user)


@router.get("/me")
def me(current_user: Annotated[dict, Depends(get_current_user)]):
    """Return the currently authenticated user's profile."""
    return _public_user(current_user)
