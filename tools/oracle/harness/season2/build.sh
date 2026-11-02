#!/bin/bash
# build.sh : builds the S2 harness DLL (d3d11.dll, x64 Windows) on the Mac.
# Needs: rustup target add x86_64-pc-windows-gnu; brew install mingw-w64 (x86_64-w64-mingw32-gcc).
# Prints the DLL's path.
set -euo pipefail
D=$(cd "$(dirname "$0")" && pwd)
cd "$D/native"
export MCSM_HARNESS_BUILD=${MCSM_HARNESS_BUILD:-$(git rev-parse --short HEAD)$(git diff --quiet -- . ../../native/src || echo -dirty)}
cargo build --release --target x86_64-pc-windows-gnu >&2
f="$D/native/target/x86_64-pc-windows-gnu/release/d3d11.dll"
[[ -f "$f" ]] || { echo "build failed" >&2; exit 1; }
echo "$f"
