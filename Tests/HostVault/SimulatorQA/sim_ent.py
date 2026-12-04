"""Bounded linker entitlement inspection for the disposable Simulator host."""
import plistlib
import struct

MACH_HEADER = struct.Struct("<8I")
SEGMENT = struct.Struct("<II16sQQQQiiII")
SECTION = struct.Struct("<16s16sQQIIIIIIII")
SECTION_NAME = b"__entitlements".ljust(16, b"\0")
TEXT_SEG = b"__TEXT".ljust(16, b"\0")
GROUP = "BOLTVAULTQ.com.nickel.boltreframe.VaultFoundationQA"
EXPECTED = {"application-identifier": GROUP, "keychain-access-groups": [GROUP]}


class UniqueDict(dict):
    def __setitem__(self, key, value):
        if key in self:
            raise ValueError("duplicate plist key")
        super().__setitem__(key, value)


def require(condition, error):
    if not condition:
        raise ValueError(error)


def inspect(binary, hosted_test=False):
    require(MACH_HEADER.size <= len(binary) <= 16 * 1024 * 1024, "host size")
    magic, cpu, sub, kind, count, size, _, _ = MACH_HEADER.unpack_from(binary)
    require((magic, cpu, sub, kind) == (0xfeedfacf, 0x100000c, 0, 8 if hosted_test else 2), "not thin arm64 executable")
    start = pos = MACH_HEADER.size
    end = start + size
    require(1 <= count <= 128 and end <= len(binary), "load-command bounds")
    entitlement = None
    text_segment_seen = False
    for _ in range(count):
        require(pos + 8 <= end, "truncated command")
        cmd, length = struct.unpack_from("<II", binary, pos)
        require(8 <= length <= end - pos and length % 8 == 0, "invalid command length")
        if cmd == 0x19:
            require(length >= SEGMENT.size, "truncated segment")
            _, _, name, vm, vm_size, off, width, _, _, nsects, _ = SEGMENT.unpack_from(binary, pos)
            require(length == SEGMENT.size + nsects * SECTION.size, "section count")
            if name == TEXT_SEG:
                require(not text_segment_seen, "duplicate text segment")
                require(off == 0 and end <= width <= len(binary), "invalid text segment")
                text_segment_seen = True
            for s in range(nsects):
                sec = SECTION.unpack_from(binary, pos + SEGMENT.size + s * SECTION.size)
                section, segment, addr, width2, off2, _, _, _, flags, *_ = sec
                if section != SECTION_NAME:
                    continue
                require(segment == name == TEXT_SEG and entitlement is None, "ambiguous entitlement section")
                require(flags & 0xff == 0 and 0 < width2 <= 4096, "invalid entitlement type or length")
                require(end <= off2 and off2 + width2 <= width, "invalid entitlement file range")
                require(vm <= addr and addr - vm == off2 and addr - vm + width2 <= vm_size, "invalid entitlement mapping")
                entitlement = binary[off2:off2 + width2]
        pos += length
    require(pos == end, "mismatched load-command size")
    if hosted_test:
        require(entitlement is None, "hosted test has unexpected simulated entitlements")
        return None
    require(entitlement is not None, "no exact entitlement section")
    require(plistlib.loads(entitlement, fmt=plistlib.FMT_XML, dict_type=UniqueDict) == EXPECTED,
            "unexpected Simulator entitlement dictionary")
    return entitlement


def inspect_host(binary):
    return inspect(binary)
