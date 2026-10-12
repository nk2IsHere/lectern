"""Write dlog Lua snippets (from dlog_lua.py's TSV) as length-prefixed records for
compile_snippets.lua: '<kind> <nbytes>\n<text>'. Viscond texts get the engine's
'return ' prefix unless they already contain 'return ' (GameApp.exe 0x9e2ea0).
usage: python3 -I snippets_export.py <dlog_lua_snippets.tsv> <out.rec>"""
import sys, ast
src, out = sys.argv[1:3]
with open(out, "wb") as fo:
    for line in open(src, encoding="utf-8"):
        f = line.rstrip("\n").split("\t", 5)
        if len(f) < 6:
            continue
        kind, text = f[1], ast.literal_eval(f[5])
        if kind == "viscond":
            t = text.strip()
            if not t:
                continue
            if "return " not in t:
                text = "return " + t
        b = text.encode("utf-8")
        fo.write(f"{kind} {len(b)}\n".encode() + b)
