#!/bin/zsh
# pigshadow_variants.sh <out-root> [at] [size]: captures D1 at runtime <at> s (default 47) with the
# research build of mcsm_player on the toolchain image (/Volumes/mcsm-toolchain/research-sp3g: a
# copy of the work mirror whose TtShadows reads MCSM_SHX_* experiment switches; repo code untouched).
# Variants: base (as shipped), nomirror (no x mirror in the light NDC: light-facing faces drawn),
# nomirror_b0 (and bias 0), base_b0, nomirror_flip (and the light's travel sign flipped).
set -e
out=${1:?out root}; at=${2:-47}; size=${3:-2560x1440}
bin=/Volumes/mcsm-toolchain/research-sp3g/mcsm/apps/mcsm_player/build/macos/Build/Products/Release/mcsm_player.app/Contents/MacOS/mcsm_player
slice=/Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse
run() { local name=$1; shift
  mkdir -p $out/$name
  env "$@" MCSM_SHX_DUMP=$out/$name/dump $bin --slice=$slice --capture=$out/$name --at=$at --size=$size --audio=off > $out/$name/log.txt 2>&1 || echo "$name failed"
  echo "$name done"; }
run base MCSM_SHX_MIRROR=1
run nomirror MCSM_SHX_MIRROR=0
run nomirror_b0 MCSM_SHX_MIRROR=0 MCSM_SHX_BIAS=0
run base_b0 MCSM_SHX_MIRROR=1 MCSM_SHX_BIAS=0
run nomirror_flip MCSM_SHX_MIRROR=0 MCSM_SHX_TRAVEL=flip
