#!/usr/bin/env python3
"""Create a clean source ZIP. Excludes build output, dependencies, git internals and QA screenshots.

In a git checkout only tracked files are candidates, so a private file saved under a name no pattern knows
(an exported plan called Luna.json, a notes folder) cannot ship by accident.
"""
import os
import subprocess
import sys
import unicodedata
from fnmatch import fnmatch
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile
ROOT = Path(__file__).resolve().parents[1]
OUTPUT = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else ROOT.parent / "purrtion-source.zip"
EXCLUDE = {".git", "node_modules", "dist", ".build", ".swiftpm", "DerivedData", ".DS_Store", "__pycache__", ".venv", "venv",
           "playwright-results", "playwright-report", "test-results", "coverage", ".nyc_output", ".pytest_cache", "screenshots",
           # Private notes, ledgers and agent working state (mirrors .gitignore).
           "private", "ledger", ".ruff_cache", ".mypy_cache", ".agents", ".claude", ".codex", ".agent", ".ai", ".cc-writes", "scratch", "tmp", ".idea", ".vscode", "xcuserdata"}
# Personal data, secrets and local-only files, matched against the file name (mirrors .gitignore).
EXCLUDE_NAMES = (".env*", "*.pem", "*.key", "*.p12", "*.p8", "*.mobileprovision", "*.provisionprofile", "*.keychain*", ".netrc", ".npmrc",
                 "*.private.*", "*.ledger", "*.ledger.*", "LEDGER*.md", "*_ledger.md", "*-ledger.md", "ALPHA_AUDIT_*.md", "ALPHA_IMPLEMENTATION_LEDGER.md", "ALPHA_PR_DESCRIPTION.md",
                 "AGENTS.md", "AGENT.md", "CLAUDE.md", "CODEX.md", "GEMINI.md", "copilot-instructions.md",
                 "settings.local.json", "CLAUDE.local.md", "AGENTS.local.md",
                 "purrtion-plan*.json", "purrtion-portions*.csv", "purrtion-recovery*.json", "plan-backup-*.json", "plan-recovery-*.json", "plan-v1-backup*.json", "plan.json",
                 "*.plan.json", "*.log", "junit*.xml", "*.lcov", "*.xcuserstate", "*.zip", "._*", "Thumbs.db")
EXCLUDE = {name.casefold() for name in EXCLUDE}
EXCLUDE_NAMES = tuple(pattern.casefold() for pattern in EXCLUDE_NAMES)
def excluded(relative: Path) -> bool:
    if any(part.casefold() in EXCLUDE for part in relative.parts): return True
    return relative.name != ".env.example" and any(fnmatch(relative.name.casefold(), pattern) for pattern in EXCLUDE_NAMES)
def tracked_files() -> set[str] | None:
    """The files git tracks, or None when this is not a checkout (an unpacked source archive): then every file is a candidate."""
    # Git is asked, not the folder: a work tree whose repository lies elsewhere (GIT_DIR) has no `.git` entry and is a checkout all the same.
    try:
        # Where this folder lies inside the work tree git finds for it: empty at its top.
        prefix = subprocess.run(["git", "-C", str(ROOT), "rev-parse", "--show-prefix"], capture_output=True, check=True).stdout.strip()
    except (OSError, subprocess.CalledProcessError):
        # A folder with a `.git` entry that git cannot read is refused: packaging every file there is what this function prevents.
        if (ROOT / ".git").exists(): raise SystemExit("Cannot ask git which files are tracked.")
        return None
    if prefix:
        # Inside another repository's work tree, with no repository of its own that git can see: which files are private cannot be
        # told, so nothing is packaged. (A work tree whose repository lies elsewhere needs GIT_DIR and GIT_WORK_TREE set.)
        raise SystemExit(f"This folder lies inside another git work tree ({os.fsdecode(prefix)}); cannot tell which files are tracked.")
    try:
        listing = subprocess.run(["git", "-C", str(ROOT), "ls-files", "-z"], capture_output=True, check=True).stdout
    except (OSError, subprocess.CalledProcessError) as error:
        raise SystemExit(f"Cannot list the tracked files: {error}")
    # Bytes, decoded as the file system does; compared in one Unicode form, because macOS may store "ä" as two characters.
    return {unicodedata.normalize("NFC", os.fsdecode(name)) for name in listing.split(b"\0") if name}
TRACKED = tracked_files()
with ZipFile(OUTPUT, "w", ZIP_DEFLATED, compresslevel=9) as archive:
    for path in sorted(ROOT.rglob("*")):
        relative = path.relative_to(ROOT)
        # Symlinks are skipped so a link inside the repo cannot pull an outside file into the archive.
        if (path.is_file() and not path.is_symlink() and path != OUTPUT and not excluded(relative)
                and (TRACKED is None or unicodedata.normalize("NFC", relative.as_posix()) in TRACKED)):
            archive.write(path, Path("purrtion") / relative)
print(OUTPUT)
