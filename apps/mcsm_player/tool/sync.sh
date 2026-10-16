#!/bin/zsh
# Mirrors mcsm_player and the packages it path-depends on to the APFS toolchain
# image (tools/toolchain/sync.sh). Prints the app's work dir.
set -e
root=$(${0:A:h:h:h:h}/tools/toolchain/sync.sh packages/mcsm_chore packages/mcsm_runtime packages/mcsm_lua packages/mcsm_lua_native packages/mcsm_flow packages/mcsm_game packages/mcsm_slice_scene packages/mcsm_audio packages/mcsm_audio_out packages/mcsm_cargo packages/mcsm_look packages/mcsm_look_scene packages/mcsm_particles packages/mcsm_jobs packages/mcsm_paths third_party/flutter_scene apps/mcsm_player)
echo $root/apps/mcsm_player
