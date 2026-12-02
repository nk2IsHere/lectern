"""Packs a capture folder into one zip, the form that evidence a research
script reads is kept in (docs/areas/testing.md "Test data").

usage: python3.14 -I evidence_zip.py pack <folder> [<zip>] [--keep]
       python3.14 -I evidence_zip.py extract <zip> <folder> [<entry>...]
       python3.14 -I evidence_zip.py list <zip>

pack writes <folder>.zip (or <zip>) with the folder's files at their paths in
it, sorted by path. An entry is compressed with zstd at level 9 (zip method
93) and stored when zstd saves less than a tenth, as the game folder's
archives are. Every entry is read back and compared with its file, then the
folder is deleted unless --keep is given. Adding to an existing zip keeps its
entries, except those of the same path and those in a folder that the packed
folder holds too, which its files replace whole.

Needs Python 3.14 (zipfile's zstd).
"""
import os
import shutil
import sys
import time
import zipfile
from compression import zstd

LEVEL = 9


def _files(folder):
    for root, dirs, names in os.walk(folder):
        dirs.sort()
        for n in sorted(names):
            p = os.path.join(root, n)
            yield os.path.relpath(p, folder).replace(os.sep, "/"), p


def pack(folder, zip_path=None, keep=False):
    folder = folder.rstrip("/")
    zip_path = zip_path or folder + ".zip"
    entries = {}
    tops = {e.name for e in os.scandir(folder) if e.is_dir()}
    if os.path.exists(zip_path):
        with zipfile.ZipFile(zip_path) as old:
            for info in old.infolist():
                if info.filename.split("/")[0] not in tops:
                    entries[info.filename] = (old.read(info), info.date_time)
    for rel, p in _files(folder):
        with open(p, "rb") as f:
            data = f.read()
        # zip's dates start in 1980
        when = time.localtime(max(os.path.getmtime(p), 315532800))[:6]
        entries[rel] = (data, when)
    tmp = zip_path + ".new"
    with zipfile.ZipFile(tmp, "w", allowZip64=True) as z:
        for rel in sorted(entries):
            data, when = entries[rel]
            info = zipfile.ZipInfo(rel, when)
            packed = zstd.compress(data, level=LEVEL) if data else b""
            if data and len(packed) <= len(data) * 0.9:
                info.compress_type = zipfile.ZIP_ZSTANDARD
                info.compress_level = LEVEL
            else:
                info.compress_type = zipfile.ZIP_STORED
            z.writestr(info, data)
    with zipfile.ZipFile(tmp) as z:
        for rel in sorted(entries):
            if z.read(rel) != entries[rel][0]:
                os.remove(tmp)
                sys.exit(f"pack {folder}: the entry {rel} reads back differently. "
                         "The folder is kept.")
    os.replace(tmp, zip_path)
    if not keep:
        shutil.rmtree(folder)
    print(f"{zip_path}: {len(entries)} entries, {os.path.getsize(zip_path)} bytes")


def extract(zip_path, folder, names):
    with zipfile.ZipFile(zip_path) as z:
        if names:
            for n in names:
                z.extract(n, folder)
        else:
            z.extractall(folder)


def main(argv):
    if len(argv) >= 2 and argv[0] == "pack":
        args = [a for a in argv[1:] if a != "--keep"]
        pack(args[0], args[1] if len(args) > 1 else None, "--keep" in argv)
    elif len(argv) >= 3 and argv[0] == "extract":
        extract(argv[1], argv[2], argv[3:])
    elif len(argv) == 2 and argv[0] == "list":
        with zipfile.ZipFile(argv[1]) as z:
            for info in z.infolist():
                print(info.filename, info.file_size)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
