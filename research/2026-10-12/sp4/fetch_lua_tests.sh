#!/bin/sh
# Fetch the stock PUC-Rio Lua 5.2.2 test suite beside the reference oracle, where
# mcsm_lua's native/large_corpus_test reads it (lua-5.2.2-tests/), checked against the
# checksums of the copy the test was first run on. Not vendored in the repo.
#
# usage: sh fetch_lua_tests.sh [destdir]   (default $MCSM_DATA/tools/lua52f, else data/tools/lua52f)
set -eu
DEST=${1:-${MCSM_DATA:-data}/tools/lua52f}
mkdir -p "$DEST"
cd "$DEST"
[ -f lua-5.2.2-tests.tar.gz ] || curl -fsSL https://www.lua.org/tests/lua-5.2.2-tests.tar.gz -o lua-5.2.2-tests.tar.gz
[ "$(md5 -q lua-5.2.2-tests.tar.gz)" = a3dabd30e5a364c87191b0c1e6f64178 ] || { echo "md5 mismatch" >&2; exit 1; }
[ "$(shasum -a 1 lua-5.2.2-tests.tar.gz | cut -d' ' -f1)" = 89abce5ab3080783dec9785c8fe5da6d4896de05 ] || { echo "sha1 mismatch" >&2; exit 1; }
tar xzf lua-5.2.2-tests.tar.gz
ls "$DEST/lua-5.2.2-tests/all.lua"
