#!/usr/bin/env python3
"""Writes the survey's generated tables: modules-<season>.md and scenes.md.

Usage: report.py <evidence dir> <out dir>

Reads <season>-modules.json, <season>-scenes.json and <season>-layout.json
(scan.py, scenes.py, layout.py) and the screen assignment below.
"""

import json
import os
import re
import sys

# Screen of the new UI and plan step for each module. "framework" modules are
# the shipped widget and menu machinery that no screen keeps; "dev" modules are
# the debug tools; "online" modules are services the port does not offer.
MODULE_SCREENS = [
    (r"Menu_Main|Menu_MainBig|Menu_Episodes|Menu_EpisodesPreview|Menu_Carousel|UI_CarouselElementEpisode|"
     r"Menu_EpisodeSelect|Menu_SeasonPass|UI_SeasonPass|MenuBoot|MenuBootUtils|MenuAudioBank", "main menu", "U2"),
    (r"Menu_CharacterSelect|Menu_SaveFileCreator", "new game setup", "U2"),
    (r"Menu_Saves|UI_ListButtonSaves|UI_GridButtonSaves", "saves", "U2"),
    (r"Menu_Options|Menu_Controls|Menu_Gamma|Brightness|Menu_Languages|UI_Setting|UI_ListSlider|UI_ListToggle|"
     r"UI_ListButton|UI_Slider", "settings", "U2"),
    (r"Menu_Stats|SeasonStats|UI_StatPage|UI_StatPageSeason|UI_StatsItem|UI_StatsTab|ChoiceStats|ui_ListStat",
     "choices recap", "U2"),
    (r"Menu_Extras|Menu_About|Menu_Partners|Menu_PartnerMojang|Menu_VideoMenu|UI_CarouselElementVideo",
     "extras", "U2"),
    (r"Menu_Pause|Menu_Rewind", "pause menu", "U3"),
    (r"DialogChoices|GameDialog|PanicMeter", "dialog choices", "U3"),
    (r"Subtitle", "subtitles", "U3"),
    (r"Notification", "notifications", "U3"),
    (r"DialogBox|UI_Popup|UI_PopupWindow|UI_Splash|UICamera", "popups", "U3"),
    (r"Reticle|ReticleSelection|ReticleVerb|ReticleController|Cursor|LegendButton|UI_Legend|"
     r"Minecraft2Navigate|ReticleCameraControl|Minecraft2ReticleCameraControl|Look", "reticle and prompts", "U3"),
    (r"UI", "hud", "U3"),
    (r"QuickTimeEvent|QuickTimeEvent_UI|MultiQTE|StruggleQTE|Struggle|ButtonMash", "qte", "U4"),
    (r"Drag", "press and hold", "U4"),
    (r"Health|Death|Archery|ShootingGallery", "combat and health", "U4"),
    (r"Crafting|ItemPlacement|ItemPlacementBuild|Station", "crafting", "U4"),
    (r"Inventory|InventorySelection", "inventory", "U4"),
    (r"Build|BlockBuilding", "free build", "U4"),
    (r"CrowdPlay|CrowdPlayOverlay|UI_StatPageCrowd|Menu_CrowdPlayMessaging", "crowd play", "U4"),
    (r"Peek", "peek", "U4"),
    (r"InteractiveTimer", "timer", "U4"),
    (r"TitleCard", "title card", "U5"),
    (r"PreviouslyOn.*", "previously on", "U5"),
    (r"NextTimeOn.*", "next time on", "U5"),
    (r"Credits|Menu_Credits", "credits", "U5"),
    (r"Menu_EndEpisode", "end of episode", "U5"),
    (r"Vignette|AspectRatio|CameraOverlay", "letterbox and vignette", "U5"),
    (r"Menu_VideoPlayer", "video player", "U5"),
    (r"PlayerChoice|Dialog|DialogInstanceManager", "none (logic)", "-"),
    (r"Debug.*", "dev", "-"),
    (r"Menu_AccountLink|Menu_SocialShare|Menu_DLC|Menu_Store|Menu_Upsell|Menu_Download|MenuCloudSync|"
     r"MenuServedContentUtils|MenuSyncFSOverrides|UI_Feed|UI_TextureAd|Menu_TextEntry|UI_AccountLinkWidget|"
     r"UI_ListButtonStore|UI_BorderpediaGridButton|KeyboardInput|VirtualStick|Swipe", "online or touch", "-"),
    (r".*", "framework", "-"),
]

# Scenes that no Lua mentions, or that a screen other than their module's takes.
SCENE_SCREENS = {
    "ui_titleCard": ("title card", "U5"),
    "ui_locationCard": ("location card", "U5"),
    "ui_previouslyOn": ("previously on", "U5"),
    "ui_nextTimeOn": ("next time on", "U5"),
    "ui_creditsOpening": ("credits", "U5"),
    "ui_openingCredits": ("credits", "U5"),
    "ui_letterbox": ("letterbox and vignette", "U5"),
    "ui_keyArt": ("main menu backdrop", "U5"),
    "ui_characterSelect_keyArt": ("new game setup", "U2"),
    "ui_investigation": ("investigation", "U4"),
    "ui_diagram": ("settings", "U2"),
    "ui_fryingPan": ("frying pan", "U4"),
    "ui_combat": ("combat and health", "U4"),
    "ui_harperVR": ("harper VR", "U4"),
    "ui_airBubbles": ("air bubbles", "U4"),
    "ui_overlay": ("hud", "U3"),
    "ui_main": ("hud", "U3"),
    "ui_bgMusic_menuMain": ("main menu (music only)", "U2"),
    "ui_bgMusic_menuPause": ("pause menu (music only)", "U3"),
    "ui_menuAudio": ("main menu (audio only)", "U2"),
    "ui_debug": ("dev", "-"),
    "ui_debugHUD": ("dev", "-"),
    "ui_choreTrackerDev": ("dev", "-"),
    "ui_cubeStat": ("choices recap", "U2"),
    "ui_stats": ("choices recap", "U2"),
    "ui_statsBig": ("choices recap", "U2"),
    "ui_dialog": ("dialog choices", "U3"),
    "ui_station": ("crafting", "U4"),
    "ui_crafting": ("crafting", "U4"),
    "ui_inventory": ("inventory", "U4"),
    "ui_reticle": ("reticle and prompts", "U3"),
    "ui_notification": ("notifications", "U3"),
    "ui_menuEndOfEpisode": ("end of episode", "U5"),
    "ui_creditsClosing": ("credits", "U5"),
    "ui_credits": ("credits", "U5"),
    "ui_menuMain": ("main menu", "U2"),
    "ui_menuPause": ("pause menu", "U3"),
    "ui_dialogBox": ("popups", "U3"),
    "ui_popupDownload": ("online or touch", "-"),
}


def module_screen(name):
    for pat, screen, step in MODULE_SCREENS:
        if re.fullmatch(pat, name.strip()):
            return screen, step
    return "framework", "-"


def write_functions(season, mods, out):
    """Writes functions-<season>.md: each function of the modules that a screen takes."""
    lines = [f"# {season.upper()} UI module functions", "",
             "Generated by `report.py`. Per function: g (global) or l (local), lines, callers outside the UI modules,",
             "presentation engine calls (P), locals it reaches that present (via), logic calls (L), input calls (I),",
             "waits (W); a tangled function mixes logic and presentation. `CreateAssets` is tool-only and left out.", ""]
    for n in sorted(mods, key=lambda k: (module_screen(k)[1], module_screen(k)[0], k)):
        screen, step = module_screen(n)
        if step == "-":
            continue
        m = mods[n]
        lines += [f"## {n.strip()} ({screen}, {step})", "",
                  f"- File `{m['path']}`, {m['lines']} lines, wrap class {m['wrap']}"
                  + (f", episode copies {', '.join(m['episodeOverrides'])}" if m['episodeOverrides'] else "") + ".",
                  f"- UI agents, scenes and chores: {', '.join(m['uiNames'] + m['scenes'] + m['chores']) or '-'}.",
                  f"- Text ids: {', '.join(m.get('textIds', [])) or '-'}.",
                  f"- Input map functions: {', '.join(m.get('imap', [])) or '-'}.",
                  f"- Callbacks registered: {', '.join(m['loadCallbacks']) or '-'}.", "",
                  "| function | g/l | lines | callers | P | via | L | I | W | tangled |",
                  "|---|---|---|---|---|---|---|---|---|---|"]
        for f in m["functions"]:
            if f["name"] == "CreateAssets":
                continue
            lines.append(
                f"| {f['name']} | {f['kind'][0]} | {f['lines']} | {len(f.get('callersLogic', []))} | "
                f"{' '.join(f['presentation'])} | {' '.join(f['reachesLocalPresentation'])} | {' '.join(f['logic'])} | "
                f"{' '.join(f['input'])} | {' '.join(f['timing'])} | {'yes' if f['tangled'] else ''} |")
        lines.append("")
    open(os.path.join(out, f"functions-{season}.md"), "w").write("\n".join(lines))


def fmt(v):
    if isinstance(v, float):
        return f"{v:.3g}"
    if isinstance(v, list):
        return "(" + ", ".join(fmt(x) for x in v) + ")"
    if isinstance(v, dict) and "mVal" in v:
        return str(v["mVal"])
    return str(v)


def write_layout(ev, out, scene_screen):
    """Writes layout-s2.md: the agents of S2's UI scenes that a screen takes, in UI units."""
    layout = json.load(open(os.path.join(ev, "s2-layout.json")))
    lines = ["# S2 UI scene layouts", "",
             "Generated by `report.py` from Ep201's cooked agents (`layout.py`). Places are local to the parent, in UI",
             "units (the screen is 10.795 units high, y up, 0 at the centre). Size is the mesh's bounding box. Texture",
             "and font files are in `$MCSM_DATA/converted/game/s2/` under `textures/<name>.png` and",
             "`fonts/<name>.json`. Text keys come from the agent's prop chain, its own values first; the agents' literal",
             "texts are game data and stay out of this file. Places are the",
             "scene's start; the open chores move, scale and fade agents from there.", ""]
    keep = ("Text Font", "Text Scale", "Text Width", "Text Leading", "Text Color", "Text Alignment Type",
            "Text Max Lines", "Text Dialog 2.0 Node Name", "Extents Max", "Extents Min", "Render Layer")
    for sc in sorted(layout["scenes"]):
        screen, step = scene_screen.get(sc, ("?", "?"))
        if step in ("-", "?"):
            continue
        lines += [f"## {sc} ({screen}, {step})", "", "| agent | parent | place | visible | size | textures | text |",
                  "|---|---|---|---|---|---|---|"]
        for a in layout["scenes"][sc]:
            if a["kind"] in ("scene", "camera") or a["name"].startswith("audio_"):
                continue
            size = ""
            for m in a["meshes"]:
                if m.get("box"):
                    lo, hi = m["box"]
                    size = f"{hi[0] - lo[0]:.3g} x {hi[1] - lo[1]:.3g}"
            tex = " ".join(t[:-4] if t.endswith(".png") else t for m in a["meshes"] for t in m["textures"])
            text = []
            for k in keep:
                v = a["text"].get(k)
                if k == "Text Font":
                    v = a["handles"].get(k)
                if v not in (None, "", [], {}):
                    text.append(f"{k[5:] if k.startswith('Text ') else k} {fmt(v)}".replace("|", "/"))
            lines.append(f"| {a['name']} | {a['parent'] or ''} | {fmt(a['t'])} | {'yes' if a['startVisible'] else ''} | "
                         f"{size} | {tex} | {'; '.join(text)} |")
        lines.append("")
    open(os.path.join(out, "layout-s2.md"), "w").write("\n".join(lines))


def main():
    ev, out = sys.argv[1:3]
    scene_rows = []
    scene_screen = {}
    for season in ("s1", "s2"):
        mods = json.load(open(os.path.join(ev, f"{season}-modules.json")))["modules"]
        scenes = json.load(open(os.path.join(ev, f"{season}-scenes.json")))
        layout = json.load(open(os.path.join(ev, f"{season}-layout.json")))["scenes"]
        lines = [f"# {season.upper()} UI modules", "",
                 "Generated by `report.py` from `scan.py`'s index; see [the survey](survey.md) for the columns.", "",
                 "| module | lines | g/l | wrap | screen | step | entry points (callers outside UI modules) |"
                 " input maps | engine names not bound |",
                 "|---|---|---|---|---|---|---|---|---|"]
        for n in sorted(mods, key=lambda k: (module_screen(k)[1], module_screen(k)[0], k)):
            m = mods[n]
            g = sum(1 for f in m["functions"] if f["kind"] == "global")
            loc = sum(1 for f in m["functions"] if f["kind"] == "local")
            screen, step = module_screen(n)
            entries = []
            for f in m["functions"]:
                if f["kind"] == "global" and f.get("callersLogic"):
                    entries.append(f"`{f['name']}` ({len(f['callersLogic'])})")
            imaps = sorted({i.split(':')[0] for i in m.get("imap", [])})
            lines.append(f"| {n.strip()} | {m['lines']} | {g}/{loc} | {m['wrap']} | {screen} | {step} | "
                         f"{', '.join(entries) or '-'} | {', '.join(imaps) or '-'} | "
                         f"{', '.join(m['engineUnbound']) or '-'} |")
        open(os.path.join(out, f"modules-{season}.md"), "w").write("\n".join(lines) + "\n")
        write_functions(season, mods, out)

        owner = {}
        for n, m in mods.items():
            for u in m["uiNames"] + [s[:-6] for s in m["scenes"]]:
                owner.setdefault(u, []).append(n.strip())
        for sc, rec in scenes.items():
            named = [r.replace("lua:", "") for r in rec["namedBy"]]
            if sc in SCENE_SCREENS:
                screen, step = SCENE_SCREENS[sc]
            else:
                ui_named = [x for x in named if x in mods]
                screen, step = module_screen(ui_named[0]) if ui_named else ("unassigned", "?")
            ags = layout.get(sc, [])
            tex = sorted({t for a in ags for mm in a["meshes"] for t in mm["textures"]})
            fonts = sorted({v for a in ags for v in a["handles"].values() if str(v).endswith(".font")})
            if season == "s2":
                scene_screen[sc] = (screen, step)
            scene_rows.append(f"| {season.upper()} | {sc} | {len(rec['episodes'])} | {screen} | {step} | "
                              f"{', '.join(named) or 'no Lua mentions it'} | {len(ags)} | {len(tex)} | "
                              f"{', '.join(f[:-5] for f in fonts) or '-'} |")
    lines = ["# The ui_* scenes of both seasons", "",
             "Generated by `report.py`; see [the survey](survey.md) for the columns.", "",
             "| season | scene | episodes | screen | step | mentioned by (Lua and data) | agents | textures | fonts |",
             "|---|---|---|---|---|---|---|---|---|"] + scene_rows
    open(os.path.join(out, "scenes.md"), "w").write("\n".join(lines) + "\n")
    write_layout(ev, out, scene_screen)


if __name__ == "__main__":
    main()
