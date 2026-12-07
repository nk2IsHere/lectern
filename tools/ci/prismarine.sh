#!/usr/bin/env bash
# Sets up the tools of the player's build on a CI runner: the Flutter SDK of
# apps/mcsm_player/prismarine.yaml, prismarine at the pin of the pubspecs and
# the app's patched engine for each target, from prismarine's GitHub release
# over HTTPS without the GitHub CLI.
#
#   tools/ci/prismarine.sh [<target>…]
#
# A target has the form <os>-<cpu>, such as linux-arm64. The default is this
# computer's. Flutter goes into $PRISMARINE_FLUTTER or ~/.prismarine/flutter,
# prismarine into ~/.prismarine/checkout. Their bin folders go into
# $GITHUB_PATH on GitHub Actions. Elsewhere the script prints a PATH line.
set -euo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
app=$repo/apps/mcsm_player
home=$HOME/.prismarine
flutter_version=$(sed -n 's/^flutter: *//p' "$app/prismarine.yaml")
engine=$(sed -n 's/^engine: *//p' "$app/prismarine.yaml")
# Paths for the programs that are not Git Bash's own on Windows.
native() { if command -v cygpath >/dev/null; then cygpath -m "$1"; else echo "$1"; fi; }

if [[ $# -eq 0 ]]; then
  case $(uname -s) in
    Darwin) os=macos ;;
    Linux) os=linux ;;
    MINGW* | MSYS* | CYGWIN*) os=windows ;;
    *) echo "prismarine.sh: no engine for the OS $(uname -s)" >&2; exit 1 ;;
  esac
  cpu=$(uname -m)
  # Git Bash of Windows on arm64 is an x64 program and reports x86_64.
  [[ $os == windows && ${PROCESSOR_ARCHITECTURE:-}${PROCESSOR_ARCHITEW6432:-} == *ARM64* ]] && cpu=arm64
  case $cpu in
    x86_64 | amd64) cpu=x64 ;;
    aarch64 | arm64) cpu=arm64 ;;
  esac
  set -- "$os-$cpu"
fi

flutter=${PRISMARINE_FLUTTER:-$home/flutter}
if [[ ! -x $flutter/bin/flutter ]]; then
  echo "prismarine.sh: Flutter $flutter_version into $flutter"
  git clone -q --depth 1 --branch "$flutter_version" https://github.com/flutter/flutter.git "$flutter"
fi
"$flutter/bin/flutter" config --no-analytics --no-cli-animations >/dev/null
"$flutter/bin/flutter" --version
dart=$flutter/bin/dart

url=$("$dart" "$repo/tools/pin.dart" url)
sha=$("$dart" "$repo/tools/pin.dart" sha)
checkout=$home/checkout
if [[ ! -d $checkout/.git ]]; then
  echo "prismarine.sh: prismarine at $sha into $checkout"
  git clone -q --filter=blob:none "$url" "$checkout"
fi
git -C "$checkout" fetch -q origin "$sha" 2>/dev/null || git -C "$checkout" fetch -q origin
git -C "$checkout" -c advice.detachedHead=false checkout -q "$sha"
export PATH=$checkout/bin:$flutter/bin:$PATH

# The engine archives are assets of prismarine's release of the engine's tag.
releases=${url%.git}/releases/download/$engine
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
for target in "$@"; do
  archive=$work/prismarine-engine-$target.tar.xz
  echo "prismarine.sh: $engine for $target from $releases"
  curl -fsSL --retry 3 -o "$archive" "$releases/prismarine-engine-$target.tar.xz"
  curl -fsSL --retry 3 -o "$archive.sha256" "$releases/prismarine-engine-$target.tar.xz.sha256"
  # On Windows the engine is unpacked by the tar of Windows, which reads xz,
  # not by the tar of Git Bash. Its tar.exe alone goes first on PATH: with all
  # of System32 first, `env bash` of the scripts found System32's bash.exe,
  # the WSL launcher, which fails without a distribution.
  sys=
  if [[ -n ${SYSTEMROOT:-} ]] && command -v cygpath >/dev/null; then
    mkdir -p "$work/tar"
    cp "$(cygpath -u "$SYSTEMROOT")/System32/tar.exe" "$work/tar/"
    sys=$work/tar:
  fi
  PATH=$sys$PATH PRISMARINE_ENGINE_ARCHIVE=$(native "$archive") \
    prismarine engine --app="$(native "$app")" --target="$target"
  rm -f "$archive" "$archive.sha256"
done

if [[ -n ${GITHUB_PATH:-} ]]; then
  native "$flutter/bin" >> "$GITHUB_PATH"
  native "$checkout/bin" >> "$GITHUB_PATH"
else
  echo "export PATH=\"$checkout/bin:$flutter/bin:\$PATH\""
fi
