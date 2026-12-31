#!/usr/bin/env bash
# Checks one bundle of tools/release from a copy outside the checkout: its
# SHA-256 file, the version in the app's own metadata, bundle.json against the
# checkout, the base game's declarations in mods/base and the bundled mcsm
# tool, which must start with only the system's folders on PATH and read
# them. Prints a line per check and exits 1 when one fails.
#
#   tools/release/check.sh <bundle> [--player] [--work=<folder>]
#
# The bundle is a .dmg, .zip, .tar.gz or .AppImage of the checkout's version.
# --player also starts the player over a data folder without a game, checks its
# declarations and compiled mods and waits up to 120 s for the setup's menu, on
# Linux in the session of WAYLAND_DISPLAY or DISPLAY. --work is the copy's folder.

# The checks are strings for eval, whose variables shellcheck does not see.
# shellcheck disable=SC2034
set -uo pipefail

repo=$(cd "$(dirname "$0")/../.." && pwd)
app_src=$repo/apps/mcsm_player
bundle=
player=0
work=
for a in "$@"; do
  case $a in
    --player) player=1 ;;
    --work=*) work=${a#--work=} ;;
    -*) echo "check.sh: unknown argument $a" >&2; exit 64 ;;
    *) bundle=$a ;;
  esac
done
[[ -f $bundle ]] || { echo "check.sh: no bundle $bundle" >&2; exit 64; }
bundle=$(cd "$(dirname "$bundle")" && pwd)/$(basename "$bundle")
work=${work:-$(mktemp -d)}
rm -rf "$work"
mkdir -p "$work/data" "$work/run"
work=$(cd "$work" && pwd)

name=$(sed -n 's/^PRODUCT_NAME *= *//p' "$app_src/macos/Runner/Configs/AppInfo.xcconfig")
version=$(sed -n 's/^version: *\([0-9.]*\).*/\1/p' "$app_src/pubspec.yaml")
engine=$(sed -n 's/^engine: *//p' "$app_src/prismarine.yaml")
commit=$(git -C "$repo" rev-parse --short=8 HEAD)
file=$(basename "$bundle")
fail=0
check() {
  if eval "$2"; then echo "ok: $1"; else echo "FAILED: $1"; fail=1; fi
}
# The value of a key of bundle.json, which has one line of plain strings.
field() { sed -n "s/.*\"$1\": *\"\([^\"]*\)\".*/\1/p" "$info"; }

check "the SHA-256 of $file equals $file.sha256" \
  '[[ $( (cd "$(dirname "$bundle")" && { sha256sum "$file" 2>/dev/null || shasum -a 256 "$file"; }) | cut -d" " -f1) == $(cut -d" " -f1 < "$bundle.sha256") ]]'
check "$file has the version $version in its name" '[[ $file == "$name-$version-"* ]]'

case $file in
  *-macos.dmg)
    target=macos-universal
    mnt=$work/mnt
    mkdir -p "$mnt"
    hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$mnt" "$bundle" >/dev/null || exit 1
    ditto "$mnt/$name.app" "$work/$name.app"
    hdiutil detach -quiet "$mnt"
    root=$work/$name.app
    exe=$root/Contents/MacOS/$name
    info=$root/Contents/Resources/bundle.json
    tool=$root/Contents/Helpers/bin/mcsm
    plist=$root/Contents/Info.plist
    check "Info.plist has the version $version" \
      '[[ $(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$plist") == "$version" ]]'
    check "the player is universal" '[[ $(lipo -archs "$exe") == *x86_64* && $(lipo -archs "$exe") == *arm64* ]]'
    check "the app's signature holds" 'codesign --verify --deep --strict "$root"'
    ;;
  *-windows-*.zip)
    target=${file#"$name-$version-"}
    target=${target%.zip}
    powershell -NoProfile -Command "Expand-Archive -LiteralPath '$(cygpath -w "$bundle")' -DestinationPath '$(cygpath -w "$work")'" || exit 1
    root=$work/$name
    exe=$root/$name.exe
    info=$root/data/bundle.json
    tool=$root/tools/bin/mcsm.exe
    product=$(powershell -NoProfile -Command "(Get-Item '$(cygpath -w "$exe")').VersionInfo.ProductVersion" | tr -d '\r')
    check "$name.exe has the product version $version ($product)" '[[ $product == "$version" || $product == "$version+"* ]]'
    ;;
  *-linux-*.tar.gz)
    target=${file#"$name-$version-"}
    target=${target%.tar.gz}
    tar -C "$work" -xzf "$bundle" || exit 1
    root=$work/$name
    ;;
  *-linux-*.AppImage)
    target=${file#"$name-$version-"}
    target=${target%.AppImage}
    cp "$bundle" "$work/$file"
    chmod 755 "$work/$file"
    (cd "$work" && "./$file" --appimage-extract >/dev/null) || exit 1
    root=$work/squashfs-root
    check "the desktop entry has the version $version" 'grep -qx "X-AppImage-Version=$version" "$root"/*.desktop'
    ;;
  *) echo "check.sh: $file is not a bundle of tools/release" >&2; exit 64 ;;
esac
if [[ $file == *-linux-* ]]; then
  binary=$(sed -n 's/^set(BINARY_NAME "\(.*\)")/\1/p' "$app_src/linux/CMakeLists.txt")
  exe=$root/$binary
  info=$root/data/bundle.json
  tool=$root/tools/bin/mcsm
  [[ $file == *.AppImage ]] && exe=$work/$file
  check "every library of the player is found" '! grep -q "not found" <<< "$(ldd "$root/$binary")"'
  glibc=$(find "$root" -type f \( -name "*.so*" -o -perm -u+x \) -exec objdump -T {} + 2>/dev/null |
    grep -o 'GLIBC_[0-9.]*' | sort -uV | tail -1)
  echo "info: the newest glibc symbol of the bundle is ${glibc:-unknown}"
fi

check "bundle.json exists" '[[ -f $info ]]'
echo "info: bundle.json: $(cat "$info" 2>/dev/null)"
check "bundle.json has the version $version" '[[ $(field version) == "$version" ]]'
check "bundle.json has the commit $commit" '[[ $(field commit) == "$commit" ]]'
check "bundle.json has the engine $engine" '[[ $(field engine) == "$engine" ]]'
check "bundle.json has the target $target" '[[ $(field target) == "$target" ]]'

# The tool and the player run in a clean environment: no SDK, no checkout.
clean=(env -i "HOME=$HOME" "PATH=/usr/bin:/bin:/usr/sbin:/sbin" "LANG=C.UTF-8" "MCSM_DATA=$work/data")
if [[ $file == *-windows-* ]]; then
  clean=(env "PATH=/c/Windows/System32:/c/Windows" "MCSM_DATA=$(cygpath -m "$work/data")")
fi
tool_runs() {
  local out
  out=$(cd "$work/run" && "${clean[@]}" "$@" game migrations --json 2>&1)
  grep -q '"gameFormat"' <<< "$out" || { tail -5 <<< "$out"; return 1; }
}
check "the bundled mcsm starts" 'tool_runs "$tool"'
# The base game's declarations, which the tool and the player read before
# any season: each file of the checkout's mods/base in the resources, and the
# tool's merge of them with the seasons and slices of the checkout.
base_held() {
  local f
  for f in "$repo"/mods/base/*.yml; do
    cmp -s "$f" "$(dirname "$info")/mods/base/$(basename "$f")" || { echo "info: $(basename "$f") differs or is missing"; return 1; }
  done
}
check "the resources hold mods/base as the checkout has it" 'base_held'
tool_declares() {
  local out
  out=$(cd "$work/run" && "${clean[@]}" "$tool" game declarations 2>&1)
  grep -q '^season s1: ' <<< "$out" && grep -q '^slice ep101: s1, play' <<< "$out" ||
    { tail -5 <<< "$out"; return 1; }
}
check "the bundled mcsm reads the base declarations" 'tool_declares'
if [[ $file == *-macos.dmg ]]; then
  if arch -x86_64 /usr/bin/true 2>/dev/null; then
    check "the bundled mcsm starts as x86_64 under Rosetta" 'tool_runs arch -x86_64 "$tool"'
  else
    echo "info: no Rosetta here, the x86_64 tool did not run"
  fi
fi
check "the bundled impellerc starts" '"${clean[@]}" "$(dirname "$tool")/impellerc" --help >/dev/null 2>&1 || [[ $? -eq 1 ]]'
# A shader compile into a bundle with a cache of compiled entries runs code
# that a start leaves alone: 0.2.0's compiled tool stopped at its first one.
shaders_compile() {
  local out
  out=$(cd "$work/run" && "${clean[@]}" "$tool" shaders check 2>&1)
  grep -q '^shaders: ok' <<< "$out" || { tail -5 <<< "$out"; return 1; }
}
check "the bundled mcsm compiles a shader bundle" 'shaders_compile'

# The mods of Lectern that are programs of their own, each with its library, and
# the build of one by the bundled tool, which needs only a Dart SDK.
programs_held() {
  local m d
  for m in "$repo"/mods/*/program/lib/main.dart; do
    d=${m%/program/lib/main.dart}
    [[ -s $(dirname "$info")/mods/$(basename "$d")/program.dill ]] || { echo "info: $(basename "$d") has no program.dill"; return 1; }
  done
}
check "the resources hold the mods' programs" 'programs_held'
shipped_held() {
  local out
  out=$(cd "$work/run" && "${clean[@]}" "$tool" mods shipped 2>&1)
  grep -q '^mods shipped: ok' <<< "$out" || { tail -5 <<< "$out"; return 1; }
}
check "each compiled mod has its library for each CPU" 'shipped_held'

if ((player)); then
  log=$work/player.log
  # A new process group on Linux holds the AppImage's runtime and the player.
  group=()
  command -v setsid >/dev/null && group=(setsid)
  extra=()
  [[ $file == *.AppImage ]] && extra=("APPIMAGE_EXTRACT_AND_RUN=1")
  # The display of the session goes to the player too.
  for v in DISPLAY WAYLAND_DISPLAY XDG_RUNTIME_DIR GDK_BACKEND; do
    [[ -n ${!v:-} ]] && extra+=("$v=${!v}")
  done
  # The game folder has the pointers that 0.5.3 wrote. The compiled mods that
  # are parts of Lectern start without theirs, and those of the Mods page, with
  # an api of their own in metadata.yml, where that page's file has them on.
  mkdir -p "$work/data/converted/game" "$work/data/mods"
  cp "$app_src"/test/fixtures/data_0_5_3/converted/game/*.yml "$work/data/converted/game/"
  on=
  for m in "$repo"/mods/*/program/lib/main.dart; do
    m=$(basename "${m%/program/lib/main.dart}")
    grep -q '^api:' "$repo/mods/$m/metadata.yml" && on+="${on:+, }{\"id\": \"$m\", \"on\": true}"
  done
  echo "{\"mods\": [$on]}" > "$work/data/mods/mods.json"
  logpath=$log
  [[ $file == *-windows-* ]] && logpath=$(cygpath -m "$log")
  (cd "$work/run" && exec ${group[@]+"${group[@]}"} "${clean[@]}" ${extra[@]+"${extra[@]}"} MCSM_BACKGROUND=1 "MCSM_LOG_FILE=$logpath" \
    "$exe" --saves=off --audio=mute --menu --mods=on > "$work/player.out" 2>&1 < /dev/null) &
  pid=$!
  # A mod of the Mods page starts as the menu shows, after its line in the log.
  programs_up() {
    local m
    for m in "$repo"/mods/*/program/lib/main.dart; do
      grep -qE "mod $(basename "${m%/program/lib/main.dart}"): (not )?started" "$log" || return 1
    done
  }
  shown=0
  for _ in $(seq 1 120); do
    grep -q "main menu: shown" "$log" 2>/dev/null && shown=$((shown + 1))
    ((shown > 0)) && { programs_up || ((shown > 20)); } && break
    kill -0 $pid 2>/dev/null || break
    sleep 1
  done
  if [[ -n ${group[*]+set} ]]; then kill -- -$pid 2>/dev/null; else kill $pid 2>/dev/null; fi
  wait $pid 2>/dev/null
  check "the player found its release $version" 'grep -q "release $version " "$log"'
  check "the player read the base declarations" 'grep -q "declarations: seasons s1, s2" "$log"'
  check "the player showed the main menu with the setup" 'grep -q "main menu: shown" "$log"'
  # The player's own folder gets a library only when a mod lacks one.
  own_programs() {
    local m
    for m in "$repo"/mods/*/program/lib/main.dart; do
      grep -q "mod $(basename "${m%/program/lib/main.dart}"): started" "$log" || { echo "info: $m did not start"; return 1; }
    done
    ! compgen -G "$work/data/programs/*" || return 1
  }
  check "the player started the mods' programs and compiled none" 'own_programs'
  grep -h -m4 "release \|renderer: \|main menu\|error" "$log" "$work/player.out" 2>/dev/null | cut -c1-200 | sed 's/^/info: /'
  [[ -s $log ]] || tail -20 "$work/player.out" | sed 's/^/info: /'
fi

((fail)) && { echo "check.sh: $file FAILED"; exit 1; }
echo "check.sh: $file ok"
