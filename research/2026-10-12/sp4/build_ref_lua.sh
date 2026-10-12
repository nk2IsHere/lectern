#!/bin/sh
# Build the research-only reference oracle: PUC-Rio Lua 5.2.3 configured like GameApp.exe
# (lua_Number = float, LUA_NUMBER_FMT "%.14g", lua_str2number = strtod) and reading/writing
# the exe's 32-bit chunk layout (size_t = 4 in the header and in string lengths).
# Like the exe it is built without LUA_COMPAT_ALL (the exe's library tables have no compat
# functions) and with LUA_NUMBER_FLOAT instead of LUA_NUMBER_DOUBLE (the exe truncates float->int
# and hashes number keys with frexp: no IEEE754 trick), and its string-hash seed is fixed at 0 so that `pairs` order is reproducible:
# the mcsm_lua differential tests use the same seed (docs/formats/lua-runtime.md).
# Not product code and not vendored: the Lua sources come from a local stock copy given as $1
# (fetch_lua_src.sh puts one on the drive). Output binaries go to $2.
#
# usage: sh build_ref_lua.sh [lua-5.2.3/src] [outdir]
#   defaults: /Volumes/external/mcsm-data/reference/lua-5.2.3/src, /Volumes/external/mcsm-data/tools/lua52f
# Verified 2026-10-12: loads all 1,574 shipped chunks (S1 1,021 + S2 553 copies) and
# re-dumps every one byte-identically (redump.lua).
set -eu
SRC=${1:-/Volumes/external/mcsm-data/reference/lua-5.2.3/src}
OUT=${2:-/Volumes/external/mcsm-data/tools/lua52f}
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
    # LUA_NUMBER_FLOAT instead of LUA_NUMBER_DOUBLE: like the exe, no IEEE754/MSASM conversion
    # tricks (float->int truncates, luai_hashnum is the frexp version, unsigned via floor).
    (r"^#define LUA_NUMBER_DOUBLE[ \t]*$", "#define LUA_NUMBER_FLOAT"),
    (r"^#define LUA_NUMBER\t(double|float)[ \t]*$", "#define LUA_NUMBER\tfloat"),
    (r"^#define LUA_NUMBER_SCAN\t+\"%l?f\"[ \t]*$", "#define LUA_NUMBER_SCAN\t\t\"%f\""),
    # float->int like the exe's _ftol2 (out of range -> INT_MIN), not C's undefined
    # behaviour (arm64 saturates, which makes luac's constant dedup address-dependent).
    (r"^#define LUA_NUMBER_FMT\t+\"[^\"]*\"[ \t]*$", "#define LUA_NUMBER_FMT\t\t\"%.14g\"\n#define lua_number2int(i,n) ((i) = ((n) >= (lua_Number)INT_MIN && (n) < -(lua_Number)INT_MIN) ? (int)(n) : INT_MIN)\n#define lua_number2integer(i,n) lua_number2int(i,n)"),
    # lua_Integer is the exe's 32-bit ptrdiff_t (luaL_checkint/checkinteger, lua_tointeger).
    (r"^#define LUA_INTEGER\tptrdiff_t[ \t]*$", "#define LUA_INTEGER\tint"),
    # luai_nummod as the exe's x87 code at 53-bit precision (D3D9 device created with
    # D3DCREATE_FPU_PRESERVE): a/b in double, floor stored as float, the rest in double.
    (r"^#define luai_nummod\(L,a,b\).*$", "#define luai_nummod(L,a,b)\t((lua_Number)((double)(a) - (double)(lua_Number)l_mathop(floor)((double)(a)/(double)(b))*(double)(b)))"),
    (r"^#define lua_str2number\(s,p\).*$", "#define lua_str2number(s,p)\tstrtod((s), (p))"),
])
sub("lundump.c", [
    (r"^ size_t size;\n LoadVar\(S,size\);", " unsigned int size; /* 32-bit size_t chunk format */\n LoadVar(S,size);"),
    (r"\*h\+\+=cast_byte\(sizeof\(size_t\)\);", "*h++=cast_byte(4); /* chunks from the 32-bit exe */"),
])
# tonumber(s, base) accumulates like the exe's x87 code (0xa26f01: fild/fmul/fiadd/fstp
# dword at 53-bit precision): one rounding to float per digit, not two.
sub("lbaselib.c", [
    (r"n = n \* \(lua_Number\)base \+ \(lua_Number\)digit;", "n = (lua_Number)((double)n * (double)base + (double)digit);"),
])
sub("lstate.c", [
    (r"^  g->seed = makeseed\(L\);", "  g->seed = 0;  /* fixed hash seed: mcsm differential tests */"),
])
sub("ldump.c", [
    (r"^  size_t size=0;", "  unsigned int size=0;"),
    (r"^  size_t size=s->tsv.len\+1;", "  unsigned int size=(unsigned int)(s->tsv.len+1);"),
])
EOF
CORE="lapi.c lcode.c lctype.c ldebug.c ldo.c ldump.c lfunc.c lgc.c llex.c lmem.c lobject.c lopcodes.c lparser.c lstate.c lstring.c ltable.c ltm.c lundump.c lvm.c lzio.c lauxlib.c lbaselib.c lbitlib.c lcorolib.c ldblib.c liolib.c lmathlib.c loslib.c lstrlib.c ltablib.c loadlib.c linit.c"
# shellcheck disable=SC2086
cc -O2 -ffp-contract=off -DLUA_USE_POSIX -DLUA_USE_DLOPEN -w -o "$OUT/lua52f" lua.c $CORE -lm
# shellcheck disable=SC2086
cc -O2 -ffp-contract=off -DLUA_USE_POSIX -DLUA_USE_DLOPEN -w -o "$OUT/luac52f" luac.c $CORE -lm
echo 'print(_VERSION, tostring(0.1), 367345665)' | "$OUT/lua52f" -
