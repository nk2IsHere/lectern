#!/usr/bin/env bash
# prismarine.sh <command> handles the pin of prismarine in this tree. Run it
# without a command for the list of commands.
#
# The pubspecs give the URL below with no account in it. Each machine maps it
# to a real repository with git's url.<source>.insteadOf, set once by `map`.
# A Mac maps it to the local prismarine repository, a machine with access to
# the private GitHub repository maps it to that. A container maps it to a
# bare repo that `ship` fills.
#
# With `link`, pub resolves prismarine from the checkout and rewrites the
# tracked pubspec.lock files with its local paths. Run `unlink` and pub get
# before a commit.
set -euo pipefail
url=https://prismarine.invalid/prismarine.git
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
cd "$repo"

usage() {
  cat <<'EOF'
prismarine.sh <command>
  url                  prints the git URL of the pin
  sha                  prints the pinned commit
  pin <commit>         sets the pinned commit in every pubspec
  link <checkout>      points every resolution at a local prismarine checkout
                       (pubspec_overrides.yaml)
  unlink               removes those overrides
  map <source>         maps the URL to <source> in the global git config
  source               prints the source that the URL maps to on this machine
  ship <host> <dir>    makes the bare repo <dir> on ssh <host> hold the pinned
                       commit
EOF
}

# The tracked pubspecs that hold a prismarine dependency.
pinned() { git grep -l "url: $url" -- '*pubspec.yaml'; }

# The directories that resolve on their own, the workspace root included.
roots() {
  echo .
  git ls-files '*pubspec.yaml' | grep -v -e '^research/' -e '^third_party/flutter_gpu/' -e '^pubspec.yaml$' |
    while read -r f; do
      grep -q '^resolution: workspace$' "$f" || dirname "$f"
    done
}

sha() {
  local s
  s=$(pinned | xargs sed -n 's/^ *ref: \([0-9a-f]\{40\}\)$/\1/p' | sort -u)
  if [[ $(wc -l <<<"$s") -ne 1 || -z $s ]]; then
    echo "prismarine.sh: the pubspecs pin different commits: $(tr '\n' ' ' <<<"$s")" >&2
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
    echo "prismarine.sh: pinned $2; run dart pub get at the root and flutter pub get in packages/mcsm_look_scene" >&2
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
          printf '  %s:\n    path: %s\n' "${p##*/}" "$p"
        done
      } >"$d/pubspec_overrides.yaml"
      echo "$d/pubspec_overrides.yaml"
    done
    ;;
  unlink)
    roots | while read -r d; do
      f=$d/pubspec_overrides.yaml
      if [[ -f $f ]] && grep -q 'prismarine.sh link' "$f"; then rm "$f" && echo "removed $f"; fi
    done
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
    if ssh -o BatchMode=yes "$host" "git -C '$dir' cat-file -e '$pin^{commit}'" 2>/dev/null; then exit 0; fi
    src=$("$0" source)
    [[ -n $src ]] || { echo "prismarine.sh: no source for $url here (prismarine.sh map <source>)" >&2; exit 1; }
    ssh -o BatchMode=yes "$host" "[ -d '$dir' ] || git init -q --bare '$dir'"
    git -C "$src" cat-file -e "$pin^{commit}" 2>/dev/null ||
      { echo "prismarine.sh: $src has no commit $pin" >&2; exit 1; }
    git -C "$src" push -q "$host:$dir" "$pin:refs/pins/$pin"
    ;;
  *)
    usage
    exit 2
    ;;
esac
