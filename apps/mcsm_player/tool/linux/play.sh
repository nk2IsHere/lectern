#!/usr/bin/env bash
# tool/linux/play.sh [--build-only] [mcsm_player args…]: the Linux play.sh.
# Builds the release player from this checkout in its own build mirror
# ($MCSM_DATA/work/mcsm-linux) and plays episode 1 (the ep101 slice). Extra
# args pass through as for tool/play.sh (macOS), which lists them.
#
# Reads <repo>/.env like tools/toolchain/env.sh: MCSM_DATA (default
# <repo>/data), MCSM_FLUTTER (default <repo>/data/flutter, 3.47.7),
# MCSM_LOCAL_ENGINE (unset: the patched engine when fetched or built, `off`:
# Flutter's stock engine, a path: that engine/src) and MCSM_LOCAL_ENGINE_NAME.
# MCSM_BACKGROUND=1 runs unattended (small window in a corner, never takes
# focus); unset, the window is an attended one.
set -euo pipefail
here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
repo=$(cd "$here/../../../.." && pwd)
if [[ -f $repo/.env ]]; then
  set -a
  # shellcheck disable=SC1091
  source "$repo/.env"
  set +a
fi
: "${MCSM_DATA:=$repo/data}"
[[ $MCSM_DATA == /* ]] || MCSM_DATA=$repo/$MCSM_DATA
: "${MCSM_FLUTTER:=$repo/data/flutter}"
export MCSM_DATA MCSM_FLUTTER
export PATH=$MCSM_FLUTTER/bin:$PATH PUB_CACHE=${PUB_CACHE_MCSM:-$MCSM_DATA/pub-cache}

build_only=0
args=()
for a in "$@"; do
  if [[ $a == --build-only ]]; then build_only=1; else args+=("$a"); fi
done

# The patched engine (third_party/flutter_engine/README.md): fetched into
# $MCSM_DATA/engine/linux-<cpu>/src or built into $MCSM_DATA/engine/flutter.
case $(uname -m) in
  aarch64 | arm64) target=linux-arm64; : "${MCSM_LOCAL_ENGINE_NAME:=linux_release_arm64}" ;;
  *) target=linux-x64; : "${MCSM_LOCAL_ENGINE_NAME:=host_release}" ;;
esac
engine_args=()
desc='stock Flutter engine'
if [[ ${MCSM_LOCAL_ENGINE-auto} == auto ]]; then
  MCSM_LOCAL_ENGINE=
  for c in "$MCSM_DATA/engine/$target/src" "$MCSM_DATA/engine/flutter/engine/src"; do
    if [[ -e $c/out/$MCSM_LOCAL_ENGINE_NAME/flutter_patched_sdk_product &&
          -e $c/out/$MCSM_LOCAL_ENGINE_NAME/libflutter_linux_gtk.so ]]; then
      MCSM_LOCAL_ENGINE=$c
      break
    fi
  done
elif [[ $MCSM_LOCAL_ENGINE == off ]]; then
  MCSM_LOCAL_ENGINE=
fi
if [[ -n $MCSM_LOCAL_ENGINE ]]; then
  engine_args=(--local-engine-src-path="$MCSM_LOCAL_ENGINE"
    --local-engine="$MCSM_LOCAL_ENGINE_NAME" --local-engine-host="$MCSM_LOCAL_ENGINE_NAME")
  desc="patched engine $MCSM_LOCAL_ENGINE_NAME ($MCSM_LOCAL_ENGINE)"
fi

# The build mirror (as tools/toolchain/sync.sh): pure-Dart workspace members
# lose `resolution: workspace` so the app can path-depend on them.
work=${MCSM_SYNC_WORK:-$MCSM_DATA/work/mcsm-linux}
dirs=(packages/mcsm_chore packages/mcsm_runtime packages/mcsm_math packages/mcsm_lua
  packages/mcsm_lua_native packages/mcsm_flow packages/mcsm_game packages/mcsm_slice_scene
  packages/mcsm_audio packages/mcsm_audio_out packages/mcsm_enlighten packages/mcsm_look
  packages/mcsm_look_scene packages/mcsm_render packages/mcsm_particles packages/mcsm_paths apps/mcsm_shadow
  third_party/flutter_scene third_party/flutter_gpu apps/mcsm_player)
for d in "${dirs[@]}"; do
  [[ -d $repo/$d ]] || continue
  mkdir -p "$work/$d"
  rsync -a --delete --exclude build/ --exclude .dart_tool/ --exclude pubspec.lock \
    --exclude .flutter-plugins-dependencies --filter 'P flutter_scene_generated/**' \
    --exclude /linux/flutter/ephemeral/ --exclude /windows/flutter/ephemeral/ \
    --exclude /pubspec.yaml --filter 'P /pubspec.yaml' \
    "$repo/$d/" "$work/$d/"
  if [[ -f $repo/$d/pubspec.yaml ]]; then
    tmp=$(mktemp)
    sed '/^resolution: workspace$/d' "$repo/$d/pubspec.yaml" > "$tmp"
    if cmp -s "$tmp" "$work/$d/pubspec.yaml"; then rm "$tmp"; else mv "$tmp" "$work/$d/pubspec.yaml"; fi
  fi
done
app=$work/apps/mcsm_player
stamp=$app/.dart_tool/mcsm_pub_get.stamp
# The stamp holds the list of prismarine overrides (tools/toolchain/prismarine.sh
# link). A change of that list resolves again.
overrides=$(find "$work/packages" "$work/third_party" "$work/apps" -maxdepth 2 -name pubspec_overrides.yaml | sort)
if [[ ! -f $app/.dart_tool/package_config.json || ! -f $stamp || "overrides: $overrides" != "$(<"$stamp")" ||
      -n $(find "$work/packages" "$work/third_party" "$work/apps" -maxdepth 2 \( -name pubspec.yaml -o -name pubspec_overrides.yaml \) -newer "$stamp" -print -quit) ]]; then
  (cd "$app" && flutter pub get >&2)
  printf 'overrides: %s\n' "$overrides" > "$stamp"
fi

echo "mcsm: building on the $desc" >&2
(cd "$app" && flutter build linux --release "${engine_args[@]}" > "$work/build-linux.log" 2>&1) || {
  tail -40 "$work/build-linux.log" >&2
  exit 1
}
case $target in linux-arm64) cpu=arm64 ;; *) cpu=x64 ;; esac
bin=$app/build/linux/$cpu/release/bundle/mcsm_player
echo "mcsm: built $bin" >&2
((build_only)) && exit 0
exec "$bin" --slice="$MCSM_DATA/converted/s1/slices/ep101" \
  --routes="$repo/apps/mcsm_player/tool/routes" "${args[@]}"
