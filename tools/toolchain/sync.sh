#!/bin/zsh
# sync.sh <repo-relative dir>…: mirrors those directories of the repo into the APFS
# toolchain image (/Volumes/mcsm-toolchain/work/mcsm/<same path>), where pub get, tests
# and Flutter builds run (the internal disk is full; exFAT breaks codesign). Pure-Dart
# workspace members lose `resolution: workspace` in the mirror so Flutter apps can
# path-depend on them. Prints the mirror root.
set -e
repo=${0:A:h:h:h}
work=/Volumes/mcsm-toolchain/work/mcsm
[[ -d /Volumes/mcsm-toolchain ]] || hdiutil attach -nobrowse /Volumes/external/mcsm-data/toolchain.sparsebundle >/dev/null
for d in "$@"; do
  mkdir -p "$work/$d"
  # flutter_scene_generated/ holds build-hook outputs on the image only: keep
  # them (the repo has just the .gitignore files), or the hook sees itself as
  # fresh and the app ships without its .fmat materials.
  rsync -a --delete --exclude build/ --exclude .dart_tool/ --exclude pubspec.lock \
    --exclude .flutter-plugins-dependencies --filter 'P flutter_scene_generated/**' \
    "$repo/$d/" "$work/$d/"
  if [[ -f "$work/$d/pubspec.yaml" ]]; then
    sed -i '' '/^resolution: workspace$/d' "$work/$d/pubspec.yaml"
  fi
done
echo $work
