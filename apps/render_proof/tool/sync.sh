#!/bin/zsh
# Mirrors render_proof and the packages it path-depends on to the APFS toolchain
# image (tools/toolchain/sync.sh). Prints the app's work dir.
set -e
root=$(${0:A:h:h:h:h}/tools/toolchain/sync.sh packages/mcsm_paths packages/mcsm_math packages/mcsm_slice_scene tools/lint/analysis third_party/flutter_scene apps/render_proof)
echo $root/apps/render_proof
