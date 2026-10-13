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
  # pubspec.yaml is mirrored separately (below): rewriting it on every sync
  # bumped its mtime, which made each build re-resolve and recompile (~85 s).
  rsync -a --delete --exclude build/ --exclude .dart_tool/ --exclude pubspec.lock \
    --exclude .flutter-plugins-dependencies --filter 'P flutter_scene_generated/**' \
    --exclude /pubspec.yaml --filter 'P /pubspec.yaml' \
    "$repo/$d/" "$work/$d/"
  if [[ -f "$repo/$d/pubspec.yaml" ]]; then
    tmp=$(mktemp)
    sed '/^resolution: workspace$/d' "$repo/$d/pubspec.yaml" > "$tmp"
    if cmp -s "$tmp" "$work/$d/pubspec.yaml"; then rm "$tmp"; else mv "$tmp" "$work/$d/pubspec.yaml"; fi
  fi
done
echo $work
