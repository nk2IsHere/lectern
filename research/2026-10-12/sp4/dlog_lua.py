"""Census of Lua text embedded in S1 dialogs (typed-JSON mirror from `mcsm json`).
Collects DlgNodeScript.mScriptText and every non-empty mScriptVisCond, parses them
with luasrc.py and classifies their shapes. Also lists any other string field that
looks like Lua (identifier followed by '(').

usage: python3 -I dlog_lua.py <json/dlog dir> <out dir>
Writes <out>/dlog_lua_summary.json and <out>/dlog_lua_snippets.tsv (game-derived: off-repo).
"""
import sys, os, json, re
from collections import Counter, defaultdict

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import luasrc as LS

LIT = {"string", "number", "bool", "nil"}
BLOCKING = {"Yield", "Sleep", "Wait", "WaitForNextFrame", "WaitForCallbacks", "ChorePlayAndWait",
            "ControllerWait", "DlgWait", "DialogWait", "PathAgentToAndWait", "PathAgentWait",
            "RenderDelay", "SoundPlayAndWait", "VoicePlayAndWait", "DlgRunAndWait", "WaitForChore"}
LUAISH = re.compile(r"[A-Za-z_][A-Za-z0-9_.:]*\s*\(")


def callee_name(e):
    if e[0] == "name":
        return e[1]
    if e[0] == "index" and e[1][0] == "name" and e[2][0] == "string":
        return e[1][1] + "." + e[2][1].strip('"')
    return "<expr>"


def collect(o, dlog, out, other, ctx=None):
    if isinstance(o, dict):
        t = o.get("$type", ctx)
        for k, v in o.items():
            if k == "mScriptText" and isinstance(v, str):
                out.append((dlog, "script", t, v, o.get("mbBlocking"), o.get("mbExecuteOnInstanceRetire")))
            elif k == "mScriptVisCond" and isinstance(v, str):
                if v.strip():
                    out.append((dlog, "viscond", ctx or t, v, None, None))
            elif isinstance(v, str):
                if LUAISH.search(v) and k not in ("$type", "$file") and not v.endswith((".chore", ".dlog")):
                    other[(k, t)].append(v[:120])
            else:
                collect(v, dlog, out, other, t if t and t.startswith("Dlg") else ctx)
    elif isinstance(o, list):
        for x in o:
            collect(x, dlog, out, other, ctx)


def classify_script(ast):
    stmts = ast[1]
    kinds = Counter(s[0] for s in stmts)
    nodes = list(LS.walk(ast))
    feats = set()
    for n in nodes:
        if n[0] in ("if", "while", "repeat", "fornum", "forin", "goto", "label", "break"):
            feats.add("control:" + n[0])
        if n[0] in ("function", "funcstat", "localfunc"):
            feats.add("function_def")
        if n[0] == "local":
            feats.add("local")
        if n[0] == "assign":
            feats.add("assign")
        if n[0] == "return":
            feats.add("return")
        if n[0] == "method":
            feats.add("method_call")
        if n[0] == "table":
            feats.add("table_ctor")
        if n[0] == "binop":
            feats.add("binop:" + n[1])
        if n[0] == "unop":
            feats.add("unop:" + n[1])
        if n[0] == "vararg":
            feats.add("vararg")
    calls = [n for n in nodes if n[0] in ("call", "method")]
    names = [callee_name(c[1]) if c[0] == "call" else "<method>:" + c[2] for c in calls]
    if not stmts:
        shape = "empty"
    elif all(s[0] == "callstat" for s in stmts):
        lit = all(all(a[0] in LIT or (a[0] == "unop" and a[1] == "-" and a[2][0] == "number") for a in s[1][2])
                  for s in stmts if s[1][0] == "call")
        if len(stmts) == 1:
            shape = "one_call_literal_args" if lit else "one_call_expr_args"
        else:
            shape = "calls_only_literal_args" if lit else "calls_only_expr_args"
    else:
        shape = "statements:" + "+".join(sorted(kinds))
    return shape, feats, names


def classify_expr(e):
    if e[0] == "call":
        return "call"
    if e[0] == "unop" and e[1] == "not" and e[2][0] == "call":
        return "not_call"
    if e[0] == "binop" and e[1] in ("==", "~=", "<", ">", "<=", ">=") and e[2][0] == "call":
        return "call_compare_literal" if e[3][0] in LIT else "call_compare_expr"
    if e[0] == "binop" and e[1] in ("and", "or"):
        return "and_or"
    if e[0] in ("name", "index"):
        return "variable"
    if e[0] in LIT:
        return "literal"
    return "other:" + e[0]


def main():
    src, outdir = sys.argv[1:3]
    rows = []
    other = defaultdict(list)
    files = sorted(f for f in os.listdir(src) if f.endswith(".json"))
    for f in files:
        d = json.load(open(os.path.join(src, f)))
        collect(d, f[:-5], rows, other)
    summ = {"dlogs": len(files), "snippets": len(rows)}
    by_kind = Counter(r[1] for r in rows)
    summ["by_field"] = dict(by_kind)
    summ["dlogs_with_lua"] = len({r[0] for r in rows})
    distinct = defaultdict(set)
    shapes = Counter()
    vshapes = Counter()
    feats = Counter()
    callees = Counter()
    callees_v = Counter()
    parse_fail = []
    blocking_flag = Counter()
    script_calls_blocking = Counter()
    stmt_counts = Counter()
    lines_out = []
    for dlog, kind, t, text, blocking, retire in rows:
        distinct[kind].add(text.strip())
        if kind == "script":
            blocking_flag[(blocking, retire)] += 1
            try:
                ast = LS.parse(text)
            except LS.LuaSyntaxError as e:
                parse_fail.append((dlog, kind, text[:200], str(e)))
                shapes["PARSE_FAIL"] += 1
                continue
            shape, fs, names = classify_script(ast)
            shapes[shape] += 1
            stmt_counts[len(ast[1])] += 1
            for x in fs:
                feats[x] += 1
            for n in names:
                callees[n] += 1
            if any(n in BLOCKING for n in names):
                script_calls_blocking[bool(blocking)] += 1
            lines_out.append(f"{dlog}\tscript\t{t}\t{blocking}\t{shape}\t{text!r}")
        else:
            try:
                e = LS.parse_expr(text)
                sh = classify_expr(e)
                for n in LS.walk(e):
                    if n[0] == "call":
                        callees_v[callee_name(n[1])] += 1
            except LS.LuaSyntaxError as ex:
                # maybe a statement block (e.g. 'return x')
                try:
                    LS.parse(text)
                    sh = "statement_block"
                except LS.LuaSyntaxError:
                    parse_fail.append((dlog, kind, text[:200], str(ex)))
                    sh = "PARSE_FAIL"
            vshapes[sh] += 1
            lines_out.append(f"{dlog}\tviscond\t{t}\t\t{sh}\t{text!r}")
    summ["distinct_texts"] = {k: len(v) for k, v in distinct.items()}
    summ["script_shapes"] = dict(shapes.most_common())
    summ["script_statement_counts"] = dict(sorted(stmt_counts.items()))
    summ["script_features"] = dict(feats.most_common())
    summ["script_blocking_retire_flags"] = {f"blocking={a},retire={b}": v for (a, b), v in blocking_flag.items()}
    summ["scripts_calling_blocking_fn_by_blocking_flag"] = {str(k): v for k, v in script_calls_blocking.items()}
    summ["script_callees"] = dict(callees.most_common())
    summ["viscond_shapes"] = dict(vshapes.most_common())
    summ["viscond_callees"] = dict(callees_v.most_common())
    summ["parse_failures"] = parse_fail
    summ["other_luaish_fields"] = {f"{k}@{t}": {"count": len(v), "samples": v[:5]} for (k, t), v in other.items()}
    json.dump(summ, open(os.path.join(outdir, "dlog_lua_summary.json"), "w"), indent=1)
    with open(os.path.join(outdir, "dlog_lua_snippets.tsv"), "w") as fo:
        fo.write("\n".join(lines_out) + "\n")
    print(json.dumps({k: summ[k] for k in ("dlogs", "snippets", "by_field", "dlogs_with_lua", "distinct_texts",
                                           "script_shapes", "viscond_shapes")}, indent=1))
    print("parse failures:", len(parse_fail))


if __name__ == "__main__":
    main()
