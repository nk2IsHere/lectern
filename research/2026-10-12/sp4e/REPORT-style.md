# Style idles: the Style component, style guides, persistence (S1 GameApp.exe)

Read-only RE. Raw dumps (off-repo): `/Volumes/external/mcsm-data/research/2026-10-12/sp4e/S/` (disassembly `f_7ffb40.asm`, `f_800ab0.asm`, `f_803640.asm`, `f_7feff0.asm`, `f_61a2d0.asm`, `f_619b60.asm`, `f_619480.asm`, `f_617dd0.asm`, `f_802810.asm`, `f_616440.asm`, `f_7ff660_etc.asm`, `lua_bindings.asm`; data `raw/REUBEN*.style`, `raw/AXEL.style`; `stylevals.py` + `stylevals.txt`).

Tags: [EXE addr] read in the code; [LOCAL] data or earlier reports; [INFERRED].

**Short answer.** The Style component plays the guide's idle chore as a **looping chore at priority −600**, above the face/body base layers (−1001/−1000). The idle values persist in R, but the idle is **turned off when the chore that registered it is removed** ("Style Idles On" = false kills every style idle at once); the next chore with style tracks turns it back on and immediately replays the persisted values (DisgustA for Reuben) before its own keys arrive. So between back-to-back Exchanges the mood carries over. Our port has no Style system, and the slice has no style guides or idle chores.

## Q1. The component, who has it, its keys

- `Style`: an agent ObjData without vtable; MetaClassDescription getter 0x804490, size 0xbc [EXE 0x8044f5]; attached with `AddObjData` 0x804520 [EXE 0x803e4a]. Bound methods `MethodOptimizedImpl<Style, void(const String&)>` / `<Style, void(bool)>`.
- `Style::SetupAgent` 0x803640 (module setup list [EXE 0x56eaa8]) creates it only when the props parent `module_style.prop` (0x428c30(handle, 1); handle 0xdf8d08) [EXE 0x8036c8, 0x56f142, 0xc029b0]. `character.prop` parents it [LOCAL], so every character has a Style. AnimationManager only looks it up for 0x1000 values [EXE 0x95ff11–0x95ff81].
- Keys (module_style.prop; Symbols 0xdd5bc0…0xdd5c40, strings 0xc047e0–0xc048ea) [EXE]:
  - `Style Guide`…`Style Guide5`: the style guide name ("REUBEN" → `REUBEN.style`).
  - `Style Idle`…`Style Idle5`: the ActingPaletteClass name ("DisgustA"); if the agent has a property named like the value, that property's value is used (0x7feec0 → 0x40c230) — how "User Idle N" works; a value ending in `.chore`/`.anm` plays that resource (0x7ff101–0x7ff115, 0x7ff5a0–0x7ff603); `Name(X)` selects palette group X (parse 0x7ff1b9–0x7ff3fe; group semantics INFERRED).
  - `User Idle 1–5`: a change re-applies all idles (0x7ffb30 → 0x7ff660).
  - `Style Idles On` (bool, default false): master switch, callback 0x802810.
  - `Style Base Idle` (AnimOrChore, null in the slice) at −999 with "Style Base Idle Transition Time" 0.5 (0x802160 / 0x7fedf0).
- Slice data [LOCAL stylevals.txt, 2,319 chores]: `Style Guide/Idle` (~3,200) and `Guide2/Idle2` (~3,170), flags 0x05081000 (persistent kind 5 + 0x1000); 8 transient (0x05101000). Index 1 = face/mood guide ("REUBEN"), index 2 = body guide ("REUBEN-BODY").
- Layout [EXE]: +0 agent; +0x08/+0x24/+0x40/+0x5c/+0x78 guide names 1–5; +0x94…+0xa4 owning controller per `Style Idle i`; +0xa8…+0xb8 per `Style Guide i`.

## Q2. What it plays

- `.style` = `StyleGuide` (MSV5; 434 in S1): `mPaletteClasses[]` (ActingPaletteClass: `mName`, `mAlternateNames`, groups) → ActingPaletteGroup (`mName` "Default", `mIdle` AnimOrChore, `mTalkingIdle`, `mMumbleMouth`, `mTransitionIn/Out`, `mTransitions`, `mIdleTransitionTimeOverride`) [LOCAL s1_types.g.dart, hexdump]. **Not in the slice**; our reader fails on it (block end mismatch, sp3a gaps); the closure doesn't follow guides.
- REUBEN.style: NormalA/AngryA/ConfusedA/DisgustA/FearA/HappyA/SadA/ThinkingA, group "Default", `mIdle` = `skM5_idle_reuben<Class>.chore`. REUBEN-BODY.style: StandA → `skM5_idle_reubenStandA.chore`, SitA, SitBelly, StandLookAtJesse{Front,Left,Right}, with transition anims.
- `Style::ApplyIdle(i)` 0x7feff0: return if guide i is empty or Idles On is false; resolve `<guide>.style` (0x605130 / 0x436370 / 0x8043d0; suffix INFERRED); find the class (0x5fec80); `0x61a2d0(i, agent, guide, class, arg4, group, id = 0xdd5a88→0x606320())`.
- `0x61a2d0`: one stack of `PaletteClassStatus` (0x60 bytes) per (index, agent) (maps 0xdd8eb0/ec4/ed8/eec, 0x616d70): same class+group playing → no-op (revive if fading); null class → fade the top out with "Style Idle Transition Out Time Override" (0 in S1 → immediate Stop + Kill, 0x617dd0); new class → push (+0x28 class, +0x2c group, +0x34 previous, +0x38 id, +0x40 priority).
- Priority [EXE 0x61ab22–0x61ab96]: base **−600** (`[0xc2d438]`); with a live previous: index 1 → prev + 1; index 2 with "Fix Pop In Additive Idle Transitions" (true) → −600 and the previous demoted to −601 (0x5fc660); other indices with Fix Pop → −600.
- Play 0x619480: an anim → a controller + AddAnimation; a chore (all REUBEN idles) → remap "default"/"Default"/"DEFAULT" to the agent, `Chore::Play` 0x6eda60 at that priority, `Play`, `FadeIn(t)` 0x5fd080, flags |= 0x40 (**looping**).
- Fade-in 0x619b60: first idle in the slot: "Style Idle Transition In Time Override" (0 → instant) unless −1; a change: global override `[0xdafed4]` ≥ 0, else the group's `mIdleTransitionTimeOverride` (−1 in REUBEN), else pref "Style Idle Transition Time" (**0.2**, Project.lua:144); `mInstantChange` → 0; the old idle killed when the fade completes (0x6172f0 / 0x615880; INFERRED) or faded over 0.01 s at t = 0.
- No per-frame update: property-callback driven (flushes #1–#6); the idle chores are ordinary controllers.

## Q3. Persistence; StyleIdleUsePersistentBehavior

- `Style::AddController` 0x7ffb40 (per 0x1000 value at AddAnimation): owner set → log, reject (the second chore isn't registered); else owner = ctrl; for `Style Idle i` also set **Idles On = true** unless manual control (`[0xe0fce1]`) (0x4024b0 mode 1 → R local key); non-persistent only: register the key callback now.
- `Style::RemoveController` 0x800ab0 (from 0x95f5f0 at +0x90): per owned idle slot with no status or status id (+0x38) == −1 → **Idles On = false** (unless manual); non-persistent only: unregister, reset the key (0x40ba70), stop the slot (0x7fed60); clear owners (guide slots: owner only).
- Idles On callback 0x802810: true → `ReapplyAll` 0x7ff660 (each persistent index from the props, arg4 = 1; then the base idle); false → each persistent index null class → kill now; stop the base idle.
- The id at +0x38 comes from the old "Dialog System" 0xdd5a88 (0x606320), which has no instances in S1 → −1 → removal always turns idles off [INFERRED].
- `StyleIdleUsePersistentBehavior()` (0x78beb0 → 0x7fec20(1, −1)) sets all five bytes `[0xe0fcdc..e0]` = 1; S1 calls it at boot [LOCAL _project.pseudo.lua:156]. Then `Style::SetupAgent` registers the `Style Idle i` / `Style Guide i` / `User Idle i` callbacks at agent setup [EXE 0x8037cf–0x803e37]; removal doesn't reset keys or stop slots; values stay in R and the next Idles On re-applies them. `StyleIdleSetPersistentBehavior(i, b)` (0x78bee0) one byte; `StyleIdleSetManualControl(b)` (0x78bf30 → 0x7fec50) `[0xe0fce1]` (also all persistent when true); S1 Lua never calls it.
- Exchange → Exchange [INFERRED from frame order]: N+1 step 2 old +0x90 → Idles On false; FLUSH #1 idles killed; step 19 next chore registers → Idles On true; FLUSH #6 persisted values re-applied, idles restart instantly; N+2 step 16 new keys: same class no-op, different class crossfades ~0.2 s. When no style chore follows (free walk), the idle stays off and the base layer shows. Edge: a chore started from a +0x8c callback registers before the old leaves and is rejected; the old removal then turns idles off for its whole length.

## Q4. Reuben in the treehouse

| Chore | Reuben's values |
|---|---|
| cs_dragonCostume_2–_6 | REUBEN / **DisgustA**, REUBEN-BODY / **StandA** |
| _1 | NormalA → FearA → ConfusedA → … → AngryA |
| _7 | ConfusedA |
| _8–_11 | HappyA from 2.808 s |
| _12, _13, _17, _18 | NormalA |

After _5 / _6: `skM5_idle_reubenDisgustA.chore` (0.964 s, looped; `reuben_face_moodDisgustA.anm` + an embedded blink-like chore) and `skM5_idle_reubenStandA.chore` (2.667 s, looped). In _5 Reuben has no animation resources (his disgust face comes only from the idle); in _6 `skM5_reuben_toDisgustA.chore` (−0.5 → 0.75 s, prio 95) + `reuben_face_blinkDisgust.chore`, then only the DisgustA idle holds the face — the reported snap.

## Q5. Base layers

The idle runs at −600 (−601/−599 in transitions): above the Ver2 base layers (face −1001, walk idle −1000, base idle −999), below the walk path (−549), eyes (−548) and every chore (9900). Idles On false → the base layers (NormalA face) show again.

## Implementation checklist (Dart)

- Converter/slice: fix the StyleGuide reader (`mPaletteClasses`, groups, `mIdle`/`mTransitions`), export `json/style/*.style.json`; the slice closure follows `Style Guide*` values in the scene's chores and props to `<NAME>.style` and its idle/transition chores and anims (REUBEN, REUBEN-BODY, JESSE, JESSE-BODY, AXEL, AXEL-BODY, OLIVIA, OLIVIA-BODY, …).
- mcsm_chore: lifecycle events for 0x1000 values: `styleAdd(ctrl, agent, key)` at Play, `styleRemove(ctrl)` at +0x90; keep the kind-5 write to R.
- Style per agent (props inherit module_style.prop): guide[1..5], idleOwner, guideOwner; globals persistent[5], manual; `StyleIdleUsePersistentBehavior` / `StyleIdleSetPersistentBehavior` / `StyleIdleSetManualControl`; callbacks at setup on Idles On / Style Idle i / Style Guide i / User Idle i; styleAdd/styleRemove as Q3; apply(i) as Q2 (prop indirection, `.chore`/`.anm`, class lookup, same-class no-op, looping ChorePlay at −600 with the stacking rules, fades).
- Prefs (Project.lua): In 0, Out 0, Transition 0.2, Fix Pop true, Base Idle Transition 0.5.
- Re-check D1 with style idles on (cs_treeHouse_1 has style tracks for Olivia and Jesse).
- Open: the id source being −1 in S1; the `<name>.style` lookup (0x8043d0, StyleGuideMapper / `_styleOverrides.sgm`); 0x616440's combine; same-frame contribution of re-applied idles; group selection and alternate names.
