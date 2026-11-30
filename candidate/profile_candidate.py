"""Apply explicitly supported Bolt settings to an isolated candidate checkout."""
import argparse
import json
import os
from pathlib import Path
import sys
from tempfile import NamedTemporaryFile

_MAX_BYTES = 1024
_LITERALS = {"standard": "false", "large": "true"}

class InvalidRequest(ValueError):
    """Request did not match Bolt's reviewed candidate schema."""

def _unique(pairs):
    result = {}
    for key, val in pairs:
        if key in result:
            raise InvalidRequest("Duplicate JSON field.")
        result[key] = val
    return result

def emit(stream, output):
    data = stream.read(_MAX_BYTES + 1)
    if len(data) > _MAX_BYTES:
        raise InvalidRequest("Request exceeds 1,024 bytes.")
    try:
        profile = json.loads(data.decode("utf-8"), object_pairs_hook=_unique)
    except (UnicodeError, json.JSONDecodeError, RecursionError) as exc:
        raise InvalidRequest("Expected one valid UTF-8 JSON request.") from exc
    if (type(profile) is not dict or set(profile) != {"schema", "chatText"}
            or type(profile["schema"]) is not int or profile["schema"] != 1
            or type(profile["chatText"]) is not str or profile["chatText"] not in _LITERALS):
        raise InvalidRequest("Only schema 1 with chatText standard or large is allowed.")
    literal = _LITERALS[profile["chatText"]]
    source = f"enum BoltCandidateDefaults {{\n    static let largeChatText = {literal}\n}}\n"
    with NamedTemporaryFile(mode="w", encoding="utf-8", newline="\n",
                            dir=output.parent, delete=False) as temporary:
        temp_path = Path(temporary.name)
        try:
            temporary.write(source)
            temporary.close()
            os.replace(temp_path, output)
        finally:
            temp_path.unlink(missing_ok=True)

def _main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.parse_args()
    output = Path(__file__).resolve().parents[1] / "Sources" / "BoltCandidateDefaults.swift"
    try:
        emit(sys.stdin.buffer, output)
    except InvalidRequest as exc:
        parser.exit(2, f"Rejected: {exc}\n")

if __name__ == "__main__":
    _main()
