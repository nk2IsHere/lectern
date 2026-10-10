#!/bin/zsh
# Mirrors apps/render_proof to the APFS toolchain image, where pub get, tests and
# builds run (the internal disk is full; exFAT breaks codesign). Prints the work dir.
set -e
here=${0:A:h:h}
work=/Volumes/mcsm-toolchain/work/render_proof
[[ -d /Volumes/mcsm-toolchain ]] || hdiutil attach -nobrowse /Volumes/external/mcsm-data/toolchain.sparsebundle >/dev/null
mkdir -p $work
rsync -a --delete --exclude build/ --exclude .dart_tool/ --exclude pubspec.lock \
  --exclude .flutter-plugins-dependencies "$here/" "$work/"
echo $work
