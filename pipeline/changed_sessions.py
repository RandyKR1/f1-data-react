"""
Describe which exported session files changed, for the daily refresh's commit
message. Reads `git status` for public/data/sessions/ and names each session
from public/data/index.json, e.g. "2026 Lusail Race (11428)".

Prints a commit message to stdout: a subject line, then one line per session
(new files first, then updated ones), then a note if only index.json changed.
Prints nothing if nothing under public/data changed.

Contacts no API. Run from anywhere:
    python pipeline/changed_sessions.py
"""

import json
import subprocess
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
DATA_DIR = REPO_ROOT / "public" / "data"


def changed_files():
    """(status, path) pairs from git status for public/data, e.g. ("??", "public/data/...")."""
    out = subprocess.run(
        ["git", "status", "--porcelain", "--untracked-files=all", "--", "public/data"],
        cwd=REPO_ROOT, capture_output=True, text=True, check=True).stdout
    return [(line[:2].strip(), line[3:]) for line in out.splitlines() if line.strip()]


def session_names():
    """{session_key: "2026 Lusail Race"} from index.json."""
    index = json.loads((DATA_DIR / "index.json").read_text(encoding="utf-8"))
    return {s["session_key"]: f"{s['year']} {s['location']} {s['session_name']}"
            for m in index["meetings"] for s in m.get("sessions", [])}


def describe(session_path, names):
    """"2026 Lusail Race (11428)" for public/data/sessions/11428.json."""
    key = int(Path(session_path).stem)
    return f"{names.get(key, 'session')} ({key})"


def main():
    files = changed_files()
    if not files:
        return                                    # nothing changed: no message
    names = session_names()
    sessions = [(status, path) for status, path in files if "/sessions/" in path]
    new = [describe(p, names) for st, p in sessions if st in ("??", "A")]
    updated = [describe(p, names) for st, p in sessions if st not in ("??", "A")]

    if new:
        subject = "Add " + ", ".join(new)
    elif updated:
        subject = "Refresh " + ", ".join(updated)
    else:
        subject = "Update schedule index"
    if len(subject) > 72:                         # keep the subject short; details below
        subject = f"Add or refresh {len(sessions)} session(s)"

    lines = [subject, ""]
    lines += [f"New: {name}" for name in new]
    lines += [f"Updated: {name}" for name in updated]
    if not sessions:
        lines.append("Only public/data/index.json changed (schedule update).")
    lines += ["", "Automated daily refresh (.github/workflows/daily-refresh.yml)."]
    print("\n".join(lines))


if __name__ == "__main__":
    sys.exit(main())
