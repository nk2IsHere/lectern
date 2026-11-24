# Sourced by the repo's scripts. Loads <repo>/.env (gitignored; see .env.example),
# then sets:
#   MCSM_DATA  where the data lives (slices, captures, runs, research data, the Lua
#              oracle); default <repo>/data (gitignored). A relative value is the
#              repo's. Dart code reads the same through package:mcsm_paths.
#   MCSM_BACKGROUND  1 (default): a player started from these scripts runs
#              unattended — it never activates, takes focus or the pointer
#              (MainFlutterWindow.swift), so test runs don't disturb a player in
#              use; tool/play.sh clears it for the owner's own window.
#   MCSM_LOCAL_ENGINE  the patched engine for release builds, used when one
#              is there (fetched or built; third_party/flutter_engine/README.md
#              of the pinned prismarine checkout, tools/toolchain/prismarine.sh),
#              else the stock one; `off` or empty: stock; a path: that engine/src.
#   MCSM_LOCAL_ENGINE_NAME  its out dir (host_release_arm64 on an arm64 Mac,
#              host_release on Intel): release builds for that architecture
#              only; profile and debug builds use the stock engine.
#   PRISMARINE_IMPELLERC  the patched engine's impellerc, when there is one (S2's
#              shader bundles need it).
#   PATH, PUB_CACHE, PRISMARINE_ENGINE_DIR  the Flutter SDK (3.47.7), pub
#              cache and engine directory of the machine, as below.
mcsm_repo=${${(%):-%x}:A:h:h:h}
if [[ -f $mcsm_repo/.env ]]; then
  set -a
  source $mcsm_repo/.env
  set +a
fi
: ${MCSM_DATA:=$mcsm_repo/data}
[[ $MCSM_DATA == /* ]] || MCSM_DATA=$mcsm_repo/$MCSM_DATA
# The Flutter SDK, pub cache and engine directory of the machine, which
# prismarine's command bin/prismarine uses too. MCSM_FLUTTER and
# PUB_CACHE_MCSM win when set, then ~/.prismarine/flutter, pub-cache and
# engine, then the repo's data/flutter and data/pub-cache and
# $MCSM_DATA/engine. A folder that is a link is used under its real path.
# Update the SDK with `$MCSM_FLUTTER/bin/flutter upgrade`.
if [[ -z $MCSM_FLUTTER ]]; then
  MCSM_FLUTTER=${PRISMARINE_FLUTTER:-$HOME/.prismarine/flutter}
  [[ -x $MCSM_FLUTTER/bin/flutter ]] || MCSM_FLUTTER=$mcsm_repo/data/flutter
fi
[[ -d $MCSM_FLUTTER ]] && MCSM_FLUTTER=${MCSM_FLUTTER:A}
if [[ -z $PUB_CACHE_MCSM ]]; then
  PUB_CACHE_MCSM=${PRISMARINE_PUB_CACHE:-$HOME/.prismarine/pub-cache}
  [[ -d $PUB_CACHE_MCSM ]] || PUB_CACHE_MCSM=$mcsm_repo/data/pub-cache
fi
[[ -d $PUB_CACHE_MCSM ]] && PUB_CACHE_MCSM=${PUB_CACHE_MCSM:A}
: ${PRISMARINE_ENGINE_DIR:=$HOME/.prismarine/engine}
[[ -d $PRISMARINE_ENGINE_DIR ]] || PRISMARINE_ENGINE_DIR=$MCSM_DATA/engine
[[ -d $PRISMARINE_ENGINE_DIR ]] && PRISMARINE_ENGINE_DIR=${PRISMARINE_ENGINE_DIR:A}
export MCSM_DATA MCSM_FLUTTER PRISMARINE_FLUTTER=$MCSM_FLUTTER PRISMARINE_ENGINE_DIR
export MCSM_BACKGROUND=${MCSM_BACKGROUND-1}
export PATH=$MCSM_FLUTTER/bin:$PATH PUB_CACHE=$PUB_CACHE_MCSM PRISMARINE_PUB_CACHE=$PUB_CACHE_MCSM
# Flags for a release `flutter build macos` (empty on the stock engine), and
# a one-line description of the engine for the scripts to print.
mcsm_engine_args=()
mcsm_engine_desc='stock Flutter engine'
if [[ $(uname -m) == arm64 ]]; then
  : ${MCSM_LOCAL_ENGINE_NAME:=host_release_arm64}
  mcsm_engine_target=macos-arm64
else
  : ${MCSM_LOCAL_ENGINE_NAME:=host_release}
  mcsm_engine_target=macos-x64
fi
if [[ ${MCSM_LOCAL_ENGINE-auto} == auto ]]; then
  MCSM_LOCAL_ENGINE=
  for c in $PRISMARINE_ENGINE_DIR/$mcsm_engine_target/src $PRISMARINE_ENGINE_DIR/flutter/engine/src; do
    if [[ -e $c/out/$MCSM_LOCAL_ENGINE_NAME/flutter_patched_sdk_product &&
          -d $c/out/$MCSM_LOCAL_ENGINE_NAME/FlutterMacOS.xcframework ]]; then
      MCSM_LOCAL_ENGINE=$c
      break
    fi
  done
elif [[ $MCSM_LOCAL_ENGINE == off ]]; then
  MCSM_LOCAL_ENGINE=
fi
export MCSM_LOCAL_ENGINE MCSM_LOCAL_ENGINE_NAME
if [[ -n $MCSM_LOCAL_ENGINE ]]; then
  mcsm_engine_args=(--local-engine-src-path=$MCSM_LOCAL_ENGINE
    --local-engine=$MCSM_LOCAL_ENGINE_NAME --local-engine-host=$MCSM_LOCAL_ENGINE_NAME)
  mcsm_engine_desc="patched engine $MCSM_LOCAL_ENGINE_NAME ($MCSM_LOCAL_ENGINE)"
  # The engine's own impellerc: S2's shaders need it (mcsm9: per-block
  # uniform limits, storage resources, per-shader targets; the SDK's refuses
  # them).
  if [[ -x $MCSM_LOCAL_ENGINE/out/$MCSM_LOCAL_ENGINE_NAME/impellerc ]]; then
    export PRISMARINE_IMPELLERC=$MCSM_LOCAL_ENGINE/out/$MCSM_LOCAL_ENGINE_NAME/impellerc
  fi
  # A fetched engine older than the pinned prismarine's release (its
  # third_party/flutter_engine/RELEASE; `prismarine engine package` records it in
  # prismarine-engine.txt, mcsm-engine.txt before prismarine1): say so (it
  # still works; the newer features are found at run time).
  mcsm_engine_info=${MCSM_LOCAL_ENGINE%/src}/prismarine-engine.txt
  [[ -f $mcsm_engine_info ]] || mcsm_engine_info=${MCSM_LOCAL_ENGINE%/src}/mcsm-engine.txt
  mcsm_engine_release=$($mcsm_repo/tools/toolchain/prismarine.sh checkout 2>/dev/null)/third_party/flutter_engine/RELEASE
  if [[ -f $mcsm_engine_info && -f $mcsm_engine_release ]]; then
    mcsm_engine_have=$(sed -n 's/^release=//p' $mcsm_engine_info)
    : ${mcsm_engine_have:=engine-deb287481e3c-mcsm6}  # before the line existed
    mcsm_engine_want=$(cat $mcsm_engine_release)
    if [[ $mcsm_engine_have != $mcsm_engine_want ]]; then
      echo "mcsm: the fetched engine is $mcsm_engine_have, prismarine's release is $mcsm_engine_want: tools/toolchain/fetch_engine.sh updates it" >&2
    fi
  fi
fi
# The same for a profile build (tool/profile.sh): a self-built profile out dir
# (`prismarine engine build --mode=profile` of the pinned checkout), which
# takes the profiling Dart flags (--no-inline-alloc, --profile_vm); empty (the
# stock engine) when there is none or MCSM_LOCAL_ENGINE is off.
mcsm_engine_profile_args=()
if [[ ${MCSM_LOCAL_ENGINE_PROFILE-auto} == auto ]]; then
  MCSM_LOCAL_ENGINE_PROFILE=
  if [[ -n $MCSM_LOCAL_ENGINE ]]; then
    for c in $MCSM_LOCAL_ENGINE $PRISMARINE_ENGINE_DIR/flutter/engine/src; do
      if [[ -d $c/out/${MCSM_LOCAL_ENGINE_NAME/release/profile}/FlutterMacOS.xcframework ]]; then
        MCSM_LOCAL_ENGINE_PROFILE=$c
        break
      fi
    done
  fi
elif [[ $MCSM_LOCAL_ENGINE_PROFILE == off ]]; then
  MCSM_LOCAL_ENGINE_PROFILE=
fi
if [[ -n $MCSM_LOCAL_ENGINE_PROFILE ]]; then
  p=${MCSM_LOCAL_ENGINE_NAME/release/profile}
  mcsm_engine_profile_args=(--local-engine-src-path=$MCSM_LOCAL_ENGINE_PROFILE
    --local-engine=$p --local-engine-host=$p)
  unset p
fi
