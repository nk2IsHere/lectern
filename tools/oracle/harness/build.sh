#!/bin/bash
# build.sh : builds the harness DLL (d3d9.dll, 32-bit Windows) on the Mac.
# Needs: rustup target add i686-pc-windows-gnu; brew install mingw-w64 (i686-w64-mingw32-gcc).
# Prints the DLL's path.
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd)
cd "$D/native"
export MCSM_HARNESS_BUILD=${MCSM_HARNESS_BUILD:-$(git rev-parse --short HEAD)$(git diff --quiet -- . || echo -dirty)}
cargo build --release --target i686-pc-windows-gnu 2>&1 | grep -v -e 'warning: resolving _D3DPERF' -e 'stdcall-fixup' >&2 || true
f="$D/native/target/i686-pc-windows-gnu/release/d3d9.dll"
[[ -f "$f" ]] || { echo "build failed" >&2; exit 1; }
echo "$f"
