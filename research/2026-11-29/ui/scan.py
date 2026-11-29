#!/usr/bin/env python3
"""Indexes the UI modules of one season for the Flutter UI survey.

Reads the decompiled views of the season's scripts and of its episodes'
script overrides, and the Lua text that the season's flows, chores, props and
scenes carry. Writes one JSON record per UI module: its top-level functions
(global or local, so a mod can see which ones it can replace after the
shipped module loads), the engine functions, scenes, chores and agents each
function uses, and the callers of each global outside the UI modules.

Usage: scan.py <game folder> <season> <lua strings file> <bound names file> <out.json>

The Lua strings file holds one `path:"text"` line per string found in the
season's JSON data (rg output); the bound names file holds the engine names
our runtime binds, one a line.
"""

import json
import os
import re
import sys
from collections import defaultdict

SEASON_EPISODES = {
    "s1": ["ep101", "ep102", "ep103", "ep104", "ep105", "ep106", "ep107", "ep108"],
    "s2": ["ep201", "ep202", "ep203", "ep204", "ep205"],
}

# The modules of each season that draw or drive UI. Others are game logic.
UI_MODULES = {
    "s2": r"^(Menu.*|UI.*|Dialog|DialogBox|DialogChoices|DialogInstanceManager|Notification|PlayerChoice|"
    r"ChoiceStats|SeasonStats|StruggleQTE|MultiQTE|QuickTimeEvent|QuickTimeEvent_UI|Crafting|"
    r"Minecraft2ReticleCameraControl|Minecraft2Navigate|Reticle.*|Inventory|Health|CrowdPlay|"
    r"CrowdPlayOverlay|PanicMeter|Peek|Subtitle|TitleCard|PreviouslyOn.*|NextTimeOn.*|Credits|Vignette|"
    r"AspectRatio|Cursor|LegendButton|Widget.*|GridMenu|CoverFlow|TabPanels|Pane|Button|ClickText|"
    r"VirtualStick|Swipe|Drag|Death|Brightness|ItemPlacement.*|Build|BlockBuilding|ShootingGallery|"
    r"CameraOverlay|Look|Station|DebugHUD|DebugMenu.*)$",
    "s1": r"^(Menu.*|UI.*|ui_ListStat|Dialog|DialogBox|GameDialog|Notification|PlayerChoice|ChoiceStats|"
    r"Struggle|ButtonMash|QuickTimeEvent|QuickTimeEvent_UI|Crafting|InteractiveTimer|Inventory|"
    r"InventorySelection|Health|PanicMeter|Peek|Subtitle|PreviouslyOn|NextTimeOn.*|Credits|Vignette|"
    r"AspectRatio|Cursor|LegendButton|Widget.*|BouncyListBoxWidget|ListBoxWidget|SliderWidget|IconPane|"
    r"IconPaneButton|NavHelp_Button|ButtonDispatch.*|KeyboardInput|Reticle.*|GridMenu|CoverFlow.*|"
    r"TabPanels|Pane|Button|ClickText|VirtualStick|Swipe|Drag|Death|Brightness|ItemPlacement|"
    r"BlockBuilding|Archery|Look|Station|DebugMenu|DebugLoader)$",
}

TOP_GLOBAL_FN = re.compile(r"^function\s+([A-Za-z_][\w.:]*)\s*\(")
TOP_GLOBAL_ASSIGN_FN = re.compile(r"^([A-Za-z_][\w.]*)\s*=\s*function\s*\(")
TOP_LOCAL_FN = re.compile(r"^local\s+(?:function\s+([A-Za-z_]\w*)|([A-Za-z_]\w*)\s*=\s*function)\s*\(")
TOP_LOCAL_VAR = re.compile(r"^local\s+([A-Za-z_][\w, ]*)")
TOP_GLOBAL_DATA = re.compile(r"^([A-Za-z_]\w*)\s*=")
CALL = re.compile(r"(?<![\w.:])([A-Za-z_]\w*)\s*\(")
METHOD_ADD = re.compile(r"\b(Callback_\w+)\s*:\s*(Add|Remove)\s*\(\s*([\w.]+)")
STRING = re.compile(r'"((?:[^"\\]|\\.)*)"')
IDENT = re.compile(r"(?<![\w.])([A-Za-z_]\w*)")

# Engine functions by the role they play in a UI module.
PRESENTATION = re.compile(
    r"^(Scene(Add|Hide|Show|Open|Close|IsActive|IsHidden|SetRenderLayer|GetCamera|SetCamera\w*|Remove|"
    r"SetTimeScale|GetAgents|AddScene\w*)|Chore\w*|Controller\w*|Text\w*|Font\w*|Render\w*|Cursor\w*|"
    r"AgentHide|AgentIsHidden|AgentSet(Pos|Rot|Scale|WorldPos|WorldRot|Selectable)|AgentGet(Pos|Scale|"
    r"WorldPos|ScreenPos|Extents|ScreenExtents)\w*|AgentFindInScene|AgentAtScreenPos|AgentAtCursorPos|"
    r"AgentAtLogicalScreenPos|Overlay\w*|Sprite\w*|Shader\w*|Bitmap\w*|Texture\w*|Subtitle\w*|"
    r"Preload_Scene|Dialog_GetFont|ScreenPos\w*|.*ToScreen\w*|GetScreen\w*|Camera\w*|Letterbox\w*|"
    r"SoundPlay\w*|SoundStop\w*|Sound_\w*|PlaySound\w*)$"
)
INPUT = re.compile(r"^(Input\w*|.*Mouse\w*|Key\w*|Pad\w*|Joystick\w*|Touch\w*|EventMapper\w*|"
                   r"Callback_On(Set)?Input\w*|IsKey\w*|.*Cursor(Pos|Get)\w*)$")
LOGIC = re.compile(r"^(Save\w*|Load|Logic\w*|GameLogic\w*|GetPreferences|SetPreferences\w*|Random\w*|"
                   r"GetTotalTime|GetFrameTime|GetTime\w*|Dlg\w*|Game_\w*|SaveLoad_\w*|Achievement\w*|"
                   r"EventLog\w*|ChoiceStats_\w*|Episode\w*|Inventory_(Add|Remove|Has)\w*|Crafting_(Build|Is)\w*|"
                   r"DialogRun|Dialog_Run|DlgRun|ScriptManager\w*|PersistentLogic\w*|AutoPlay\w*)$")
TIMING = re.compile(r"^(Wait\w*|Sleep|Thread\w*|ChorePlayAndWait|ControllerWait\w*|WaitForNextFrame)$")
TOOL_ONLY = {"CreateAssets"}


def read(path):
    with open(path, encoding="utf-8", errors="replace") as f:
        return f.read()


def season_views(root, season):
    """Returns {module: (path, text)} for the season, then episode overrides."""
    views = {}
    base = os.path.join(root, season, "scripts", "view")
    for n in sorted(os.listdir(base)):
        if n.endswith(".lua"):
            views[n[:-4]] = (f"{season}/scripts/view/{n}", read(os.path.join(base, n)))
    overrides = defaultdict(dict)
    for ep in SEASON_EPISODES[season]:
        d = os.path.join(root, ep, "scripts", "view")
        if not os.path.isdir(d):
            continue
        for n in sorted(os.listdir(d)):
            if n.endswith(".lua"):
                overrides[n[:-4]][ep] = (f"{ep}/scripts/view/{n}", read(os.path.join(d, n)))
    return views, overrides


def split_functions(text):
    """Splits a view into top-level units: (kind, name, first line, body)."""
    lines = text.split("\n")
    units = []
    i = 0
    while i < len(lines):
        line = lines[i]
        kind = name = None
        m = TOP_GLOBAL_FN.match(line) or TOP_GLOBAL_ASSIGN_FN.match(line)
        if m:
            kind, name = "global", m.group(1)
        else:
            m = TOP_LOCAL_FN.match(line)
            if m:
                kind, name = "local", m.group(1) or m.group(2)
        if kind:
            j = i
            if not re.search(r"\bend\s*$", line) or line.count("function") > line.count(" end"):
                j = i + 1
                while j < len(lines) and not re.match(r"^end\b", lines[j]):
                    j += 1
            units.append((kind, name, i + 1, "\n".join(lines[i:j + 1])))
            i = j + 1
            continue
        m = TOP_LOCAL_VAR.match(line)
        if m:
            for v in m.group(1).split(","):
                units.append(("localvar", v.strip(), i + 1, line))
        else:
            m = TOP_GLOBAL_DATA.match(line)
            if m and m.group(1) not in ("local", "end", "if", "for", "while", "return"):
                units.append(("globaldata", m.group(1), i + 1, line))
        i += 1
    return units


def classify_strings(strings):
    scenes, chores, agents, other = set(), set(), set(), set()
    for s in strings:
        if s.endswith(".scene") or re.fullmatch(r"(ui|adv|logic)_\w+\.scene", s):
            scenes.add(s)
        elif s.endswith(".chore"):
            chores.add(s)
        elif re.fullmatch(r"ui_\w+", s):
            agents.add(s)
        elif s:
            other.add(s)
    return scenes, chores, agents, other


def analyse_module(name, text, engine, local_names):
    units = split_functions(text)
    module_locals = {u[1] for u in units if u[0] in ("local", "localvar")}
    funcs = []
    all_strings = set()
    for kind, fname, line, body in units:
        if kind not in ("global", "local"):
            continue
        calls = defaultdict(int)
        for c in CALL.findall(body.split("\n", 1)[1] if "\n" in body else ""):
            calls[c] += 1
        strings = set(STRING.findall(body))
        all_strings |= strings
        scenes, chores, agents, _ = classify_strings(strings)
        eng = sorted(c for c in calls if c in engine)
        locs = sorted(c for c in calls if c in module_locals and c != fname)
        funcs.append({
            "name": fname,
            "kind": kind,
            "line": line,
            "lines": body.count("\n") + 1,
            "engine": eng,
            "presentation": sorted(c for c in eng if PRESENTATION.match(c)),
            "input": sorted(c for c in calls if INPUT.match(c)),
            "logic": sorted(c for c in calls if LOGIC.match(c)),
            "timing": sorted(c for c in calls if TIMING.match(c)),
            "callsLocal": locs,
            "callsGlobal": sorted(c for c in calls if c not in engine and c not in module_locals
                                  and c not in LUA_STD and c != fname),
            "uiStrings": sorted(scenes | chores | agents),
            "callbacks": sorted({f"{m[0]}:{m[1]}({m[2]})" for m in METHOD_ADD.findall(body)}),
        })
    # Module-level statements outside functions: callbacks registered at load.
    top = "\n".join(u[3] for u in units if u[0] in ("globaldata", "localvar"))
    load_callbacks = sorted({f"{m[0]}:{m[1]}({m[2]})" for m in METHOD_ADD.findall(text)
                             if not any(m[2] in f["name"] for f in funcs if False)})
    scenes, chores, agents, other = classify_strings(set(STRING.findall(text)))
    engine_all = sorted({c for f in funcs if f["name"] not in TOOL_ONLY for c in f["engine"]}
                        | {c for c in CALL.findall(top) if c in engine})
    pres_locals = {f["name"] for f in funcs if f["kind"] == "local" and f["presentation"]}
    # Locals that reach presentation through other locals.
    changed = True
    while changed:
        changed = False
        for f in funcs:
            if f["kind"] == "local" and f["name"] not in pres_locals and set(f["callsLocal"]) & pres_locals:
                pres_locals.add(f["name"])
                changed = True
    for f in funcs:
        f["reachesLocalPresentation"] = sorted(set(f["callsLocal"]) & pres_locals)
        f["tangled"] = bool((f["presentation"] or f["reachesLocalPresentation"]) and f["logic"])
    hidden = sorted(pres_locals)
    return {
        "functions": funcs,
        "globalData": sorted(u[1] for u in units if u[0] == "globaldata"),
        "localVars": sorted(u[1] for u in units if u[0] == "localvar"),
        "loadCallbacks": load_callbacks,
        "scenes": sorted(scenes),
        "chores": sorted(chores),
        "uiNames": sorted(agents),
        # Localised text ids and dialog node names: lower camel words joined by underscores.
        "textIds": sorted(o for o in other if re.fullmatch(r"[a-z][A-Za-z0-9]*_[A-Za-z0-9_]+", o)
                          and not re.match(r"(adv|env|obj|sk|cam|logic|audio|module|material)_", o)),
        "engine": engine_all,
        "presentationEngine": sorted(c for c in engine_all if PRESENTATION.match(c)),
        "localsWithPresentation": hidden,
        "lines": text.count("\n") + 1,
    }


def wrap_class(rec):
    """Returns how a mod can replace the module's presentation after it loads.

    globals: every function with presentation is a global.
    thin-globals: presentation is in locals, and each global that reaches it
      does nothing logic-visible (no logic calls), so the globals can be
      replaced whole.
    tangled: some function mixes logic calls with presentation, directly or
      through a local; replacing it means re-implementing its logic, so the
      module needs the engine shim (its chunk loaded over an environment
      whose presentation calls go to the UI model).
    none: no presentation calls.
    """
    fs = [f for f in rec["functions"] if f["name"] not in TOOL_ONLY]
    if not any(f["presentation"] for f in fs):
        return "none"
    if any(f["tangled"] for f in fs):
        return "tangled"
    if not rec["localsWithPresentation"]:
        return "globals"
    return "thin-globals"


LUA_STD = set("""assert collectgarbage dofile error getmetatable ipairs load loadfile loadstring next pairs pcall print
rawequal rawget rawlen rawset require select setmetatable tonumber tostring type xpcall unpack function if return and
or not while for local then else elseif end in do repeat until""".split())


def main():
    root, season, strings_file, bound_file, out = sys.argv[1:6]
    eps = SEASON_EPISODES[season]
    engine = set()
    for ep in eps:
        engine |= set(json.load(open(os.path.join(root, ep, "manifest.json")))["engineApi"])
    bound = set(read(bound_file).split())
    views, overrides = season_views(root, season)
    ui_re = re.compile(UI_MODULES[season])
    ui_names = sorted(n for n in views if ui_re.match(n))

    imaps = {}
    for ep in [season] + eps:
        d = os.path.join(root, ep, "json", "imap")
        if os.path.isdir(d):
            for n in os.listdir(d):
                rec = json.load(open(os.path.join(d, n)))["root"]
                imaps[rec.get("mName", n)] = sorted({e["mScriptFunction"] for e in rec["mMappedEvents"]})
    modules = {}
    for n in ui_names:
        path, text = views[n]
        rec = analyse_module(n, text, engine, None)
        rec["path"] = path
        rec["episodeOverrides"] = sorted(overrides.get(n, {}))
        modules[n] = rec

    # Global names defined by UI modules, then their references elsewhere.
    owner = {}
    for n, rec in modules.items():
        for f in rec["functions"]:
            if f["kind"] == "global":
                owner[f["name"]] = n
        for g in rec["globalData"]:
            owner.setdefault(g, n)
    refs = defaultdict(lambda: defaultdict(int))

    def scan(source, text, own_module):
        for ident in IDENT.findall(text):
            m = owner.get(ident)
            if m and m != own_module:
                refs[ident][source] += 1

    for n, (path, text) in views.items():
        scan(f"lua:{n}", text, n)
    for n, eps_ in overrides.items():
        for ep, (path, text) in eps_.items():
            scan(f"lua:{ep}/{n}", text, n)
    for line in read(strings_file).split("\n"):
        if ":" not in line:
            continue
        path, _, text = line.partition(":")
        parts = path.split("/")
        src = f"{parts[1] if parts[0] in eps or parts[0] == season else parts[0]}:{os.path.basename(path)}"
        if parts[0] in eps:
            src = f"{parts[0]}/{src}"
        scan(src, text.replace('\\"', '"'), None)

    for n, rec in modules.items():
        for f in rec["functions"]:
            if f["kind"] != "global":
                continue
            r = refs.get(f["name"], {})
            f["callersUi"] = sorted(s for s in r if s.startswith("lua:") and s[4:].split("/")[-1] in modules)
            f["callersLogic"] = sorted(s for s in r if not (s.startswith("lua:") and s[4:].split("/")[-1] in modules))
            f["callerCount"] = sum(r.values())
        rec["engineUnbound"] = sorted(e for e in rec["engine"] if e not in bound)
        rec["imap"] = sorted(f"{imap}:{fn}" for imap, fns in imaps.items() for fn in fns
                             if any(f["name"] == fn for f in rec["functions"]))
        rec["wrap"] = wrap_class(rec)

    json.dump({"season": season, "uiModules": ui_names, "modules": modules}, open(out, "w"), indent=1,
              sort_keys=True)


if __name__ == "__main__":
    main()
