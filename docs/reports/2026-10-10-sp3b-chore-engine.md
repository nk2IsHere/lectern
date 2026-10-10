# SP3b: the chore engine (2026-10-10)

`packages/mcsm_chore` plays Telltale chores from a converted slice, the way GameApp.exe does. It is pure Dart; its only runtime dependency is `vector_math`.
- **API:** `ChoreEngine(SliceIndex)` with `play` / `advance` / `evaluate`, which yields per-agent pose, properties and mover, plus a stream of voice and sound events.
- **Evidence:**
  - `research/2026-10-10/sp3/REPORT-chores.md`;
  - two RE passes made during this plan: `REPORT-chore-nesting.md`, and the mouth-mixing trace (see Open items).

## What it does

| Piece | Rule | Status |
|---|---|---|
| Curves (`curve.dart`) | Tangent modes 1–4, Catmull-Rom with linear-side control points `2v0 − v1`, ends hold. An empty float curve evaluates to 0 (0x5bd1d0). | PROVEN |
| Controllers | The play frame shows t = 0 (0x5fdc61). Loop fmod; end-pause holds; end → stop on the next update. Contribution = own × parent. Fades. `SetTime` (0x5fc7b0): clamp over the length, fmod-wrap under 0, a zero length adopts t, a negative length gives 0. | PROVEN (fade clock INFERRED) |
| Model | Typed chore JSON: resource kinds by handle type or agent flags, controls, remap, group includes, embedded chores, agent flags and attachments. | — |
| Instances (`chore_inst.dart`) | Per chore agent (0x7dd560 → 0x6ed1a0), so resources no agent lists never play. Nested chores: new per (agent, resource) on the resource controller, with one agent (remap, else `default`) bound to the parent's scene agent (0x6ede50). Time-synced resources take the chore time with no clamp (0x5fc440). | PROVEN |
| Mixer | Priority groups, normalised weights, a top-down cover that equals the lerp chain with early-out, additive masks. A nested mixer enters its parent as one entry. | PROVEN for floats; skeleton and strings INFERRED |
| Groups | w = clamp(Σ include·membership, 0, 1) per bone, applied at each nesting level. Properties under a non-empty include are kept (the shipped pref "Chore Agent Group Filter Includes Nonskeleton" = true). | PROVEN |
| Strings and bools | Last live entry per priority group; the highest group at ≥ 0.5 of the largest weight wins; additive strings never show. Voice lines run at priority 10000. | PROVEN (REPORT-mouth-mixing.md) |
| Clips | GLB pose layer (local), additive layer (stored space, composed as T + R·(S·(Q·Ta)), Q ⊗ Qa). `#root` is not loaded. Sidecar property tracks. | Additive order INFERRED |
| Engine | Hierarchical mixing: chore agent → nested at resource priority → agent at chore priority. Properties keyed by Symbol. Blocking `absoluteNode` → mover. Voice/sound/snapshot events on contribution crossings. | Structure PROVEN |

## Data results (treehouse slice, Ep101 male)

- **Chores:**
  - all 288 chore JSONs load;
  - every chore instantiates and updates over its length: 1,883 chore instances, 11,794 bindings, nesting depth ≤ 3, 0 missing nested chores, 0 problems;
  - `cs_treeHouse_1`: 25 agents, 147 bindings, 49 instances in its tree.
- **Clips:** all 872 clip GLBs load and sample finite values.
- **`cs_treeHouse_1` played from 0 at priority 9900** (`test/engine_data_test.dart`):

  | Time | Check | Result |
  |---|---|---|
  | 6.03 s | `ResourceStarted` for Olivia's line 367345665 | within 1 frame |
  | 7.0 s | Olivia's pose differs from rest | ≥ 20 joints |
  | 6.5–9.0 s | Olivia's `Speaker - Mouth Shape` follows her lip-sync track | > 90% of frames; a viseme at 7 s |
  | 8.4 s | `Active Camera` of `adv_forestTreehouse.scene` | `…:cam_olivia_OTS` |
  | 9.2 s | Reuben `Runtime: Visible` | false |

- **Cost:** about 1.4 ms per frame (JIT) with `cs_treeHouse_1` and the slot-1 blocker playing. The worst frame, 14 ms, is the first load of a clip; the player should preload a chore's clips when it plays.

## Final review fixes

A fresh opus reviewer checked the branch against the disassembly ("merge with fixes"). Each fix below has a test that failed first:
- **Kind routing.** Values now route by their kind byte (the `mFlags` top byte):
  - kind-7 `absoluteNode` on animation and chore resources no longer moves agents;
  - only kind-4 blocking tracks do;
  - only kind 5 becomes a property;
  - audio parameters stay on the resource, reachable from the event's `binding`;
  - disabled values are parked.

  Before this fix, Jesse, Olivia and the armour stand took kind-7 anchors in 419–659 of 808 frames.
- **Transform tracks interpolate** (INFERRED rule; an RE pass is tracing `KeyframedValue<Transform>`). The opening camera dolly and Jesse's 0.56–2.0 s move now move, instead of stepping.
- **End-pause** fires the end callbacks on the next update and keeps holding (0x5fdc74).
- **Fades** don't run while a controller is paused or manual (0x5fd7aa before 0x5fd878), and a fade-in unpauses (0x5fd080).
- **Errors:**
  - a missing or malformed manifest, chore or clip is a `FormatException` naming the file;
  - a nested chore the slice lacks is recorded as a problem.
- **String/bool mixing, voice priority 10000 and the include pref:** from the mouth RE; see the "Strings and bools" row.

## Corrections to earlier docs

- `docs/formats/narrative.md`: embedded chores that no agent lists do **not** run with their parent (earlier: "all of them run"). The runtime semantics section now has the proven rules.
- **`REPORT-chores.md`:**
  - Animation's AddToChoreInst is 0x569ab0, not 0x8457a0;
  - "time clamped to [0, length]" is only half of `SetTime`: under 0 it wraps;
  - the brief's `default → owner` at top level doesn't exist; it's a ChorePlay pair.

## Open items

- **Double contribution:** for nested mixers, the outer controller's contribution reaches nested values through parentage and again on the outer entry. The engine applies it once, as coverage. The exe's cancellation math for a mixer-of-mixers is untraced.
- **Skeleton mixer:** per-bone mask application and rotation blending follow the float mixer (INFERRED).
- **Mouth precedence (resolved):** see `research/2026-10-10/sp3/REPORT-mouth-mixing.md`. Voice lines run at priority 10000 and strings mix by the exe's rule, so lip sync beats moods. A first version credited the group-include rule for this, but the shipped pref keeps those values.
- **Not implemented, reported as a problem when met:**
  - mirrored resources (3 in the slice): the mirror bone table isn't in the slice;
  - `relativeNode` blocking: 0 in the treehouse.
- **From the final review (minor, deferred):**
  - negative timeScale (the exe clamps or wraps);
  - the clip-resource filter (`mFlags & 0x2000`, 7 resources);
  - nested entries carrying the outer additiveMix;
  - resolving agent-name strings (value flag 0x400000) up the remap chain;
  - events emitted mid-walk (a listener that plays chores would throw);
  - caching group masks per frame;
  - the mover's coverage;
  - `mixPose` without bone ops.
- **Not implemented, silently skipped:**
  - clip mover values (kind 4, 196 in the slice): reference frame untraced;
  - `Chore Resource- Enabled Rule`: none in the treehouse; rules belong to SP4;
  - look-at (`Procedural_LookAt`) and style idles.

## Executor rulings

Every decision the executor took where the plan, the spec or the evidence left a choice (from the run ledger), each with its cost if wrong:

- brief's control typing (Vector3/Quaternion) — the slice has no such KeyframedValue types; Transform → Trs, Handle → file name, others pass through as decoded JSON — cost if wrong: a converter later for a type 3b doesn't consume
- data test written after the model (unit tests went RED first) — it validates the model against real data rather than driving it; embedded Procedural_LookAt (18) are empty in the mirror, so only Chore embeddings are typed — cost if wrong: none for 3b (look-at is 3f)
- the play frame skips fades too, not only time — 0x5fdc61 clears the update flag, so nothing updates that frame — cost if wrong: a fade started with play lags one frame
- **Superseded (final review I3: fades stop while paused or manual; fade-in unpauses):** fades run in unscaled seconds and continue while paused (an end-paused chore can still fade out) — ControllerFadeTo's clock isn't traced — cost if wrong: fade timing under timeScale ≠ 1
- resource time goes through SetTime (0x5fc7b0) — the plan's "clamped to [0, resLength]" is wrong under 0: negative times fmod-wrap; a zero length adopts the time; the -100000 sentinel (6 resources) always gives 0 — cost if wrong: none (read from code)
- empty KeyframedValue<float> evaluates to 0 and is still bound (0x5bd1d0, 0x568c80 name-only match) — 265 empty Time hold at 0, 40 empty contribution mute — cost if wrong: none (read from code)
- MixOps carries additiveIdentity/scaleAdditive/combineAdditive/applyAdditive instead of one addAdditive — the exe mixes the additive pose separately and SklNode::Update applies it once (0x68c960); stacking deltas in priority order is INFERRED — cost if wrong: multi-additive bones differ slightly
- the blocker test's blocker is an additive identity layer, and half-weight passes 1 + 0.5·2 = 2 (brief's numbers assumed a non-additive blocker, which would replace the pose) — cost if wrong: none
- joint math uses explicit Hamilton product and active rotation (vector_math's rotated() is the conjugate) — cost if wrong: none (pinned by test)
- task-done runs the mixer test only — Task 4's uncommitted chore_inst data test is red until its RE lands
- rotations interpolate by nlerp (hemisphere-checked), not the brief's slerp — the engine lerps/nlerps between keys (0x843910) and the GLB keys are the engine's keys — cost if wrong: sub-degree differences mid-key on large key gaps
- JointOps(scale, adjust) carries a stored-space additive onto the local pose: T + R·(S·(Q·Ta)) (brief's INFERRED order) — Clip.jointOps(j) builds it — cost if wrong: additive translations on non-uniform bones
- properties are Map<String, Control> (name/type/curve, reusing Control.fromKeyframed) rather than bare Curve — cost if wrong: none
- ChoreInst instances per chore agent (0x7dd560 → 0x6ed1a0): resources no agent lists (the 40 embedded editor chores) never play; a resource listed by N agents gets N controllers — PROVEN — cost if wrong: none
- nested chores are new per (agent, resource) on the resource controller, with exactly one agent: the parent chore agent's name through the remap property (case-sensitive key), matched case-insensitively, else `default`, bound to the parent's scene agent; nested remap {nested: Resolve1(parent)} set before its resources — PROVEN (0x6ede50, 0x7dd140) — cost if wrong: none
- the brief's `owner` / top-level `default → owner` is dropped: top-level CreateAgents has no default case (PROVEN); ChorePlay pairs go in `remap`, and `sceneAgent` (lookup) skips agents the scene lacks unless mFlags & 4 — cost if wrong: none
- time-synced resources take the chore's eval time with no clamp/wrap (0x5fc440 bypasses SetTime) — PROVEN — the plan's "time = choreT" stands, without clamping
- `Chore Resource- Enabled Rule` is not evaluated (no treehouse resource has one; rules are SP4) — cost if wrong: a rule-gated resource plays
- a nesting depth guard (16) records a problem instead of recursing (bad-data guard; treehouse max depth 3, 0 problems)
- mixing is hierarchical as the exe: per chore agent instance, per value; a nested chore's mixer enters its parent at the resource priority with the outer group mask (and outer mFlags & 1 drops nested movers); each root chore's agent mixer enters the agent at the chore priority — PROVEN structure (0x6ee2fb, 0x7de43c)
- a mixer entering another weighs coverage (1 − remaining) of its own effective-weighted entries, not × the outer controller again — the exe's double application is open (REPORT-chore-nesting §9) — cost if wrong: nested layers under a partial outer contribution are too strong
- mixParts normalises the shown layers and finishMix lerps from the base by coverage — equal to the lerp chain for floats/translations; rotations blend in one weighted sum (INFERRED for the skeleton mixer anyway)
- properties key by Symbol (Control.crc); names from the data plus knownPropertyNames (Speaker - Mouth Shape, Runtime: Visible, Active Camera); own crc64 (symbolOf) in mcsm_chore, cross-checked against telltale as a dev dependency (spec: telltale dev-only)
- **Superseded (REPORT-mouth-mixing.md: the shipped pref keeps them; lip sync wins by priority 10000):** non-skeletal values under a non-empty group include are dropped unless the receiving chore agent has mFlags & 2 (PROVEN 0x7e04fe); this is what keeps nested mood chores' mouth shape off Olivia during her line (data test: mouth follows the lip-sync > 90% of 6.5–9 s)
- mirrored resources (3 in the treehouse) play unmirrored with a reported problem (mirror bone table not in the slice) — cost if wrong: 3 gestures on the wrong side
- clip mover values (kind 4, sidecar 'mover', 196 in the slice) are NOT applied — their reference frame is untraced; blocking absoluteNode tracks (100000) place agents — cost if wrong: root motion of walk clips missing where no blocking track covers it
- agents driven once stay in evaluate()'s result, at rest when released, so the binding layer resets them
- fade mode 1 (eased over controller time, 0x5fd55b) not modelled — Lua callers' mode untraced — cost if wrong: fade shapes differ

**Deferred minors** (final review):

- M1 negative timeScale (exe clamps to 0 and ends / wraps when looping)
- M2 clip-resource filter (mFlags & 0x2000, 7 resources) unimplemented and unlogged
- M3 nested entries don't carry the outer additiveMix (no data effect)
- M4 value flag 0x400000 agent-name strings not resolved up the remap chain
- M5 sync events emitted during the root walk (a listener calling play/stop would throw)
- M6 groupMask and key strings recomputed per binding per frame (0.93 ms median; fine)
- M7 AgentState.mover drops coverage (a fading blocking track acts at full weight)
- M8 mixPose applies additives without bone S/R (unused by the engine)
- M9 spec's telltale curve cross-check test missing
