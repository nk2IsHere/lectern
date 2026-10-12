#!/bin/sh
# Build the research-only reference oracle: PUC-Rio Lua 5.2.3 configured like GameApp.exe
# (lua_Number = float, LUA_NUMBER_FMT "%.14g", lua_str2number = strtod) and reading/writing
# the exe's 32-bit chunk layout (size_t = 4 in the header and in string lengths).
# Not product code and not vendored: the Lua sources come from a local copy given as $1
# (stock 5.2.3 `src/` directory). Output binaries go to $2 (use a scratch directory).
#
# usage: sh build_ref_lua.sh <lua-5.2.3/src> <outdir>
# Verified 2026-10-12: loads all 1,574 shipped chunks (S1 1,021 + S2 553 copies) and
# re-dumps every one byte-identically (redump.lua).
set -eu
SRC=$1
OUT=$2
mkdir -p "$OUT/src"
cp "$SRC"/*.c "$SRC"/*.h "$OUT/src/"
cd "$OUT/src"
python3 -I - <<'EOF'
import re
def sub(path, pairs):
    s = open(path).read()
    for pat, rep in pairs:
        if re.search(pat, s, flags=re.M):
            s = re.sub(pat, lambda m: rep, s, count=1, flags=re.M)
        else:
            raise SystemExit(f"{path}: pattern not found: {pat}")
    open(path, "w").write(s)
sub("luaconf.h", [
    (r"^#define LUA_NUMBER\t(double|float)[ \t]*$", "#define LUA_NUMBER\tfloat"),
    (r"^#define LUA_NUMBER_SCAN\t+\"%l?f\"[ \t]*$", "#define LUA_NUMBER_SCAN\t\t\"%f\""),
    (r"^#define LUA_NUMBER_FMT\t+\"[^\"]*\"[ \t]*$", "#define LUA_NUMBER_FMT\t\t\"%.14g\""),
    (r"^#define lua_str2number\(s,p\).*$", "#define lua_str2number(s,p)\tstrtod((s), (p))"),
])
sub("lundump.c", [
    (r"^ size_t size;\n LoadVar\(S,size\);", " unsigned int size; /* 32-bit size_t chunk format */\n LoadVar(S,size);"),
    (r"\*h\+\+=cast_byte\(sizeof\(size_t\)\);", "*h++=cast_byte(4); /* chunks from the 32-bit exe */"),
])
sub("ldump.c", [
    (r"^  size_t size=0;", "  unsigned int size=0;"),
    (r"^  size_t size=s->tsv.len\+1;", "  unsigned int size=(unsigned int)(s->tsv.len+1);"),
])
EOF
CORE="lapi.c lcode.c lctype.c ldebug.c ldo.c ldump.c lfunc.c lgc.c llex.c lmem.c lobject.c lopcodes.c lparser.c lstate.c lstring.c ltable.c ltm.c lundump.c lvm.c lzio.c lauxlib.c lbaselib.c lbitlib.c lcorolib.c ldblib.c liolib.c lmathlib.c loslib.c lstrlib.c ltablib.c loadlib.c linit.c"
# shellcheck disable=SC2086
cc -O2 -DLUA_COMPAT_ALL -DLUA_USE_POSIX -DLUA_USE_DLOPEN -w -o "$OUT/lua52f" lua.c $CORE -lm
# shellcheck disable=SC2086
cc -O2 -DLUA_COMPAT_ALL -DLUA_USE_POSIX -DLUA_USE_DLOPEN -w -o "$OUT/luac52f" luac.c $CORE -lm
echo 'print(_VERSION, tostring(0.1), 367345665)' | "$OUT/lua52f" -
