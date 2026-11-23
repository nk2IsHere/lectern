#!/bin/zsh
# Mirrors mcsm_player and the packages it path-depends on to the APFS toolchain
# image (tools/toolchain/sync.sh). Prints the app's work dir.
# tools/lint/analysis holds the analysis options every package includes.
set -e
root=$(${0:A:h:h:h:h}/tools/toolchain/sync.sh packages/mcsm_chore packages/mcsm_runtime packages/mcsm_lua packages/mcsm_lua_native packages/mcsm_flow packages/mcsm_game packages/mcsm_slice_scene packages/mcsm_math packages/mcsm_audio packages/mcsm_audio_out packages/mcsm_enlighten packages/mcsm_look packages/mcsm_look_scene packages/mcsm_render packages/mcsm_particles packages/mcsm_paths apps/mcsm_shadow tools/lint/analysis third_party/flutter_scene third_party/flutter_gpu apps/mcsm_player)
app=$root/apps/mcsm_player
# flutter build re-resolves only when the app's own pubspec changes, so a path
# package's new dependency (mcsm_audio_out → prismarine_cargo) left a stale package
# config. Resolve when any mirrored pubspec or prismarine override
# (tools/toolchain/prismarine.sh link) is newer than the last resolve
# (a stamp of ours: pub leaves an unchanged package config untouched, and
# touching that file would make the build recompile). The stamp holds the
# list of overrides. An override that is gone resolves again too.
stamp=$app/.dart_tool/mcsm_pub_get.stamp
overrides=$(find $root/packages $root/third_party $app -maxdepth 2 -name pubspec_overrides.yaml | sort)
if [[ ! -f $app/.dart_tool/package_config.json || ! -f $stamp || "overrides: $overrides" != "$(<$stamp)" ||
      -n $(find $root/packages $root/third_party $app -maxdepth 2 \( -name pubspec.yaml -o -name pubspec_overrides.yaml \) -newer $stamp -print -quit) ]]; then
  (cd $app && flutter pub get >&2)
  print -r -- "overrides: $overrides" > $stamp
fi
echo $app
