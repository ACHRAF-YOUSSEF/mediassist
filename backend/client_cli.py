"""Terminal client for the MediAssist API: a continuous question/answer consultation.
    uv run python client_cli.py                # API_URL (default http://localhost:8000), API_KEY from env
Type in English, French, Arabic, Tunisian or Arabizi. Ctrl+C ends and deletes the session."""
import os
import shutil
import textwrap

import httpx

BASE = os.getenv("API_URL", "http://localhost:8000")
KEY = os.getenv("API_KEY", "")


def show(text: str) -> str:
    """Terminals without bidi/shaping (foot, kitty, alacritty...) draw Arabic as separate, reversed letters.
    ARABIC_FIX=1 pre-shapes and reorders it for them. Do NOT enable it in terminals that already handle
    Arabic (Konsole, GNOME Terminal, WezTerm with bidi): it would be reversed twice."""
    if not os.getenv("ARABIC_FIX"):
        return text
    try:
        import arabic_reshaper
        try:
            from bidi import get_display
        except ImportError:
            from bidi.algorithm import get_display
    except ImportError:
        return text + "\n[install: uv add arabic-reshaper python-bidi]"
    width = max(shutil.get_terminal_size().columns - 6, 20)
    out = []
    for line in text.splitlines():
        for chunk in textwrap.wrap(line, width) or [""]:     # wrap BEFORE reordering, or wrapped lines come out backwards
            out.append(get_display(arabic_reshaper.reshape(chunk)))
    return "\n".join(out)


def send(c: httpx.Client, url: str, text: str) -> dict:
    """POST one message; on a server/LM Studio error show it and let the user retry the same text."""
    while True:
        try:
            r = c.post(url, json={"message": text})
            r.raise_for_status()
            return r.json()
        except httpx.HTTPStatusError as e:
            print(f"[error {e.response.status_code}] {e.response.text}")
        except httpx.HTTPError as e:
            print(f"[connection error] {e}")
        if input("retry? [Y/n] ").strip().lower() == "n":
            raise SystemExit(1)


def main():
    headers = {"X-API-Key": KEY} if KEY else {}
    sid = None
    with httpx.Client(base_url=BASE, headers=headers, timeout=180) as c:
        try:
            text = input("Describe the patient (age, sex, main complaint): ").strip()
            d = send(c, "/v1/consult", text)
            sid = d["session_id"]
            print(f"[session {sid} | {d['language']}/{d['dialect']}]")
            while True:
                print(f"\nAI: {show(d['text'])}")
                for w in d.get("warnings", []):
                    print(f"   [warning] {w}")
                if os.getenv("DEBUG"):
                    print(f"   [EN: {d['text_en']}]")
                if d["status"] == "final":
                    break
                text = input("\nYou: ").strip()
                if text:
                    d = send(c, f"/v1/consult/{sid}/messages", text)
        except (KeyboardInterrupt, EOFError):
            print("\nbye")
        finally:
            if sid:
                c.delete(f"/v1/consult/{sid}")      # don't leave patient data in server memory


if __name__ == "__main__":
    main()