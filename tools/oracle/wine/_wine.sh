# Sourced by the Wine oracle's Mac-side scripts. MCSM_WINE_DIR is the
# oracle's directory on the workstation (prefix, logs, bin/wine-oracle.sh;
# default $MCSM_WS_ROOT/agents/winecle); MCSM_WINE_INSTANCE (1-3, default 1)
# picks the parallel instance and is passed on to wine-oracle.sh. The
# workstation's ssh alias (MCSM_WS_HOST) and root (MCSM_WS_ROOT) come from the
# environment or the private config (tools/toolchain/private_env.sh).
. "$(dirname "${BASH_SOURCE[0]}")/../../toolchain/private_env.sh"
mcsm_need MCSM_WS_HOST
[[ -n ${MCSM_WINE_DIR:-} ]] || mcsm_need MCSM_WS_ROOT
WH=$MCSM_WS_HOST
WD=${MCSM_WINE_DIR:-$MCSM_WS_ROOT/agents/winecle}
WI=${MCSM_WINE_INSTANCE:-1}
WO="MCSM_WINE_INSTANCE=$WI MCSM_WINE_DIR=$WD $WD/bin/wine-oracle.sh"
WL=$WD/logs; [[ $WI == 1 ]] || WL=$WD/logs$WI   # this instance's logs
ws() { ssh -o BatchMode=yes -o LogLevel=ERROR "$WH" "$@"; }
