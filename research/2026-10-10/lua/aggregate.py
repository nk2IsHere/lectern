"""Aggregate scan_<season>.json into engine-API candidate lists, exe cross-check.

usage: python3 -I aggregate.py <research-narrative dir> <s1 exe> <s2 exe>
Writes lua-analysis/engine_api_*.csv/json, script_defined_*.csv, groups.csv, etc.
"""
import sys, os, json, csv, re
from collections import Counter, defaultdict

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import exe_strings as X

ROOT = EXE1 = EXE2 = AN = None  # set in main() when run as a script

STDLIB = set("""assert collectgarbage dofile error getmetatable ipairs load loadfile next
pairs pcall print rawequal rawget rawlen rawset require select setmetatable tonumber
tostring type xpcall _G _VERSION coroutine debug io math os package string table bit32""".split())
COMPAT51 = set("unpack loadstring module getfenv setfenv gcinfo newproxy math.mod".split())

GROUPS = [
    ("Agent", r"^(Agent|ActorToAgent)"),
    ("Chore", r"^Chore"),
    ("Controller (anim/chore playback)", r"^Controller"),
    ("Dialog/Dlg", r"^(Dialog|Dlg)"),
    ("Subtitle/Voice", r"^(Subtitle|Voice)"),
    ("Sound/Audio", r"^(Sound|Audio|Music|ReloadMasterAudioBus)"),
    ("Scene", r"^Scene"),
    ("Camera", r"^(Camera|fToFov$|fovToF$)"),
    ("Animation/Idle/Style", r"^(Animation|PlayAnimation|Idle|Style|Look|WalkAnimator)"),
    ("Walk/Path/Physics", r"^(Walk|PathAgent|Physics|Nav)"),
    ("Property", r"^Property"),
    ("Game/Logic/Rules", r"^(Game|Logic|Rule)"),
    ("Input/InputMapper", r"^(Input|Key|Mouse|Touch|Joystick|IsJoystick)"),
    ("Cursor/Rollover", r"^(Cursor|Rollover)"),
    ("Text/Lang/Localization", r"^(Text|Lang|Locali|UTF8|GetActiveLocalizations|GetChoreLocalizations|GetUserSystemLanguage)"),
    ("UI/Overlay/Menu/TextBox", r"^(UI|Menu|Overlay|ShowGenericTextBox|ShowPasswordBox|GetGenericTextBoxResults|GetPasswordBoxResults|IsGenericTextBoxFinished|IsPasswordBoxFinished|IsPasswordBoxSupported|Inventory|ShowAgentFilter)"),
    ("Thread/Wait/Callback", r"^(Thread|Wait|Sleep|Yield$|GetCurrentThread|SetDoPostUpdateScriptCall|Register\w*Callback|Set\w*Callback|EngineAddOnAgentSetupCallback)"),
    ("Render/Shader/Light/Effect/Mesh", r"^(Render|Shader|Light|Effect|Mesh|Texture|EnableLight)"),
    ("Store/DLC/Online/Social/Telemetry", r"^(IOSStore|BeginOffers|BeginPurchase|BeginUpdate|InstallEpisode|MountEpisode|MountAllEpisodes|DisableEpisode|IsEpisode|IsStoreEmpty|IsRegistered|OffersEnumeration|LocalContentEnumeration|Facebook|TellNet|CrowdPlay|DLCStatus|SocialData|GetEpisodePrice|Http|NetworkAPI|NetworkCloud|Download|Upload|SerializeDownloaded|SaveDownloaded|CheckEDATKey|EventLog|CreateEventLog|CreateSessionEventLog|Analytics|QueryEventLog|DeleteAllEvents|DeleteEvents|ForceEventLog|ProcessLogs|SessionLog|ProdReport|RegisterEventLog|NodeUsageData|GetSessionEventLogName)"),
    ("Resource/File/Bundle/Load/Save", r"^(Resource|File|Directory|Bundle|Load|Save|Unload|Preload|ProjectSetID|Register\w*Description|\w*ResourceLocation|AssembleResources|Create\w*SetDescription|Create\w*Config|_resourceRegistry|SetBlockedAssetLogging|SetEncryptionKeyOverride|Revert$|RevisionControl|SetFreewalkEnabled)"),
    ("Platform/Engine/System/Tool", r"^(Platform|IsEngine|IsRunning|IsChromeOS|IsEditorMode|IsToolBuild|Engine|GetDevice|ScreenToViewport|DeviceToViewport|GetHeap|GarbageCollect|ResetEngine|ResetGame|NewGame|GetNeedResetEngine|GetResetCode|GetProjectName|GetPreferences|System\w*Dialog|Tool|Print$|DoString|FlushPerformanceMonitor|StartExternalPlatforms|GetEngineFunctionDescriptions|NoteAddCategory|IterateAutoPlay)"),
    ("Time/Frame", r"^(GetFrame|GetTotalTime|GetTimeScale|SetTimeScale|GetAverageFrameTime|GetFrameNumber)"),
    ("Math/Vector/Quaternion/Color/Random", r"^(Vector|Quaternion|Color$|Math|Random|GetPercent)"),
    ("Symbol/Type/Container/Script", r"^(Symbol|CRCToSymbol|Base64ToSymbol|StringToSymbol|TypeName|IsScriptObject|ScriptManager|ScriptEnum|Container|AddGlobal|Create$)"),
    ("Movie/Video", r"^(Movie|Video)"),
    ("Game-specific helpers (likely missing scripts)", r"^(Episode_|Chase_|Combat|Health_|FireProjectile)"),
]


def group_of(name):
    for g, rx in GROUPS:
        if re.search(rx, name):
            return g
    if name.startswith("k") and len(name) > 1 and name[1].isupper():
        return "kConstants"
    if name.startswith("e") and len(name) > 1 and name[1].isupper():
        return "eEnums"
    return "Other"


def load_scan(season):
    return json.load(open(os.path.join(AN, f"scan_{season}.json")))


def season_stats(scan):
    reads, calls, files_r, defined, def_files = Counter(), Counter(), defaultdict(set), set(), defaultdict(set)
    field_reads = Counter()
    for fname, d in scan.items():
        for n, c in d["reads"].items():
            reads[n] += c
            files_r[n].add(fname)
        for n, c in d["calls"].items():
            calls[n] += c
        for n in d["writes"]:
            defined.add(n)
            def_files[n].add(fname)
        for q, c in d["field_reads"].items():
            field_reads[q] += c
    return reads, calls, files_r, defined, def_files, field_reads


def main():
    global ROOT, EXE1, EXE2, AN
    ROOT, EXE1, EXE2 = sys.argv[1], sys.argv[2], sys.argv[3]
    AN = os.path.join(ROOT, "lua-analysis")
    exe = {"s1": X.load(EXE1), "s2": X.load(EXE2)}
    out = {}
    scans = {s: load_scan(s) for s in ("s1", "s2")}
    per = {}
    for s in ("s1", "s2"):
        reads, calls, files_r, defined, def_files, field_reads = season_stats(scans[s])
        data, runs = exe[s]
        undefined = set(reads) - defined
        cand = sorted(n for n in undefined if n not in STDLIB)
        rows = []
        for n in cand:
            rows.append({
                "name": n, "group": group_of(n), "reads": reads[n], "calls": calls[n],
                "files": len(files_r[n]), "exe": X.classify(n, data, runs) or "absent",
                "compat51": n in COMPAT51,
            })
        # script-defined names that are also engine strings and read in their own defining file
        wrapped = []
        for n in sorted(defined):
            if n in STDLIB:
                continue
            cl = X.classify(n, data, runs)
            if cl not in ("exact", "nulbounded"):
                continue
            selfread = any(n in scans[s][f]["reads"] for f in def_files[n])
            wrapped.append({"name": n, "group": group_of(n), "reads": reads[n], "calls": calls[n],
                            "files": len(files_r[n]), "exe": cl, "read_in_defining_file": selfread,
                            "defined_in": ";".join(sorted(f.split(":", 1)[1] for f in def_files[n]))})
        stdlib_used = sorted(n for n in reads if n in STDLIB)
        per[s] = dict(reads=reads, calls=calls, files_r=files_r, defined=defined,
                      def_files=def_files, rows=rows, wrapped=wrapped, stdlib_used=stdlib_used,
                      field_reads=field_reads)
        with open(os.path.join(AN, f"engine_api_candidates_{s}.csv"), "w", newline="") as fh:
            w = csv.DictWriter(fh, fieldnames=list(rows[0].keys()))
            w.writeheader()
            w.writerows(sorted(rows, key=lambda r: (-r["calls"], -r["reads"], r["name"])))
        with open(os.path.join(AN, f"script_defined_also_in_exe_{s}.csv"), "w", newline="") as fh:
            w = csv.DictWriter(fh, fieldnames=list(wrapped[0].keys()))
            w.writeheader()
            w.writerows(wrapped)
        # script-defined globals per file
        perfile = []
        for fname, d in scans[s].items():
            if d["writes"]:
                nf = sum(1 for n, k in d["write_kinds"].items() if "function" in k)
                perfile.append({"file": fname.split(":", 1)[1], "kind": fname.split(":", 1)[0],
                                "archive": d.get("archive", ""), "set": d.get("set", ""),
                                "globals_defined": len(d["writes"]), "global_functions": nf,
                                "qualified_funcs(T.f)": sum(1 for q in d["func_defs"] if "." in q)})
        perfile.sort(key=lambda r: -r["globals_defined"])
        with open(os.path.join(AN, f"script_defined_by_file_{s}.csv"), "w", newline="") as fh:
            w = csv.DictWriter(fh, fieldnames=list(perfile[0].keys()))
            w.writeheader()
            w.writerows(perfile)
        with open(os.path.join(AN, f"script_defined_globals_{s}.csv"), "w", newline="") as fh:
            w = csv.writer(fh)
            w.writerow(["name", "kinds", "defined_in", "reads_elsewhere", "calls"])
            for n in sorted(defined):
                kinds = set()
                for f in def_files[n]:
                    kinds |= set(scans[s][f]["write_kinds"].get(n, []))
                w.writerow([n, ";".join(sorted(kinds)), ";".join(sorted(f.split(":", 1)[1] for f in def_files[n])),
                            reads[n], calls[n]])
        per[s]["perfile"] = perfile
    json.dump({s: {"rows": per[s]["rows"], "wrapped": per[s]["wrapped"], "stdlib_used": per[s]["stdlib_used"],
                   "defined_count": len(per[s]["defined"]), "read_count": len(per[s]["reads"])}
               for s in per}, open(os.path.join(AN, "engine_api_raw.json"), "w"), indent=1)
    # summary to stdout
    for s in per:
        rows = per[s]["rows"]
        c = Counter(r["exe"] for r in rows)
        print(s, "distinct global reads", len(per[s]["reads"]), "defined", len(per[s]["defined"]),
              "stdlib used", len(per[s]["stdlib_used"]), "candidates", len(rows), dict(c),
              "wrapped(defined&exe)", len(per[s]["wrapped"]),
              "wrapped&selfread", sum(1 for r in per[s]["wrapped"] if r["read_in_defining_file"]))


if __name__ == "__main__":
    main()
