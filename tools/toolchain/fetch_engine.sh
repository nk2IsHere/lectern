#!/usr/bin/env bash
# fetch_engine.sh [target] downloads the patched Flutter engine of the release
# in third_party/flutter_engine/RELEASE of the pinned prismarine checkout. It
# runs `prismarine engine fetch` of that checkout through the dependency of
# tools/mcsm, which unpacks the engine into
# the engine directory of the machine, <dir>/<target>/. The directory is
# PRISMARINE_ENGINE_DIR, else ~/.prismarine/engine, else $MCSM_DATA/engine. The
# engine README of prismarine lists the targets.
# The script reads MCSM_DATA and MCSM_FLUTTER from
# <repo>/.env as env.sh does, and PRISMARINE_ENGINE_REPO, the repo of the
# releases from prismarine1 on, from the environment or the private config.
# Run `dart pub get` at the root once before, which puts the pinned checkout
# into the pub cache. Windows uses fetch_engine.ps1.
set -euo pipefail
repo=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
if [[ -f $repo/.env ]]; then
  set -a
  # shellcheck disable=SC1091
  source "$repo/.env"
  set +a
fi
: "${MCSM_DATA:=$repo/data}"
[[ $MCSM_DATA == /* ]] || MCSM_DATA=$repo/$MCSM_DATA
if [[ -z ${MCSM_FLUTTER:-} && -x $repo/data/flutter/bin/flutter ]]; then MCSM_FLUTTER=$repo/data/flutter; fi
: "${PUB_CACHE:=${PUB_CACHE_MCSM:-$repo/data/pub-cache}}"
export MCSM_DATA MCSM_FLUTTER PUB_CACHE
# shellcheck disable=SC1091
. "$repo/tools/toolchain/private_env.sh"
[[ -n ${MCSM_ENGINE_ARCHIVE:-${PRISMARINE_ENGINE_ARCHIVE:-}} ]] || mcsm_need PRISMARINE_ENGINE_REPO
export PRISMARINE_ENGINE_REPO=${PRISMARINE_ENGINE_REPO:-}
engine=${PRISMARINE_ENGINE_DIR:-$HOME/.prismarine/engine}
[[ -d $engine ]] || engine=$MCSM_DATA/engine
export PRISMARINE_ENGINE_DIR=$(cd -P "$engine" 2>/dev/null && pwd || echo "$engine")
export PRISMARINE_PUB_CACHE=$PUB_CACHE PRISMARINE_ENGINE_ARCHIVE=${PRISMARINE_ENGINE_ARCHIVE:-${MCSM_ENGINE_ARCHIVE:-}}
[[ -n ${MCSM_FLUTTER:-} ]] && export PRISMARINE_FLUTTER=$MCSM_FLUTTER
dart=${MCSM_FLUTTER:+$MCSM_FLUTTER/bin/}dart
cd "$repo/tools/mcsm"
exec "$dart" run prismarine_cli:prismarine engine fetch ${1:+--target=$1}
