#!/bin/bash
# gdb_s2.sh (research/2026-11-02/s2h2/oracle/s2gdb.sh for any S2 instance: MCSM_WINE_INSTANCE, MCSM_WINE_S2_DIR) <script.gdb> [timeout s] [outdir] : runs a gdb script on the S2 Wine
# oracle's Minecraft2.exe through winedbg's gdb proxy, ON the workstation
# (in a work dir of your own, $W below). Same
# approach as tools/oracle/wine/wine-oracle.sh's gdb_run, for the x64 S2
# prefix. The script must end by deleting its breakpoints and detaching.
# Put breakpoints on the main thread only: when two job threads hit a
# breakpoint at once, gdb's step-over through winedbg fails an internal
# assertion and leaves the game stopped.
# Usage from the Mac, while holding the S2 slot (hold.sh) with the game paused:
#   scp s2gdb.sh state.gdb "$MCSM_WS_HOST:$MCSM_WS_ROOT/agents/<you>/"
#   ssh "$MCSM_WS_HOST" "cd $MCSM_WS_ROOT/agents/<you> && MCSM_WS_ROOT=$MCSM_WS_ROOT ./s2gdb.sh state.gdb 600 <out> <frames>" &
#   then step frames with the harness; dumps land in <out> (default <work dir>/out).
# Never kill an attached winedbg (Wine kills the debuggee with it).
set -uo pipefail
A=${MCSM_WINE_S2_DIR:?the instance directory}
W=${S2GDB_WORK:-$(pwd)}
export PATH=/opt/wine-stable/bin:$PATH
export WINEPREFIX=$A/prefix
export WINEDEBUG=-all
export DISPLAY=:$((89 + ${MCSM_WINE_INSTANCE:-1}))
unset WAYLAND_DISPLAY
script=$1; t=${2:-120}; out=${3:-$W/out}; frames=${4:-4}
mkdir -p "$out"
w=$(python3 -I -c '
import json, socket
s = socket.create_connection(("127.0.0.1", 7889 + int(__import__("os").environ.get("MCSM_WINE_INSTANCE", "1"))), timeout=5)
print(json.loads(s.makefile().readline())["pid"])') || { echo "no harness"; exit 1; }
port=$(python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')
nohup wine winedbg --gdb --no-start --port "$port" "$w" > "$W/winedbg.log" 2>&1 < /dev/null &
for _ in $(seq 1 40); do ss -ltn | grep -q ":$port " && break; sleep 0.25; done
sed "s#@OUT@#$out#g; s#@FRAMES@#$frames#g" "$script" > "$W/run.gdb"
timeout -s INT "$t" gdb -nx -batch -ex 'set pagination off' -ex 'set architecture i386:x86-64' \
  -ex "target remote 127.0.0.1:$port" -x "$W/run.gdb" > "$W/gdb.log" 2>&1
echo "gdb exit $?"; tail -n 60 "$W/gdb.log"
