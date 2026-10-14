# ui_overlay stays black after the treehouse → ForestStage change

S1 `GameApp.exe`, read-only RE (2026-10-14). Listing: `research/2026-10-10/anim-translation/full_text.asm`; helper `research/2026-10-12/sp4/fn.py`.
Tags: **[EXE addr]** read in the code; **[LOCAL]** data/scripts; **[INFERRED]** fits the code, last step not traced.

## Short answer

Our model is wrong about what happens to an agent's runtime property set **R** when the agent is destroyed. The exe runs a cleanup per AgentInfo, `0x497100(AgentInfo, Scene)`, right after the agent is destroyed. It runs on every scene-side destroy path. When the agent's scene is **"Exclude From Save Games"** (Scene +0x94 bit 0), or the AgentInfo is **"Scene: Transient"**, the cleanup **clears R** (its keys and key-callback records, and its parents) and releases it from the object cache.

`ui_overlay.scene`'s scene agent inherits `ui_overlay.prop` → `ui_scene.prop`, which has `Exclude From Save Games = true` [LOCAL `json/prop/ui_scene.prop.json`, `ui_overlay.prop.json`, `json/scene/ui_overlay.scene.json`]. So `Scene_RemoveAll` at `SceneOpen(adv_forestStage)` wipes these keys from `ui_overlay`'s R:
- "Runtime: Visible" = true;
- "Text Background Color" α = 1 (both written persistently by `ui_overlay_fadeOut`).

When the UI scene is re-added, agent init 0x4ec500 finds no "Runtime: Visible" and writes "Scene: Start Visibility" = **false**. The overlay is hidden, so ForestStage is visible.

Our port keeps every R for the whole session (`Runtime.agentRuntimeSet` is a named set that is never cleared), so the overlay comes back visible with α ≈ 1.

## 1. The R cleanup at agent destruction: `0x497100` [EXE]

**Callers.** All of them run it right after `0x4ed9e0(agent, 0)` and `Agent destroy 0x4ee7e0(&agent)`, and only for AgentInfos with a live agent (`[info+0x14] != 0`):
- `Scene_Close` 0x49bb10 (loop at 0x49bc63–0x49bccf; call **0x49bc8e**);
- `Scene_RemoveAll` 0x49bf00, which inlines the close for each scene in `[0xdd5810]`, UI scenes included (call **0x49c1be**);
- the deferred-delete flush 0x499f80 (AgentDestroy; call **0x49a070**);
- `SceneDeleteAgent` 0x73b3f0 (call **0x73b58b**).

**Body**, with `this` = AgentInfo, the argument = Scene, and R = the handle `[info+0x90]`:
1. `t` = the AgentInfo's "Scene: Transient" (`0xdd5868`, read from S `info+0x40` via 0x402620, default false) [0x49712a–0x497148].
2. If `t`: `R->0x42e8e0(1)` clears R's callback records (+0xc) and keys (+0x38) [0x49714e–0x497180].
3. `R->0x42cbd0(0)` = ClearParents. Each parent's child entry is dropped (0x429910, which unlocks the parent at empty), the list is cleared, and children are notified (0x42ca00, flags 0x20) [0x4971bc; 0x42cbd0].
4. If R's HandleObjectInfo lock count (`HOI+0x44`, the xadd in 0x40d410) ≠ 0, return and keep R [0x4971c1–0x4971f0].
   - Locks come from children (0x4297e0 locks the HOI when the child list goes 0→1; 0x429910/0x4299c0 unlock at empty) and from X's write target (+0x4c).
   - Both are gone by now: the agent destroy unlocks X's write target and clears its handle (0x4ec2cc–0x4ec2dd in 0x4ec270). The agent dtor 0x4eca40 destroys the embedded E (+0x5c) through the PropertySet dtor 0x42e9f0, which calls ClearParents (0x42ea76). That unlocks R.
5. If `(scene+0x94 & 1) || t`, go to the release [0x4971f6–0x497205 → 0x49737b].
6. Otherwise:
   - if R's own key count `0x42afe0(0)` (the size of the +0x38 map) is ≤ 0 or ≠ 1, R is kept;
   - with exactly one key, if `R["Runtime: Visible"]` (`0xdd5418`) equals `R["Scene: Start Visibility"]` (`0xdd5860`, 0x4b4170 with parents), R is cleared (0x42e9a0) and released [0x49726a–0x497376].
   - Because R's parents were just cleared, this branch fires only when R holds Start Visibility locally [INFERRED].
7. **Release** [0x49737b–0x4973eb]:
   - `R->0x42e9a0(0)` = ClearParents + 0x42ccd0 + (flag bit 21 → 0x4429b0) + `0x42e8e0(1)` (callbacks and keys cleared);
   - then `0x55b6e0(handle)`: clears HOI +0x24 bit 0 (the "keep" flag that 0x55d910 set at creation, 0x55dbfb) and sets HOI +0x28 (last-used frame) to 0, so the cache can evict R.

**Re-creation.** Agent creation 0x49cd40 reuses `[info+0x90]` when it still resolves (0x49d183–0x49d195). Otherwise it builds `"<agent>:<scene>" Runtime Properties` (0x4985e0) and find-or-creates it in the object cache (0x55d910: an existing cache entry is returned, else a new PropertySet is made with flags +0x4 |= 0x10, +0x8 |= 0x80). Then: `R->ClearParents` (0x49d269), E.AddParent(R) (0x49d2c4), R.AddParent(S) (0x49d324).

Either way the agent finds an **empty** R. Evicted, it is re-created empty. Not evicted, its keys were cleared in step 7. The two are indistinguishable [INFERRED].

**Exclude From Save Games → Scene +0x94 bit 0.** The scene-agent key callback is registered at 0x4a012b in 0x49fd10, and 0x494250 sets or clears `[scene+0x94] & 1`. The flag lives on the Scene, so it outlives the scene agent's destruction inside the same close loop [EXE]. It takes the current value the way the other scene-agent keys do, such as Scene Render Priority [INFERRED, as in REPORT-saveload].

## 2. Where `ui_overlay_fadeOut`'s values land (Q2)

Confirmed from REPORT-property-restore [EXE 0x960061–0x960147]: kind-5 values without 0x100000 go to map +0x38 with destination **R**. Valueflags 0x05080000 are persistent, so "Runtime: Visible" and "Text Background Color" are written into `ui_overlay:ui_overlay.scene Runtime Properties`.

Killing or ending the controller (0x95f5f0, map +0x38) writes nothing, and R keeps the last value. Destroying the agent (0x95f260 → 0x95ebf0) drops the nodes. Neither path clears R; only 0x497100 does.

## 3. Contribution 0 at the end of the montage's nested resource (Q3)

The track ends (15.0, 1.0), (15.0, 0.0). At c = 0, 0x95ed30 writes the **base**: dst R's key read from src R with parents (0x42b150(…, 4)) [0x95ee97–0x95eede].
- For a persistent key, R already holds the last mixed value (α = 1, visible).
- The base equals it, the equality guard skips the write, and the black **holds** until the scene change.
- This is the same in our port, and correct.

## 4. Agent init (Q1 first half), confirmed

0x4ec500 checks `0x42a490("Runtime: Visible", 1)` on R. That search covers parents, and R's parent is S by then [0x4ec546–0x4ec553]. If the key is missing, it reads "Scene: Start Visibility" (default true) and creates "Runtime: Visible" in R (0x4024b0) [0x4ec58c–0x4ec5e7].

No class `.prop` in the slice defines "Runtime: Visible" [LOCAL grep of `json/prop`]. So after the cleanup, `ui_overlay` gets Start Visibility = **false** [LOCAL `ui_overlay.scene` AgentInfo].

## 5. Other scene-change steps (Q4)

The R release fully explains the observed behaviour. I did not trace `EndScene`, `SceneOpen` or `Game_StartScene` further, because none of them touch `ui_overlay` [LOCAL Game.lua 384–503, ForestStage.lua]. `UI_OverlayFadeIn` is reached only with `bFadeIn`.

## Rule to implement

At every agent destruction through the scene paths (`_close`, `removeAll`, the deferred deletes in `process`, `deleteNow`), **after** `hooks.destroyAgent(a)`:

```
excluded  = the scene's "Exclude From Save Games" (Scene +0x94 bit 0; take it
            before the close loop: the scene agent dies first in our loop)
transient = a.data "Scene: Transient"
R         = runtime.agentRuntimeSet(a.name, entry: a.data)
if (excluded || transient)                         → clear R
else if R.ownKeys.length == 1 and R.own("Runtime: Visible") == R.own("Scene: Start Visibility")
                                                   → clear R   (rare; INFERRED dead in practice)
clear R = drop R's own keys (PropSet.clearLocal) and the key-callback records
          registered on R (PropertyClearKeys semantics, 0x42e8e0(1)).
```

Keep R's parent S in our model: the exe re-adds the same parent at re-creation (0x49d324).

Skip the clear if anything still inherits from R (the exe's lock count; in our port nothing normally does).

## Adjacent fidelity gap: E survives agent destruction in our port

E (`agentTransientSet`) is embedded in the exe's Agent at +0x5c and destroyed with it (0x4eca40 → 0x42e9f0). A re-created agent starts with an empty E. Ours is cached in `_eOf` and never cleared. `destroyAgent` should clear E's keys too (and X's callbacks, which it already removes).

## Files and functions touched

- `packages/mcsm_game/lib/src/scenes.dart`:
  - `_destroy` (all paths go through it): call a new hook, e.g. `hooks.releaseRuntimeProps(a, excluded:)`;
  - `_close` and `removeAll`: compute the scene's excluded flag before destroying agents;
  - `process` (deferred deletes) and `deleteNow` (`SceneDeleteAgent`);
  - `SceneHooks`: the new hook.
- `packages/mcsm_game/lib/src/session.dart`:
  - implement the hook next to `destroyAgent` (≈ line 1898);
  - `initAgent` (≈ 1661) then works unchanged (R lacks "Runtime: Visible" → Start Visibility);
  - reuse or port `_excluded` from `api/saveload.dart` (it needs the live scene agent, so evaluate it before the loop);
  - optionally drop the `noSaveSets` entry.
- `packages/mcsm_runtime/lib/src/runtime.dart`: `agentRuntimeSet` / `agentTransientSet` (clear helpers).
- `packages/mcsm_runtime/lib/src/property_store.dart`: `PropSet.clearLocal`, plus a way to drop a set's callback records (`clearCallbacks` exists only on the store).

**Expected side effects:** every UI agent of a scene closed by `Scene_RemoveAll` (TheEnd → treehouse, treehouse → ForestStage, …) loses its runtime state. So do transient agents re-created under the same name, such as `ui_overlay_textTimer`. Single-scene treehouse captures should not change. Episode captures may.

**Acceptance:** the headless repro from the brief. After adv_forestStage opens (~549.6 s), `ui_overlay`'s "Runtime: Visible" is false, `Text Background Color` resolves to S/class (α = 1, but the agent is hidden), and ForestStage renders.
