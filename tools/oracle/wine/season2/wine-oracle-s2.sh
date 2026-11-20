#!/bin/bash
# wine-oracle-s2.sh <command>: the S2 Wine exe oracle, run on the
# workstation (the Mac-side tools/oracle/wine/season2/*.sh call it over ssh;
# deploy.sh copies it to $MCSM_WINE_S2_DIR/bin). Every process it kills is
# checked to belong to this prefix first (WINEPREFIX in /proc/<pid>/environ),
# never by name: others work on this machine. `wine-oracle-s2.sh help` lists
# the commands.
set -uo pipefail
# The oracle's directory: MCSM_WINE_S2_DIR, else the parent of this script's
# bin/ (deploy.sh puts it in $MCSM_WINE_S2_DIR/bin).
A=${MCSM_WINE_S2_DIR:-$(cd "$(dirname "$0")/.." && pwd)}
LOGS=$A/logs
RUNDIR=$A/run
export PATH=/opt/wine-stable/bin:$PATH
export WINEPREFIX=$A/prefix
export WINEDEBUG=${WINEDEBUG:--all}
# Instance n (MCSM_WINE_INSTANCE, default 1) is its own directory (winecle-s2,
# winecle-s2-<n>: prefix, logs, run), Xvfb :89+n and harness port 7889+n, so
# two sessions can run Minecraft2.exe side by side.
INST=${MCSM_WINE_INSTANCE:-1}
export DISPLAY=${MCSM_WINE_S2_DISPLAY:-:$((89 + INST))}
unset WAYLAND_DISPLAY   # X11 only (the prefix also sets Graphics=x11)
export MCSM_HARNESS_PORT=${MCSM_HARNESS_PORT:-$((7889 + INST))}
# The d3d11 the harness forwards to: DXVK's x64 d3d11 under another file
# name. A second module whose base name is d3d11.dll would make Wine answer
# the game's import with it (S1's d3d9 trap), so DXVK's is loaded by full path.
export MCSM_HARNESS_REAL_D3D11=${MCSM_HARNESS_REAL_D3D11:-'C:\mcsm\dxvk\dxvk_d3d11.dll'}
# RandomSeed(0)'s clock seed, pinned by the harness (seed.rs): _project.lua
# seeds the Lua generator from time() at boot, and S2 picks visible things
# with it (the treasure room's banners), so launches seconds apart differ.
# 1793318400 is the port's deterministic seed (mcsm_game fixedTimeSeed); 0 = the
# real clock, as the shipped game.
export MCSM_HARNESS_SEED=${MCSM_HARNESS_SEED:-1793318400}
# Lua's string-hash seed, pinned by the harness (lua_seed.rs): each new Lua
# state seeds it from time() and addresses, so pairs() over string keys
# runs in a new order at every launch; 0 is the port's seed, off = the clock.
export MCSM_HARNESS_LUA_SEED=${MCSM_HARNESS_LUA_SEED:-0}
export DXVK_LOG_LEVEL=${DXVK_LOG_LEVEL:-warn}
export DXVK_LOG_PATH=$LOGS
GAME=$WINEPREFIX/drive_c/mcsm/s2
# Xvfb and DXVK are the S1 oracle's (its directory beside this one); the S2
# install is <root>/s2 for an oracle in <root>/agents/<name>.
S1A=${MCSM_WINE_DIR:-$(dirname "$A")/winecle}
XVFB=$S1A/tools/xvfb/usr/bin/Xvfb
DXVK=$S1A/dxvk/dxvk-3.1.1
S2=${MCSM_S2_INSTALL:-$(dirname "$(dirname "$A")")/s2}
mkdir -p "$RUNDIR" "$LOGS"

setup_prefix() {
  [[ -e $WINEPREFIX ]] && { echo "setup: $WINEPREFIX exists" >&2; return 1; }
  WINEDLLOVERRIDES="mscoree,mshtml=" wineboot -i > "$LOGS/wineboot.log" 2>&1 || return 1
  wineserver -w
  local U=$WINEPREFIX/drive_c/users/$USER d f
  for d in Desktop Documents Downloads Music Pictures Videos; do
    if [[ -L $U/$d ]]; then rm "$U/$d"; mkdir "$U/$d"; fi
    echo "kept a real folder so Wine does not relink it to /home/$USER (S2 oracle)" > "$U/$d/.keep-not-a-symlink"
  done
  for f in d3d11 dxgi d3d10core; do
    cp "$DXVK/x64/$f.dll" "$WINEPREFIX/drive_c/windows/system32/"
    cp "$DXVK/x32/$f.dll" "$WINEPREFIX/drive_c/windows/syswow64/"
    wine reg add 'HKCU\Software\Wine\DllOverrides' /v $f /t REG_SZ /d native /f > /dev/null
  done
  wine reg add 'HKCU\Software\Wine\Drivers' /v Audio /t REG_SZ /d "" /f > /dev/null
  wine reg add 'HKCU\Software\Wine\Drivers' /v Graphics /t REG_SZ /d x11 /f > /dev/null
  mkdir -p "$GAME" "$WINEPREFIX/drive_c/mcsm/dxvk" "$WINEPREFIX/drive_c/mcsm/oracle/harness"
  cp "$DXVK/x64/d3d11.dll" "$WINEPREFIX/drive_c/mcsm/dxvk/dxvk_d3d11.dll"
  cp "$S2"/*.exe "$S2"/*.dll "$GAME/"
  ln -s "$S2/Archives" "$GAME/Archives"
  wineserver -w
  echo "setup: ready ($WINEPREFIX, display $DISPLAY, port $MCSM_HARNESS_PORT); deploy the harness DLL next"
}

mine() {  # pid belongs to this prefix
  tr '\0' '\n' < "/proc/$1/environ" 2>/dev/null | grep -qx "WINEPREFIX=$WINEPREFIX"
}

game_pid() {
  local p
  for p in $(pgrep -u "$(id -u)" -f 'Minecraft2\.exe'); do
    # the game itself (argv[0] Minecraft2.exe, or C:\…\Minecraft2.exe), not
    # start.exe or the shell that launched it
    if mine "$p" && tr '\0' '\n' < "/proc/$p/cmdline" 2>/dev/null | head -1 | grep -qE '^([A-Z]:\\.*\\)?Minecraft2\.exe$'; then
      echo "$p"; return 0
    fi
  done
  return 1
}

harness() {  # harness <json request> : one reply line (python3, no client needed)
  python3 -I - "$MCSM_HARNESS_PORT" "$1" <<'EOF'
import socket, sys
try:
    s = socket.create_connection(("127.0.0.1", int(sys.argv[1])), timeout=5)
    f = s.makefile("rw")
    f.readline()                       # greeting
    f.write(sys.argv[2] + "\n"); f.flush()
    print(f.readline().strip())
except Exception as e:
    print("ERR %s" % e)
EOF
}

frame() { harness '{"id":1,"cmd":"status"}' | sed -n 's/.*"frame":\([0-9]*\).*/\1/p'; }

xvfb_up() {
  [[ -f $RUNDIR/xvfb.pid ]] && kill -0 "$(cat "$RUNDIR/xvfb.pid")" 2>/dev/null &&
    grep -q Xvfb "/proc/$(cat "$RUNDIR/xvfb.pid")/cmdline" 2>/dev/null
}

xvfb_start() {
  xvfb_up && return 0
  local n=${DISPLAY#:}
  if [[ -e /tmp/.X11-unix/X$n ]]; then
    echo "display $DISPLAY is taken by another X server; set MCSM_WINE_S2_DISPLAY" >&2; return 1
  fi
  nohup "$XVFB" "$DISPLAY" -screen 0 1280x800x24 -nolisten tcp -noreset > "$LOGS/xvfb.log" 2>&1 < /dev/null &
  echo $! > "$RUNDIR/xvfb.pid"
  for _ in $(seq 1 20); do [[ -e /tmp/.X11-unix/X$n ]] && return 0; sleep 0.25; done
  echo "Xvfb did not start ($LOGS/xvfb.log)" >&2; return 1
}

guard() {  # the prefix's user folders must be its own, not links into /home
  local d
  for d in Desktop Documents Downloads Music Pictures Videos; do
    if [[ -L $WINEPREFIX/drive_c/users/$USER/$d ]]; then
      echo "prefix folder $d is a link to $(readlink "$WINEPREFIX/drive_c/users/$USER/$d"): refusing (the game would write the user's files)" >&2
      return 1
    fi
  done
}

stop_game() {
  local p; p=$(game_pid) || { echo "stop: not running"; return 0; }
  kill "$p"
  for _ in $(seq 1 40); do kill -0 "$p" 2>/dev/null || { echo "stop: $p ended"; return 0; }; sleep 0.25; done
  mine "$p" && kill -9 "$p"
  echo "stop: $p killed"
}

start_game() {
  guard || return 1
  [[ -f $GAME/d3d11.dll ]] || { echo "start: no harness DLL in $GAME (run tools/oracle/wine/season2/deploy.sh)" >&2; return 1; }
  xvfb_start || return 1
  stop_game > /dev/null
  local t0; t0=$(date +%s.%N)
  ( cd "$GAME" && exec nohup wine Minecraft2.exe > "$LOGS/game.log" 2>&1 < /dev/null ) &
  local p="" first="" now
  for i in $(seq 1 240); do  # up to 60 s
    sleep 0.25
    p=$(game_pid) && echo "$p" > "$RUNDIR/game.pid"
    now=$(frame)
    if [[ -n $now ]]; then
      if [[ -n $first && $now -gt $first ]]; then
        printf 'start: game %s running (frame %s -> %s) after %.1f s\n' "$p" "$first" "$now" "$(awk "BEGIN{print $(date +%s.%N) - $t0}")"
        return 0
      fi
      first=${first:-$now}
    fi
  done
  echo "start: no advancing frame after 60 s ($LOGS/game.log, harness.log)" >&2
  return 1
}

usage() {
  cat <<'EOF'
wine-oracle-s2.sh <command>: S2 Minecraft2.exe (x64) under Wine 11 + DXVK
3.1.1 on the RTX, in its own headless X server (Xvfb :89+n for instance n,
MCSM_WINE_INSTANCE), never on the workstation's desktop displays :0/:1 or the
S1 oracles' :77-:79; the S2 harness DLL (d3d11.dll in the game folder) listens
on 127.0.0.1:7889+n. Two instances (winelock --s2 hands out the free one:
winecle-s2 and winecle-s2-2); S1's oracles are tools/oracle/wine/wine-oracle.sh.

  setup            create the prefix from scratch (if absent): wineboot, real
                   user folders, DXVK x64/x32 d3d11/dxgi/d3d10core native,
                   no audio driver, X11, the game exe/DLLs copied and
                   Archives linked from the S2 install
  start            (re)start the game (Xvfb first if needed); waits until the
                   harness answers with an advancing frame; prints the time
  stop             stop the game (its PID; SIGKILL after 10 s), then this
                   prefix's wineserver and its services (`wineserver -k` with
                   this WINEPREFIX only); `start` restarts without the latter
  status           Xvfb, game PID, harness status line
  pid              the game's Linux PID (empty when not running)
  recover          stop and start again (after a hang)
  xvfb | xvfb-stop the headless X server on $DISPLAY
  wine <args>      run wine in the oracle's prefix
EOF
}

case ${1:-status} in
  setup) setup_prefix ;;
  start) start_game ;;
  stop) stop_game; wineserver -k 2>/dev/null; echo "stop: wineserver of $WINEPREFIX ended" ;;
  pid) game_pid ;;
  status)
    xvfb_up && echo "xvfb: $(cat "$RUNDIR/xvfb.pid") on $DISPLAY" || echo "xvfb: down"
    echo "game: $(game_pid || echo none)"
    echo "harness: $(harness '{"id":1,"cmd":"status"}')" ;;
  recover) stop_game; start_game ;;
  xvfb) xvfb_start && echo "xvfb: $(cat "$RUNDIR/xvfb.pid") on $DISPLAY" ;;
  xvfb-stop) xvfb_up && kill "$(cat "$RUNDIR/xvfb.pid")" && echo "xvfb stopped" ;;
  wine) shift; wine "$@" ;;
  help | -h | --help) usage ;;
  *) usage; exit 2 ;;
esac
