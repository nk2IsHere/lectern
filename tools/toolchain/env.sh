# Sourced by the repo's scripts. Loads <repo>/.env (gitignored; see .env.example),
# then sets:
#   MCSM_DATA  where the data lives (slices, captures, runs, research data, the Lua
#              oracle); default <repo>/data (gitignored). A relative value is the
#              repo's. Dart code reads the same through package:mcsm_paths.
#   MCSM_BACKGROUND  1 (default): a player started from these scripts runs
#              unattended — it never activates, takes focus or the pointer
#              (MainFlutterWindow.swift), so test runs don't disturb a player in
#              use; tool/play.sh clears it for the user's own window.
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
