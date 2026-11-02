#!/usr/bin/env python3
"""exe_names.py: the oracle scripts' exe addresses, from the harness's exe data files.

  exe_names.py <exe> [<file>]      copies <file> (or stdin) to stdout with every
                                   {{name}} replaced by that address of <exe>
  exe_names.py <exe> --get <name>  prints one address

<exe> is GameApp.exe or Minecraft2.exe; its data file is the one in
tools/oracle/harness/exes/ whose "exe" it is (MCSM_EXE_DATA=<file stem> picks
one when several builds have files). An unknown name is an error, so a script
never runs with a placeholder left in it.
"""
import json
import os
import re
import sys
from pathlib import Path

EXES = Path(__file__).resolve().parent / "harness" / "exes"


def data_for(exe):
    want = os.environ.get("MCSM_EXE_DATA")
    found = []
    for f in sorted(EXES.glob("*.json")):
        d = json.loads(f.read_text())
        if d["exe"].lower() == exe.lower() and (want is None or f.stem == want):
            found.append(d)
    if len(found) != 1:
        sys.exit(f"exe_names: {len(found)} data files for {exe} in {EXES} (set MCSM_EXE_DATA)")
    return found[0]["addresses"]


def main(argv):
    if len(argv) < 2 or any(a in ("-h", "--help") for a in argv[1:]):
        print(__doc__.strip())
        return 0 if len(argv) >= 2 else 2
    names = data_for(argv[1])
    if len(argv) == 4 and argv[2] == "--get":
        if argv[3] not in names:
            sys.exit(f"exe_names: no address {argv[3]!r} for {argv[1]}")
        print(names[argv[3]])
        return 0
    # Bytes in and out, so CRLF scripts keep their line ends.
    raw = Path(argv[2]).read_bytes() if len(argv) > 2 else sys.stdin.buffer.read()
    text = raw.decode()

    def sub(m):
        if m.group(1) not in names:
            sys.exit(f"exe_names: no address {m.group(1)!r} for {argv[1]}")
        return names[m.group(1)]

    sys.stdout.buffer.write(re.sub(r"\{\{(\w+)\}\}", sub, text).encode())
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
