#!/bin/zsh
# d1_check.sh: the treehouse D1 reference for "unchanged" checks
# (docs/memory/status-sp3f.md "References").
#
#   d1_check.sh make <out dir> [<player binary>] [<source tree>]
#   d1_check.sh compare <reference dir> <new dir>
#
# make: the D1 capture (the treehouse slice's seed scene, 1/60 s frames,
# time() seed fixedTimeSeed, the footage's pick: a click on ui_dialog_mouse2
# 6.5167 s after the first choices, d1_pick.json) at the 22 acceptance times
# plus 10.53 and 40, with its events.jsonl and audio.wav, then the headless
# `route_bench seed --until=40 --fingerprint` of the same seed scene (no
# pick: the timed choice's default) from <source tree>'s mcsm_game. The
# player defaults to the toolchain mirror's release build (data/work/mcsm),
# the source tree to this script's repo. MCSM_D1_SLICE overrides the slice
# (default $MCSM_DATA/converted/s1/slices/adv_forestTreehouse; from a worktree
# export MCSM_DATA, which the worktree's .env doesn't set); a reference
# is only good for the slice it was made with, so `make` writes the slice's
# manifest hash to slice.txt.
# compare: byte compare of events.jsonl, audio.wav, fingerprint.txt and every
# frame; for frames that differ, the share of pixels that differ.
set -e
here=${0:A:h}
repo=${here:h:h:h}
source $repo/tools/toolchain/env.sh >/dev/null
data=${MCSM_DATA:-$repo/data}
slice=${MCSM_D1_SLICE:-$data/converted/s1/slices/adv_forestTreehouse}
# A worktree has no data/ of its own: export MCSM_DATA (the main checkout's data).
[[ -f $slice/manifest.json || $1 == compare ]] || { echo "d1_check: no slice at $slice (set MCSM_DATA or MCSM_D1_SLICE)"; exit 2; }
# Python with numpy and PIL for the pixel counts (the research scripts' anaconda).
py=${MCSM_PY:-/opt/anaconda3/bin/python}
[[ -x $py ]] || py=python3
times=1,2.5,4,5.5,7,8.5,10,10.53,11.5,13,14.5,16,17.5,19,21,26,29,33,37,40,43,48,53,60
case $1 in
  make)
    out=${2:?out dir}
    app=${3:-$repo/data/work/mcsm/apps/mcsm_player/build/macos/Build/Products/Release/mcsm_player.app/Contents/MacOS/mcsm_player}
    src=${4:-$repo}
    mkdir -p $out
    out=${out:A}
    $app --background=on --saves=off --slice=$slice --scene=adv_forestTreehouse \
      --input=$here/d1_pick.json --capture=$out --at=$times > $out/capture.log 2>&1 & pid=$!
    for i in $(seq 1 900); do kill -0 $pid 2>/dev/null || break; sleep 1; done
    if kill -0 $pid 2>/dev/null; then
      echo "d1_check: capture timed out"; kill $pid; sleep 1; kill -9 $pid 2>/dev/null; exit 124
    fi
    wait $pid
    shasum -a 256 $slice/manifest.json | cut -c1-16 > $out/slice.txt
    (cd $src/packages/mcsm_game && dart run tool/route_bench.dart seed --slice=$slice --until=40 \
      --fingerprint=$out/fingerprint.txt > $out/route_bench.log 2>&1)
    git -C $src rev-parse --short HEAD > $out/commit.txt 2>/dev/null || true
    echo "d1_check: reference in $out ($(ls $out | grep -c '^frame_') frames)"
    ;;
  compare)
    a=${2:?reference dir} b=${3:?new dir}
    [[ $(cat $a/slice.txt) == $(cat $b/slice.txt) ]] || echo "slice differs: $(cat $a/slice.txt) vs $(cat $b/slice.txt)"
    same=1
    for f in events.jsonl audio.wav fingerprint.txt; do
      if cmp -s $a/$f $b/$f; then echo "same     $f"; else echo "DIFFERS  $f"; same=0; fi
    done
    for f in $a/frame_*.png; do
      n=${f:t}
      if cmp -s $f $b/$n; then continue; fi
      same=0
      $py -I -c "
import sys, numpy as np
from PIL import Image
x = np.asarray(Image.open(sys.argv[1]).convert('RGB')).astype(int)
y = np.asarray(Image.open(sys.argv[2]).convert('RGB')).astype(int)
d = np.abs(x - y).max(axis=2)
print('DIFFERS  %s: %.3f %% of pixels, max %d' % (sys.argv[3], 100 * (d > 0).mean(), d.max()))
" $f $b/$n $n 2>/dev/null || echo "DIFFERS  $n"
    done
    (( same )) && echo "d1_check: identical" || { echo "d1_check: differs"; exit 1; }
    ;;
  *) echo "usage: d1_check.sh make <out> [<player>] [<source tree>] | compare <ref> <new>"; exit 2 ;;
esac
