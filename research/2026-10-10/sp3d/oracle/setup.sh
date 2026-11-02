#!/bin/zsh
# setup.sh: builds the SP3d audio oracle (dev only): a CrossOver bottle on the APFS
# toolchain image with 32-bit embeddable Python, the game's own FMOD 1.06.02 DLLs and
# the banks an event needs. Everything game-derived stays off-repo. Idempotent.
#   usage: setup.sh [bank…]   (default: Master Bank, its strings, 101, 101 Music, Common)
set -e
repo=${0:A:h:h:h:h:h}
cx=/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/bin
export CX_BOTTLE_PATH=${CX_BOTTLE_PATH:-/Volumes/mcsm-toolchain/bottles}
bottle=mcsm-fmod
root=$CX_BOTTLE_PATH/$bottle/drive_c/mcsm
cache=${MCSM_DATA:-$repo/data}/research/2026-10-10/sp3d/oracle
py=python-3.11.9-embed-win32.zip

[[ -d $CX_BOTTLE_PATH/$bottle ]] || $cx/cxbottle --bottle $bottle --create --template win10_64 \
  --description "mcsm FMOD 1.06 oracle (dev only)"
mkdir -p $root/banks $root/out $cache
[[ -f $cache/$py ]] || curl -sSfL -o $cache/$py https://www.python.org/ftp/python/3.11.9/$py
[[ -f $root/py/python.exe ]] || { mkdir -p $root/py && unzip -q -o $cache/$py -d $root/py; }
cp $repo/s1/fmod.dll $repo/s1/fmodstudio.dll $root/
cp ${0:A:h}/render_event.py $root/
banks=("$@")
(( $#banks )) || banks=("Master Bank.bank" "Master Bank.strings.bank" "101.bank" "101 Music.bank" "Common.bank")
for b in $banks; do
  [[ -f "$root/banks/$b" ]] || (cd $repo && dart run tools/mcsm/bin/mcsm.dart cat s1 "$b" > "$root/banks/$b")
done
echo "bottle $bottle ready at $root"
