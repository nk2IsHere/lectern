#!/bin/zsh
# sync.sh <repo-relative dir>…: mirrors those directories of the repo into the
# build mirror (<repo>/data/work/mcsm/<same path>, gitignored), where pub get, tests
# and Flutter builds run with the project's own Flutter (data/flutter, PUB_CACHE
# data/pub-cache: tools/toolchain/env.sh). Pure-Dart workspace members lose
# `resolution: workspace` in the mirror so Flutter apps can path-depend on them.
# Prints the mirror root. MCSM_SYNC_SRC (default the repo) mirrors another tree
# with the same layout (play.sh: a `git archive HEAD`), MCSM_SYNC_WORK (default
# data/work/mcsm) into another mirror.
set -e
repo=${MCSM_SYNC_SRC:-${0:A:h:h:h}}
work=${MCSM_SYNC_WORK:-${0:A:h:h:h}/data/work/mcsm}
for d in "$@"; do
  mkdir -p "$work/$d"
  # flutter_scene_generated/ holds build-hook outputs on the image only: keep
  # them (the repo has just the .gitignore files), or the hook sees itself as
  # fresh and the app ships without its .fmat materials. Nor copy a source
  # tree's own (a worktree a test or build ran in has them): rsync would
  # overwrite the hook's newer output with them, and a build whose hook
  # didn't re-run then shipped those stale shader bundles.
  # pubspec.yaml is mirrored separately (below): rewriting it on every sync
  # bumped its mtime, which made each build re-resolve and recompile (~85 s).
  rsync -a --delete --exclude build/ --exclude .dart_tool/ --exclude pubspec.lock \
    --exclude .flutter-plugins-dependencies \
    --include 'flutter_scene_generated/**/' --include 'flutter_scene_generated/**/.gitignore' \
    --exclude 'flutter_scene_generated/**' \
    --exclude /pubspec.yaml --filter 'P /pubspec.yaml' \
    "$repo/$d/" "$work/$d/" >&2
  # A package that no longer builds through flutter_scene's hook (no
  # flutter_scene_generated/ in the tree) loses the mirror's: rsync can't
  # delete a directory whose contents it was told to keep. It says so on
  # stdout (macOS's rsync), which is why its output goes to stderr above:
  # callers read this script's stdout as the mirror's path.
  if [[ ! -d "$repo/$d/flutter_scene_generated" && -d "$work/$d/flutter_scene_generated" ]]; then
    rm -rf "${work:?}/${d:?}/flutter_scene_generated"
  fi
  if [[ -f "$repo/$d/pubspec.yaml" ]]; then
    tmp=$(mktemp)
    sed '/^resolution: workspace$/d' "$repo/$d/pubspec.yaml" > "$tmp"
    if cmp -s "$tmp" "$work/$d/pubspec.yaml"; then rm "$tmp"; else mv "$tmp" "$work/$d/pubspec.yaml"; fi
  fi
done
echo $work
