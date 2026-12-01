"""Atomic local storage for device credential digests, not credentials."""
import json
import os
from pathlib import Path
import re
import tempfile


_ID = re.compile(r"[0-9a-f]{32}\Z")
_DIGEST = re.compile(r"[0-9a-f]{64}\Z")


def _unique(pairs):
    records = dict(pairs)
    if len(records) != len(pairs):
        raise ValueError("Duplicate key in the local pairing registry.")
    return records


def _validate(records):
    if not isinstance(records, dict) or len(records) > 8:
        raise ValueError("Invalid local paired-device list.")
    if not all(isinstance(k, str) and _ID.fullmatch(k) and
               isinstance(v, str) and _DIGEST.fullmatch(v) for k, v in records.items()):
        raise ValueError("Invalid credential digest record.")


class DeviceStore:
    def __init__(self, path: Path):
        self._file = path

    def load(self) -> dict[str, bytes]:
        if self._file.is_symlink():
            raise ValueError("The local pairing registry cannot be a link.")
        try:
            with self._file.open("rb") as src:
                body = src.read(2049)
        except FileNotFoundError:
            return {}
        if len(body) > 2048:
            raise ValueError("Invalid local pairing registry size.")
        value = json.loads(body.decode("ascii"), object_pairs_hook=_unique)
        if (not isinstance(value, dict) or set(value) != {"schema", "devices"} or
                type(value["schema"]) is not int or value["schema"] != 1):
            raise ValueError("Unknown local pairing registry format.")
        records = value["devices"]
        _validate(records)
        return {device: bytes.fromhex(digest) for device, digest in records.items()}

    def save(self, devices: dict[str, bytes]) -> None:
        records = {device: digest.hex() for device, digest in devices.items()}
        _validate(records)
        if self._file.is_symlink():
            raise ValueError("The local pairing registry cannot be a link.")
        payload = json.dumps({"schema": 1, "devices": records}, separators=(",", ":")).encode("ascii")
        fd, name = tempfile.mkstemp(prefix=".bolt-devices-", dir=self._file.parent)
        try:
            with os.fdopen(fd, "wb") as dst:
                dst.write(payload)
                dst.flush()
                os.fsync(dst.fileno())
            os.replace(name, self._file)
        finally:
            Path(name).unlink(missing_ok=True)
