#!/bin/bash
# run.sh <dump dir> <events> <out dir>: builds duster_gpu in a scratch copy
# (gpu_smoke's macOS runner, the duster shaders through the engine's
# impellerc, the mcsm9 engine) and runs it on rdc_duster.py's dumps.
#   MCSM_ENGINE_SRC   an engine src dir with out/host_release_arm64 (mcsm9)
#   MCSM_FLUTTER_GPU  a third_party/flutter_gpu with the mcsm9 Dart side
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd)
R=$(cd "$D/../../../.." && pwd)
ENG=${MCSM_ENGINE_SRC:?set MCSM_ENGINE_SRC}
GPU=${MCSM_FLUTTER_GPU:?set MCSM_FLUTTER_GPU}
W=${DGPU_WORK:-${TMPDIR:-/tmp}/duster_gpu}
S=$R/packages/mcsm_enlighten/shaders
rm -rf "$W" && mkdir -p "$W/dgpu_generated"
cp -R "$D/lib" "$W/"
sed "s#FLUTTER_GPU#$GPU#" "$D/pubspec.yaml" > "$W/pubspec.yaml"
cp -R "$R/tools/gpu_smoke/macos" "$W/macos"
# Out of the app sandbox: it reads the dumps and writes its results.
for e in "$W"/macos/Runner/*.entitlements; do
  perl -0pi -e 's#(<key>com.apple.security.app-sandbox</key>\s*)<true/>#$1<false/>#' "$e"
done
sed "s#../../../../packages/mcsm_enlighten/shaders#$S#" "$D/duster.shaderbundle.json" > "$W/bundle.json"
"$ENG/out/host_release_arm64/impellerc" --sl="$W/dgpu_generated/duster.shaderbundle" \
  --metal-version=2.3 --include="$S" --shader-bundle="$(cat "$W/bundle.json")"
cd "$W"
flutter build macos --release --local-engine-src-path="$ENG" \
  --local-engine=host_release_arm64 --local-engine-host=host_release_arm64 > build.log 2>&1 \
  || { tail -30 build.log; exit 1; }
app=$(ls -d build/macos/Build/Products/Release/*.app | head -1)
mkdir -p "$3"
DGPU_IN=$1 DGPU_EIDS=$2 DGPU_OUT=$3 timeout 300 "$app/Contents/MacOS/$(basename "$app" .app)" 2>&1 | grep DUSTER
