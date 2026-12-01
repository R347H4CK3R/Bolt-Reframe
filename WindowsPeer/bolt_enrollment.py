"""Pure local enrollment state. Not wired to Bolt Peer or a listener."""
from __future__ import annotations

from dataclasses import dataclass, field
import hashlib
import hmac
import re
import secrets
from threading import Lock
import time

_HEX = re.compile(r"[a-f0-9]{64}\Z")
_NUMBER = re.compile(r"[0-9]{6}\Z")


class EnrollmentError(ValueError):
    pass


@dataclass(frozen=True)
class Ticket:
    id: str
    number: str


@dataclass(frozen=True)
class Grant:
    device_id: str
    secret: str = field(repr=False)


@dataclass
class _Pending:
    number: str
    proof_digest: bytes = field(repr=False)
    approved: bool = False


def _valid_secret(value: str) -> bool:
    return isinstance(value, str) and _HEX.fullmatch(value) is not None


def _digest(value: str) -> bytes:
    return hashlib.sha256(value.encode("ascii")).digest()


class Enrollment:
    def __init__(self, clock=time.monotonic, *, store=None):
        self._clock = clock
        self._lock = Lock()
        self._until = 0.0
        self._pending: dict[str, _Pending] = {}
        self._store = store
        self._devices: dict[str, bytes] = {} if store is None else store.load()

    def _write_devices(self, proposed: dict[str, bytes]) -> None:
        if self._store is not None:
            try:
                self._store.save(proposed)
            except (OSError, ValueError) as ex:
                raise EnrollmentError("Could not save paired devices locally.") from ex
        self._devices = proposed

    def open_locally(self) -> None:
        with self._lock:
            self._pending.clear()
            self._until = self._clock() + 120

    def close_locally(self) -> None:
        with self._lock:
            self._pending.clear()
            self._until = 0.0

    def _active(self) -> bool:
        if self._clock() >= self._until:
            self._pending.clear()
            return False
        return True

    def request(self, proof: str) -> Ticket:
        if not _valid_secret(proof):
            raise EnrollmentError("A generated phone proof is required.")
        with self._lock:
            if not self._active() or len(self._pending) >= 4:
                raise EnrollmentError("Pairing is closed or full.")
            used = {p.number for p in self._pending.values()}
            while (number := f"{secrets.randbelow(1_000_000):06d}") in used:
                pass
            ident = secrets.token_hex(16)
            self._pending[ident] = _Pending(number, _digest(proof))
            return Ticket(ident, number)

    def approve_locally(self, ident: str, number: str) -> bool:
        if not isinstance(number, str) or not _NUMBER.fullmatch(number):
            return False
        with self._lock:
            item = self._pending.get(ident) if self._active() else None
            if item is None or item.approved or not hmac.compare_digest(item.number, number):
                return False
            item.approved = True
            return True

    def approve_number_locally(self, number: str) -> bool:
        if not isinstance(number, str) or not _NUMBER.fullmatch(number):
            return False
        with self._lock:
            if not self._active():
                return False
            for item in self._pending.values():
                if not item.approved and hmac.compare_digest(item.number, number):
                    item.approved = True
                    return True
            return False

    def list_devices_locally(self) -> tuple[str, ...]:
        with self._lock:
            return tuple(self._devices)

    def claim(self, ident: str, proof: str) -> Grant | None:
        if not _valid_secret(proof):
            raise EnrollmentError("Unknown, expired, or invalid pairing.")
        with self._lock:
            item = self._pending.get(ident) if self._active() else None
            if item is None or not hmac.compare_digest(item.proof_digest, _digest(proof)):
                raise EnrollmentError("Unknown, expired, or invalid pairing.")
            if not item.approved:
                return None
            if len(self._devices) >= 8:
                raise EnrollmentError("Remove an existing device before pairing a new one.")
            device_id = secrets.token_hex(16)
            secret = secrets.token_hex(32)
            self._write_devices({**self._devices, device_id: _digest(secret)})
            del self._pending[ident]
            return Grant(device_id, secret)

    def accepts(self, secret: str) -> bool:
        if not _valid_secret(secret):
            return False
        digest = _digest(secret)
        with self._lock:
            matched = False
            for expected in self._devices.values():
                matched |= hmac.compare_digest(expected, digest)
            return matched

    def revoke_locally(self, device_id: str) -> bool:
        with self._lock:
            if device_id not in self._devices:
                return False
            updated = dict(self._devices)
            del updated[device_id]
            self._write_devices(updated)
            return True
