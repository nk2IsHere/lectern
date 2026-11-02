#!/bin/bash
# wine-oracle.sh <command>: the S1 Wine exe oracle, run on the workstation
# (the Mac-side tools/oracle/wine/*.sh call it over ssh; deploy.sh copies it
# to $MCSM_WINE_DIR/bin). Every process it kills is checked to belong to this
# prefix first (WINEPREFIX in /proc/<pid>/environ), never by name: others
# work on this machine. `wine-oracle.sh help` lists the commands.
set -uo pipefail
# The oracle's directory: MCSM_WINE_DIR, else the parent of this script's bin/
# (deploy.sh puts it in $MCSM_WINE_DIR/bin).
A=${MCSM_WINE_DIR:-$(cd "$(dirname "$0")/.." && pwd)}
# MCSM_WINE_INSTANCE=1..3 (default 1) picks one of the parallel oracles: its
# own prefix (and so its own wineserver), Xvfb display, harness port, logs
# and pid files. Instance 1 keeps the original names (prefix, logs, run, :77,
# 7879); instance n uses prefix<n>, logs<n>, run<n>, :(76+n), 7878+n. The game
# install is instance 1's, shared read-only (see `setup`).
N=${MCSM_WINE_INSTANCE:-1}
[[ $N =~ ^[1-9]$ ]] || { echo "MCSM_WINE_INSTANCE must be 1-9, not $N" >&2; exit 2; }
S=; [[ $N == 1 ]] || S=$N
LOGS=$A/logs$S
RUNDIR=$A/run$S
export PATH=/opt/wine-stable/bin:$PATH
export WINEPREFIX=$A/prefix$S
export WINEDEBUG=${WINEDEBUG:--all}
export DISPLAY=${MCSM_WINE_DISPLAY:-:$((76 + N))}
unset WAYLAND_DISPLAY   # X11 only (the prefix also sets Graphics=x11)
export MCSM_HARNESS_PORT=${MCSM_HARNESS_PORT:-$((7878 + N))}
# The d3d9 the harness forwards to. DXVK's d3d9 under another file name: a
# second module named d3d9.dll (e.g. DXVK in system32) makes Wine answer the
# game's LoadLibrary("d3d9.dll") with that one, and the harness is skipped.
export MCSM_HARNESS_REAL_D3D9=${MCSM_HARNESS_REAL_D3D9:-'C:\mcsm\dxvk\dxvk_d3d9.dll'}
# MCSM_WINE_APITRACE=1 start: apitrace's d3d9 wrapper (14.0, renamed
# d3d9_trace.dll) sits between the harness and DXVK and records every D3D9
# call to C:\mcsm\oracle\harness\trace\GameApp.trace (big: keep the session
# short, dump with apitrace-linux, delete after).
if [[ -n ${MCSM_WINE_APITRACE:-} ]]; then
  # a directory: apitrace appends \d3d9.dll (the same DXVK build, in its own
  # folder, so the game's LoadLibrary("d3d9.dll") still finds the harness)
  export APITRACE_FORCE_MODULE_PATH='C:\mcsm\dxvk\x32'
  export MCSM_HARNESS_REAL_D3D9='C:\mcsm\apitrace\d3d9_trace.dll'
  export TRACE_FILE='C:\mcsm\oracle\harness\trace\GameApp.trace'
  mkdir -p "$WINEPREFIX/drive_c/mcsm/oracle/harness/trace"
fi
# MCSM_WINE_RENDERDOC=1 start: RenderDoc 1.46's Vulkan layer in the game
# (DXVK's Vulkan, through winevulkan); `rdc` presses F12 on the headless X
# server (xkey.py) and waits for the capture in logs/rdc/.
RD=$(ls -d "$A"/renderdoc/renderdoc_* 2>/dev/null | head -1)
if [[ -n ${MCSM_WINE_RENDERDOC:-} ]]; then
  # The tarball's manifest names /io/dist/lib/librenderdoc.so: use a copy
  # that points at the unpacked library.
  mkdir -p "$A/renderdoc-layer" "$LOGS/rdc"
  sed "s|/io/dist/lib/librenderdoc.so|$RD/lib/librenderdoc.so|" \
    "$RD/etc/vulkan/implicit_layer.d/renderdoc_capture.json" > "$A/renderdoc-layer/renderdoc_capture.json"
  export VK_ADD_IMPLICIT_LAYER_PATH=$A/renderdoc-layer ENABLE_VULKAN_RENDERDOC_CAPTURE=1
  export RENDERDOC_CAPFILE=$LOGS/rdc/GameApp
fi
export DXVK_LOG_LEVEL=${DXVK_LOG_LEVEL:-warn}
export DXVK_LOG_PATH=$LOGS
# MCSM_WINE_GAME: another game folder (e.g. links to the install's files beside
# a test build of the harness DLL), so a test never replaces the shared DLL.
GAME=${MCSM_WINE_GAME:-$WINEPREFIX/drive_c/mcsm/oracle/s1}
XVFB=$A/tools/xvfb/usr/bin/Xvfb
mkdir -p "$RUNDIR" "$LOGS"
SHARED=$A/prefix/drive_c/mcsm/oracle/s1   # the one game install (instance 1's)

# setup : creates this instance's prefix (n >= 2) like instance 1's: a fresh
# wineboot, real user folders, the native June 2010 d3dx9_43/d3dcompiler_43,
# the registry settings (redist/setup.reg + Graphics=x11), DXVK and the
# apitrace wrapper, C:\mcsm\oracle\s1 as a link to instance 1's install,
# its own C:\mcsm\oracle\harness, and VM 1's prefs/saves (vmdocs/).
setup_prefix() {
  [[ $N != 1 ]] || { echo "setup: instance 1 is the original prefix" >&2; return 1; }
  [[ -e $WINEPREFIX ]] && { echo "setup: $WINEPREFIX exists" >&2; return 1; }
  WINEDLLOVERRIDES="mscoree,mshtml=" wineboot -i > "$LOGS/wineboot.log" 2>&1 || return 1
  wineserver -w
  local U=$WINEPREFIX/drive_c/users/$USER d
  for d in Desktop Documents Downloads Music Pictures Videos; do
    if [[ -L $U/$d ]]; then rm "$U/$d"; mkdir "$U/$d"; fi
    echo "kept a real folder so Wine does not relink it to /home/$USER (winecle oracle)" > "$U/$d/.keep-not-a-symlink"
  done
  cp "$A/redist/d3dx9_43.dll" "$A/redist/D3DCompiler_43.dll" "$WINEPREFIX/drive_c/windows/syswow64/"
  wine regedit /S "Z:$(echo "$A/redist/setup.reg" | tr / '\\')"
  wine reg add 'HKCU\Software\Wine\Drivers' /v Graphics /t REG_SZ /d x11 /f > /dev/null
  mkdir -p "$WINEPREFIX/drive_c/mcsm/oracle/harness"
  cp -r "$A/prefix/drive_c/mcsm/dxvk" "$A/prefix/drive_c/mcsm/apitrace" "$WINEPREFIX/drive_c/mcsm/"
  ln -s "$SHARED" "$WINEPREFIX/drive_c/mcsm/oracle/s1"
  mkdir -p "$U/Documents/Telltale Games/s1"
  ( cd "$A/vmdocs/Telltale Games/s1" && cp -r Net ./*.bundle ./*.prop "$U/Documents/Telltale Games/s1/" )
  wineserver -w
  echo "setup: instance $N ready ($WINEPREFIX, display $DISPLAY, port $MCSM_HARNESS_PORT)"
}

mine() {  # pid belongs to this prefix
  tr '\0' '\n' < "/proc/$1/environ" 2>/dev/null | grep -qx "WINEPREFIX=$WINEPREFIX"
}

game_pid() {
  local p
  for p in $(pgrep -u "$(id -u)" -f 'GameApp\.exe'); do
    # the game itself (argv[0] C:\…\GameApp.exe), not start.exe or the loader
    if mine "$p" && tr '\0' '\n' < "/proc/$p/cmdline" 2>/dev/null | head -1 | grep -q '^[A-Z]:\\.*GameApp\.exe$'; then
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
    echo "display $DISPLAY is taken by another X server; set MCSM_WINE_DISPLAY" >&2; return 1
  fi
  nohup "$XVFB" "$DISPLAY" -screen 0 1280x800x24 -nolisten tcp -noreset > "$LOGS/xvfb.log" 2>&1 < /dev/null &
  echo $! > "$RUNDIR/xvfb.pid"
  for _ in $(seq 1 20); do [[ -e /tmp/.X11-unix/X$n ]] && return 0; sleep 0.25; done
  echo "Xvfb did not start (logs/xvfb.log)" >&2; return 1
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
  xvfb_start || return 1
  stop_game > /dev/null
  local t0; t0=$(date +%s.%N)
  ( cd "$GAME" && exec nohup wine GameApp.exe > "$LOGS/game.log" 2>&1 < /dev/null ) &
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
  echo "start: no advancing frame after 60 s (logs/game.log, harness.log)" >&2
  return 1
}

winpid() {  # the game's Windows pid (decimal), from the harness greeting
  python3 -I -c '
import json, socket, sys
s = socket.create_connection(("127.0.0.1", int(sys.argv[1])), timeout=5)
print(json.loads(s.makefile().readline())["pid"])' "$MCSM_HARNESS_PORT" 2>/dev/null
}

# gdb_run <script.gdb> [timeout s] : gdb on the game through winedbg's gdb
# proxy (`winedbg --gdb --no-start`): no ptrace, so Ubuntu's ptrace_scope=1
# doesn't matter. The script must end by deleting its breakpoints and
# detaching. On the timeout gdb gets SIGINT, which stops the game and runs the
# rest of the script (delete/detach/quit). Never kill an attached winedbg:
# Wine kills its debuggee then (kill-on-exit), and the game dies.
gdb_run() {
  local script=$1 t=${2:-120} w port name
  [[ -f $script ]] || script=$A/bin/$script
  name=$(basename "$script" .gdb)
  w=$(winpid) || { echo "gdb: the harness doesn't answer (no Windows pid)" >&2; return 1; }
  port=$(python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
  # winedbg's stub listens on every interface (INADDR_ANY, gdbproxy.c) for
  # its one connection: only for the second until gdb connects.
  nohup wine winedbg --gdb --no-start --port "$port" "$w" > "$LOGS/winedbg-$name.log" 2>&1 < /dev/null &
  echo $! > "$RUNDIR/winedbg.pid"
  for _ in $(seq 1 40); do ss -ltn | grep -q ":$port " && break; sleep 0.25; done
  timeout -s INT "$t" gdb -nx -batch -ex 'set architecture i386' -ex "target remote 127.0.0.1:$port" \
    -x "$script" > "$LOGS/gdb-$name.log" 2>&1
  echo "gdb: log $LOGS/gdb-$name.log"
}

backtrace() {
  local out=$LOGS/hang-$(date +%Y%m%d-%H%M%S).txt
  gdb_run "$A/bin/hang.gdb" 60 > /dev/null && cp "$LOGS/gdb-hang.log" "$out" && echo "$out"
}

usage() {
  cat <<'EOF'
wine-oracle.sh <command>: S1 GameApp.exe (the no-ASLR copy) under Wine + DXVK
on the RTX, in its own headless X server (Xvfb :77), never on the
workstation's desktop displays :0/:1; the harness DLL listens on
127.0.0.1:7879. MCSM_WINE_INSTANCE=2|3 runs a parallel oracle (:78/:79,
7880/7881); MCSM_WINE_GAME=<folder> starts the game from another folder.

  setup            create this instance's prefix (MCSM_WINE_INSTANCE >= 2)
  start            (re)start the game (Xvfb first if needed); waits until the
                   harness answers with an advancing frame; prints the time
  stop             stop the game (its PID only; SIGKILL after 10 s)
  status           Xvfb, game PID, harness status line
  pid              the game's Linux PID (empty when not running)
  recover          after a hang: save a gdb backtrace of every thread to
                   logs/hang-<time>.txt, kill the game by PID, start it again
  bt               the gdb backtrace alone (game keeps running)
  rdc              RenderDoc capture of the next frame (after
                   MCSM_WINE_RENDERDOC=1 start); prints the .rdc path
  gdb <f.gdb> [s]  run a gdb script on the game (winedbg's gdb proxy;
                   tools/oracle/wine/gdb/*.gdb, deployed to bin/), log in
                   logs/gdb-<name>.log; SIGINT after s seconds (default 120)
  xvfb | xvfb-stop the headless X server on $DISPLAY
  wine <args>      run wine in the oracle's prefix (e.g. `wine reg query ...`)
EOF
}

case ${1:-status} in
  setup) setup_prefix ;;
  start) start_game ;;
  stop) stop_game ;;
  pid) game_pid ;;
  status)
    xvfb_up && echo "xvfb: $(cat "$RUNDIR/xvfb.pid") on $DISPLAY" || echo "xvfb: down"
    echo "game: $(game_pid || echo none)"
    echo "harness: $(harness '{"id":1,"cmd":"status"}')" ;;
  recover)
    if game_pid > /dev/null; then echo "recover: backtrace in $(backtrace)"; fi
    start_game ;;
  rdc)  # RenderDoc capture of the next frame (game started with MCSM_WINE_RENDERDOC=1)
    before=$(ls "$LOGS/rdc" 2>/dev/null | wc -l)
    python3 -I "$A/bin/xkey.py" F12 "$DISPLAY"
    for _ in $(seq 1 120); do
      sleep 0.5
      n=$(find "$LOGS/rdc" /tmp/RenderDoc -name '*.rdc' -newer "$RUNDIR/game.pid" 2>/dev/null | wc -l)
      [[ $n -gt 0 && $(ls "$LOGS/rdc" 2>/dev/null | wc -l) -gt $before || $n -gt 0 ]] && break
    done
    find "$LOGS/rdc" /tmp/RenderDoc -name '*.rdc' -newer "$RUNDIR/game.pid" -printf '%TT %s %p\n' 2>/dev/null ;;
  bt) backtrace ;;
  gdb) shift; gdb_run "$@" ;;
  xvfb) xvfb_start && echo "xvfb: $(cat "$RUNDIR/xvfb.pid") on $DISPLAY" ;;
  xvfb-stop) xvfb_up && kill "$(cat "$RUNDIR/xvfb.pid")" && echo "xvfb stopped" ;;
  wine) shift; wine "$@" ;;
  help | -h | --help) usage ;;
  *) usage; exit 2 ;;
esac
