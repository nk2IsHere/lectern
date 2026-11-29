#!/usr/bin/env python3
"""Maps each ui_* scene of a season to the Lua that mentions it.

Usage: scenes.py <game folder> <season> <lua strings file> <out.json>

For each ui_* scene of the season's episodes, lists the episodes that hold it
and every script (decompiled view) and data string that mentions the scene, with
or without its `.scene` extension.
"""

import json
import os
import re
import sys
from collections import defaultdict

EPISODES = {"s1": [f"ep10{i}" for i in range(1, 9)], "s2": [f"ep20{i}" for i in range(1, 6)]}


def main():
    root, season, strings_file, out = sys.argv[1:5]
    held = defaultdict(list)
    for ep in EPISODES[season]:
        for n in sorted(os.listdir(os.path.join(root, ep, "scenes"))):
            if n.startswith("ui_") and n.endswith(".fscene"):
                held[n[:-7]].append(ep)
    texts = {}
    for d, tag in [(os.path.join(root, season, "scripts", "view"), "")] + [
            (os.path.join(root, ep, "scripts", "view"), ep + "/") for ep in EPISODES[season]]:
        if os.path.isdir(d):
            for n in os.listdir(d):
                if n.endswith(".lua"):
                    texts[f"lua:{tag}{n[:-4]}"] = open(os.path.join(d, n), errors="replace").read()
    data = defaultdict(list)
    for line in open(strings_file, errors="replace"):
        path, _, text = line.partition(":")
        data[f"data:{path.split('/')[0]}/{os.path.basename(path)}"].append(text)
    result = {}
    for scene, eps in sorted(held.items()):
        pat = re.compile(r'["\\]+' + re.escape(scene) + r'(\.scene)?\\?"')
        refs = sorted(k for k, t in texts.items() if pat.search(t))
        refs += sorted(k for k, ts in data.items() if any(pat.search(t) for t in ts))
        result[scene] = {"episodes": eps, "namedBy": refs}
    json.dump(result, open(out, "w"), indent=1, sort_keys=True)


if __name__ == "__main__":
    main()
