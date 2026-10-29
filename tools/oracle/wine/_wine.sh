# Sourced by the Wine oracle's Mac-side scripts. MCSM_WINE_DIR is the
# oracle's directory on the workstation (prefix, logs, bin/wine-oracle.sh);
# MCSM_WINE_INSTANCE (1-3, default 1) picks the parallel instance and is
# passed on to wine-oracle.sh.
WD=${MCSM_WINE_DIR:-/mnt/storagelinux/mcsm/agents/winecle}
WI=${MCSM_WINE_INSTANCE:-1}
WO="MCSM_WINE_INSTANCE=$WI $WD/bin/wine-oracle.sh"
WL=$WD/logs; [[ $WI == 1 ]] || WL=$WD/logs$WI   # this instance's logs
ws() { ssh -o BatchMode=yes -o LogLevel=ERROR home-workstation "$@"; }
