# Mouth shape: lip-sync vs mood mixing

S1 `GameApp.exe`. Research subagent report, saved by the executor. Disassembly dumps, the tools used and extracted data are off-repo, in `/Volumes/external/mcsm-data/research/2026-10-10/sp3b/mouth/`. This file holds RE notes only.

Tags:
- **P (PROVEN)**: read in code or data, with addresses.
- **I (INFERRED)**: a reading that fits the code but whose last step wasn't traced.

## Summary

- **Lip-sync priority (P).** Voice lines raise their resource controller's priority to **10000**, a constant (0x626edf, `.rdata` 0xc2d454). The lip-sync clip's values go into the speaking agent's normal per-name mixers under that controller.
- **How String/bool mixers combine (P).** The highest-priority group wins if its weight is at least half of the largest group weight, with the last entry winning inside a group. So lip-sync (10000) beats mood chores (95/98) for the whole line.
- **The include rule doesn't decide this.** The "non-skeletal values under an include are dropped" rule is controlled by the pref "Chore Agent Group Filter Includes Nonskeleton". `project_general.prop` sets it to **True**, so the rule does not drop the moods' mouth strings in the shipped game.

## 1. How a LanguageRes adds its lip-sync (P)

**Which functions.**
- `.lang` (LanguageRes) op-3 is 0x626e20 (registered at 0x414e5f; extension string "lang" at 0xc2d378).
- `.langres` (LanguageResource) op-3 is 0x62f640 (0x41532e, "langres"). It does the same thing; its priority constant is at 0xc2d450 = 10000.
- 0x7afa60 is **SoundEventData**'s op-3 (type init 0x581dc0, RTTI `.?AVSoundEventData@@`), not LanguageRes's.

**What 0x626e20 does,** with `info` = the AddToChoreInst block {agentInst, -, resource, rc, ...}:
1. If `obj+0xc` (alias ID) is not 0, it resolves the aliased LanguageRes through 0x532310.
2. **`rc.SetPriority(*(int*)0xc2d454 = 10000)`** (0x626ed6 → 0x5fc660). This overwrites the `mPriority` (1) that 0x6ed1a0 set, and re-sorts any mixers that hold `rc`.
3. `rc.flags |= 0x2000`. This is the voice/language category bit: it is the same bit set by `ControllerSetVoice` 0x74d308 and `ControllerSetLanguage` 0x74d698. For comparison, music is 0x10000 and ambient 0x80000. No mixer reads it.
4. Builds a 0x54-byte object (0x6d9600). Its +0x4c gets bit 1 from resource `mFlags & 0x100` and bit 2 from `& 0x200` (I: subtitle first/last), and it is attached to `rc` (0x62d000).
5. Resource `mFlags & 0x2` or `& 0x400` skips the animation part (0x627054..0x627062).
6. Gets the animation with 0x626a80(langres) (I: `mhAnimation`, else `<id>.anm`). **If there is no animation:**
   - it falls back to "Mumble Mouth Animation" / "Phoneme" handling (0x627128, key Symbols 0xdd56a0..0xdd56b8 = "Phoneme Table", "Phoneme Enable", "Mumble Mouth Animation", "Phoneme Base Animation");
   - these are null in S1 (audio report).
7. **Choosing the path:**
   - `wa` = the agent's WalkAnimator component (type 0x4f05c0).
   - `talking` = `wa && wa.HasTalkingIdle()` (0x6df040 checks the agent prop "Talking Idle", 0xdd5a18 ← 0xc2f254).
   - **LipSync 2.0 path:** taken if `LipSync2Enabled()` (0x7fa450, byte 0xe0fca0) is true and `talking` is false. It goes to the LipSync2 component (type 0x62d9f0, RTTI `.?AVLipSync2@@`) through 0x7fc4c0.
   - **Classic path otherwise:** it calls the animation's **meta-op 3 with the same `info`** (0x62776d). For an Animation that is 0x569ab0 → 0x7df970 per value.
   - Then, if the agent prop "Phoneme Base Animation" (0xdd56b8) is a valid handle, it is added the same way (0x6277e8..0x62782d).
8. Unless `langres+0x10 & 0x10`, it adds the voice through the sound-event helpers 0x7afe90 / 0x7afd10 / 0x6262e0 plus op-3.

**The LipSync 2.0 pref.**
- Byte 0xe0fca0 is written only by callback 0x7fa460. That callback is registered at 0x7fa570 on the GetPreferences set for key "Enable LipSync 2.0" (0xc587ac).
- `project_lipsync2.prop` sets it to False. So S1 takes the classic path.

**Result for `cs_treeHouse_1` / Olivia.** The lip-sync value `Speaker - Mouth Shape` (KeyframedValue<String>, flags 0x5080000) is added:
- to Olivia's per-name String mixer in the exchange chore's ChoreAgentInst (the same mixer the moods feed);
- under controller `rc_lang`: priority 10000; contribution = the LanguageRes `contribution` curve (0 → 1 at 6.03 s, 1 → 0 at 13.45 s, linear keys) × the chore chain; resource time = Time × `mResLength`;
- with no mask (empty include; the default weight array 0xe0e560 is filled with 1.0 by 0x568960).

After the clip's last key (`Default` at the clip length), the clip holds `Default` at full weight until the block ends.

## 2. The String and bool mixers (P)

**Locations.**
- `AnimationMixer<String>` vtable 0xc60bfc; slot +0x20 = 0x931f90 → **0x92c5d0**.
- `AnimationMixer<bool>` vtable 0xc60bb4; +0x20 = 0x9306e0 → **0x9253d0**. It runs the same algorithm (12-byte accumulator).
- The float mixer is 0x930d40 → 0x926aa0 (see REPORT-chores §6).
- The String accumulator is 0x40 bytes: {String value @0, String additive @0x1c, float contribution @0x38, float additiveMix @0x3c}.

**Rebuild (0x6b3710, run when mixer flag 0x8000 is set).**
- An entry goes to the inactive list if its value has flag 1 (disabled) or its controller's contribution (+0x20) is < 1e-5. Otherwise it is sorted in by controller priority, highest first, with ties keeping insertion order (0x6b3680).
- `mixer+0x34` = the lowest priority among entries whose value is additive (0x10000) or whose controller's additiveMix (+0x4c) is < 1. It is 9,999,999 when there are none.
- The mixer's own flag 0x10000 is set if any such entry exists. Flag 0x1 is set when no entries are active.

**ComputeValue(out, &wParent).**
```
if count == 0: out.contribution = 0; return
groups = []; remAdd = 1; grpAddMin = 1; maxW = 0
for e in active (priority desc):
    if e.prio != curPrio: closeGroup()
    c = (ctrl.flags & 0x1000000) ? ctrl.effContribution(+0x48) : 0
    w = *e.mask(+0x20) * c * wParent
    if (mixer.flags & 0x40000) and ctrl paused: continue
    r = {value: "", contribution: 0, additiveMix: 1}
    e.value.ComputeValue(&r, ctrl, ctrl.time(+0x18), &w)   // vtable +0x20
    if r.contribution > 1e-5: keep r in the group; sumW += r.contribution
    grpAddMin = min(grpAddMin, 1 + (r.additiveMix * ctrl.additiveMix(+0x4c) - 1) * w)
closeGroup():
    remAdd *= grpAddMin; grpAddMin = 1
    if the group has kept entries:
        gVal = value of the LAST kept entry      // String*float (0x930ee0) returns a copy; bool: the last one is assigned
        gW   = max contribution in the group
        groups.push(gVal, gW); maxW = max(maxW, gW)
        if prio >= mixer+0x34: stop if gW > 0.99999 and remAdd < 1e-5   // additive layers below still pending
        else:                  stop if gW > 0.99999
after all entries: closeGroup()
if groups and maxW > 0:
    out.value = groups[last].value                 // the lowest group processed
    for k = last-1 .. 0:                           // the highest priority is checked last, so it wins
        if groups[k].w / max(maxW, 1e-6) >= 0.5: out.value = groups[k].value
out.contribution = maxW; out.additiveMix = grpAddMin * remAdd; out.additive = ""
```

**Consequences.**
- There is no weighted blend of strings or bools:
  - inside one priority, the last-inserted entry with weight > 1e-5 wins;
  - across priorities, the highest group with relative weight ≥ 0.5 wins.
- The "≥ 0.5" rule compares a group's weight with the largest group weight. It has nothing to do with additive values.
- **Nested chores.** A nested chore's mixer reports contribution = its largest group weight. That includes `c_rc` twice: once through parenting of the inner controllers, once through `wParent`. This only matters for the 0.5 comparison.
- **Treehouse example.** Olivia's mood chores 112 (`toConfusedA`) and 117 (`toSternA`), both at priority 95, overlap from 10.34 to 10.88 s. The one listed later (117) gives the mood mouth while both are active. Lip-sync, when active, beats both.

## 3. KeyframedValue<String>::ComputeValue (0x8c8270, P)

**Vtable.** The AnimatedValueInterface subobject's vtable is 0xc5f60c, slot +0x20.

**Layout.** Samples are 0x2c bytes: time @0, inverse span to the next key @4, tangent mode @0xc, String @0x10. The sample count is at +0x54 and the array at +0x5c.

**Evaluation.**
- No keys → empty value.
- Before the first key, or only one key → the first value. After the last key → the last value.
- Between keys (binary search):
  - previous key's mode 1 (step) → the previous value;
  - mode 2, or 2→1 → an interpolation helper (0x8c62f0);
  - modes 3/4 → a 4-point helper.

  Every mouth key in the treehouse uses mode 1.

**Additive values.** If the value's flags include **0x10000**, the result goes to `out+0x1c` (the additive slot) with `out.contribution = 0` (0x8c836f..0x8c8390, 0x8c87bf..0x8c87da). Otherwise it goes to `out+0` with `contribution = *w`.

**So:**
- Additive String tracks never show.
- Single-key tracks act as constants at full weight; there is no special case for them.
- The mbNoPose single-key skip (controller bit 0x1) is never set in the treehouse.

## 4. The include rule for property values (P, with the I noted)

**Where values are kept or dropped (0x7df970).** Once an include map is non-empty (`resource+0x104`), the path depends on the value's kind and on whether the agent has a skeleton:

| Kind | Path |
|---|---|
| 0x40..0x60 | component path |
| 3/9 with a skeleton | single-bone path |
| 8 (pose) with a skeleton | per-bone mask |
| anything else, including kind 5 properties | **0x7e04f6:** `keep = 0x4036c0() \|\| (receivingChoreAgent.mFlags & 2)`; when kept, no mask is attached |

**The flag.**
- 0x4036c0 returns byte 0xdd13f8. It is written only by 0x4036b0.
- 0x4036b0 is the key callback registered at 0x405d13..0x405d26, inside boot function 0x405170, on the GetPreferences set. That set is 0x403540 → 0xdd1524, the same set the Lua `GetPreferences` (0x756160) returns.
- The key is the Symbol 0xdd1658 ← "Chore Agent Group Filter Includes Nonskeleton" (0xc2cea4), crc64 `a630f7d394b1d054`.

**Its value.**
- The compiled-in default is 0 (false).
- **`project_general.prop` sets it True** (data, P). No other S1 prop or Lua sets it.
- I: the prefs file is applied after the callback is registered. 0x405170 registers callbacks first, then loads `project.prop` (0x406002) and `project_general.prop` (0x4061e6); `project_*.prop` are globbed at 0x407ae5.

**Does it reach nested mixers? Yes.**
- At 0x7e08d5..0x7e09b6, a per-name mixer is looked up by (name, value type, kind, `flags & 0x180000`), using 0x568c80. When it is created (type op 7), it takes `mixer.flags |= value.flags & ~0x4000`. So a nested String mixer carries kind 5 and is tested at 0x7e04f6 at the outer level.
- The rule also applies at the inner level. Every face resource inside `skM1_olivia_to*A.chore` (the `jesse_face_mood*A.anm` clips) has a non-empty include.
- With the pref True, both levels keep the String. With it False, both levels would drop it. That would make every mood clip's mouth key dead data, which supports True.

## 5. Mouth.lua (P, S1 bytecode disassembly)

**On agent setup** (`EngineAddOnAgentSetupCallback`):
1. Return unless the props have the globals `speaker` and `module_skeleton`, and `Skeleton File` is set.
2. Build `agent.mPropKeys[shape] = Symbol("Mesh " .. FileStripExtension(ResourceGetName(skel)) .. "_mouth" .. shape .. " - Visible")` for each of the 15 shapes (AA, Default, EE, FV, Happy, HappyB, HappyC, I, LL, MM, None, O, Scared, SH, U), keeping only keys that are in `PropertyGetKeys(props)`.
3. If AA's key is missing, return with no callback.
4. `PropertyRemove(props, "Speaker - Mouth Shape")`. This drops the local key. `speaker.prop` defaults it to "".
5. `PropertyAddKeyCallback(props, "Speaker - Mouth Shape", OnSetMouthShape)`, then call it once with `PropertyGet(...)`.

**OnSetMouthShape(key, v):**
```
if v == "" or v not in the 15 shapes: v = "Default"
elif mPropKeys[v] == nil: v = (v == "HappyB" or v == "HappyC") ? "Happy" : "Default"   // single step, no re-check
for shape, sym in pairs(mPropKeys): PropertySet(props, sym, shape == v)
```

**Edge case.** If the fallback shape itself has no mesh, every mouth mesh is hidden. Mouth.lua has no separate mood or lip-sync handling: it only sees the mixed property.

**Callback firing.** `project_general.prop` has "Enable Callbacks For Unchanged Key Sets" = False. I: the callback fires only when the value changes.

## 6. Value flags (`AnimationValueInterfaceBase.mFlags`, +0x10 in the value)

| Bits | Meaning |
|---|---|
| top byte (byte +0x13) | value kind. P: 0x05 for property/String values; 7 is dropped (0x7dfa8d); 4 = mover; 3/9 = bone; 8 = pose |
| 0x80000 | P: set by the Animation loader at 0x5699da when neither 0x80000 nor 0x100000 is set; part of the mixer key (0x7e0931). It does not change how values mix. Community name "RuntimeAnimation" [SRC]. |
| 0x100000 | P: on control curves (Time 0x1100000, contribution 0x2100000); also part of the mixer key |
| 0x10000 | P: additive. KeyframedValue routes it to the additive slot (§3). The mixer's own 0x10000 is recomputed in 0x6b3710. |
| 0x8000 | P: mixer dirty (rebuild) |
| 0x40000 | P: skip entries on paused controllers |
| 0x4000 | P: masked out when a value's flags are copied to a new mixer |
| 0x1 | P: disabled |

**Treehouse census.**

| Flags | Where |
|---|---|
| `0x5080000` | all 199 lip-sync clips (many keys); 26 mood/blink face clips (single key) |
| `0x5090000` | two `_add` body gestures (`skM1_minecraftGMStandA_cheer_add`, `skM1_jesseStandA_laugh_add`), whose mouth keys are never applied |

No bit makes mood or single-key values yield to lip-sync.

## 7. Corrections to earlier reports

- **REPORT-chores §2 / REPORT-chore-nesting §5:** 0x7afa60 is SoundEventData's op-3. LanguageRes is 0x626e20 and LanguageResource is 0x62f640.
- **REPORT-chores §7:** the global flag 0xdd13f8 is the pref "Chore Agent Group Filter Includes Nonskeleton". Its compiled default is false, but `project_general.prop` sets it **True**.
- **REPORT-chores §12 / open question 7:** the String/bool rule is "highest priority group with relative weight ≥ 0.5; last entry wins within a priority". It is not "TE's ≥ 0.5 rule for additive values". Additive String/bool values are ignored.
- **REPORT-audio:**
  - Project.lua's `SetPreference` block (lines 125–148, including "Enable LipSync 2.0" = false) runs only `if IsToolBuild()` (`TEST R4 C=0`; it jumps to 105 when false).
  - In the shipped game the value comes from `project_lipsync2.prop` (False).
  - Open question 6 is answered by §1–2.

## 8. What `mcsm_chore` should do

- **LanguageRes resources:**
  - after creating the resource controller, set its priority to 10000;
  - add the lip-sync clip's values (and "Phoneme Base Animation" if set) through the normal Animation AddToChoreInst, using the LanguageRes's own agent instance, resource and controller.
- **Include rule:** treat "Chore Agent Group Filter Includes Nonskeleton" as **true**. Non-skeletal values under a non-empty include are kept, unmasked, at both the inner and outer level. Stop dropping them.
- **String/bool mixers:** implement §2 exactly:
  - priority groups, last kept entry wins inside a group, group weight = maximum;
  - early stop at weight > 0.99999, depending on the additive threshold;
  - final pick = highest group with weight ÷ maxW ≥ 0.5, else the lowest group processed;
  - output contribution = maxW.
- **Keyframed String/bool values:** if the value has 0x10000, return contribution 0 and leave the main value unset.
- **Mouth.lua:** apply §5's rule on value change.

## 9. Open items

- **Agent-level merge (0x95fae0 → 0x7dbab0 / 0x7dad10, partly read).** I: per-chore mixers compete by chore controller priority with the same String rule. The exchange chore must outrank the `Walk Animation - Idle Face` chore (`<char>_face_default`, whose own Default track is at 100000 inside that chore), or the idle face would mask lip-sync. That needs the dialog exchange chore priority and the WalkAnimator idle-face priority (REPORT-chores open question 1).
- **LanguageRes `additive` curve.** LanguageRes resources have none. The initial `rc+0x4c` is assumed to be 1.
- **KeyframedValue<bool>::ComputeValue (0x7d4f00).** I: it handles additive values the same way as String.
- **Prefs load order (I).** That the `project_*.prop` values reach the prefs set after the callbacks are registered is inferred from the order inside 0x405170. The parent-add mechanism was not traced.
- **0x626e20 details:** the 0x54-byte subtitle(?) object and the 4-byte object data (Symbol 0xe017ec) were not identified.

## Files (off-repo, `/Volumes/external/mcsm-data/research/2026-10-10/sp3b/mouth/`)

- **Disassembly:** `fn_626e20.asm`, `fn_62f640.asm`, `fn_7afa60.asm`, `fn_92c5d0.asm` (String mixer), `fn_9253d0.asm` (bool mixer), `fn_926aa0.asm`, `fn_930d40.asm` / `fn_931f90.asm` / `fn_9306e0.asm` (thunks), `fn_8c8270.asm` (KeyframedValue<String> eval), `fn_6b3710.asm` (mixer rebuild), `fn_95fae0.asm`.
- **Tools:** `tools/cs.py` (strings / dwords at virtual addresses), `tools/vtbl.py` (RTTI → vtable).
- **Data:** `pj/json/prop/` (JSON of `project_general`, `project_lipsync2` and `speaker` props) and `ex_lua/` (decrypted S1 Lua). Both are game-derived and stay off-repo.
