# Sourced by the repo's scripts. Loads <repo>/.env (gitignored; see .env.example),
# then sets mcsm's own variables:
#   MCSM_DATA  where the data lives (slices, captures, runs, research data, the Lua
#              oracle); default <repo>/data (gitignored). A relative value is the
#              repo's. Dart code reads the same through package:mcsm_paths.
#   MCSM_BACKGROUND  1 (default): a player started from these scripts runs
#              unattended — it never activates, takes focus or the pointer
#              (MainFlutterWindow.swift), so test runs don't disturb a player in
#              use; tool/play.sh clears it for the owner's own window.
# The SDK, pub cache and engine come from `prismarine env --app=apps/mcsm_player`
# (PATH, PUB_CACHE, PRISMARINE_IMPELLERC, which S2's bundles need,
# PRISMARINE_ENGINE_ARGS, PRISMARINE_ENGINE_PROFILE_ARGS), run as
# PRISMARINE_COMMAND, else the `prismarine` on PATH, else the pin's command
# (`dart run prismarine_cli:prismarine` in tools/mcsm). The player's scripts read
# the old names: mcsm_engine_args and mcsm_engine_profile_args (release and
# profile flags, empty on the stock engine), mcsm_engine_desc, MCSM_FLUTTER,
# MCSM_LOCAL_ENGINE and MCSM_LOCAL_ENGINE_NAME. MCSM_LOCAL_ENGINE=off: stock.
mcsm_repo=${${(%):-%x}:A:h:h:h}
if [[ -f $mcsm_repo/.env ]]; then
  set -a
  source $mcsm_repo/.env
  set +a
fi
: ${MCSM_DATA:=$mcsm_repo/data}
[[ $MCSM_DATA == /* ]] || MCSM_DATA=$mcsm_repo/$MCSM_DATA
export MCSM_DATA MCSM_BACKGROUND=${MCSM_BACKGROUND-1}

# The callers run with set -e, which a failed lookup would end.
mcsm_prismarine=(${PRISMARINE_COMMAND:-$(command -v prismarine || true)})
if [[ ! -x $mcsm_prismarine[1] ]]; then
  mcsm_dart=${PRISMARINE_FLUTTER:-$HOME/.prismarine/flutter}/bin/dart
  if [[ ! -x $mcsm_dart ]]; then
    echo "mcsm: no prismarine command and no Flutter SDK in ~/.prismarine/flutter. Install them as prismarine's docs/building.md says" >&2
    return 1
  fi
  mcsm_cache=${PRISMARINE_PUB_CACHE:-$HOME/.prismarine/pub-cache}
  [[ -d $mcsm_cache ]] && mcsm_prismarine=(env PUB_CACHE=${mcsm_cache:A}) || mcsm_prismarine=()
  mcsm_prismarine+=($mcsm_dart run prismarine_cli:prismarine)
fi
mcsm_prismarine_env=$(cd $mcsm_repo/tools/mcsm && $mcsm_prismarine env --shell=sh --app=$mcsm_repo/apps/mcsm_player) || {
  echo "mcsm: \`prismarine env --app=apps/mcsm_player\` failed; run prismarine doctor apps/mcsm_player" >&2
  return 1
}
eval "$mcsm_prismarine_env"
export PRISMARINE_PUB_CACHE=$PUB_CACHE
MCSM_FLUTTER=${$(command -v flutter):h:h}
export MCSM_FLUTTER PRISMARINE_FLUTTER=$MCSM_FLUTTER

mcsm_engine_args=()
mcsm_engine_profile_args=()
mcsm_engine_desc='stock Flutter engine'
MCSM_LOCAL_ENGINE_NAME=
if [[ $MCSM_LOCAL_ENGINE == off ]]; then
  MCSM_LOCAL_ENGINE=
elif [[ -n $PRISMARINE_ENGINE_ARGS ]]; then
  mcsm_engine_args=(${=PRISMARINE_ENGINE_ARGS})
  mcsm_engine_profile_args=(${=PRISMARINE_ENGINE_PROFILE_ARGS})
  MCSM_LOCAL_ENGINE=${${mcsm_engine_args[(r)--local-engine-src-path=*]}#*=}
  MCSM_LOCAL_ENGINE_NAME=${${mcsm_engine_args[(r)--local-engine=*]}#*=}
  mcsm_engine_desc="patched engine $MCSM_LOCAL_ENGINE_NAME ($MCSM_LOCAL_ENGINE)"
else
  MCSM_LOCAL_ENGINE=
fi
export MCSM_LOCAL_ENGINE MCSM_LOCAL_ENGINE_NAME
