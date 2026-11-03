#!/bin/bash
# fmod109-ws.sh <command>: the FMOD 1.09.04 render oracle on the workstation.
# A non-game harness: 64-bit embeddable Python runs S2's shipped fmod64.dll /
# fmodstudio64.dll offline (NOSOUND_NRT output, a float capture DSP on the
# master), so renders are deterministic and need no display or audio device.
# It lives in C:\mcsm\fmod109 of the S2 oracle's prefix (a Wine 11 prefix
# holds 1.3 GB of DLLs and the workstation's disk is small), so it runs only
# inside the coordinator's Wine lock (the S2 slot, or an S1 instance). The
# Mac side (fmod109.sh) copies this script into <dir>/bin and calls it over
# ssh.
#
#   setup            unpack Python, copy the DLLs (idempotent)
#   run <py> <args>  run C:\mcsm\fmod109\<py> with the prefix's Python (args are Windows
#                    paths or plain values); prints its output
#   du               the oracle's disk use
set -uo pipefail
A=${MCSM_FMOD109_DIR:-$(cd "$(dirname "$0")/.." && pwd)}
export PATH=/opt/wine-stable/bin:$PATH
S2P=${MCSM_WINE_S2_DIR:-$(dirname "$A")/../winecle-s2}/prefix
export WINEPREFIX=$S2P
# An S1 instance of the lock (MCSM_WINE_INSTANCE 1-3) runs it in that
# instance's win64 prefix instead, through a link to the same folder, so a
# render needn't wait for the one S2 slot.
case ${MCSM_WINE_INSTANCE:-} in
  1) export WINEPREFIX=$(dirname "$A")/../winecle/prefix ;;
  2|3) export WINEPREFIX=$(dirname "$A")/../winecle/prefix$MCSM_WINE_INSTANCE ;;
esac
export WINEDEBUG=${WINEDEBUG:--all}
export WINEDLLOVERRIDES="mscoree,mshtml="
# No display: nothing here draws, and no Windows dialog can appear anywhere.
unset DISPLAY WAYLAND_DISPLAY
S2=$S2P/drive_c/mcsm/s2
O=$S2P/drive_c/mcsm/fmod109
PY=python-3.11.9-embed-amd64.zip

case ${1:-help} in
setup)
  mkdir -p "$A/cache"
  [[ -d $WINEPREFIX/drive_c ]] || { echo "setup: no S2 oracle prefix at $WINEPREFIX" >&2; exit 1; }
  mkdir -p "$O/banks" "$O/out" "$O/in"
  [[ -f $A/cache/$PY ]] || curl -sSfL -o "$A/cache/$PY" "https://www.python.org/ftp/python/3.11.9/$PY"
  [[ -f $O/py/python.exe ]] || { mkdir -p "$O/py" && (cd "$O/py" && python3 -c "import zipfile,sys; zipfile.ZipFile(sys.argv[1]).extractall('.')" "$A/cache/$PY"); }
  # The scripts sit one folder above python.exe; the embeddable build's
  # ._pth is the whole sys.path.
  grep -qx '\.\.' "$O/py/python311._pth" || echo '..' >> "$O/py/python311._pth"
  cp "$S2/fmod64.dll" "$S2/fmodstudio64.dll" "$O/"
  echo "setup: ready at $O"
  ;;
run)
  shift
  if [[ $WINEPREFIX != "$S2P" && ! -e $WINEPREFIX/drive_c/mcsm/fmod109 ]]; then
    ln -s "$O" "$WINEPREFIX/drive_c/mcsm/fmod109"
  fi
  py=$1; shift
  cd "$O" && timeout "${MCSM_FMOD109_TIMEOUT:-900}" wine 'C:\mcsm\fmod109\py\python.exe' "C:\\mcsm\\fmod109\\$py" "$@"
  ;;
du)
  du -sh "$A" "$O" "$O/banks" "$O/out" "$O/in" 2>/dev/null
  ;;
*)
  sed -n 2,16p "$0"
  ;;
esac
