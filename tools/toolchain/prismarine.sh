#!/usr/bin/env bash
# prismarine.sh <command> handles the pin of prismarine in this tree. Run it
# without a command for the list of commands.
#
# The pubspecs and Cargo.toml files give the URL below with no account in it.
# Each machine maps it to a real repository with git's url.<source>.insteadOf,
# set once by `map`: the local prismarine repository on a Mac, the private
# GitHub repository elsewhere, a bare repo that `ship` fills in a container.
#
# With `link`, pub and cargo resolve prismarine from the checkout and rewrite
# the tracked lock files. Run `unlink`, pub get and a cargo build before a
# commit.
set -euo pipefail
url=https://prismarine.invalid/prismarine.git
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$repo"

usage() {
  cat <<'EOF'
prismarine.sh <command>
  url                  prints the git URL of the pin
  sha                  prints the pinned commit
  check                fails unless the pinned commit is in the main branch of
                       the source and pub resolved this tree to it
  pin <commit>         sets the pinned commit in every pubspec and Cargo.toml
  link <checkout>      points every resolution at a local prismarine checkout
                       (pubspec_overrides.yaml, .cargo/config.toml)
  checkout             prints the prismarine checkout that this tree uses, the
                       linked one or else the pinned commit in the pub cache
                       (dart pub get at the root first). The engine's scripts,
                       RELEASE and flutter_gpu come from it.
  unlink               removes those overrides
  map <source>         maps the URL to <source> in the global git config
  source               prints the source that the URL maps to on this machine
  ship <host> <dir>    makes the bare repo <dir> on ssh <host> hold the pinned
                       commit
EOF
}

# The tracked pubspecs that hold a prismarine dependency. A tree without git,
# such as a shipped archive of HEAD, has only tracked files.
pinned() {
  if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    git grep -l "url: $url" -- '*pubspec.yaml'
  else
    find . -name pubspec.yaml -not -path './data/*' -not -path '*/.dart_tool/*' -exec grep -l "url: $url" {} +
  fi
}

# The tracked Cargo.toml files that hold a prismarine dependency.
crates() { git grep -l "git = \"$url\"" -- '*Cargo.toml' || true; }

# The prismarine crates that the Cargo.toml file $1 depends on.
crate_names() { awk -v u="git = \"$url\"" 'index($0, u) && $2 == "=" { print $1 }' "$1"; }

# The directories that resolve on their own, the workspace root included.
roots() {
  echo .
  git ls-files '*pubspec.yaml' | grep -v -e '^research/' -e '^pubspec.yaml$' |
    while read -r f; do
      grep -q '^resolution: workspace$' "$f" || dirname "$f"
    done
}

sha() {
  local s
  s=$({
    pinned | xargs sed -n 's/^ *ref: \([0-9a-f]\{40\}\)$/\1/p'
    crates | while read -r f; do sed -n 's/.*git = "[^"]*", rev = "\([0-9a-f]\{40\}\)".*/\1/p' "$f"; done
  } | sort -u)
  if [[ $(wc -l <<<"$s") -ne 1 || -z $s ]]; then
    echo "prismarine.sh: the pubspecs and Cargo.toml files pin different commits: $(tr '\n' ' ' <<<"$s")" >&2
    exit 1
  fi
  echo "$s"
}

case ${1:-} in
  url) echo "$url" ;;
  sha) sha ;;
  pin)
    [[ ${2:-} =~ ^[0-9a-f]{40}$ ]] || { echo "usage: prismarine.sh pin <40-digit commit>" >&2; exit 2; }
    pinned | xargs perl -0pi -e "s{(url: \Q$url\E\n *path: [^\n]+\n *ref: )[0-9a-f]{40}}{\${1}$2}g"
    crates | while read -r f; do
      perl -pi -e "s{(git = \"\Q$url\E\", rev = \")[0-9a-f]{40}}{\${1}$2}g" "$f"
      # Cargo resolves the moved dependency again and keeps the other versions.
      cargo fetch -q --manifest-path "$f"
    done
    echo "prismarine.sh: pinned $2; run dart pub get at the root and flutter pub get in packages/mcsm_look_scene and apps/mcsm_player" >&2
    ;;
  link)
    src=$(cd "${2:?usage: prismarine.sh link <prismarine checkout>}" && pwd)
    [[ -f $src/packages/prismarine_kept/pubspec.yaml ]] || { echo "prismarine.sh: $src is not a prismarine checkout" >&2; exit 2; }
    roots | while read -r d; do
      {
        echo "# Written by tools/toolchain/prismarine.sh link. Remove with unlink."
        echo "dependency_overrides:"
        for p in "$src"/packages/prismarine_*/; do
          p=${p%/}
          # pub resolves every override. A Flutter package in a pure-Dart
          # root would make that root a Flutter one.
          if grep -q 'sdk: flutter' "$p/pubspec.yaml" && ! grep -q 'sdk: flutter' "$d/pubspec.yaml"; then
            continue
          fi
          printf '  %s:\n    path: %s\n' "${p##*/}" "$p"
        done
        printf '  prismarine_lint:\n    path: %s\n' "$src/tools/lint"
        printf '  prismarine_profiler:\n    path: %s\n' "$src/tools/profiler"
        # This file replaces the pubspec's own overrides. They are copied, and
        # a flutter_gpu override of the pin takes the checkout's flutter_gpu.
        awk '/^dependency_overrides:/ { on = 1; next } on && /^[^ #]/ { on = 0 }
          on && /^  [^ #]/ { gpu = ($1 == "flutter_gpu:") } on && !gpu' "$d/pubspec.yaml"
        if awk '/^dependency_overrides:/ { o = 1; next } /^[^ #]/ { o = 0 } o && /^  flutter_gpu:/ { f = 1 } END { exit !f }' "$d/pubspec.yaml"; then
          printf '  flutter_gpu:\n    path: %s\n' "$src/third_party/flutter_gpu"
        fi
      } >"$d/pubspec_overrides.yaml"
      echo "$d/pubspec_overrides.yaml"
    done
    crates | while read -r f; do
      d=$(dirname "$f")/.cargo
      mkdir -p "$d"
      {
        echo "# Written by tools/toolchain/prismarine.sh link. Remove with unlink."
        echo "[patch.\"$url\"]"
        crate_names "$f" | while read -r n; do
          printf '%s = { path = "%s" }\n' "$n" "$src/packages/$n/native"
        done
      } >"$d/config.toml"
      echo "$d/config.toml"
    done
    ;;
  unlink)
    roots | while read -r d; do
      f=$d/pubspec_overrides.yaml
      if [[ -f $f ]] && grep -q 'prismarine.sh link' "$f"; then rm "$f" && echo "removed $f"; fi
    done
    crates | while read -r c; do
      f=$(dirname "$c")/.cargo/config.toml
      if [[ -f $f ]] && grep -q 'prismarine.sh link' "$f"; then
        rm "$f" && rmdir "$(dirname "$f")" 2>/dev/null
        echo "removed $f"
      fi
    done
    ;;
  check)
    pin=$(sha)
    src=$("$0" source)
    [[ -n $src ]] || { echo "prismarine.sh check: no source for $url here (prismarine.sh map <source>)" >&2; exit 1; }
    if [[ -d $src ]]; then
      git=(git -C "$src")
    else
      # A remote source is read through a bare clone without blobs.
      tmp=$(mktemp -d)
      trap 'rm -rf "$tmp"' EXIT
      git clone -q --bare --filter=blob:none "$src" "$tmp" ||
        { echo "prismarine.sh check: cannot clone $src" >&2; exit 1; }
      git=(git -C "$tmp")
    fi
    "${git[@]}" cat-file -e "$pin^{commit}" 2>/dev/null ||
      { echo "prismarine.sh check: the pin $pin is not a commit of $src" >&2; exit 1; }
    "${git[@]}" merge-base --is-ancestor "$pin" refs/heads/main ||
      { echo "prismarine.sh check: the pin $pin is not in the main branch of $src. Land it in prismarine first" >&2; exit 1; }
    roots | while read -r d; do
      if [[ -f $d/pubspec_overrides.yaml ]] && grep -q 'prismarine.sh link' "$d/pubspec_overrides.yaml"; then
        echo "prismarine.sh check: $d/pubspec_overrides.yaml points to a local checkout. Run prismarine.sh unlink and pub get" >&2
        exit 1
      fi
    done || exit 1
    cfg=.dart_tool/package_config.json
    [[ -f $cfg ]] || { echo "prismarine.sh check: no $cfg. Run dart pub get at the root" >&2; exit 1; }
    # Pub keeps a git dependency in a checkout whose directory ends in the commit.
    for p in prismarine_kept prismarine_lint; do
      grep -A1 "\"name\": \"$p\"" "$cfg" | grep -q "rootUri\": \"file://.*-$pin/" ||
        { echo "prismarine.sh check: $cfg does not resolve $p to the pin $pin. Run dart pub get at the root" >&2; exit 1; }
    done
    echo "prismarine.sh check: the pin $pin is in main of $src and resolved"
    ;;
  checkout)
    if [[ -f pubspec_overrides.yaml ]] && grep -q 'prismarine.sh link' pubspec_overrides.yaml; then
      p=$(sed -n 's|^ *path: \(.*\)/packages/prismarine_[a-z_]*$|\1|p' pubspec_overrides.yaml | sed -n 1p)
    else
      # The pub cache of prismarine's machines when PUB_CACHE is not set.
      c=${PUB_CACHE:-${PRISMARINE_PUB_CACHE:-$HOME/.prismarine/pub-cache}}
      [[ -d $c ]] || c=$HOME/.pub-cache
      p=$c/git/prismarine-$(sha)
    fi
    [[ -f $p/third_party/flutter_engine/RELEASE ]] ||
      { echo "prismarine.sh: no prismarine checkout at $p. Run dart pub get at the root." >&2; exit 1; }
    echo "$p"
    ;;
  map)
    git config --global "url.${2:?usage: prismarine.sh map <source>}.insteadOf" "$url"
    ;;
  source)
    git config --get-regexp '^url\..*\.insteadof$' | awk -v u="$url" '$2 == u { sub(/^url\./, "", $1); sub(/\.insteadof$/, "", $1); print $1 }'
    ;;
  ship)
    host=${2:?usage: prismarine.sh ship <host> <bare repo dir>}
    dir=${3:?usage: prismarine.sh ship <host> <bare repo dir>}
    pin=$(sha)
    # Cargo fetches the branches and HEAD of the repo, pub any commit. Each
    # pin gets a branch, and HEAD points to the last one shipped.
    head="git -C '$dir' symbolic-ref HEAD refs/heads/pins/$pin"
    if ssh -o BatchMode=yes "$host" "git -C '$dir' rev-parse -q --verify 'refs/heads/pins/$pin' >/dev/null && $head" 2>/dev/null; then exit 0; fi
    src=$("$0" source)
    [[ -n $src ]] || { echo "prismarine.sh: no source for $url here (prismarine.sh map <source>)" >&2; exit 1; }
    ssh -o BatchMode=yes "$host" "[ -d '$dir' ] || git init -q --bare '$dir'"
    git -C "$src" cat-file -e "$pin^{commit}" 2>/dev/null ||
      { echo "prismarine.sh: $src has no commit $pin" >&2; exit 1; }
    git -C "$src" push -q "$host:$dir" "$pin:refs/pins/$pin" "$pin:refs/heads/pins/$pin"
    ssh -o BatchMode=yes "$host" "$head"
    ;;
  *)
    usage
    exit 2
    ;;
esac
