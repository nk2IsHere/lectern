# Sourced by the S2 Wine oracle's Mac-side scripts. MCSM_WINE_S2_DIR is the
# oracle's directory on the workstation (prefix, logs, bin/wine-oracle-s2.sh).
WD=${MCSM_WINE_S2_DIR:-/mnt/storagelinux/mcsm/agents/winecle-s2}
WO="$WD/bin/wine-oracle-s2.sh"
WL=$WD/logs
ws() { ssh -o BatchMode=yes -o LogLevel=ERROR home-workstation "$@"; }
