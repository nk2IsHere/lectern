#!/bin/sh
# Validate every .glb under DIR with N parallel node processes; aggregate the summaries.
# Usage: research/2026-10-10/gltfval/validate-all.sh DIR [N]   (run `npm install` here once)
here=$(cd "$(dirname "$0")" && pwd)
find "$1" -name '*.glb' -print0 | xargs -0 -n 400 -P "${2:-10}" node "$here/validate.mjs" | node -e '
let f = 0, e = 0, w = 0; const codes = {}; const bad = [];
require("readline").createInterface({ input: process.stdin }).on("line", (l) => {
  const p = l.split("\t");
  if (p[0] !== "SUMMARY") { bad.push(l); return; }
  f += +p[1]; e += +p[2]; w += +p[3];
  for (const [k, v] of Object.entries(JSON.parse(p[4]))) codes[k] = (codes[k] ?? 0) + v;
}).on("close", () => {
  for (const l of bad.slice(0, 50)) console.log(l);
  console.log(`${f} files: ${e} errors, ${w} warnings`); console.log(codes);
});'
