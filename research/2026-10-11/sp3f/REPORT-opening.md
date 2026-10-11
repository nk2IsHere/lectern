# SP3f: what the shipped game plays at the treehouse opening

S1 Ep101, `adv_forestTreehouse`, from scene open to the first interior cut. Research subagent report, saved by the executor. Game-derived dumps are off-repo in `/Volumes/external/mcsm-data/research/2026-10-11/sp3f/`. This file holds RE notes and footage measurements only.

**Tags:**
- `[LOCAL: …]`: game data, by file and resource.
- `[EXE 0x…]`: `s1/GameApp.exe` code, read from the full `.text` listing built by the anim-translation pass.
- `[footage t=…]`: `ep101-gamezard-0-10m.mp4`, in seconds.

Each claim is marked **PROVEN** or **INFERRED**.

## Summary

**The crane is real chore data that our engine never plays.** `env_forestTreehouse_cs_treeHouse_1.chore` carries an embedded chore, resource 137: `(Post Ratings) env_forestTreehouse_cs_treeHouse_1.chore`.
- Its resource flags are `0x5000`, which is cut + **master cut** (`0x4000`).
- **What the game does:** `Chore::Play` (`0x6eda60`) calls `Chore::GetMasterCut` (`0x6ec000`, the Lua `ChoreGetMasterCut`) and plays the chore that comes back. **PROVEN** [EXE].
- **Why we differ:** `mcsm_chore` plays the file's own top-level timeline. That is the pre-ratings edit. Resource 137 is listed by no agent, so we never touch it.

**The master cut is 17.95 s long** [LOCAL: cs_treeHouse_1 res 137 embedded Chore]. It:
- nests the original chore at **4.5–17.95**, with `Time` 4.5→0 and 17.95→1, i.e. original t = master t − 4.5;
- adds, on top:
  - a **crane on `cam_cutsceneChore`** (priority 100000): 5 keys from (7.62, 2.28, 36.72) at t=0 to (7.14, 16.99, 42.05) at t=12.766;
  - the **enabled narrator line 367346032**, "But when one story ends, another one begins.", at 2.355–6.242;
  - `obj_bannerGabrielForestTreehouseA03` placed in front of the lens;
  - Axel hidden;
  - a 3.68 s fade-in from black;
  - its own music, ambience and VOX-snapshot keys.

**Footage timing: master t=0 = footage 253.62 ± 0.04.** Five independent anchors agree within 62 ms, and none show time stretch or hitches:
- two voice lines by audio cross-correlation;
- the hard cut;
- two later voice lines.

So:
- the original chore's t=0 is footage **258.12**;
- the Exchange lasts **17.95 s**, not 13.45 s;
- the Choices node arrives at master 17.95, footage 271.57.

**Our D1 driver** must:
- play master cuts;
- start on `cam_cutsceneChore` before any `Active Camera` key;
- add the `ui_overlay` fade agent;
- shift every acceptance time by +4.5 s.

The full list is in §7.

**Scale.** 428 of S1's chores have a master cut, including the Ep101 prologue. The earlier "editor-only" reading in REPORT-chore-nesting §5 and `docs/formats/narrative.md` line 154 is wrong.

## 1. The shipped sequence, scene open → first interior cut

**Time bases.**
- *Master t* is time in `(Post Ratings) env_forestTreehouse_cs_treeHouse_1.chore`, which is what the Exchange plays.
- *Orig t* = master t − 4.5.
- *Footage* = 253.62 + master t (§4).

### Before master t=0

| Footage | What happens | Evidence |
|---|---|---|
| 238.0–238.2 | Prologue line 367071345, "In the end…", starts. It sits at 99.0 in the prologue chore, so the prologue's t0 ≈ 139.1. | [footage] subtitle onset; [LOCAL: Ep101 `env_theEnd_cs_orderOfTheStone_2.chore` res 175 block 99.0]. INFERRED (subtitle = voice onset, as checked in the treehouse, §4) |
| ~247.5 → 252.0 | The prologue fades to black: `ui_overlay_fadeIn.chore` runs reversed (Time 1→0) at 108.408–113.256 in the prologue's own master cut, `(Post Ratings Cut) env_theEnd_cs_orderOfTheStone_2.chore`. The footage reaches black at 252.0. | [LOCAL: prologue master cut res 9]; [footage luminance 250→252]. The ±0.3 s fit is INFERRED |
| ~253.2 | The prologue master cut ends (114.1). Game_PreloadScene/DlgWait → `Game_EndScene("ForestTreehouse")` → `SceneOpen("adv_forestTreehouse")` → `Game_NewScene` → `Game_StartScene` → `DlgRun(cs_treeHouse)` (REPORT-scenario). A UI icon shows at 253.15–254.4. | INFERRED: the ≈0.4 s switch time and what the icon means (save or load; SP5) |
| < 253.62 | `cs_treeHouse` runs: the Idle `blocker` (slot 1, `bg_forestTreehouse_treeHouse_blocker.chore`), then the non-blocking `Checkpoint`, then the Exchange → `Chore::Play(env_forestTreehouse_cs_treeHouse_1.chore)` → **master cut substituted**. | [LOCAL: env_forestTreehouse.dlog]; [EXE] §3. PROVEN (substitution) |

### The master cut

| Master t | Orig t | Footage | What happens | Evidence |
|---|---|---|---|---|
| 0 | — | 253.62 | The master cut starts at the Exchange priority (9900). `ui_overlay`: `Runtime: Visible` true, `Text Background Color` black α=1, stretched over 0–3.679 (fade-in). Axel `Runtime: Visible` = false (key 4.064, held before the first key). Banner A03 gets its absoluteNode and is visible (keys 3.478, held). The camera is `cam_cutsceneChore` on its first crane key. | [LOCAL: master cut res 6, 3, 4, 5, 1]. Hold-before-first-key for bool is PROVEN (narrative.md, 0x7d5091). The camera choice is INFERRED, §2.3 |
| 0.0455 / 0.376 | — | 253.67 / 254.0 | Ambience: Play true; Definition `forestStage.ambience`. | [LOCAL: res 9] |
| 0.22 | — | 253.84 | Snapshot `VOX Mix Vol Raise` active, intensity 0.2. | [LOCAL: res 10] |
| 0.142 / 0.544 | — | 253.76 / 254.16 | Music event name: null, then `event:/Music/101/mus_autoChickenFarm` (`36d38ebec1ef3b62`). | [LOCAL: res 8; slice `audio/event_symbols.json`] |
| ~0.95 → 3.68 | — | ~254.55 → 257.3 | The forest and the Gabriel banner fade in. | [footage luminance] PROVEN as a match; the exact alpha curve is not fitted |
| 2.355–6.242 | — | 255.97–259.86 | NARRATOR **367346032** (voice `367078220`, flags 0x300 first+last subtitled). It sits on chore agent **Olivia**, so its lip-sync clip `367078220` drives Olivia's mouth, which is off screen. | [LOCAL: res 7]; [footage xcorr 255.972, corr 0.889] PROVEN |
| 0 → 2.953 | — | 253.6 → 256.6 | Crane: the camera pulls back from the banner (z 36.72→38.47) at ground height (y 2.28→2.38). | [LOCAL: res 1 keys]; [footage 255–256.5: the banner fills the frame, then recedes] PROVEN |
| 2.953 → 5.863 | — | 256.6 → 259.5 | The camera rises (y 2.38→4.29). The banner slides down out of frame. | [footage 258–259.5] PROVEN |
| 3.5415 | — | 257.16 | Music `Play` true. Volume ramps 0→0.133 over 0.828–3.619; looping from 4.431. | [LOCAL: res 8]. Not checked in the footage (§8) |
| 4.5 | 0 | 258.12 | **The original chore begins**, nested as res 0 on every one of its 25 agents (resource priority 1). | [LOCAL: res 0 blocks/Time] PROVEN |
| 5.863 → 9.103 | — | 259.5 → 262.7 | The camera climbs through the canopy (y 4.29→10.17). | [footage 260.1–262.6: leaves] PROVEN |
| 6.5 | 2.0 | 260.12 | Orig `Active Camera` key → `cam_cutsceneChore`. The camera doesn't change: the master track keeps driving its transform. | [LOCAL: orig scene-agent track] |
| 9.06 | — | 262.68 | Banner A03 hidden. | [LOCAL: res 5] |
| 9.103 → 12.766 | — | 262.7 → 266.4 | The camera emerges above the canopy and reveals the treehouse (y 10.17→16.99, yaw −172°→−170°, pitch ≈ −0.5°). | [footage 263.1–266.3] PROVEN |
| 9.17 → 10.516 | — | 262.8 → 264.1 | `Lens - Focus Distance` 0→1. `Lens - Auto Focus Enabled` is false (key 8.205, held) until 12.766. | [LOCAL: res 2] |
| 10.53 | 6.03 | 264.15 | Olivia **367345665** voice and subtitle. | [footage xcorr 264.164, corr 0.721] PROVEN |
| 12.766 | 8.266 | 266.39 | Cut: `Active Camera` → `cam_olivia_OTS` (orig key), lens 85 mm. Jesse is swinging the sword. | [footage: first interior frame 266.350, luminance diff 84.8] PROVEN (±1 frame) |
| 13.561 | 9.061 | 267.18 | Reuben hidden. | [LOCAL: orig] |
| 17.95 | 13.45 | 271.57 | The master cut ends, so the Exchange ends. Next: the tutorial Script, then Choices + the 'Idle' Exchange `cs_treeHouse_6`. | [footage: 367345666, at 0.75 in cs6, heard at 272.325 → cs6 starts at 271.575] PROVEN |

**Not played anywhere:** narrator **367346012**, "And sometimes, even the greatest heroes…".
- It is disabled in the original chore (res 129, `mbEnabled=false`) and absent from the master cut.
- It is absent from the footage too: voice `367078221` xcorr 0.108.

PROVEN [LOCAL; footage]. The dlog Exchange still lists both narrator lines. The list does not trigger playback.

## 2. The camera data behind the forest → leaves → reveal crane

### 2.1 The track [LOCAL: cs_treeHouse_1 res 137 → embedded res 1, PROVEN data]

- **Agent:** `cam_cutsceneChore`.
- **Resource:** embedded master-cut resource 1, mResName `adaffc9bcf2e1328`. Flags 0x10 mark it as an agent node resource. Priority 100000.
- **`contribution`:** one key, (3.5, 1.0), so it is 1 throughout.
- **`absoluteNode`**, a `KeyframedValue<Transform>` (value flags 0x4080100):

| Key t | Tangent | mTrans | mRot (x, y, z, w) | Derived fwd(+Z) pitch / yaw |
|---|---|---|---|---|
| 0.0000 | 2 (linear) | (7.6160, 2.2828, 36.7163) | (−0.003283, −0.998997, −0.039847, 0.020178) | +4.6° / −177.7° |
| 2.9530 | 3 (smooth) | (7.6575, 2.3825, 38.4693) | (−0.002244, −0.999840, 0.007358, 0.016176) | −0.8° / −178.1° |
| 5.8630 | 3 | (7.6504, 4.2897, 39.0910) | (0.002099, 0.999830, −0.002058, −0.018217) | −0.2° / −177.9° |
| 9.1031 | 3 | (7.4140, 10.1687, 40.4598) | (0.000885, 0.997702, −0.003690, −0.067655) | −0.4° / −172.2° |
| 12.7658 | 1 (stepped) | (7.1389, 16.9884, 42.0477) | (−0.000375, 0.996502, −0.004655, −0.083440) | −0.5° / −170.4° |

**Evaluation.** Use the existing `KeyframedValue<Transform>` rules (narrative.md: linear lerp/slerp segments, else uniform Catmull-Rom). The last key holds past 12.766.

**Comparison with our D1 dolly.** Our dolly is the orig track, which plays at priority 1 inside the master cut and is therefore masked. It ran from (8.61, 18.50, 36.70) to (7.27, 18.25, 32.54) with pitch ≈ −3.2…−4.0° and yaw ≈ −161°. The shipped end pose is **1.26 lower, 9.5 further back (+z), ~3° more level and ~9° more yaw**. This matches the observation "lower than ours, looking slightly up, ends near our framing".
- PROVEN: the data.
- INFERRED: the pitch and yaw sign under our mirrored axes. The convention is unchecked, so only the differences are meaningful.

### 2.2 The banner and the hidden agent [LOCAL: master cut res 3/4/5, PROVEN data]

**`obj_bannerGabrielForestTreehouseA03`:**
- `absoluteNode` = (7.5231, 3.2496, 33.8803) with identity rotation (key 3.478, contribution 1 from the key at 2.0);
- `Runtime: Visible` true at 3.478, false at 9.0597.
- Its scene `Scene: Location Info` attaches it to `group_bannersForest` (node `9998c52203e1d56b`), and the group sits at the identity.
- The mover rule says absoluteNode is the parent-relative local transform (REPORT-transform-values). So in world space it stands about 2.84 units in front of the first crane key, 1 unit up. That matches the footage, where the banner fills the centre of the frame.
- INFERRED: that the attachment node's frame is the identity. The footage match supports it.

**Axel:** `Runtime: Visible` false (key 4.064, held from t=0). He stands at (−6.74, 0, 0), which could otherwise be in view of the forest shot.

### 2.3 Which camera renders before the first `Active Camera` key

**The footage proves the view from master ~0.95 is `cam_cutsceneChore` on the master-cut crane.** The banner geometry and the motion match (§1). Nothing sets `Active Camera` before orig 2.0 = master 6.5.

**INFERRED: `cam_cutsceneChore` is the scene's initial camera (`SceneGetCamera`).**
- Three scene agents have `Camera Push` = true, in agent-list order:

  | Agent index | Agent |
  |---|---|
  | 63 | `cam_cutsceneChore` |
  | 226 | `cam_cutsceneChoreSpin` |
  | 261 | `cam_fx` |

  [LOCAL: adv_forestTreehouse.scene]
- The `Camera Push` key callback (`0x5f8300`) calls the scene camera-layer push `0x49bd20` → `0x49b8c0`. That push **appends** to a `std::list` (`0x4b4880` inserts before the list head).
- The current-camera getter `0x499090` returns the **front** element, pruning dead entries.
- So the first agent pushed stays current: `cam_cutsceneChore`.

What is not traced: agent creation order, and `0x4b1a50`'s choice of layer. `Game_NewScene` then writes the name into `Scene - Camera` [LOCAL: Game.lua 874–880].

### 2.4 Ruled out [LOCAL, PROVEN]

**Attachment and parenting.**
- `cam_cutsceneChore` has no scene attachment (`mAttachmentAgent` "").
- `mAttachment.mbDoAttach` is false in both the orig chore and the master cut.

**`cam_cutsceneChoreSpin` / `dummy_cam_cutsceneChoreSpin`.**
- They appear only in the montage/punch chores (`cs_resourceMontage_*`, `cs_punchIt_2`, `choreScrubber_punchThatTree_2`, `timer_jesseStrugglesWithSquid_1`).
- They don't appear in any opening chore.

**Camera layers and Lua.**
- `ForestTreehouse.lua` only calls `Game_NewScene`/`Game_StartScene`; its debug branches are off in a shipped build.
- `Scene - Camera` is "".
- No Episode101 hook touches cameras.
- The only Lua use of `cam_cutsceneChore` is tool code (`Tools.lua`, `ChoreUtilities.lua`).
- [LOCAL: pseudo-decompiled Lua in `/Volumes/external/mcsm-data/research/2026-10-10/sp3/scenario/pseudo*/`]

**An earlier dlog node.** `cs_treeHouse` is the entry, and its chain is unchanged (REPORT-scenario).

**The previous scene's last shot.** The prologue's final shot is its own `cam_cutscene` move (keys 99.43–113.072 at the dragon) with a fade to black. It is not the crane. [LOCAL: prologue master cut res 2/3/9]

**Other chores in the opening.** The blocker and `cs_treeHouse_5/6/7` have no master cut [LOCAL: cutscan]. Among the opening chores, `cs_treeHouse_1` is the only one that changes.

## 3. Executable evidence: master-cut substitution

**`Chore::GetMasterCut`, `0x6ec000` (thiscall, one out-param). PROVEN.**
- If `Chore.mFlags & 0x40` (offset +0x1c) and `+0xf0` ≠ 0, it recurses on `+0xf0`. INFERRED: a cut redirects to its owning chore.
- Otherwise it walks `mResources` (count +0xe4, array +0xec). The **first** resource with `mFlags & 0x4000` (`[res+0x18] >> 14 & 1`, `0x6ec07e`..`0x6ec087`) has its handle resolved to the embedded object, and that object is returned.
- If no resource matches, it returns the chore itself (`0x6ec138`).
- `mbEnabled` is not tested.
- **Cross-check:** `0x6ec3e0` has the same 0x40/+0xf0 test and returns the owner's name for a cut. `0x6edbf4` confirms +0x1c is `mFlags`, since bit 8 drives the end-pause.

**The function is the Lua `ChoreGetMasterCut`.** Its only callers are:
- itself;
- `Chore::Play` (`0x6edab1`);
- the Lua binding at `0x770820`. `lua_registrations.tsv` registers it as `ChoreGetMasterCut`, and `LookAtUtilities.lua` and `QuickTimeEvent.lua` call it.

**`Chore::Play`, `0x6eda60` (`ret 0x1c`, 7 args). PROVEN.**
- At `0x6edaa6` it calls `GetMasterCut` unless the 7th argument (`[ebp+0x20]`) is non-zero.
- The result is stored in `[ebp+0x14]`, and `ebx = [ebp+0x14]` (`0x6edba9`) then feeds the ChoreInst create (`0x7dd560`), `SetLength(mLength)` and end-pause.

**Every call site of `Chore::Play` passes 0 for that argument.** PROVEN for the listed sites. The pushes are either literal `0` or a register that is only ever `xor`ed to 0 in its function:
- `0x9393c2`, `0x95da65`, `0x9699ba`, `0x96e336`, `0x96e4bf` (dialog region);
- `0x76c180`, `0x76c65d` (Lua `ChorePlay`);
- `0x6dd262`…`0x6de507`, `0x7fc0d9`, `0x80279f`, `0x9e4685`, `0x9e4751`, `0x613346`, `0x619aee`.

Which of the five dialog sites is the Exchange is INFERRED. A candidate is `0x96e336`, which takes its priority from a float at `+0xfc`. The footage proves the Exchange substitutes.

**Nested chores are not substituted.** PROVEN by xref completeness. Nested and embedded instancing (`AddToChoreInst` `0x6ede50` → `0x6ed1a0`) never calls `0x6ec000`. So:
- the original nested inside its own master cut plays as authored;
- the master cut's resource 137, which no agent lists, stays unreachable from inside it, so nothing recurses.

**Data corroboration [LOCAL].** In the prologue master cut, the `Active Camera` keys are spelled `"(Post Ratings Cut) env_theEnd_cs_orderOfTheStone_2.chore:cam_cutscene"`. That is the name of the chore the controller actually runs.

**Binary layout [LOCAL].** A resource's mResName is the CRC64 of the embedded chore's `mName`: `(Post Ratings) env_forestTreehouse_cs_treeHouse_1.chore` → `14022ca69fc9a6f2`. The serialization is `[i32 mVersion=2][u64 mResName][f32 mResLength][i32 mPriority][i32 mFlags]`.

**Correction to earlier notes.** `REPORT-chore-nesting.md` §5 ("`(Trimming Pass)` / `(Post Ratings)` … look editor-only", INFERRED) and `docs/formats/narrative.md` line 154 are wrong for master cuts. Suggested replacement for the last sentence of narrative.md line 154:

> A resource with `mFlags & 0x4000` (master cut; 0x5000 = cut + master) is different: `Chore::Play` (0x6eda60) plays the embedded chore returned by `Chore::GetMasterCut` (0x6ec000: the first resource with 0x4000, else the chore itself; a cut chore (`mFlags & 0x40`) redirects to its owner) instead of the file's top level. Every engine/Lua play path passes 0 for the bypass argument. The master cut usually nests the original as a 0x2000 resource with a `Time` remap, e.g. `(Post Ratings) env_forestTreehouse_cs_treeHouse_1.chore` (17.95 s, original at 4.5–17.95). Nested instancing (0x6ede50) does not substitute. [EXE; research/2026-10-11/sp3f/REPORT-opening.md]

**Scale [LOCAL: `cutscan.py` over every S1 `.chore` copy].**
- 497 distinct S1 chores carry named cuts; **428 of them have a master cut**. The common cut names are `Master`, `masterCut`, `edit`, `dirTrim`, `Post Ratings`, `Trimming Pass`, `Submission`…
- In the treehouse slice there are 9: `cs_treeHouse_1`, `cs_forestWalk_19` `(Trimming Pass)`, `cs_punchIt_2`, `cs_resourceMontage_11/14/16`, `choreScrubber_collectaton2-4_1`, `choreScrubber_punchThatTree_2` and `timer_jesseStrugglesWithSquid_1`.
- The Ep101 prologue `env_theEnd_cs_orderOfTheStone_2` has one too: `(Post Ratings Cut)`, same 114.1 s, nesting the original 1:1 and adding fades, camera, Gabriel and music overrides.

So this is an engine-level rule, not a D1 special case.

## 4. Footage ↔ chore time

| Anchor | Data | Footage | → master t0 |
|---|---|---|---|
| NARRATOR 367346032 voice start | master 2.355 | 255.972 (xcorr 0.889) | 253.617 |
| OLIVIA 367345665 voice start | orig 6.03 = master 10.53 | 264.164 (xcorr 0.721) | 253.634 |
| Cut to `cam_olivia_OTS` | orig 8.2658 = master 12.7658 | first interior frame 266.350 | 253.584 (−1 frame) |
| 367345666 voice start, `cs_treeHouse_6` at 0.75 after the Exchange ends | master 17.95 + 0.75 | 272.325 (xcorr 0.566) | 253.625 |
| 367345667, `cs_treeHouse_6` at 4.59 | master 17.95 + 4.59 | 276.186 (xcorr 0.529) | 253.646 |

**Master t0 = 253.62.** The spread is 62 ms over 22 s, so the chore runs at wall-clock rate, with no stretch and no lost time. **The orig chore's t=0 is 258.12.** PROVEN.

**Method.**
- Voice: footage audio mono at 16 kHz, normalised cross-correlation against the slice's voice mp3s (`footsync.py voice`).
- Cut: 64×36 grey frames at 60 fps, mean absolute difference (`footsync.py cuts`).
- Visual checks: single-frame `ffmpeg -ss T -i … -frames:v 1` grabs at master 0.5, 1.5, …, 12.75.

**Note on the brief's footage times (263.8 line, ~255 subtitle).** They were early by about 0.4–1 s. Contact sheets made with `-ss X … -vf fps=N` mislabel frames by up to ~1 s. Use per-frame seeks.

## 5. Why our run differs (root cause)

1. `mcsm_chore`/`Runtime.playChore` plays `env_forestTreehouse_cs_treeHouse_1.chore`'s own top level (13.45 s) instead of its master cut (17.95 s). PROVEN: `mcsm_chore/lib` has no 0x4000 handling, and the engine does substitute (§3).
2. The orig chore's own camera track (the dolly) is the pre-ratings camera. In the shipped game it still plays, nested at priority 1, but the master cut's `cam_cutsceneChore` track at priority 100000 masks it.
   - The rule is PROVEN: "nested chore competes at agent level with its resource's priority" (REPORT-chore-nesting §7).
   - The effect is visible in the footage.
3. The narrator lines are disabled in the orig chore because the master cut re-adds 367346032 at a new time. 367346012 was cut.
4. Because the orig content starts 4.5 s into the Exchange, every downstream time shifts by +4.5 s. That covers the Choices, the `cs_treeHouse_6` timer start and the default-choice chain.

## 6. Other master-cut overrides [LOCAL: master cut res 8/9/10/2, PROVEN data; mixing per narrative.md]

The master cut's agent-property resources are priority 100000. The nested orig resource is priority 1. So the master cut's keys win for any property they key:

| Agent / property | Master-cut keys (master t) | What orig alone would give (master t = orig + 4.5) |
|---|---|---|
| music `Sound Music - Event Name` | 0.142 null, 0.544 `mus_autoChickenFarm` | 8.598 `mus_autoChickenFarm` |
| music `Sound Music - Play` | 3.5415 true | 8.041 |
| music `Sound Music - Volume` | 0.828 → 0.0, 3.619 → 0.1333 | 7.883 → 0.1333 |
| music `Sound Music - Event is Looping` / `Track 1 vol` | 4.431 true / 9.894 → 1.0 | 8.931 / 9.901 |
| ambience Play / Definition / Volume | 0 false, 0.0455 true / 0.376 `forestStage.ambience` / 0.993 → 0, 3.014 → 0.2578, 12.758 → 0.2578, 13.475 → 0.0878 | 4.5 / 4.545 / 4.876; 4.5 → 0, 4.809 → 0.258, 12.844, 13.561 |
| `audio_snapshot_emitter_VOX Mix Vol Raise` | 0.22 Active true, Intensity 0.2 | — |
| `cam_cutsceneChore` `Lens - Auto Focus Enabled` / `Lens - Focus Distance` | 8.205 false, 12.766 true / 9.170 → 0.0, 10.516 → 1.0 | empty |

**Not overridden by the master cut**, so it comes from the orig, shifted by +4.5:
- **Lenses:** `Lens - Current Lens` 70 mm at 8.604 (held from 4.5), 85 mm at 12.766. The master's tracks for this are empty.
  - Before 4.5 the camera uses its scene `Field of View` 35°. That is close to 70 mm's 34.35°, so there is no visible jump.
  - INFERRED: that empty tracks don't contribute.
- **SFX one-shots:** from 6.844.
- **Snapshots:** `SFX Mix EQ High` 6.754–12.759; reverb snapshot 8.181/8.252.
- **Ambience emitter:** `AMB_IntJesseTreehouse` Play at 13.182, Volume 0.5 at 13.561.
- **Lights:** keys at 10.508/14.808/15.135.
- **Visibility:** redstone pile at 7.527, wooden sword at 10.887, Reuben hidden at 13.561.
- **Performance:** all animation and style tracks.

## 7. What the D1 driver and runtime must add or change

1. **Master-cut substitution in the chore engine**, not the driver. `ChoreEngine.play(file)` resolves `GetMasterCut`:
   - take the first resource with `mFlags & 0x4000` whose `embeddedChore` exists;
   - else, if the chore's `mFlags & 0x40` and it has an owner, use the owner's master cut;
   - else use the chore itself.

   Then play that chore: its `mLength` (17.95), agents and resources. Apply it to every play (Exchange, idle slots, Lua-equivalent plays). **Do not** apply it to nested or embedded instancing. Log both the requested file and the cut name in `chore_start`.
2. **Nesting inside the master cut** follows the existing nested rules. Resource 0 is `env_forestTreehouse_cs_treeHouse_1.chore` by file, flags 0x2000, priority 1, block [4.5, 17.95], `Time` 4.5→0 / 17.95→1 (linear) and `contribution` 1.
   - It is listed on all 25 orig agents. Each gets one nested instance with the same-named agent.
   - The orig's own `(Post Ratings)` resource stays unlisted, so it never plays.
3. **The initial camera is `cam_cutsceneChore`** from scene open. Model `SceneGetCamera` as the first `Camera Push`=true agent in scene order (INFERRED, §2.3).
   - Today `CameraDirector.update()` returns null until an `Active Camera` value exists.
   - From master 0 the camera's transform must come from the master-cut track, which is held before and after its keys.
4. **A `ui_overlay` agent.** UI.lua's init does `SceneAdd("ui_overlay")` [LOCAL: UI.lua line 372]. `ui_overlay.scene` (UI set) has the agent `ui_overlay` (`ui_overlay_text.prop`, start-hidden) and a scene render priority of 150.
   - Render it as a fullscreen quad of `Text Background Color` while `Runtime: Visible`.
   - The master cut plays `ui_overlay_fadeIn.chore` (1.0 s, Visible true→false, black α 1→0 with tangent mode 4) stretched over 0–3.679.
   - Add `ui_overlay.scene` to the slice or runtime boot. It is not in the treehouse slice.
   - Start D1 with the overlay black and visible. That is the prologue's residue: UI.lua marks both properties non-transient (`ChoreSetPropertyTransient … false`). INFERRED: that the values persist.
5. **Timing.** The Exchange controller length is 17.95, so `runD1` reaches the Choices 17.95 s after the Exchange starts. That puts `cs_treeHouse_6` and its timer at +17.95. Update the D1 acceptance numbers, all relative to the Exchange start:

   | Event | Old | New |
   |---|---|---|
   | narrator line start | — | 2.355 |
   | Olivia line 367345665 | 6.03 | **10.53** |
   | cut to `cam_olivia_OTS` | 8.266 | **12.766** |
   | music Play | ~3.54 / event ~4.1 | **3.5415** (event set 0.544) |
   | Reuben hidden | 9.061 | **13.561** |
   | Choices + `cs_treeHouse_6` | 13.45 | **17.95** |
   | tutorial show | — | ≥18.95 |
   | timer (unchanged) | ~7.0 | ~7.0 |

6. **Event log.** Expect `line_start` 367346032 (speaker NARRATOR, agent Olivia) at 2.355–6.242. Expect **no** 367346012. Add `visible` events for Axel (false, t=0) and for banner A03 (true at 0, false at 9.06).
7. **Banner A03 placement.** Apply its master-cut `absoluteNode` as the local transform under its attachment (`group_bannersForest`, identity), so it stands at about (7.52, 3.25, 33.88) world. The current fscene puts A03 at the identity with no parent.
8. **Audio.** Honour the master cut's music, ambience and VOX-snapshot keys over the nested orig's (priority 100000 beats 1).
9. **Optional, renderer.** `Lens - Auto Focus Enabled` and `Lens - Focus Distance` keys mean a focus pull at 9.17–10.52. They only matter if depth of field gets implemented.
10. **Beyond D1.** If the driver ever starts at the prologue, `env_theEnd_cs_orderOfTheStone_2` has its own master cut too. The same engine rule covers it.

**Data is already present.** The slice already carries what this needs:
- the master cut, embedded in the chore JSON;
- `ui_overlay_fadeIn.chore`;
- the voice `367078220.mp3`;
- the lip-sync `animations/skM1_olivia/367078220.glb`.

Only `ui_overlay.scene` is missing.

## 8. Other footage-vs-data timing notes (254–275)

**PROVEN:**
- **Subtitles and voice start together**, within one frame:
  - narrator glyphs first appear 255.8–256.0, voice at 255.97;
  - Olivia's glyphs at 264.0–264.2, voice at 264.16.
- **Subtitles are revealed progressively** (typewriter). The full narrator line is shown from ~256.5.
- **Choices UI:** first visible at 271.7, complete by 271.9 (master 18.1–18.3). That is after the Exchange ends at 271.57, plus the `ui_dialog` show animation (SP5).
- **"You have a limited time to choose!" tutorial:** appears between 272.6 and 273.0. That fits `Notification_ShowTutorial("tut_dialogTimer", 1.0, 6)`: the node starts at 17.95, waits 1.0 s, then plays the show chore.
- **Visible scene:** from ~254.55 (master ~0.95). Luminance peaks at ~257.25 (master 3.64), just as the 3.679 fade ends.

**INFERRED:**
- **UI icon(s) at 253.15–254.4:** before and at master 0, during the scene switch. Probably the checkpoint save or a load indicator (SP5).
- **Prologue → treehouse handover:** the prologue master cut ends at ~253.2. The treehouse master starts at 253.62, so the switch takes ≈0.4 s. The prologue t0 (≈139.1) comes from its last line's subtitle onset (±0.1 s).

**Not verified:**
- **Music start (master 3.54 = 257.16).** The music is quiet (volume 0.133) under the voice. Its event also enters its timeline through a transition to position 1,345,401 (≈28 s), so a sample cross-correlation does not map directly (AutoChickenFarm_137_B2 best match at 259.17, corr 0.32).

## 9. Open items

- **Initial camera:** trace agent creation order and `0x4b1a50`, which selects the layer, to make the `SceneGetCamera` = first `Camera Push` agent rule PROVEN.
- **Property persistence after a chore ends:** `ChoreSetPropertyTransient(false)` versus our runtime. It matters for the `ui_overlay` black hold across the scene switch and for Axel staying hidden.
- **Empty keyframed tracks:** whether the master's empty `Lens - Current Lens` / `Focal Length` tracks are skipped by the mixer. The data says nothing else would make sense.
- **Lip-sync side effect:** the narrator line's clip drives Olivia's mouth because the LanguageRes sits on chore agent `Olivia`. She is off screen, but a faithful runtime does the same.

## Files

**In the repo, under `research/2026-10-11/sp3f/` (scripts, no game data):**
- `mastercuts.py`: lists master cuts in chore JSON, with the nested original's block/Time and the added resources. `--detail` lists them all; `--dump DIR` writes each master cut as a standalone chore JSON for `sp3/scenario/chore_summary.py`.
- `cutscan.py`: byte-scans extracted `.chore` files for `(<cut>) <name>` embedded cuts. It reads the cut resource's flags to mark master cuts (`*`).
- `symgrep.py`: greps extracted files for symbol CRC64s or strings.
- `footsync.py`: footage voice-onset cross-correlation and hard-cut detection. Re-running it reproduces the §4 anchors.

**Off-repo, under `/Volumes/external/mcsm-data/research/2026-10-11/sp3f/`:**
- `raw/{chore,dlog,lua,scene}/<archive>/<name>`: every S1 copy, from `mcsm extract --all-copies` (Lua decrypted).
- `postratings_cs_treeHouse_1.chore.json` and `mastercuts/(Post Ratings) env_forestTreehouse_cs_treeHouse_1.chore.json`: the master cut as standalone chore JSON.
- `chore_postratings_cs_treeHouse_1.txt` and `chore_blocker.txt`: `chore_summary.py` timelines.
- `cutscan_s1.txt`: the S1 census.
- `json/json/{prop,scene,chore}/…`: `module_transition_map.prop`, `ui_overlay.scene`, `ui_overlay.prop` and the `ui_overlay_*` chores.
