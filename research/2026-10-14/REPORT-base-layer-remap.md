# Base-layer chore remap (spec episode-m0 R7)

2026-10-14. GameApp.exe (S1, PE32). Disassembly `research/2026-10-10/anim-translation/full_text.asm`; excerpts and census scripts in this folder. Tags: **[EXE addr]** read in machine code here, **[EXE prior]** from an earlier report/doc, **[LOCAL]** measured on slice data, **[INFERRED]** reasoning.

## Answer in one paragraph

The WalkAnimator plays all its chores (`Walk Animation - Idle`, `- Idle Face`, `- Eyes`, `- Forward`, `Talking`/`Talking Idle`) through one remap object it owns (WalkAnimator+0xc0). That remap is the agent's **`Idle Agent Remap`** property (a `Map<String,String>`, default `{}` in `module_walk_animator.prop`), copied in, with **`default` → the owner's name** inserted last, so it overrides any `default` entry. The `Idle Agent Remap` key callback 0x6dcde0 builds it. The engine does not remap the chore's first or only agent, and it does not match by skeleton or prop. Every chore agent is looked up in that map by its exact, case-sensitive name. A hit uses the mapped name. A miss keeps the chore agent's own name. The result must then name a live scene agent, found case-insensitively, or that chore agent is skipped. This covers chores with several agents: each agent is mapped on its own. For example, `genericFemale_eyes_default.chore` has `GenericFemale` and `obj_lookAtGenericFemale`, which become `GenericFemaleFair01` and `obj_lookAtGenericFemaleFair01`. The whole map is also copied into the ChoreInst's remap, so the procedural look-at's `Target Agent` (`obj_lookAtGenericFemale`) is translated the same way at 0x826e05/0x828021. In Ep101 the data supports this: the fair NPCs, Fanboy, Fangirl, Usher2 and others carry exactly these maps. In ForestStage the traced rule turns the 46 "drives no agent" slots into 0. The treehouse is unchanged (13 slots, none retargeted). Style idles use a different path, a fresh `{default, Default, DEFAULT}` → agent map with no `Idle Agent Remap`, which `style.dart` already does.

## 1. The traced rule

### 1.1 The WalkAnimator's key callbacks

- **Symbols.** Static initializers 0xc045c0–0xc0479f construct the WalkAnimator's key Symbols (`call 0x43a660` on 0xdd5988 + 8·i from the strings at 0xc2f080…). [EXE]

| global | key | callback (registered at) |
|---|---|---|
| 0xdd59a8 | Walk Animation - Forward | 0x6ddbb0 (0x6dfd90) |
| 0xdd5a70 | **Idle Agent Remap** | **0x6dcde0** (0x6dffaf) |
| 0xdd59c8 | Walk Animation - Animation Set | 0x6de760 (0x6e001c) |
| 0xdd5998 | Walk Animation - Idle | 0x6dd2d0 (0x6e0089) |
| 0xdd59a0 | Walk Animation - Idle Face | 0x6dd780 (0x6e00f5) |
| 0xdd5990 | Walk Animation - Eyes | 0x6de120 (0x6e0162) |
| 0xdd5a18 | Talking Idle | 0x6de540 (0x6e01cf) |
| 0xdd5a10 | Talking | 0x6df450 (0x6e023b) |

- **`WalkAnimator::SetAgent` (0x6dfca0).** It stores the agent at this+0xc (0x6dfd23) and sets this+0xd4 = 1 (0x6dfd40). Each callback is registered on the agent's property set (agent+0x58) with `0x428960`, which appends a per-key node at the tail of the set's list (0x4289ea–0x428a0b). Then `0x42c6a0(this)` at 0x6e0654 → `0x42b7d0(owner, 0)` runs this owner's callbacks with their current values, walking the nodes in list order (0x42b7e3–0x42b8d1). Last, this+0xd4 = 0 (0x6e065c). [EXE]
- **Order.** `Idle Agent Remap` is registered before Idle, Idle Face, Eyes and Talking Idle, so the remap is filled before the base layers first play. That holds if no earlier owner has already created those keys' nodes on the agent's set. [EXE order; the caveat is INFERRED]

### 1.2 The `Idle Agent Remap` callback (0x6dcde0)

- It copies the new value into this+0xc0/0xc4. If the source differs (0x6dce27–0x6dce30), it erases the old tree with `0x4fe2d0` (0x6dce3f), copies with `0x427540` (0x6dce4a), then calls `0x43aee0(this+0xc0, value)` (0x6dce59). A null value (key absent) also takes this path (0x6dce18–0x6dce24). [EXE; the helpers' exact semantics are INFERRED from shape]
- If an agent is set (this+0xc ≠ 0, 0x6dce5e), it builds the String `"default"` (0xc2ca8c, length 7; 0x6dce67–0x6dce9e). It then does `map[“default”]` with `0x58c530` on this+0xc4 (0x6dcedd) and assigns the agent's name (agent+0x28) with `0x402770` (0x6dcee5–0x6dceeb). So `default` → owner is written **after** the copy. [EXE]
- If this+0xd4 == 0, i.e. a live change rather than SetAgent, it sets the flag, re-fires all of this WalkAnimator's callbacks (`0x42c6a0` at 0x6dcf5a), and clears the flag. [EXE]
- **Live layers are not restarted.** The base-layer callbacks return early when a controller exists and the AnimOrChore value is unchanged (Idle: 0x6dd34f–0x6dd390). A runtime change of the remap therefore only affects chores started later. [EXE]

### 1.3 Every WalkAnimator chore play passes this+0xc0 as the remap

The remap is `Chore::Play`'s third argument (0x6eda60: out, priority, **remap**, controller, 0, 0, bypass = 0):

| handler | Play call | remap arg | priority |
|---|---|---|---|
| Idle 0x6dd2d0 | 0x6dd737 | `add edi,0xc0` 0x6dd729 | [0xc2d424] = −1000 |
| Idle Face 0x6dd780 | 0x6ddb70 | `add edx,0xc0` 0x6ddb62 | −1000, or [0xc2d428] = −1001 when [0xdd5a84]&1 (0x6ddb02–0x6ddb19) |
| Eyes 0x6de120 | 0x6de507 | `add ecx,0xc0` 0x6de4f9 | [0xd892e0] = −598 |
| Forward 0x6ddbb0 | 0x6ddfa5 | `lea eax,[edi+0xc0]` 0x6ddf97 | [0xd892dc] = −599 |
| Talking / Talking Idle via 0x6dcf90 | 0x6dd262 | `add eax,0xc0` 0x6dd255 | [0xc2d42c] = 10000 |

[EXE; the priority values were read from the PE .data.]

### 1.4 How `Chore::Play` applies the remap

- **Empty map.** `Chore::Play` treats a remap whose size field (+0xc) is 0 as null (0x6edb9a–0x6edba7). Otherwise it passes the remap to agent creation `0x7dd560` (0x6edbd2). Because SetAgent always adds `default`, the WalkAnimator's remap is never empty. [EXE]
- **Per-agent lookup (0x7dd560), for each chore agent:**
  - Its name comes from `0x6f4870`.
  - It is looked up in the remap: std::map lower_bound `0x424440`, then a byte compare `0x402ba0`, which is case-sensitive (0x7dd69f–0x7dd72f).
  - On a hit the name becomes the mapped value (node+0x28, 0x7dd72f). On a miss it stays the chore agent's own name.
  - An empty name is skipped (0x7dd7d4). The name `"__skip"` (0xc56f40) is skipped (0x7dd7f6–0x7dd854).
  - The scene agent is found by name with `0x4ec9d0` (0x7dd876). A missing agent skips that chore agent unless its mFlags has bit 4 (0x7de0fe–0x7de119). [EXE; the case-insensitive agent lookup is EXE prior, narrative.md "Instancing per agent"]
- **The ChoreInst copy (0x7de286–0x7de36c).**
  - The play remap is first inverted into a temporary map, tmp[to] = from (0x7de2b0–0x7de2de: `0x58c530(node+0x28)` = node+0xc).
  - `CreateAgentInst` 0x7dd140 receives tmp. It sets the ChoreInst remap map[choreAgent] = sceneAgent (0x7dd182–0x7dd19d), then map[tmp.value] = tmp.key for every entry (0x7dd1a2–0x7dd218).
  - Net effect: the ChoreInst's map (+0x10, resolved by `0x7dce00`, own map then parent +0x34) holds **every** play-remap pair, including pairs for names that are not chore agents.
  - Edge case: two remap keys with the same target collapse to the key that sorts last. No Ep101 `Idle Agent Remap` has duplicate values. [EXE; LOCAL: 0 duplicates]
- **Look-at targets.** The procedural look-at resolves its `Target Agent` (+0x38, EXE prior REPORT-lookat §1) through `0x7dce00` with recursion. Callers: 0x826dfc–0x826e05 and 0x82801b–0x828021, plus 0x82418e for a remapped map. This happens **before** the camera test at 0x826e4c. [EXE]
  - Aside: at 0x826e4c–0x826e72 that test is a full-string equality with `"cam"` (0xc2fef0), not a `cam…` prefix. REPORT-lookat says "prefix", so this is worth a separate check.

### 1.5 What this rules out

- **Not "first/only agent → owner".** Agents are mapped by name only.
- **Not "only `default`".** Any key in `Idle Agent Remap` maps.
- **Not by skeleton or prop.** Nothing in 0x6dcde0 or 0x7dd560 looks at either.
- **Chores with several agents.** Each agent is mapped on its own. Unmapped names that are real scene agents are driven as named; for example `Axel_eyes_default.chore`'s `Axel`, and `skM5_idle_reubenStandA_dragonAttached.chore`'s `obj_headDragon`/`obj_wingsDragon`. Unmapped names with no scene agent are skipped.

### 1.6 Style idles are a separate path

`Style` plays its idle through `0x6eda60` at 0x619aee. Its remap is a fresh local map holding `"default"`, `"Default"` and `"DEFAULT"` → the agent's name (0x61980e, 0x6198b7, 0x619960; each `0x58c530` + `0x402770` with agent+0x28). It does **not** use `Idle Agent Remap`. `packages/mcsm_game/lib/src/style.dart` already does exactly this; no change is needed there. [EXE]

## 2. Data census (Ep101 slice) [LOCAL]

`census.py` and `census2.py` (outputs `census.json` and `census2.json`):

- **Method.** For every `character` agent in `slices/ep101/manifest.json`, each base-layer key is resolved the way `SliceIndex.agentValueOf` does it (scene keys, then props with their parents). Each chore's agents come from `json/chore`. Runtime look-at targets count as existing, following `lookat_targets.dart` (`obj_lookAt<Name>[Eyes]` for agents with `Eye Look-At Properties`).
- **"Current"** = remap `{default: owner}`. **"Exe"** = `Idle Agent Remap` + `{default: owner}`.

**All of Ep101:**

| | slots |
|---|---|
| Base-layer chore slots (Idle / Idle Face / Eyes) | 878 |
| Slots with a non-`default` chore agent | 801 (most address their own name, e.g. `Jesse`) |
| Owners resolving `Idle Agent Remap` | all 878 (`module_walk_animator.prop` default `{$map: []}`) |
| Current rule: drives nothing | 370 |
| Exe rule: drives nothing | 51 |
| Rule retargets the slot | 346 |
| — from nothing to the owner | 319 |
| — from a **different** live agent to the owner | 21 |

- **The 21 wrong-agent slots.** Today these base layers drive the wrong agent. For example, Usher2's three base layers drive `Usher`, and in `adv_wildernessTile` the base layers of `GenericFemaleFair01`, `GenericMaleFair01`, `GenericFemale01` and others drive the literal `GenericFemaleFair`, `GenericMaleFair` and `GenericFemale` agents.
- **The 51 that stay empty** are all in `ui_keyArt` and `ui_diorama`. Owners such as `Jesse_episode1` play chores that address `Jesse` with no remap entry and no `Jesse` agent in those scenes, so the exe drives nothing there either.
- **`Idle Agent Remap` values across 893 agents that have the key:** 739 empty, 137 with 2 entries, 17 with 3. No `default` key, no `__skip`, no duplicate values.

**Treehouse (adv_forestTreehouse):** 13 slots, 0 driving nothing under either rule, 0 retargeted. Every chore addresses its owner by name, plus `obj_lookAt<Name>[Eyes]`, or `default` (`fx_cloud_idle.chore`).

**ForestStage (adv_forestStage):** 78 slots. Current rule: 46 drive nothing (the 46 warnings). Exe rule: 0.

| chore | key | chore agents | owners | `Idle Agent Remap` → exe target |
|---|---|---|---|---|
| genericFemale_face_default | Idle Face | 1: GenericFemale | GenericFemaleFair01–10 | GenericFemale → GenericFemaleFairNN |
| genericFemale_eyes_default | Eyes | 2: GenericFemale, obj_lookAtGenericFemale | GenericFemaleFair01–10 | → GenericFemaleFairNN, obj_lookAtGenericFemaleFairNN; look-at target obj_lookAtGenericFemale → obj_lookAtGenericFemaleFairNN |
| genericMale_face_default | Idle Face | 1: GenericMale | GenericMaleFair01–10 | GenericMale → GenericMaleFairNN |
| genericMale_eyes_default | Eyes | 2: GenericMale, obj_lookAtGenericMale | GenericMaleFair01–10 | → GenericMaleFairNN, obj_lookAtGenericMaleFairNN; target likewise |
| genericMaleFair_face_default | Idle Face | 1: GenericMaleFair | Fanboy | → Fanboy |
| genericMaleFair_eyes_default | Eyes | 2: GenericMaleFair, obj_lookAtGenericMaleFair | Fanboy | → Fanboy, obj_lookAtFanboy; target → obj_lookAtFanboy |
| skM1_idle_genericMaleFair | Idle | 1: GenericMaleFair | Fanboy | → Fanboy |
| genericFemaleFair_face_default | Idle Face | 1: GenericFemaleFair | Fangirl | → Fangirl |
| genericFemaleFair_eyes_default | Eyes | 2: GenericFemaleFair, obj_lookAtGenericFemaleFair | Fangirl | → Fangirl, obj_lookAtFangirl; target → obj_lookAtFangirl |
| skM1_idle_genericFemaleFair | Idle | 1: GenericFemaleFair | Fangirl | → Fangirl |

The fair NPCs' Idle slot is empty in ForestStage (their body pose comes from elsewhere). The other 32 ForestStage slots (Jesse, Axel, Olivia, Petra, Lukas, Reuben, Maya, Gill, Aiden, Announcer, clouds) address their owner by name or as `default` and are unchanged. `skM5_idle_reubenStandA_dragonAttached` (3 agents: Reuben, obj_headDragon, obj_wingsDragon) drives all three by name under both rules.

## 3. Proposed change

### 3.1 `packages/mcsm_runtime/lib/src/runtime.dart`

```dart
  /// The WalkAnimator's chore remap (this+0xc0; `Idle Agent Remap`
  /// callback 0x6dcde0): the agent's `Idle Agent Remap` pairs, then
  /// `default` → [agent] written last (it wins). Every WalkAnimator chore
  /// (Idle 0x6dd737, Idle Face 0x6ddb70, Eyes 0x6de507, Forward 0x6ddfa5,
  /// Talking 0x6dd262) plays with it; keys match case-sensitively (0x7dd6ac).
  static Map<String, String> walkAnimatorRemap(
    String agent,
    Object? idleAgentRemap,
  ) {
    final out = <String, String>{};
    final pairs = switch (idleAgentRemap) {
      {r'$map': final List l} => l,
      final Map m => [for (final e in m.entries) [e.key, e.value]],
      _ => const [],
    };
    for (final p in pairs) {
      if (p case [final String from, final String to]) out[from] = to;
    }
    out['default'] = agent;
    return out;
  }
```

`startBaseLayer` takes the remap and stops hard-coding `{'default': agent}`:

```dart
  ChoreHandle? startBaseLayer(
    String agent,
    String key,
    Object? value, {
    int? priority,
    Map<String, String>? remap, // the session passes its live value
  }) {
    ...
        final h = playChore(
          f,
          priority: ...,
          loop: true,
          remap: remap ??
              walkAnimatorRemap(
                agent,
                slice.agentValue(agent, 'Idle Agent Remap'),
              ),
        );
```

- `startBaseLayersFor` needs no change, because the default reads the slice.
- Keep the "drives no agent" warning. It stays correct for the 51 key-art/diorama slots.
- Update the doc comment ("prop chores address their owner as `default`") and narrative.md's [LOCAL] line 161 ("Chores referenced from an agent's props address that agent as `default`"). That line is wrong for 801/878 Ep101 slots. Replace it with this rule, tagged [EXE 0x6dcde0, 0x7dd560].

### 3.2 `packages/mcsm_game/lib/src/session.dart`

- **`_syncBaseLayer`.** Pass `remap: Runtime.walkAnimatorRemap(a.name, propsOf(a).get(symbolOfLua('Idle Agent Remap'))?.value)`. That reads the runtime set, so a Lua `AgentSetProperty` of the map is seen. Runtime Map values are `{$map: [[k, v], …]}` (containers.dart:88), and the helper accepts that shape.
- **`initAgent`.** Also register a key callback on `Idle Agent Remap` that calls `sync()` for the three base-layer keys. This reproduces the re-fire at 0x6dcf5a. `_syncBaseLayer` already returns early for the same file with a live layer, which matches 0x6dd390, so running layers keep their old instance as in the exe. Order: register it before the base-layer keys, as the exe does (0x6dffc4 < 0x6e009e).

### 3.3 `packages/mcsm_chore` look-at target

- **Change.** In `engine.dart` (~line 343), resolve the target through the instance's remap chain before the lookup: `input?.call(ai.sceneAgent, spec.withTargetAgent(ai.inst.resolveAgent(spec.targetAgent)))`. You could instead give `LookAtSpec` a resolved name. Do this before the `cam` test in `lookAtDirection`, as at 0x826e05 → 0x826e4c.
- **Why.** Without it, the fair NPCs' eyes chores instance correctly but their look-at targets `obj_lookAtGenericFemale`/`…Male`/`…MaleFair`/`…FemaleFair` are "not found". With it they resolve to the runtime targets `obj_lookAt<Owner>`.
- **Already in place.** `ChoreInst` copies the whole play remap into `_remap` (`_remap.addAll(remap)`), which matches 0x7dd140's extra pairs. Optional fidelity: the exe's tmp inversion collapses duplicate targets; there are none in the data.

### 3.4 Not changed

`style.dart` already uses `{default, Default, DEFAULT}` (0x619aee path). The montage's own `default` remaps are not WalkAnimator plays.

## 4. Test cases

**Unit tests, `mcsm_runtime/test` (SliceFixture + chore_json):**

1. **Remap by name.** Character `GenericFemaleFair01` has `Idle Agent Remap` `{$map: [[GenericFemale, GenericFemaleFair01], [obj_lookAtGenericFemale, obj_lookAtGenericFemaleFair01]]}` and `Walk Animation - Idle Face` → a chore with one agent `GenericFemale`. `startBaseLayer` instances one agent on `GenericFemaleFair01` and logs no "drives no agent".
2. **Several agents.** The eyes chore has agents `[GenericFemale, obj_lookAtGenericFemale]` and both scene agents exist. Expect instance agents `[GenericFemaleFair01, obj_lookAtGenericFemaleFair01]` in chore order, `inst.resolveAgent('obj_lookAtGenericFemale') == 'obj_lookAtGenericFemaleFair01'`, and priority −598.
3. **`default` always wins.** `Idle Agent Remap` `{default: Reuben}` on `Jesse`, with a chore whose agent is `default` → drives Jesse. `walkAnimatorRemap('Jesse', {$map: [[default, Reuben]]})['default'] == 'Jesse'`.
4. **Empty or absent map is the current behaviour.** `{$map: []}` or null gives `{default: Jesse}`. The treehouse capture stays byte-identical to `captures/perfA-old` (spec R9).
5. **Unmapped names.** A chore agent `Axel` on owner `Axel` with no entry drives Axel. A chore agent `Jesse` on owner `Jesse_episode1` with no `Jesse` agent keeps the "drives no agent" warning.
6. **Case-sensitive keys.** `{$map: [[genericfemale, X]]}` does not map `GenericFemale`, so it is skipped and warns.
7. **`__skip`.** `{$map: [[GenericFemale, __skip]]}` gives no instance for that chore agent (0x7dd7f6).
8. **Wrong-agent case.** Scene agents `Usher` and `Usher2`. Usher2 has `{Usher: Usher2, obj_lookAtUsher: obj_lookAtUsher2}` and its base layers use `usher_*` chores. Expect them to drive Usher2 only, and Usher's own layers to be unaffected.

**Engine test, `mcsm_chore`:**

9. A look-at resource with Target Agent `obj_lookAtGenericFemale`, played with the remap above → `lookAtInput` receives `obj_lookAtGenericFemaleFair01` and no "look-at target … not found" problem is logged.

**Session test, `mcsm_game/test/walk_animator_test.dart`:**

10. Setting `Idle Agent Remap` at runtime while the layers live does not restart them (same `baseLayers[key]` instance). A subsequent new `Walk Animation - Idle` value plays with the new map.
11. A remap change after a layer was killed restarts it with the new map, mirroring the re-fire at 0x6dcf5a reaching a handler with no controller.

**Data tests, ep101 slice:**

12. **ForestStage.**
    - 0 "drives no agent" warnings, down from 46.
    - Every `GenericFemaleFairNN`, `GenericMaleFairNN`, Fanboy and Fangirl face/eyes layer drives its owner.
    - Fanboy/Fangirl idles drive Fanboy/Fangirl.
    - No look-at "not found" problems for `obj_lookAtGeneric*`.
13. **Treehouse.** Base-layer instance agents are identical before and after (13 slots).
14. **Census guard.** Over all 3D Ep101 scenes the rule leaves only the ui_keyArt/ui_diorama slots inert. For the M0 route that means none in treehouse or ForestStage.

## Files

- `REPORT-base-layer-remap.md` (this report).
- Census: `census.py`, `census2.py`, `census.json`, `census2.json`.
- Disassembly excerpts:
  - `setagent_6dfca0.asm`, `idleagentremap_6dcde0.asm`
  - `idle_6dd2d0.asm`, `idleface_6dd780.asm`, `eyes_6de120.asm`
  - `forward_6ddbb0.asm`, `talkplay_6dcf90.asm`, `talkingidle_6de540.asm`
  - `createagentinst_7dd140.asm`, `lookat_resolve_826e05.asm`, `style_play_619aee.asm`, `region_6dea.asm`
  - Chore::Play and 0x7dd560 are already in `research/2026-10-10/sp3/chores/`.
