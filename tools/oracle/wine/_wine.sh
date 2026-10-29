# Sourced by the Wine oracle's Mac-side scripts. MCSM_WINE_DIR is the
# oracle's directory on the workstation (prefix, logs, bin/wine-oracle.sh).
WD=${MCSM_WINE_DIR:-/mnt/storagelinux/mcsm/agents/winecle}
WO="$WD/bin/wine-oracle.sh"
ws() { ssh -o BatchMode=yes -o LogLevel=ERROR home-workstation "$@"; }
