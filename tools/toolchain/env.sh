# Sourced by the repo's scripts. Loads <repo>/.env (gitignored; see .env.example),
# then sets:
#   MCSM_DATA  where the data lives (slices, captures, runs, research data, the Lua
#              oracle); default <repo>/data (gitignored). A relative value is the
#              repo's. Dart code reads the same through package:mcsm_paths.
#   MCSM_BACKGROUND  1 (default): a player started from these scripts runs
#              unattended — it never activates, takes focus or the pointer
#              (MainFlutterWindow.swift), so test runs don't disturb a player in
#              use; tool/play.sh clears it for the user's own window.
#   MCSM_LOCAL_ENGINE  unset (default): apps build with Flutter's prebuilt engine.
#              Set (in .env) to a patched engine checkout's engine/src
#              (docs/superpowers/plans/2026-10-16-perf-e-engine.md, e.g.
#              $MCSM_DATA/engine/flutter/engine/src): release builds then use
#              its out/host_release_arm64 (mcsm_engine_args; the app becomes
#              arm64-only). Profile and debug builds stay on the prebuilt engine.
#   PATH, PUB_CACHE  the project's own Flutter (data/flutter, 3.47.7 stable) and pub
#              cache; update the SDK with `$MCSM_FLUTTER/bin/flutter upgrade`.
mcsm_repo=${${(%):-%x}:A:h:h:h}
if [[ -f $mcsm_repo/.env ]]; then
  set -a
  source $mcsm_repo/.env
  set +a
fi
: ${MCSM_DATA:=$mcsm_repo/data}
[[ $MCSM_DATA == /* ]] || MCSM_DATA=$mcsm_repo/$MCSM_DATA
: ${MCSM_FLUTTER:=$mcsm_repo/data/flutter}
export MCSM_DATA MCSM_FLUTTER
export MCSM_BACKGROUND=${MCSM_BACKGROUND-1}
export PATH=$MCSM_FLUTTER/bin:$PATH PUB_CACHE=${PUB_CACHE_MCSM:-$mcsm_repo/data/pub-cache}
# Flags for a release `flutter build macos` (empty with the prebuilt engine).
mcsm_engine_args=()
if [[ -n $MCSM_LOCAL_ENGINE ]]; then
  export MCSM_LOCAL_ENGINE
  mcsm_engine_args=(--local-engine-src-path=$MCSM_LOCAL_ENGINE
    --local-engine=host_release_arm64 --local-engine-host=host_release_arm64)
fi
