"""Validate a PC-local, explicitly approved foreground input plan. No input backend here."""
from dataclasses import dataclass
import time
import unicodedata

KEYS = frozenset({"TAB", "ESC", "UP", "DOWN", "LEFT", "RIGHT", "HOME", "END", "BACKSPACE"})

@dataclass(frozen=True)
class Step:
    kind: str
    value: str | tuple[int, int]

class StopPlan(RuntimeError):
    pass

def validate(payload, size):
    width, height = size
    if not isinstance(payload, list) or not 1 <= len(payload) <= 12:
        raise ValueError("A preview must contain 1–12 input steps.")
    steps = []
    for row in payload:
        if not isinstance(row, dict):
            raise ValueError("Invalid input step.")
        kind = row.get("kind")
        if kind == "click" and set(row) == {"kind","x","y"}:
            x,y=row["x"],row["y"]
            if type(x) is int and type(y) is int and 0 <= x < width and 0 <= y < height:
                steps.append(Step(kind,(x,y)))
                continue
        if kind == "type" and set(row) == {"kind","text"}:
            text=row["text"]
            if (isinstance(text,str) and 1 <= len(text) <= 600 and
                    not any(unicodedata.category(c).startswith("C") for c in text) and text.isprintable()):
                steps.append(Step(kind,text))
                continue
        if kind == "key" and set(row) == {"kind","key"}:
            key=row["key"]
            if isinstance(key,str) and key in KEYS:
                steps.append(Step(kind,key))
                continue
        raise ValueError("Only scoped clicks, plain text and editor navigation are supported.")
    return tuple(steps)

def perform(confirmed_steps, approved_window, foreground_window, enabled, send):
    """Run prevalidated/approved steps until denial; the real backend must recheck at injection."""
    deadline = time.monotonic() + 15
    for step in confirmed_steps:
        if time.monotonic() >= deadline or not enabled() or foreground_window() != approved_window:
            raise StopPlan("Input stopped because the approved Windows session or window changed.")
        send(step)
