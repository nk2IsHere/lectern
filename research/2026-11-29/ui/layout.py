#!/usr/bin/env python3
"""Lists the layout of each ui_* scene of one episode for the Flutter UI survey.

Usage: layout.py <game folder> <season> <episode> <out.json>

Reads the episode's cooked agents (cooked/agents.json) and the props of each
agent's chain (json/prop, episode first, then season). For each agent of a
ui_* scene: its parent, local translation, rotation and Render Axis Scale,
start visibility, Render Layer, its meshes with the textures their glTF files
name, the Text props of its chain (first value wins: the agent's own, then the
chain in order), the fonts, chores and other handles its chain holds, and any
Lua text its props carry (button scripts). Positions are in the UI camera's
units: cam_ui sits at z 41 with a vertical field of view of 15 degrees, so
the screen's half height is 41 * tan(7.5 deg) = 5.3977 units.
"""

import json
import os
import struct
import sys

HALF_HEIGHT = 41.0 * 0.13165249758739583  # tan(7.5 deg)


def glb_info(path):
    """Returns the texture file names a glTF file refers to and its first material's bounding box."""
    try:
        with open(path, "rb") as f:
            b = f.read()
        n = struct.unpack("<I", b[12:16])[0]
        j = json.loads(b[20:20 + n])
    except (OSError, ValueError, struct.error):
        return [], None
    box = None
    for m in j.get("materials", []):
        bb = m.get("extras", {}).get("telltale", {}).get("mBoundingBox")
        if bb:
            box = [bb["mMin"], bb["mMax"]]
            break
    return [os.path.basename(i.get("uri", "")) for i in j.get("images", [])], box


def main():
    root, season, ep, out = sys.argv[1:5]
    agents = json.load(open(os.path.join(root, ep, "cooked", "agents.json")))
    prop_cache = {}

    def prop(name):
        if name not in prop_cache:
            rec = None
            for d in (ep, season):
                p = os.path.join(root, d, "json", "prop", name + ".json")
                if os.path.exists(p):
                    rec = json.load(open(p))["root"]
                    break
            prop_cache[name] = rec
        return prop_cache[name]

    def mesh_path(rel):
        for d in (ep, season):
            p = os.path.join(root, d, rel)
            if os.path.exists(p):
                return p
        return None

    scenes = {}
    for a in agents:
        sc = a.get("scene") or ""
        if not sc.startswith("ui_"):
            continue
        keys = dict(a.get("keys", {}))
        text, handles, scripts = {}, {}, []
        for k, v in keys.items():
            if isinstance(v, str) and "(" in v and k[:1] not in "S":
                scripts.append(v)
        for pn in a.get("props", []):
            rec = prop(pn)
            if not rec:
                continue
            for p in rec.get("props", []):
                kname = p["key"].get("name") or p["key"].get("$sym")
                val = p["value"]
                if kname.startswith("Text") or kname in ("Extents Max", "Extents Min", "Render Layer",
                                                          "Render Axis Scale", "Render Constant Alpha"):
                    text.setdefault(kname, keys.get(kname, val))
                if p["type"].startswith("Handle<") and isinstance(val, dict) and val.get("file"):
                    handles.setdefault(kname, val["file"])
                if p["type"] == "String" and isinstance(val, str) and "(" in val and ")" in val:
                    scripts.append(val)
        loc = keys.get("Scene: Location Info", {}).get("mInitialLocalTransform", {})
        meshes = []
        for m in a.get("outputs", {}).get("meshes", []):
            mp = mesh_path(m)
            tex, box = glb_info(mp) if mp else ([], None)
            meshes.append({"mesh": m, "textures": tex, "box": box})
        scenes.setdefault(sc[:-6] if sc.endswith(".scene") else sc, []).append({
            "name": a["name"],
            "kind": a.get("kind"),
            "parent": a.get("attachAgent") or keys.get("Scene: Location Info", {}).get("mAttachmentAgent") or None,
            "t": loc.get("mTrans", a.get("translation")),
            "r": loc.get("mRot", a.get("rotation")),
            "startVisible": a.get("startVisible"),
            "meshes": meshes,
            "props": a.get("props", []),
            "text": text,
            "handles": handles,
            "scripts": sorted(set(scripts)),
        })
    json.dump({"episode": ep, "uiHalfHeight": HALF_HEIGHT, "scenes": scenes}, open(out, "w"), indent=1,
              sort_keys=True, default=str)


if __name__ == "__main__":
    main()
