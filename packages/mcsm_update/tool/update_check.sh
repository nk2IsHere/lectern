#!/usr/bin/env bash
# Checks an update and a go back on macOS or Linux between two releases. It
# installs the bundle of the older release, serves the newer release's
# folder on 127.0.0.1 and lets the installed player find, download and apply
# the update through its main menu, unattended. The swapped-in player is
# then sent back to the older version through Previous Version.
#
#   update_check.sh <older bundle> <newer release folder> <work folder> [<game folder>]
#
# The older bundle is a .dmg, a .tar.gz or an .AppImage. The newer release
# folder holds its bundle for this computer and its release.json, signed by
# release-json.sh with --download=http://127.0.0.1:47811. The work folder
# receives the install and the data folder. On macOS it must be outside
# Desktop, Documents and Downloads, which an app started by Finder may not
# read without asking. A game folder makes the main menu. A Linux run needs
# the display variables of a session, such as WAYLAND_DISPLAY. Each player
# runs at most five minutes. Prints one line per check and exits 1 when one
# fails.
set -uo pipefail
older=$1 release=$2 work=$3 game=${4:-}
port=47811
mkdir -p "$work"
work=$(cd "$work" && pwd)
data=$work/data
log=$work/player.log
rm -rf "$work/install" "$data/updates" "$data/versions" "$log"
mkdir -p "$work/install" "$data"
[[ -n $game ]] && printf '{"game": "%s"}\n' "$game" > "$data/settings.json"
fail=0
check() { if eval "$2"; then echo "ok: $1"; else echo "FAILED: $1"; fail=1; fi; }

case $older in
  *.dmg)
    mnt=$(mktemp -d)
    hdiutil attach -nobrowse -readonly -noautoopen -mountpoint "$mnt" "$older" >/dev/null
    ditto "$mnt"/*.app "$work/install/Lectern.app"
    hdiutil detach -quiet "$mnt"
    bundle=$work/install/Lectern.app
    exe=$bundle/Contents/MacOS/Lectern
    info() { cat "$bundle/Contents/Resources/bundle.json"; } ;;
  *.tar.gz)
    tar -C "$work/install" -xzf "$older"
    bundle=$(ls -d "$work"/install/*/)
    bundle=${bundle%/}
    exe=$bundle/$(cd "$bundle" && ls | grep -v '\.so$' | while read -r f; do [[ -f $f && -x $f ]] && echo "$f"; done | head -1)
    info() { cat "$bundle/data/bundle.json"; } ;;
  *.AppImage)
    bundle=$work/install/$(basename "$older")
    cp "$older" "$bundle" && chmod 755 "$bundle"
    exe=$bundle
    info() { (cd "$work" && "$bundle" --appimage-extract data/bundle.json >/dev/null 2>&1 && cat squashfs-root/data/bundle.json && rm -rf squashfs-root); } ;;
  *) echo "update_check.sh: $older is not a .dmg, .tar.gz or .AppImage" >&2; exit 64 ;;
esac
version() { info | sed -n 's/.*"version": *"\([^"]*\)".*/\1/p'; }
from=$(version)
echo "installed $from from $(basename "$older")"

python3 -I -m http.server $port --bind 127.0.0.1 --directory "$release" > "$work/server.log" 2>&1 &
server=$!
trap 'kill $server 2>/dev/null' EXIT
for _ in $(seq 1 20); do curl -fs -o /dev/null http://127.0.0.1:$port/release.json && break; sleep 0.5; done
to=$(sed -n 's/.*"version": *"\([^"]*\)".*/\1/p' "$release/release.json" | head -1)

# Runs the installed player with menu presses until it quits for the swap.
run() {
  env MCSM_DATA="$data" MCSM_UPDATE_URL=http://127.0.0.1:$port/release.json MCSM_BACKGROUND=1 \
    MCSM_LOG_FILE="$log" MCSM_MENU_PRESS_MS=25000 MCSM_MENU_SHOTS=0 \
    timeout 300 "$exe" --saves=off --audio=mute --menu --menu-press="$1" > "$work/player.out" 2>&1 < /dev/null
  echo "player exit $? after $1"
}
# Waits up to 90 s for the started player of [version] to log its release, then stops it.
started() {
  for _ in $(seq 1 45); do grep -q "release $1 " "$log" 2>/dev/null && break; sleep 2; done
  local pids
  pids=$(ps -eo pid=,args= | grep -F "$bundle" | grep -v -e grep -e self-update | awk '{print $1}')
  # An AppImage's player runs from its mounted image with the image's path
  # in APPIMAGE.
  if [[ -d /proc/self ]]; then
    for p in $(ps -u "$(id -u)" -o pid=); do
      { tr '\0' '\n' < "/proc/$p/environ"; } 2>/dev/null | grep -qx "APPIMAGE=$bundle" && pids="$pids $p"
    done
  fi
  [[ -n $pids ]] && kill $pids
  grep -q "release $1 " "$log"
}

run settings,game,update,update
check "the update to $to started the new player" "started $to"
check "the installed bundle is $to" '[[ $(version) == "$to" ]]'
check "versions/$from keeps the old bundle" '[[ -e $data/versions/$from ]]'
if [[ $(uname) == Darwin ]]; then
  check "no quarantine on the installed app" '! xattr -r "$bundle" | grep -q quarantine'
  echo "Gatekeeper's assessment: $(spctl -a "$bundle" 2>&1 | tail -1)"
fi
: > "$log"
run settings,game,goBack
check "the go back started $from" "started $from"
check "the installed bundle is $from again" '[[ $(version) == "$from" ]]'
check "versions/$to keeps the newer bundle" '[[ -e $data/versions/$to ]]'
echo "the swaps' log: $data/updates/self-update.log"
exit $fail
