#!/bin/bash
# shell.sh start|stop: a headless GNOME Shell (Wayland display mcsm-ep201play-0, a virtual 1920x1080@60 monitor on
# the RTX, its own D-Bus session). start records the dbus-run-session PID in shell.pid; stop ends that session's
# children and itself by PID (never by name).
W=$MCSM_WS_ROOT/agents/ep201play
case $1 in
  start)
    XDG_RUNTIME_DIR=/run/user/1000 setsid dbus-run-session -- gnome-shell --headless --wayland --no-x11 \
      --virtual-monitor 1920x1080@60 --wayland-display mcsm-ep201play-0 > $W/shell.log 2>&1 &
    echo $! > $W/shell.pid
    for i in $(seq 1 30); do [[ -S /run/user/1000/mcsm-ep201play-0 ]] && break; sleep 1; done
    ls -la /run/user/1000/mcsm-ep201play-0 ;;
  stop)
    p=$(cat $W/shell.pid 2>/dev/null) || exit 0
    kids=$(ps -o pid= --ppid $p 2>/dev/null)
    kill $kids $p 2>/dev/null; sleep 3
    for k in $kids $p; do kill -0 $k 2>/dev/null && kill -9 $k; done
    rm -f $W/shell.pid; ps -o pid,cmd --ppid $p 2>/dev/null | tail -n +2 ;;
esac
