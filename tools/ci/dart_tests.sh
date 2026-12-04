#!/usr/bin/env bash
# Runs the tests of every Dart package of the repository without game data:
# the tests tagged gamedata, slicedata or oracle are left out, as are the
# Flutter packages. Run it at the repository root after dart pub get.
#
#   tools/ci/dart_tests.sh [<package folder>…]
#
# Without arguments it runs every package under packages/, mods/, apps/ and
# tools/ that has a test folder. Exits 1 when a package's tests fail.
set -uo pipefail
cd "$(dirname "$0")/../.." || exit 1
if [[ $# -eq 0 ]]; then
  for f in $(git ls-files 'packages/*/pubspec.yaml' 'mods/*/pubspec.yaml' 'apps/*/pubspec.yaml' 'tools/*/pubspec.yaml'); do
    d=$(dirname "$f")
    [[ -d $d/test ]] || continue
    grep -q '^  flutter:$' "$f" && continue
    set -- "$@" "$d"
  done
fi
failed=()
for d in "$@"; do
  echo "== $d"
  # A package outside the workspace resolves on its own.
  if ! grep -q '^resolution: workspace' "$d/pubspec.yaml"; then
    (cd "$d" && dart pub get >/dev/null) || { failed+=("$d"); continue; }
  fi
  (cd "$d" && dart test -x gamedata -x slicedata -x oracle --timeout=120s --reporter=failures-only)
  rc=$?
  # 79: every test of the package needs game data.
  ((rc == 0 || rc == 79)) || failed+=("$d")
done
if ((${#failed[@]})); then
  echo "dart_tests.sh: failed in ${failed[*]}"
  exit 1
fi
echo "dart_tests.sh: $# packages passed"
