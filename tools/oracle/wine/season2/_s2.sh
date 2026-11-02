# Sourced by the S2 Wine oracle's Mac-side scripts. MCSM_WINE_S2_DIR is the
# oracle's directory on the workstation (prefix, logs, bin/wine-oracle-s2.sh;
# default $MCSM_WS_ROOT/agents/winecle-s2). The workstation's ssh alias
# (MCSM_WS_HOST) and root (MCSM_WS_ROOT) come from the environment or the
# private config (tools/toolchain/private_env.sh).
. "$(dirname "${BASH_SOURCE[0]}")/../../../toolchain/private_env.sh"
mcsm_need MCSM_WS_HOST
[[ -n ${MCSM_WINE_S2_DIR:-} ]] || mcsm_need MCSM_WS_ROOT
WH=$MCSM_WS_HOST
WD=${MCSM_WINE_S2_DIR:-$MCSM_WS_ROOT/agents/winecle-s2}
WO="MCSM_WINE_S2_DIR=$WD $WD/bin/wine-oracle-s2.sh"
WL=$WD/logs
ws() { ssh -o BatchMode=yes -o LogLevel=ERROR "$WH" "$@"; }
