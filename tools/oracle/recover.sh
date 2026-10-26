#!/bin/bash
# recover.sh : brings a hung or dead exe oracle back (MCSM_VM picks the VM).
#   1. The VM's SSH answers within ~60 s: kill the VM's GameApp, start it again
#      (no clicks) and wait until the harness answers with an advancing frame.
#   2. It doesn't: `docker restart -t 90` the VM's container (mcsm-win,
#      mcsm-win<n>), wait up to ~10 min for its SSH (a VM boot takes ~6 min
#      on the workstation's disk), then start the game as in 1.
# Kills only the VM's GameApp / restarts only that VM's container.
set -uo pipefail
O=$(cd "$(dirname "$0")" && pwd)
. "$O/_vm.sh"
container=mcsm-win; [[ $vm == 1 ]] || container=mcsm-win$vm

ssh_up() {   # the VM's SSH answers a trivial command within $1 seconds
  timeout "$1" ssh -n -o BatchMode=yes home-workstation \
    "timeout $1 ssh -n -o BatchMode=yes -o ConnectTimeout=10 -o LogLevel=ERROR -p $P mcsm@127.0.0.1 echo up" 2>/dev/null | grep -q up
}

status() {   # the harness's frame counter, or nothing
  timeout 45 dart "$O/harness.dart" --timeout=20 status 2>/dev/null |
    sed -n 's/.*"frame":\([0-9]*\).*/\1/p' | tail -1
}

start_game() {
  echo "recover: starting GameApp in VM $vm"
  timeout 120 "$O/vm.sh" 'Get-Process GameApp -EA SilentlyContinue | % { Stop-Process -Id $_.Id -Force }; Start-Sleep 2; schtasks /run /tn oracle-game | Out-Null; "started"' | grep -q started ||
    { echo "recover: could not start the game" >&2; return 1; }
  # The game's logos and first scene can take minutes on a loaded VM.
  local first="" now
  for i in $(seq 1 120); do   # up to 10 min: a loaded VM starts the game slowly
    sleep 5
    now=$(status)
    if [[ -n $now ]]; then
      if [[ -n $first && $now -gt $first ]]; then
        echo "recover: game running (frame $first -> $now)"
        return 0
      fi
      first=${first:-$now}
    fi
    (( i % 6 == 0 )) && echo "recover: waiting for the harness (${i}x5 s, frame ${now:-none})"
  done
  echo "recover: the harness never showed an advancing frame" >&2
  return 1
}

if timeout 30 ssh -n -o BatchMode=yes home-workstation "docker ps --format '{{.Names}} {{.Status}}' | grep -w $container" | grep -q Paused; then
  echo "recover: $container is paused; unpausing"
  ssh -n -o BatchMode=yes home-workstation "docker unpause $container" >/dev/null
fi

if ssh_up 60; then
  start_game && exit 0
  echo "recover: game restart failed; restarting the VM" >&2
else
  echo "recover: VM $vm SSH silent for 60 s; restarting the VM" >&2
fi

# A VM boot takes its whole RAM at once: with the workstation short of memory
# a restart has killed the other VMs' QEMU (2026-10-26). Log free -g and
# refuse unless the container's RAM_SIZE (+2 GB) is available.
mem=$(ssh -n -o BatchMode=yes home-workstation "free -g; docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' $container | grep '^RAM_SIZE='")
echo "$mem"
avail=$(echo "$mem" | awk '/^Mem:/ {print $7}')
need=$(echo "$mem" | sed -n 's/^RAM_SIZE=\([0-9]*\).*/\1/p'); need=${need:-8}
if [[ -z $avail || $avail -lt $((need + 2)) ]]; then
  echo "recover: only ${avail:-?} GB available, $container needs ${need} GB (+2): not restarting it; ask before freeing memory" >&2
  exit 1
fi
echo "recover: docker restart -t 90 $container"
ssh -n -o BatchMode=yes home-workstation "docker restart -t 90 $container" >/dev/null || { echo "recover: docker restart failed" >&2; exit 1; }
for i in $(seq 1 40); do   # ~10 min, every 15 s
  sleep 15
  if ssh_up 20; then echo "recover: VM SSH up after ~$((i * 15)) s"; start_game; exit $?; fi
  echo "recover: waiting for VM $vm SSH ($((i * 15)) s)"
done
echo "recover: VM $vm SSH never came back in 10 min" >&2
exit 1
