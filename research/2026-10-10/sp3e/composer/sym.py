"""Telltale Symbol CRC64 (ECMA-182, MSB-first, init 0, lowercased) for resolving
unnamed $sym hashes in the typed-JSON mirror.  usage: python3 -I sym.py "Key Name" ..."""
import sys

POLY = 0x42F0E1EBA9EA3693


def crc64(s: str) -> int:
    crc = 0
    for b in s.lower().encode("latin-1"):
        crc ^= b << 56
        for _ in range(8):
            crc = ((crc << 1) ^ POLY) & 0xFFFFFFFFFFFFFFFF if crc & (1 << 63) else (crc << 1) & 0xFFFFFFFFFFFFFFFF
    return crc


if __name__ == "__main__":
    for a in sys.argv[1:]:
        print(f"{crc64(a):016x}  {a}")
