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
