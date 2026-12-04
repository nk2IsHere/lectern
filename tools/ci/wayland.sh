#!/usr/bin/env bash
# Starts a headless Wayland session for the player on a Linux computer without
# a display: mutter with a virtual monitor of 1280 × 720 in its own D-Bus
# session. The player draws with Vulkan on the session's GPU, Mesa's lavapipe
# on a CI runner.
#
#   tools/ci/wayland.sh start <folder>   prints the session's variables
#   tools/ci/wayland.sh stop <folder>
#
# The folder holds the session's runtime folder, its log and the PID of
# dbus-run-session. On GitHub Actions start also writes the variables into
# $GITHUB_ENV.
set -euo pipefail
dir=${2:?usage: wayland.sh start|stop <folder>}
mkdir -p "$dir"
dir=$(cd "$dir" && pwd)
display=lectern-ci
case $1 in
  start)
    mkdir -p "$dir/xdg"
    chmod 700 "$dir/xdg"
    XDG_RUNTIME_DIR=$dir/xdg setsid dbus-run-session -- mutter --headless --wayland --no-x11 \
      --virtual-monitor 1280x720 --wayland-display "$display" > "$dir/mutter.log" 2>&1 < /dev/null &
    echo $! > "$dir/session.pid"
    for _ in $(seq 1 30); do
      [[ -S $dir/xdg/$display ]] && break
      kill -0 "$(cat "$dir/session.pid")" 2>/dev/null || break
      sleep 1
    done
    if [[ ! -S $dir/xdg/$display ]]; then
      echo "wayland.sh: mutter made no display $display in 30 s" >&2
      tail -20 "$dir/mutter.log" >&2
      exit 1
    fi
    vars="XDG_RUNTIME_DIR=$dir/xdg
WAYLAND_DISPLAY=$display
GDK_BACKEND=wayland"
    echo "$vars"
    [[ -n ${GITHUB_ENV:-} ]] && echo "$vars" >> "$GITHUB_ENV"
    ;;
  stop)
    p=$(cat "$dir/session.pid" 2>/dev/null) || exit 0
    # setsid made the session its own process group.
    kill -- "-$p" 2>/dev/null || true
    rm -f "$dir/session.pid"
    ;;
  *) echo "usage: wayland.sh start|stop <folder>" >&2; exit 64 ;;
esac
