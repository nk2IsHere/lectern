"""Checks the glTF materials of a slice part against MCSM_material's schema.

    python3 check_extension.py <schema doc> <slice dir>

The schemas are the two JSON blocks of docs/formats/port/material-extension.md.
Every glTF material with MCSM_material in meshes/*.glb and materials/*.gltf is
validated, with the extension on its texture infos, and its custom surface
file must exist. Then the Khronos validator's reports (*.report.json beside
the files) are counted by issue code. Prints the counts and exits non-zero
on a schema error, a missing surface or a validator error.
"""

import collections
import glob
import json
import os
import re
import struct
import sys

import jsonschema


def schemas(doc):
    blocks = re.findall(r"```json\n(.*?)```", open(doc).read(), re.S)
    material, info = (json.loads(b) for b in blocks[-2:])
    return (jsonschema.Draft202012Validator(material),
            jsonschema.Draft202012Validator(info))


def documents(root):
    for path in sorted(glob.glob(os.path.join(root, "meshes", "*.glb"))):
        data = open(path, "rb").read()
        n = struct.unpack("<I", data[12:16])[0]
        yield path, json.loads(data[20:20 + n])
    for path in sorted(glob.glob(os.path.join(root, "materials", "*.gltf"))):
        yield path, json.load(open(path))


def infos(value):
    """Yields every texture info (an object with an index) under value."""
    if isinstance(value, dict):
        if "index" in value:
            yield value
        for v in value.values():
            yield from infos(v)
    elif isinstance(value, list):
        for v in value:
            yield from infos(v)


def main():
    doc, root = sys.argv[1], sys.argv[2]
    material, info = schemas(doc)
    counts = collections.Counter()
    errors = []
    for path, gltf in documents(root):
        counts["documents"] += 1
        textures = len(gltf.get("textures", []))
        for i, m in enumerate(gltf.get("materials", [])):
            own = m.get("extensions", {}).get("MCSM_material")
            if own is None:
                continue
            counts["materials"] += 1
            surface = own.get("surface", "")
            counts["surface " + ("custom" if surface.startswith("surfaces/") else surface)] += 1
            where = f"{os.path.basename(path)} material {i}"
            for e in material.iter_errors(own):
                errors.append(f"{where}: {e.message} at {list(e.absolute_path)}")
            functions = [surface, own.get("values", {}).get("function", ""), own.get("vertex", "")]
            for uri in functions:
                if uri.startswith("surfaces/"):
                    if not os.path.exists(os.path.join(root, uri.split("#")[0])):
                        errors.append(f"{where}: no file {uri}")
            for key in ("vertex", "alphaFromVertexColor", "lobePower", "conversions"):
                if key in own:
                    counts[key] += 1
            for t in infos(m):
                if t["index"] >= textures:
                    errors.append(f"{where}: texture {t['index']} out of range")
                ext = t.get("extensions", {}).get("MCSM_material")
                if ext is not None:
                    counts["swizzle " + ext.get("swizzle", "?")] += 1
                    for e in info.iter_errors(ext):
                        errors.append(f"{where}: {e.message}")
    reports = collections.Counter()
    severities = collections.Counter()
    for path in glob.glob(os.path.join(root, "**", "*.report.json"), recursive=True):
        r = json.load(open(path))
        counts["reports"] += 1
        for msg in r["issues"]["messages"]:
            reports[(msg["severity"], msg["code"])] += 1
        for k in ("numErrors", "numWarnings", "numInfos", "numHints"):
            severities[k] += r["issues"][k]
    for k, v in sorted(counts.items()):
        print(f"{k}: {v}")
    print("validator:", dict(severities))
    for (severity, code), n in sorted(reports.items()):
        print(f"  severity {severity} {code}: {n}")
    for e in errors[:50]:
        print("error:", e)
    print(f"{len(errors)} schema or file errors")
    sys.exit(1 if errors or severities["numErrors"] else 0)


main()
