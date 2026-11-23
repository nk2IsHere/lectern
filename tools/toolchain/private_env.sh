# Sourced (bash or zsh) by scripts that need machine settings: hosts, remote
# roots, accounts. Nothing machine-specific is written in the public tree; the
# values come from the environment or from the private config:
#
#   <private>/config/*.env, then <private>/secrets/*.env
#
# where <private> is $MCSM_PRIVATE, else the first `private/` directory with a
# `config/` found walking up from this file (so worktrees and build mirrors
# under data/work find the main checkout's private/). A variable already set
# in the environment wins over the files. The files hold plain KEY=value lines
# (no shell expansion; `#` comments; one pair of surrounding quotes stripped).
#
# Then `mcsm_need VAR…` exits with a clear message when one is still unset.
# Variables (private/README.md lists them all):
#   MCSM_WS_HOST      ssh alias of the Linux workstation (Wine oracles, corpus)
#   MCSM_WS_ROOT      the project's root directory on the workstation
#   MCSM_VM_USER      the account inside the Windows VMs
#   MCSM_VM_PASS      its password (secrets; only tools/oracle/setup.sh)
#   MCSM_TABLET_HOST  ssh alias of the Windows tablet
#   PRISMARINE_ENGINE_REPO  owner/name of the GitHub repo with the engine
#                     releases from prismarine1 on (MCSM_ENGINE_REPO: mcsm11
#                     and older)

if [ -n "${BASH_VERSION:-}" ]; then
  _mcsm_pe_self=${BASH_SOURCE[0]}
elif [ -n "${ZSH_VERSION:-}" ]; then
  eval '_mcsm_pe_self=${(%):-%x}'
else
  _mcsm_pe_self=$0
fi
_mcsm_pe_dir=$(cd "$(dirname "$_mcsm_pe_self")" && pwd -P)

# The private checkout's directory, or empty.
mcsm_private_dir() {
  if [ -n "${MCSM_PRIVATE:-}" ]; then
    echo "$MCSM_PRIVATE"
    return
  fi
  local d=$_mcsm_pe_dir
  while [ -n "$d" ] && [ "$d" != / ]; do
    if [ -d "$d/private/config" ]; then
      echo "$d/private"
      return
    fi
    d=$(dirname "$d")
  done
}

_mcsm_pe_load() {
  local line k v
  while IFS= read -r line || [ -n "$line" ]; do
    case $line in '' | '#'*) continue ;; esac
    k=${line%%=*}
    v=${line#*=}
    case $k in '' | *[!A-Za-z0-9_]*) continue ;; esac
    case $v in
      \"*\") v=${v#\"}; v=${v%\"} ;;
      \'*\') v=${v#\'}; v=${v%\'} ;;
    esac
    if eval "[ -z \"\${$k+x}\" ]"; then export "$k=$v"; fi
  done < "$1"
}

MCSM_PRIVATE_DIR=$(mcsm_private_dir)
if [ -n "$MCSM_PRIVATE_DIR" ]; then
  for _mcsm_pe_f in "$MCSM_PRIVATE_DIR"/config/*.env "$MCSM_PRIVATE_DIR"/secrets/*.env; do
    [ -f "$_mcsm_pe_f" ] && _mcsm_pe_load "$_mcsm_pe_f"
  done
fi
unset _mcsm_pe_f

# mcsm_need VAR…: exits the calling script when any of them is unset or empty.
mcsm_need() {
  local k missing=
  for k in "$@"; do
    if eval "[ -z \"\${$k:-}\" ]"; then missing="$missing $k"; fi
  done
  [ -z "$missing" ] && return 0
  {
    echo "mcsm: missing machine setting(s):$missing"
    if [ -n "$MCSM_PRIVATE_DIR" ]; then
      echo "  not in the environment nor in $MCSM_PRIVATE_DIR/config/*.env or secrets/*.env"
    else
      echo "  no private config found (set MCSM_PRIVATE, or check out the private repo at <repo>/private;"
      echo "  see tools/toolchain/private_env.sh), and not set in the environment"
    fi
  } >&2
  exit 2
}
