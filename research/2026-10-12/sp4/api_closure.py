"""Transitive call closure over the Ep101 pseudo-decompiled scripts (pseudo.py
output), from a root set of script functions and Lua snippets, down to engine C
functions (names registered in GameApp.exe, from lua_bindings.tsv).

Resolution: a call to N resolves to a local function N of the same file, else a
global script function N (first file defining it), else an engine binding, else
"unknown". `Callback_X:Run` pulls in every handler registered anywhere with
`Callback_X:Add(h)`; `ThreadStart(f, ...)` / `ChorePlay...` style references to
script functions passed as values are followed when the argument names a
script function.

usage: python3 -I api_closure.py <pseudo_dir> <bindings.tsv> <roots.txt> [--dlog-lua lua.txt] [--json out.json]
       [--exclude <file regex>] [--callbacks Callback_A,Callback_B]   (only follow these :Run callbacks)
roots.txt lines: <File> <function>   (function as printed after '=== ', or 'main chunk')
--dlog-lua: a file with Lua snippets (one per line, \\n escaped) treated as roots.
Prints engine functions with the script functions that reach them. Names only.
Research aid (SP4 flow trace).
"""
import json, os, re, sys
from collections import defaultdict, deque

KEYWORDS = {"function", "if", "for", "not", "and", "or", "return", "local", "pairs", "ipairs",
            "goto", "string", "table", "math", "end", "then", "do", "while", "until", "else",
            "elseif", "in", "nil", "true", "false", "type", "tostring", "tonumber", "print",
            "next", "select", "unpack", "rawget", "rawset", "setmetatable", "getmetatable",
            "pcall", "error", "assert", "coroutine", "os", "io"}


def functions(path):
    cur, body, out = None, [], {}
    for ln in open(path, encoding="latin-1"):
        if ln.startswith("=== "):
            if cur:
                out[cur] = body
            m = re.match(r"=== (local )?([^(]+)\(", ln)
            cur = (m.group(2).strip(), bool(m.group(1))) if m else (ln.strip(), False)
            body = []
        elif cur:
            body.append(ln)
    if cur:
        out[cur] = body
    return out


def calls_in(text):
    text = re.sub(r'"[^"\n]*"', '""', text)
    names = set()
    for name in re.findall(r"(?<![\w.:])([A-Za-z_][A-Za-z0-9_]*)\s*\(", text):
        if name not in KEYWORDS:
            names.add(name)
    # function values passed as arguments (ThreadStart(f), Callback:Add(f), ...)
    for args in re.findall(r"\(([^()]*)\)", text):
        for a in re.split(r"\s*,\s*", args):
            if re.fullmatch(r"[A-Za-z_][A-Za-z0-9_]*", a or ""):
                names.add("&" + a)
    cbs = set(re.findall(r"(Callback_[A-Za-z0-9_]+):Run", text))
    return names, cbs


def main():
    pdir, bind_path, roots_path = sys.argv[1:4]
    dlog_lua = sys.argv[sys.argv.index("--dlog-lua") + 1] if "--dlog-lua" in sys.argv else None
    out_json = sys.argv[sys.argv.index("--json") + 1] if "--json" in sys.argv else None
    excl = re.compile(sys.argv[sys.argv.index("--exclude") + 1]) if "--exclude" in sys.argv else None
    cb_allow = set(sys.argv[sys.argv.index("--callbacks") + 1].split(",")) if "--callbacks" in sys.argv else None
    engine = {ln.split("\t")[0] for ln in open(bind_path) if "\t0x" in ln}
    files = {}
    for f in sorted(os.listdir(pdir)):
        if f.endswith(".pseudo.lua") and not (excl and excl.search(f)):
            files[f[:-len(".pseudo.lua")]] = functions(os.path.join(pdir, f))
    glob, local = {}, {}
    handlers = defaultdict(set)
    for fname, fns in files.items():
        for (name, is_local), body in fns.items():
            if is_local:
                local[(fname, name)] = body
            else:
                glob.setdefault(name, (fname, body))
            for cb, h in re.findall(r"(Callback_[A-Za-z0-9_]+):Add\(([A-Za-z_][A-Za-z0-9_]*)\)", "".join(body)):
                handlers[cb].add((fname, h))

    def resolve(fname, name):
        if (fname, name) in local:
            return ("local", fname, name)
        if name in glob:
            return ("global", glob[name][0], name)
        return None

    q = deque()
    seen = set()
    reach = defaultdict(set)  # engine fn -> script fns
    unknown = defaultdict(set)
    for ln in open(roots_path):
        ln = ln.split("#")[0].strip()
        if not ln:
            continue
        fname, fn = ln.split(None, 1)
        key = ("local", fname, fn) if (fname, fn) in local else ("global", fname, fn)
        q.append((key, "root"))
    snippets = []
    if dlog_lua:
        snippets = [s.replace("\\n", "\n") for s in open(dlog_lua).read().splitlines() if s.strip()]
    for i, s in enumerate(snippets):
        q.append((("snippet", "dlog", str(i)), "root"))
    cb_seen = set()
    while q:
        key, via = q.popleft()
        if key in seen:
            continue
        seen.add(key)
        kind, fname, name = key
        if kind == "snippet":
            text = snippets[int(name)]
            label = "dlog:%s" % name
        elif kind == "local":
            text = "".join(local.get((fname, name), []))
            label = "%s:%s" % (fname, name)
        else:
            body = files.get(fname, {}).get((name, False))
            if body is None and name in glob:
                fname, body = glob[name]
            text = "".join(body or [])
            label = "%s:%s" % (fname, name)
        names, cbs = calls_in(text)
        for n in names:
            ref = n.startswith("&")
            n = n.lstrip("&")
            r = resolve(fname if kind != "snippet" else "", n)
            if r:
                q.append((r, label))
            elif not ref:
                if n in engine:
                    reach[n].add(label)
                else:
                    unknown[n].add(label)
        for cb in cbs:
            if cb in cb_seen or (cb_allow is not None and cb not in cb_allow):
                continue
            cb_seen.add(cb)
            for (hf, h) in handlers.get(cb, ()):
                r = resolve(hf, h)
                if r:
                    q.append((r, cb))
    print("# script functions reached: %d; engine functions: %d; callbacks run: %d" % (
        len(seen), len(reach), len(cb_seen)))
    for n in sorted(reach):
        print("E\t%s\t%d\t%s" % (n, len(reach[n]), ";".join(sorted(reach[n]))[:300]))
    for n in sorted(unknown):
        print("?\t%s\t%d\t%s" % (n, len(unknown[n]), ";".join(sorted(unknown[n]))[:200]))
    if out_json:
        json.dump({"engine": {k: sorted(v) for k, v in reach.items()},
                   "unknown": {k: sorted(v) for k, v in unknown.items()},
                   "script": sorted("%s:%s:%s" % k for k in seen),
                   "callbacks": sorted(cb_seen)}, open(out_json, "w"), indent=1)


if __name__ == "__main__":
    main()
