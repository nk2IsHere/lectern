"""Build the engine-API estimate from scan_<season>.json.

usage: python3 -I build_api.py <research-narrative dir> <s1 exe> <s2 exe> <frostbone repo> <telltale-editor repo>
Outputs (lua-analysis/):
  engine_api_union.csv / .json   one row per name with per-season category, counts, exe match, docs
  engine_api_top60.csv           call-site frequency top 60
  engine_api_groups.csv          group counts
  script_modules.csv             script-defined globals per file/set
  foresttreehouse_closure.json   direct + transitive API used by ForestTreehouse.lua
  summary.json                   all headline counts
"""
import sys, os, json, csv, re
from collections import Counter, defaultdict

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import exe_strings as X
from aggregate import STDLIB, COMPAT51, group_of  # noqa: E402  (shared definitions)

ROOT, EXE1, EXE2, FROST, LUCAS = sys.argv[1:6]
ALL = len(sys.argv) > 6 and sys.argv[6] == "all"
AN = os.path.join(ROOT, "lua-analysis")
IN_SFX = "_all" if ALL else ""
OUT_DIR = os.path.join(AN, "allcopies") if ALL else AN
os.makedirs(OUT_DIR, exist_ok=True)
FT_FILE = "archive:MCSM_pc_Minecraft101_data.ttarch2/ForestTreehouse.lua" if ALL else "archive:ForestTreehouse.lua"
SEASONS = ("s1", "s2")


def is_ancestor(a, b):
    return b == a or b.startswith(a + "/")


def load_docs():
    frost = {}
    for i, ln in enumerate(open(os.path.join(FROST, "LuaFunctions.txt"), encoding="utf-8", errors="replace"), 1):
        m = re.match(r"^\[([A-Za-z_][A-Za-z0-9_]*)\]\s*$", ln)
        if m:
            frost.setdefault(m.group(1), i)
    lucas_engine, lucas_all = {}, {}
    src = os.path.join(LUCAS, "TelltaleEditor", "Source")
    for dp, _, fns in os.walk(src):
        for fn in fns:
            if not fn.endswith((".cpp", ".hpp", ".h")):
                continue
            p = os.path.join(dp, fn)
            rel = os.path.relpath(p, LUCAS)
            for i, ln in enumerate(open(p, encoding="utf-8", errors="replace"), 1):
                for m in re.finditer(r'PUSH_FUNC\(\s*\w+\s*,\s*"([^"]+)"', ln):
                    lucas_all.setdefault(m.group(1), f"{rel}#L{i}")
                    if fn == "EngineLuaAPI.cpp":
                        lucas_engine.setdefault(m.group(1), f"{rel}#L{i}")
    return frost, lucas_engine, lucas_all


def season_model(s, scan, exe):
    data, runs = exe
    reads, calls, files_r = Counter(), Counter(), defaultdict(set)
    script_reads = Counter()
    sdef_files, edef = defaultdict(set), set()
    for fname, d in scan.items():
        kind = fname.split(":", 1)[0]
        for n, c in d["reads"].items():
            reads[n] += c
            files_r[n].add(fname)
            if kind != "exe":
                script_reads[n] += c
        for n, c in d["calls"].items():
            calls[n] += c
        for n in d["writes"]:
            (edef.add(n) if kind == "exe" else sdef_files[n].add(fname))
    cat = {}
    exe_cl = {}
    for n in set(reads) | set(sdef_files) | edef:
        exe_cl[n] = X.classify(n, data, runs) or "absent"
    for n in reads:
        if n in STDLIB or n in COMPAT51:
            cat[n] = "stdlib"
        elif n in edef:
            cat[n] = "engine_lua_embedded"
        elif n not in sdef_files:
            confirmed = exe_cl[n] in ("exact", "nulbounded")
            if calls[n] > 0:
                cat[n] = "engine_c_confirmed" if confirmed else "unconfirmed_function"
            else:
                cat[n] = "value_exe_match" if confirmed else "unresolved_value"
    # script-defined names that are also exe strings: wrapped engine fns / engine->script hooks
    for n, fs in sdef_files.items():
        if n in STDLIB or exe_cl[n] not in ("exact", "nulbounded") or len(n) < 4:
            continue
        wrapped = False
        for f in fs:
            d = scan[f]
            ws = [(fid, line) for fid, nm, line, k in d["write_sites"] if nm == n]
            rs = [(fid, line) for fid, nm, line in d["read_sites"] if nm == n]
            for rf, rl in rs:
                for wf, wl in ws:
                    if is_ancestor(rf, wf) and rl is not None and wl is not None and rl <= wl:
                        wrapped = True
        if wrapped:
            cat[n] = "engine_c_wrapped"
        elif script_reads[n] == 0:
            kinds = set()
            for f in fs:
                kinds |= set(scan[f]["write_kinds"].get(n, []))
            if "function" in kinds:
                cat[n] = "engine_hook_candidate"
    return dict(reads=reads, calls=calls, files_r=files_r, sdef_files=sdef_files, edef=edef,
                cat=cat, exe_cl=exe_cl, script_reads=script_reads)


ENGINE_CATS = ("engine_c_confirmed", "engine_c_wrapped", "engine_lua_embedded", "unconfirmed_function")
CONFIRMED = ("engine_c_confirmed", "engine_c_wrapped")


def closure(scan, model, start_file, method_heuristic=False):
    """Transitive engine-API use starting from every function of start_file."""
    # index definitions: name -> [(file, fid)]
    defs = defaultdict(list)
    local_refs = defaultdict(set)
    self_keys = defaultdict(set)
    per_fid_reads = defaultdict(set)
    per_fid_fields = defaultdict(set)
    fids_of = defaultdict(list)
    for f, d in scan.items():
        if f.startswith("exe:"):
            continue
        for name, pids in d["func_defs"].items():
            for pid in pids:
                if pid != "src":
                    defs[name].append((f, pid))
        for fid, name, line in d["read_sites"]:
            per_fid_reads[(f, fid)].add(name)
        for fid, q in d.get("field_read_sites", []):
            per_fid_fields[(f, fid)].add(q)
        fids_of[f] = list(d.get("func_lines", {}).keys())
        for fid, tgt in d.get("local_fn_refs", []):
            local_refs[(f, fid)].add(tgt)
        for fid, key in d.get("self_sites", []):
            self_keys[(f, fid)].add(key)
    by_suffix = defaultdict(list)
    for name, lst in defs.items():
        if "." in name and name.split(".")[0] not in STDLIB:
            by_suffix[name.rsplit(".", 1)[1]].append(name)
    seen = set()
    api = {}
    visited_defs = {}
    frontier = [(start_file, fid) for fid in fids_of[start_file]]
    depth = 0
    multi = set()
    while frontier:
        nxt = []
        for f, fid in frontier:
            if (f, fid) in seen:
                continue
            seen.add((f, fid))
            # descendants are included (closures created here may run)
            for sub in fids_of[f]:
                if sub != fid and sub.startswith(fid + "/") and (f, sub) not in seen:
                    nxt.append((f, sub))
            for tgt in local_refs[(f, fid)]:
                if (f, tgt) not in seen:
                    nxt.append((f, tgt))
            names = per_fid_reads[(f, fid)] | per_fid_fields[(f, fid)]
            if method_heuristic:
                for k in self_keys[(f, fid)]:
                    cands = by_suffix.get(k, [])
                    if len(cands) == 1:
                        names = names | {cands[0]}
            for n in names:
                c = model["cat"].get(n)
                if c in ENGINE_CATS:
                    api.setdefault(n, (depth, c, f.split(":", 1)[1]))
                if n in defs:
                    if len({df for df, _ in defs[n]}) > 1:
                        multi.add(n)
                    visited_defs.setdefault(n, sorted({df.split(":", 1)[1] for df, _ in defs[n]}))
                    for df, dp in defs[n]:
                        if (df, dp) not in seen:
                            nxt.append((df, dp))
        frontier = nxt
        depth += 1
    return api, visited_defs, multi, len(seen)


def main():
    frost, lucas_engine, lucas_all = load_docs()
    exes = {"s1": X.load(EXE1), "s2": X.load(EXE2)}
    scans = {s: json.load(open(os.path.join(AN, f"scan_{s}{IN_SFX}.json"))) for s in SEASONS}
    models = {s: season_model(s, scans[s], exes[s]) for s in SEASONS}
    summary = {"seasons": {}}
    allnames = set()
    for s in SEASONS:
        allnames |= set(models[s]["cat"])
    rows = []
    for n in sorted(allnames):
        r = {"name": n, "group": group_of(n)}
        for s in SEASONS:
            m = models[s]
            r[f"cat_{s}"] = m["cat"].get(n, "")
            r[f"calls_{s}"] = m["calls"].get(n, 0)
            r[f"reads_{s}"] = m["reads"].get(n, 0)
            r[f"files_{s}"] = len(m["files_r"].get(n, ()))
            r[f"exe_{s}"] = m["exe_cl"].get(n, X.classify(n, *exes[s]) or "absent")
        r["frostbone25_doc_line"] = frost.get(n, "")
        r["telltale_editor_EngineLuaAPI"] = lucas_engine.get(n, "")
        r["telltale_editor_any_PUSH_FUNC"] = lucas_all.get(n, "")
        rows.append(r)

    def ucat(r):
        cs = [r["cat_s1"], r["cat_s2"]]
        for c in ("engine_c_confirmed", "engine_c_wrapped", "engine_lua_embedded", "unconfirmed_function",
                  "engine_hook_candidate", "value_exe_match", "unresolved_value", "stdlib"):
            if c in cs:
                return c
        return ""
    for r in rows:
        r["cat_union"] = ucat(r)
    fields = list(rows[0].keys())
    with open(os.path.join(OUT_DIR, "engine_api_union.csv"), "w", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=fields)
        w.writeheader()
        w.writerows(sorted(rows, key=lambda r: (r["cat_union"], -(r["calls_s1"] + r["calls_s2"]), r["name"])))
    json.dump(rows, open(os.path.join(OUT_DIR, "engine_api_union.json"), "w"), indent=1)

    # counts
    for s in SEASONS:
        c = Counter(models[s]["cat"].values())
        names = {k: sorted(n for n, v in models[s]["cat"].items() if v == k) for k in c}
        conf = [n for n in names.get("engine_c_confirmed", []) + names.get("engine_c_wrapped", [])]
        summary["seasons"][s] = {
            "files_scanned": Counter(f.split(":", 1)[0] for f in scans[s]),
            "functions_parsed": sum(d.get("nfuncs", 0) for d in scans[s].values()),
            "distinct_global_names_read": len(models[s]["reads"]),
            "distinct_globals_defined_by_scripts": len(models[s]["sdef_files"]),
            "distinct_globals_defined_by_exe_embedded_lua": len(models[s]["edef"]),
            "category_counts": dict(c),
            "engine_api_confirmed_c": len(conf),
            "engine_api_total_incl_embedded_lua_and_unconfirmed": sum(c.get(k, 0) for k in ENGINE_CATS),
            "wrapped": names.get("engine_c_wrapped", []),
            "engine_lua_embedded": names.get("engine_lua_embedded", []),
            "engine_hook_candidates": names.get("engine_hook_candidate", []),
            "value_exe_match": names.get("value_exe_match", []),
            "unresolved_values": names.get("unresolved_value", []),
            "stdlib_used": names.get("stdlib", []),
        }
    uc = Counter(r["cat_union"] for r in rows)
    summary["union_category_counts"] = dict(uc)
    union_conf = [r for r in rows if r["cat_union"] in CONFIRMED]
    union_eng = [r for r in rows if r["cat_union"] in ENGINE_CATS]
    s1c = {r["name"] for r in rows if r["cat_s1"] in CONFIRMED}
    s2c = {r["name"] for r in rows if r["cat_s2"] in CONFIRMED}
    summary["confirmed_c"] = {"s1": len(s1c), "s2": len(s2c), "union": len(s1c | s2c),
                              "intersection": len(s1c & s2c), "s1_only": len(s1c - s2c), "s2_only": len(s2c - s1c)}
    s1e = {r["name"] for r in rows if r["cat_s1"] in ENGINE_CATS}
    s2e = {r["name"] for r in rows if r["cat_s2"] in ENGINE_CATS}
    summary["engine_all"] = {"s1": len(s1e), "s2": len(s2e), "union": len(s1e | s2e)}
    summary["docs"] = {
        "frostbone25_names": len(frost), "telltale_editor_EngineLuaAPI_names": len(lucas_engine),
        "telltale_editor_all_PUSH_FUNC_names": len(lucas_all),
        "confirmed_union_in_frostbone25": sum(1 for r in union_conf if r["frostbone25_doc_line"]),
        "confirmed_union_in_EngineLuaAPI": sum(1 for r in union_conf if r["telltale_editor_EngineLuaAPI"]),
        "confirmed_union_in_any_PUSH_FUNC": sum(1 for r in union_conf if r["telltale_editor_any_PUSH_FUNC"]),
        "unconfirmed_union_in_frostbone25": sum(1 for r in rows if r["cat_union"] == "unconfirmed_function" and r["frostbone25_doc_line"]),
        "embedded_lua_in_frostbone25": sum(1 for r in rows if r["cat_union"] == "engine_lua_embedded" and r["frostbone25_doc_line"]),
    }

    # top 60 by call sites over engine categories
    top = sorted(union_eng, key=lambda r: -(r["calls_s1"] + r["calls_s2"]))[:60]
    with open(os.path.join(OUT_DIR, "engine_api_top60.csv"), "w", newline="") as fh:
        w = csv.writer(fh)
        w.writerow(["rank", "name", "group", "cat_union", "calls_s1", "calls_s2", "calls_total", "files_s1", "files_s2"])
        for i, r in enumerate(top, 1):
            w.writerow([i, r["name"], r["group"], r["cat_union"], r["calls_s1"], r["calls_s2"],
                        r["calls_s1"] + r["calls_s2"], r["files_s1"], r["files_s2"]])
    summary["top60"] = [(r["name"], r["calls_s1"] + r["calls_s2"], r["calls_s1"], r["calls_s2"], r["cat_union"]) for r in top]

    # groups
    gc = defaultdict(Counter)
    for r in rows:
        if r["cat_s1"] in CONFIRMED:
            gc[r["group"]]["confirmed_s1"] += 1
        if r["cat_s2"] in CONFIRMED:
            gc[r["group"]]["confirmed_s2"] += 1
        if r["cat_union"] in CONFIRMED:
            gc[r["group"]]["confirmed_union"] += 1
        if r["cat_union"] in ENGINE_CATS:
            gc[r["group"]]["all_engine_union"] += 1
            gc[r["group"]]["calls_total"] += r["calls_s1"] + r["calls_s2"]
    with open(os.path.join(OUT_DIR, "engine_api_groups.csv"), "w", newline="") as fh:
        w = csv.writer(fh)
        w.writerow(["group", "confirmed_s1", "confirmed_s2", "confirmed_union", "all_engine_union", "calls_total"])
        for g, c in sorted(gc.items(), key=lambda kv: -kv[1]["confirmed_union"]):
            w.writerow([g, c["confirmed_s1"], c["confirmed_s2"], c["confirmed_union"], c["all_engine_union"], c["calls_total"]])
    summary["groups"] = {g: dict(c) for g, c in gc.items()}

    # script modules
    mods = []
    for s in SEASONS:
        for f, d in scans[s].items():
            if not d["writes"]:
                continue
            mods.append({"season": s, "file": f.split(":", 1)[1], "kind": f.split(":", 1)[0],
                         "archive": d.get("archive", ""), "set": d.get("set", ""),
                         "globals_defined": len(d["writes"]),
                         "global_functions": sum(1 for k in d["write_kinds"].values() if "function" in k),
                         "qualified_functions": sum(1 for q in d["func_defs"] if "." in q)})
    mods.sort(key=lambda r: (r["season"], -r["globals_defined"]))
    with open(os.path.join(OUT_DIR, "script_modules.csv"), "w", newline="") as fh:
        w = csv.DictWriter(fh, fieldnames=list(mods[0].keys()))
        w.writeheader()
        w.writerows(mods)
    for s in SEASONS:
        ms = [m for m in mods if m["season"] == s]
        byset = defaultdict(set)
        for f, d in scans[s].items():
            for n in d["writes"]:
                byset[d.get("set") or d.get("archive")].add(n)
        summary["seasons"][s]["defining_files"] = len(ms)
        summary["seasons"][s]["globals_defined_by_set"] = {k: len(v) for k, v in sorted(byset.items(), key=lambda kv: -len(kv[1]))}
        summary["seasons"][s]["top_modules"] = [(m["file"], m["set"], m["globals_defined"], m["global_functions"], m["qualified_functions"]) for m in ms[:20]]

    # ForestTreehouse closure (S1)
    api_h, vdefs_h, multi_h, nfun_h = closure(scans["s1"], models["s1"], FT_FILE, method_heuristic=True)
    api, vdefs, multi, nfun = closure(scans["s1"], models["s1"], FT_FILE)
    ft = scans["s1"][FT_FILE]
    direct = {n: models["s1"]["cat"].get(n, "script_defined") for n in ft["reads"]}
    for n in direct:
        if direct[n] is None:
            direct[n] = "script_defined"
    clos = {
        "direct_reads": direct, "direct_calls": ft["calls"], "writes": ft["writes"],
        "strings": ft["strings"],
        "transitive_engine_api": {n: {"depth": d, "cat": c, "first_seen_in": f} for n, (d, c, f) in sorted(api.items())},
        "transitive_engine_api_count_by_cat": dict(Counter(c for d, c, f in api.values())),
        "transitive_by_group": dict(Counter(group_of(n) for n in api)),
        "script_functions_followed": vdefs, "names_with_multiple_definitions_followed": sorted(multi),
        "functions_visited": nfun,
        "max_depth": max((d for d, c, f in api.values()), default=0),
        "with_unique_method_heuristic": {
            "engine_api": {n: {"depth": d, "cat": c, "first_seen_in": f} for n, (d, c, f) in sorted(api_h.items())},
            "count": len(api_h), "functions_visited": nfun_h, "script_defs_followed": len(vdefs_h),
            "extra_over_strict": sorted(set(api_h) - set(api)),
        },
    }
    json.dump(clos, open(os.path.join(OUT_DIR, "foresttreehouse_closure.json"), "w"), indent=1)
    summary["foresttreehouse"] = {"direct_reads": direct, "transitive_api_count": len(api),
                                  "transitive_confirmed": sum(1 for d, c, f in api.values() if c in CONFIRMED),
                                  "by_cat": clos["transitive_engine_api_count_by_cat"],
                                  "functions_visited": nfun, "script_defs_followed": len(vdefs),
                                  "multi_def_names": len(multi), "max_depth": clos["max_depth"],
                                  "heuristic_count": len(api_h), "heuristic_functions_visited": nfun_h}
    json.dump(summary, open(os.path.join(OUT_DIR, "summary.json"), "w"), indent=1, default=lambda o: dict(o))
    print(json.dumps({k: summary[k] for k in ("union_category_counts", "confirmed_c", "engine_all", "docs")}, indent=1))
    for s in SEASONS:
        ss = summary["seasons"][s]
        print(s, {k: ss[k] for k in ("files_scanned", "functions_parsed", "distinct_global_names_read",
                                      "distinct_globals_defined_by_scripts", "category_counts",
                                      "engine_api_confirmed_c", "engine_api_total_incl_embedded_lua_and_unconfirmed")})
    print("FT", summary["foresttreehouse"])


if __name__ == "__main__":
    main()
