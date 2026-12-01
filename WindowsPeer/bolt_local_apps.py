"""Local PC-owned registry; not an endpoint or a generic command executor."""
from __future__ import annotations
from dataclasses import dataclass
import hashlib
import hmac
import json
from pathlib import Path
import re

ID = re.compile(r"[a-z][a-z0-9_-]{1,39}\Z")
SHA = re.compile(r"[a-f0-9]{64}\Z")
BLOCKED = frozenset({
    "cmd", "powershell", "pwsh", "wscript", "cscript", "mshta", "rundll32", "regsvr32",
    "regedit", "wmic", "schtasks", "runas", "python", "pythonw", "node", "bash", "wsl",
    "wt", "windowsterminal", "taskmgr", "mmc", "msiexec", "forfiles", "telegram", "mstsc",
})

@dataclass(frozen=True)
class Entry:
    id: str
    title: str
    path: Path
    sha256: str

class LocalApps:
    def __init__(self, entries: dict[str, Entry]):
        self._entries = entries

    @classmethod
    def load(cls, source: str) -> "LocalApps":
        if len(source.encode("utf-8")) > 64_000:
            raise ValueError("Application registry is too large.")
        records = json.loads(source)
        if not isinstance(records, list) or len(records) > 64:
            raise ValueError("Expected up to 64 locally selected programs.")
        entries = {}
        for record in records:
            if not isinstance(record, dict) or set(record) != {"id", "title", "path", "sha256"}:
                raise ValueError("An entry must not have command arguments.")
            ident, title, path_text, digest = (record[k] for k in ("id", "title", "path", "sha256"))
            if not all(isinstance(x, str) for x in (ident, title, path_text, digest)):
                raise ValueError("Invalid entry value.")
            if not ID.fullmatch(ident) or ident in entries or not SHA.fullmatch(digest):
                raise ValueError("Invalid application identity or hash.")
            if not 1 <= len(title.strip()) <= 80 or not title.isprintable():
                raise ValueError("Invalid display name.")
            path = Path(path_text)
            if (not path.is_absolute() or path_text.startswith(("\\\\", "//")) or
                    path.suffix.lower() != ".exe" or path.stem.lower() in BLOCKED):
                raise ValueError("Select a local installed application, not a shell or remote path.")
            entries[ident] = Entry(ident, title.strip(), path, digest)
        return cls(entries)

    def titles(self) -> dict[str, str]:
        return {"local_" + ident: entry.title for ident, entry in self._entries.items()}

    def get_path(self, ident: str) -> Path:
        entry = self._entries[ident]
        if entry.path.is_symlink() or not entry.path.is_file():
            raise ValueError("The registered application is missing or linked.")
        resolved = entry.path.resolve(strict=True)
        if resolved.stem.lower() in BLOCKED or resolved.suffix.lower() != ".exe":
            raise ValueError("The registered target is not an approved application.")
        with resolved.open("rb") as reader:
            if not hmac.compare_digest(hashlib.file_digest(reader, "sha256").hexdigest(), entry.sha256):
                raise ValueError("The program changed. Reconfirm it locally on Windows.")
        return resolved
