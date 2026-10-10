# Nested chores, agent remap, time sync, embedded chores and controller flags

S1 `GameApp.exe` (32-bit). Research subagent report, saved by the executor (subagents can't write report files). Follow-up to `REPORT-chores.md`. All addresses are virtual addresses in `GameApp.exe`. Disassembly dumps and the helper scripts used are off-repo, in `/Volumes/external/mcsm-data/research/2026-10-10/sp3b/`. This file holds RE notes only.

Tags:
- **PROVEN**: read in code (addresses given).
- **INFERRED**: a reading that fits the code but whose last step wasn't traced.

## Answers in brief

**Q1. Nested chore resources (PROVEN, `0x6ede50`).**
- **One per (agent, resource).** Each call to `AddToChoreInst` creates a new `ChoreInst`, and that call runs once per (parent `ChoreAgentInst`, resource). Each resource controller is also new per (agent, resource), in `0x6ed1a0`. Nothing is shared or looked up again.
- **One nested agent only.** Each nested `ChoreInst` instantiates exactly one nested `ChoreAgent`:
  1. take the **parent chore agent's own name** (`mAgentName`, not the scene name);
  2. pass it through the resource's `Chore- Agent Name Remap` (`{parentName: nestedName}`);
  3. look it up in the nested chore (case-insensitive Symbol);
  4. if not found, fall back to the nested agent called `default`;
  5. if still not found, the `ChoreInst` exists but has no agents.

  That one nested agent is bound to the **parent's scene `Agent` pointer**, not looked up by name. Its resources go through the normal per-agent loop `0x6ed1a0`.
- **Controller.** The nested chore's root controller **is the resource's `PlaybackController` itself** (`ci.ctrl = info.ctrl`, `0x6edfc1` → `0x7dd010`):
  - its length is `mResLength`, its priority `mPriority`, and it has flag 0x2;
  - `Chore::Play` is never called for it.
- **Output.** The nested agent's per-name mixers are then added as values into the **parent** `ChoreAgentInst`'s mixers, under that resource controller (`0x6ee2fb` → `0x569ab0` → `0x7df970`).

**Q1b. Resource-group include and agent flags (PROVEN).**
- **Includes: both apply, at separate levels.** They are not summed, merged or replaced.
  - The nested resource's include filters/masks its values into the nested mixers.
  - The outer resource's include filters/masks each nested mixer as it enters the parent agent's mixer.
- **`ChoreAgent mFlags & 2`.** It is read from the **receiving** `ChoreAgentInst`'s `ChoreAgent`: the nested agent at the inner level, the parent agent at the outer level.
- **Final per-bone weight (INFERRED):** the product of the two levels, assuming the skeleton mixer applies the masks per bone.

**Q2. Agent remap (PROVEN).**
- **Where it is read:**
  - `0x6ee00f` (nested `Chore` `AddToChoreInst`);
  - `0x823f29` (the `Procedural_LookAt` axis-chore instancer `0x823c40`).
- **Direction:**
  - The property is applied **forward** (key = parent chore agent name → value = nested agent name) to pick the nested agent.
  - It is also **inverted** into the nested `ChoreInst` remap, as `{nestedName: parent.Resolve(parentName)}`.
- **`0x7dce00` is name → name, not name → agent:**
  - it looks the name up in its own map (`std::string`, **case-sensitive**);
  - if the name is missing, it keeps it;
  - if `recurse`, it repeats with the parent `ChoreInst` (+0x34).
- **Case:** chore-agent lookup (`0x6eb6c0`) and scene-agent lookup use case-folded Symbol CRC64, so they are **case-insensitive**.
- **`default` is special only on nested and procedural paths.** Top-level `ChorePlay` (`0x7dd560`) has no `default` case.

**Q3. Time-synced resources (PROVEN).**
- **What the bit does.** `0x5fc4a0` sets bit 0x80 and copies the parent's eval time (+0x18). From then on, whenever the parent's eval time changes, `0x5fc440` writes the **same value** into the child's +0x18, recursively through children that also have 0x80.
- **No clamp or wrap on the child.** This propagation does **not** go through `SetTime 0x5fc7b0`. The child's own length, looping and end-pause never apply. Only the parent's own clamp/wrap (applied in the parent's `SetTime`) shows through.
- **Bit 0x80 in `SetTime`.** It makes `SetTime` update only +0x40, not +0x18. So `ControllerSetTime` has no visible effect on a synced controller.

**Q4. Embedded chores.**
- **Never instantiated without an agent (PROVEN).** A resource that no agent lists is never instantiated: every instancing path walks a `ChoreAgent`'s `mResources`. AddToChoreInst (meta-op 3) is only called from `0x6ed1a0`, `0x6ee2fb` and type forwarders.
- **No all-resources play path (PROVEN).** The 12 functions that loop over *all* chore resources are queries/tools. None of them reaches meta-op 3, `0x6ed1a0`, `0x6ed840` or `0x7dd140`.
- **Loading (PROVEN).** Embedded objects are loaded inline by the `ChoreResource` serializer `0x854b90`. They are registered in the object cache **under `mResName` when resource `mFlags & 0x1000`**, otherwise anonymously. All 40 treehouse embedded chores are unlisted and have `0x1000`.
- **How they are used (INFERRED).** They're only reached by name through `Handle<Chore>` (`ChoreScrubber`, `Struggle - Scrubbable Chore`, Lua).

**Q5. Flags.**
- **0x40 = looping** (PROVEN, `ControllerSetLooping` `0x74c888`).
- **0x80 = time-synced.** It is set only by `0x5fc4a0` (callers `0x6ed44d`, `0x7fc096`) and never cleared on controllers (PROVEN).
- The full flag table is in §6.

## 1. The nesting path

### Structures (offsets PROVEN at the cited addresses)

**`ChoreResource`** (member descriptors at `0x6f3e57`..`0x6f42b9`):

| Offset | Field |
|---|---|
| +0x08 | `mResName` |
| +0x10 | `mResLength` |
| +0x14 | `mPriority` |
| +0x18 | `mFlags` |
| +0x38 | `mhObject` |
| +0x40 | `mControlAnimation` |
| +0x88 | `mBlocks` (count +0x8c, data +0x94) |
| +0x98 | `mbNoPose` |
| +0x99 | `mbEmbedded` |
| +0x9a | `mbEnabled` |
| +0x9b | `mbIsAgentResource` |
| +0xa8 | `mResourceProperties` |
| +0x100 | `mResourceGroupInclude` (map; size at +0x104) |

**`ChoreAgent`** (`0x6f46a6`..`0x6f479e`):

| Offset | Field |
|---|---|
| +0x04 | `mAgentName` (`0x6f4870` returns `&this+4`) |
| +0x3c | `mFlags` |
| +0x40 | `mResources` |
| +0x50 | `mAttachment` (`mbDoAttach`; `mAttachTo` at +0x54) |
| +0xac | `mAgentEnabledRule` |

**`Chore`:**

| Offset | Field |
|---|---|
| +0x1c | `mFlags` |
| +0x20 | `mLength` |
| +0x30 / +0x38 | resource count / array |
| +0x40 / +0x48 | agent count / array |
| +0xc0 | own `HandleObjectInfo` |

**`ChoreInst`** (0x38 bytes, ctor `0x7dd420`):

| Offset | Field |
|---|---|
| +0x00 / +0x04 | prev / next in the global list (head `0xe0edf4`, tail `0xe0edf8`; appended at the tail) |
| +0x08 | `Handle<Chore>` |
| +0x0c | controller |
| +0x10 | remap `Map<String,String>` |
| +0x24 / +0x28 / +0x2c | agent-inst count / head / tail |
| +0x30 | clip-resource filter |
| +0x34 | parent `ChoreInst` |

**`ChoreAgentInst`** (0xa8 bytes, ctor `0x7de920`):

| Offset | Field |
|---|---|
| +0x08 | owning `ChoreInst` (`0x7bb7a0`) |
| +0x0c | `ChoreAgent` |
| +0x10 | scene `Agent` (`0x625350`) |
| +0x14 | chore controller (`0x7df430`) |
| +0x18 | skeleton handle (from the agent's `SkeletonInstance`, `0x7df8c0`..`0x7df90d`) |
| +0x20 / +0x2c / +0x38 | time / contribution / additive binding lists |
| +0x60 | an `Animation` (ctor `0x568e60`) whose values are this agent's per-name mixers |
| +0x78 | `Chore.mLength` |

**`AddToChoreInst` info block** (built at `0x6ed5bb`..`0x6ed62b`):

| Offset | Field |
|---|---|
| +0x00 | receiving `ChoreAgentInst` |
| +0x04 | nested `ChoreAgentInst` (0 except in `0x6ede50`) |
| +0x08 | `ChoreResource` |
| +0x0c | resource controller |
| +0x10 | `time` curve |
| +0x14 | `absoluteNode` value of the control animation |
| +0x18 | `Chore Resource- Targeted Blocking Agent Names` property, or 0 |

### Pseudo-code (PROVEN unless marked)

```
// Lua ChorePlay(chore, [prio=100], from1, to1, from2, to2, ...)       0x76bd30
remap = {}; for each pair i: remap[arg_i] = arg_{i+1}                  0x76be58, 0x76bf59, 0x76c069
ctrl = new PlaybackController
ci = Chore::Play(chore, prio, remap, ctrl, ...)                        0x76c180 -> 0x6eda60
ctrl.Play(); ctrl.flags &= ~LOOP(0x40)                                 0x76c18c

Chore::Play(chore, out ci, prio, remap, ctrl, ..., force)              0x6eda60
  ci = new ChoreInst                       // appended to global list  0x7dd420
  ctrl.AddObjData(ci)                                                  0x5fe810
  ci.chore = chore; ci.SetController(ctrl)                             0x7dcba0, 0x7dd010
  ctrl.name = Symbol(chore name)                                       0x5fc2a0
  ci.CreateAgents(remap or {}, force)                                  0x7dd560
  ctrl.priority = prio; ctrl.length = chore.mLength                    0x5fc660, 0x5fc260
  ctrl.ENDPAUSE(0x20000) = chore.mFlags & 8                            0x6edc01

ChoreInst::CreateAgents(ci, remap, force)                              0x7dd560
  for ca in chore.agents:
    if !ca.mAgentEnabledRule.ok(): continue                            0x7dd64f
    name = remap.find(ca.mAgentName) ?? ca.mAgentName  // std::string, case-sensitive
    if name == "" or name == "__skip": continue                        0x7dd7d4, 0x7dd80d
    agent = FindAgent(Symbol(name))   // also ".scene", "audio_*" names   0x7dd876
    if !agent && !force && !(ca.mFlags & 4): continue                  0x7de0fe
    if (ai = ci.agentInsts.find(ai.choreAgent == ca)):                 0x7de13c
        AddResources(chore, ai, ca, ci.ctrl)                           0x7de248/26a/27c
    else:
        inv = {v: k for (k, v) in remap}                               0x7de2b0
        ai = ci.CreateAgentInst(ca, agent, inv if nonempty else null)  0x7de36c
        if agent: agent.<anim mgr>.Add(ai.anim(+0x60), ci.ctrl)        0x7de43c -> 0x95fae0

ChoreInst::CreateAgentInst(ci, out ai, ca, agent, map)                 0x7dd140
  if agent: ci.remap[ca.mAgentName] = agent.name(+0x28)
  for (k, v) in map: ci.remap[v] = k        // inverts the map it is given
  ai = Chore::CreateAgentInst(ci.chore, ca, agent, ci.ctrl, ci)        0x6ed840
       // new ChoreAgentInst; ai.ci = ci; ai.Init(agent, ca) 0x7df780;
       // AddResources(chore, ai, ca, ci.ctrl)  0x6ed9cc
  if ai: append to ci.agentInsts; notify agent components (meta-op 0x36)
         ai.SetController(ci.ctrl)  // hooks 0x7de9d0 / 0x7deb10, runs ai.Update(ctrl.evalTime)  0x7df430

AddResources(chore, ai, ca, choreCtrl)                                 0x6ed1a0
  filt = ai.ci.clipFilter(+0x30)
  if filt && !filt.allowsAgent(ca.mAgentName, &resSet): return         0x6ed1e6..0x6ed1fd
  for idx in ca.mResources:                                            0x6ed226..0x6ed7d7
    r = chore.resources[idx]
    if !r.mbEnabled: continue                                          0x6ed24f
    if r.props has "Chore Resource- Enabled Rule" && !rule.ok(): continue   0x6ed260..0x6ed288
    if resSet && !resSet.contains(r.mResName): continue                0x6ed28e..0x6ed2a0
    rc = new PlaybackController; rc.flags |= MANUAL(0x2)               0x6ed2d2
    rc.SetParent(choreCtrl)                                            0x6ed30e (0x5fdfb0)
    rc.length = r.mResLength; rc.priority = r.mPriority
    rc.NOPOSE(0x1)          = r.mbNoPose                               0x6ed330
    rc.name                 = r.mResName                               0x6ed349
    rc.MIRROR(0x8000000)    = r.mFlags & 0x10000                       0x6ed34e
    rc.RELATIVE(0x10000000) = r.mFlags & 0x20000                       0x6ed366
    if r.mFlags & 4: rc.flags |= 0x10000                               0x6ed380
    ctl = r.mControlAnimation
    if (t = ctl.find("time")): ai.timeBindings += (rc, t)
    else if choreCtrl: rc.SetTimeSynced()                              0x6ed44d (0x5fc4a0)
    if (c = ctl.find("contribution")): ai.contribBindings += (rc, c)
    if (a = ctl.find("additive")): ai.additiveBindings += (rc, a)
    info = {ai, null, r, rc, t, ctl.find(absoluteNode, kind 7), blockingNamesProp}
    if !r.mbIsAgentResource && (obj = r.mhObject.Get()):
        MetaOp3(obj, info)   // Animation 0x569ab0, Chore 0x6ede50, ...    0x6ed6c4
    MetaOp3(ctl, info)       // Animation 0x569ab0: agent property/blocking tracks   0x6ed706
    choreCtrl.+0x90 += 0x5fd2d0(rc); choreCtrl.+0x94 += 0x5fe590(rc)   0x6ed725..0x6ed7ae

Chore AddToChoreInst(nested, info)                                     0x6ede50
  rc = info.ctrl; pai = info.agentInst; r = info.resource
  if nested.handle: rc.AddHandle(nested.handle)                        0x6edefb (0x5fca70)
  ci = new ChoreInst                         // new for every call     0x6edf1b
  rc.AddObjData(ci)                                                    0x6edf38
  ci.chore = nested                                                    0x6edf8c
  ci.SetController(rc)          // the resource controller IS the nested chore's controller   0x6edfc1
  ci.parent = pai.ci                                                   0x6edfdb
  ci.clipFilter = (r.mFlags & 0x2000)
                  ? r.props["Chore Resource Property- Clip Resource Filter"] : null   0x6edfe3 (0x854b40)
  name = pai.choreAgent.mAgentName          // parent CHORE agent name  0x6edfe9
  rm = r.props.get<Map<String,String>>("Chore- Agent Name Remap")      0x6ee01e (0x6f3d10)
  if rm && (v = rm.find(name)): name = v    // key = parent name, value = nested name; case-sensitive
  idx = nested.FindAgentIndex(Symbol(name)) // case-insensitive        0x6ee113
  if idx == -1: try Symbol("default"), ("Default"), ("DEFAULT")        0x6ee11d..0x6ee16a
                // all three hash to the same Symbol, so this is a single fallback
  if idx == -1: return 1                    // ci stays attached to rc, with no agents
  nca = nested.agents[idx]                                             0x6ee17f
  local = {}
  if pai.ci && rm:
      for (k, v) in rm: local[pai.ci.Resolve(k, recurse=false)] = v    0x6ee1b6..0x6ee1ec
  nai = ci.CreateAgentInst(nca, pai.agent /* pointer */, &local)       0x6ee265
        // nested ci.remap = {nca.name: agent.name} then {v: Resolve1(k)}
        // the nested agent's resources go through AddResources (0x6ed1a0) with choreCtrl = rc
  info2 = info; info2.nestedAgentInst = nai                            0x6ee26a..0x6ee29c
  ai2 = ci.FindAgentInst(pai.agent)         // the one just made       0x6ee2da (0x7dcc20)
  MetaOp3(ai2.anim(+0x60), info2)                                      0x6ee2fb
     // Animation AddToChoreInst 0x569ab0 -> 0x7df970(this = pai, value = nested per-name mixer, info2)
     // so each nested mixer enters pai's mixer with controller rc,
     // and r's filters (mFlags&1, mbNoPose, resource-group include) apply.
  return 1
```

**Per frame (PROVEN):**
1. `PlaybackController::UpdateAll` (`0x5fdc00`) advances controllers. Resource controllers skip this, because of 0x2 (`0x5fd7aa`).
2. `ChoreInst::UpdateAll` (`0x7dcdc0`) walks the global list from its head in creation order. For each `ChoreInst` whose controller has `ACTIVE` (0x1000000), it calls `ai.Update(ctrl.evalTime)` on every agent inst.
3. `ChoreAgentInst::Update` (`0x7de590`) evaluates the agent's curves at that time:
   - `time` → `rc.SetTimePercent(curve(t))` → `SetTime(curve × rc.length)`, clamped. This sets +0x18 and propagates to synced children.
   - `contribution` → `rc.SetContribution`.
   - `additive` → `rc.+0x4c = 1 − a`.

**Same-frame ordering (PROVEN).** A nested `ChoreInst` is always created after its parent, during the parent's `CreateAgents`. So the parent sets `rc`'s eval time first, and the nested chore reads it in the same frame.

**`ACTIVE` reaches nested controllers (PROVEN).** Activation recurses to children (`0x5fc6a0` loop at `0x5fc6d2`), and `SetParent` copies the parent's active state (`0x5fe190`).

### What the nested controller does and doesn't get (PROVEN)

**What it doesn't get.** `Chore::Play` is never run on a nested `ChoreInst`:
- the controller's length stays `mResLength` and its priority stays `mPriority` (both set in `0x6ed1a0`);
- the nested `Chore.mLength` (copied to `ChoreAgentInst+0x78`) does not set it;
- the nested `Chore.mFlags & 8` end-pause does not apply;
- the resource controller is never looping.

**The resulting nested chore time** is `clamp(Time(t_outer) × mResLength, 0, mResLength)`. With no `time` curve, it is `t_outer` itself.

**Contribution enters twice (INFERRED, open):**
- Each inner resource controller is parented to `rc`, so its effective contribution is `c_inner × rc.effective` (`0x5fdfb0`, `0x5fc980`).
- The nested mixer is also an entry in the parent's mixer under `rc`, so it is weighted by `rc.effective` again.

Whether the mixer math cancels the inner factor (normalisation within a group) or `c_outer` really applies twice depends on the mixer internals. That was not traced here.

## 2. Resource-group include and agent flags for nested values (PROVEN)

**Which include map `0x7df970` uses.** It reads `info.resource.mResourceGroupInclude`: count at `0x7dfb2c`, iteration at `0x7dfc8b` / `0x7dfed8` / `0x7e00ec` / `0x7e01c3`. It reads it from **whatever resource is in the info block**. The skeleton comes from the receiving `ChoreAgentInst`'s +0x18 handle or its `SkeletonInstance`, which is the same scene `Agent` at both levels.

**Inner level.**
- Nested resource values enter the nested `ChoreAgentInst` through `0x6ed1a0` → `0x569ab0` → `0x7df970`, with `info.resource` = the nested chore's resource.
- So the **nested resource's own include** decides, per value:
  - drop (all bones at weight 0);
  - attach a per-bone or single-bone mask;
  - pass unmasked.
- The mask is attached to that entry in the nested agent's per-name mixer (`0x7e0539`..`0x7e054b`, then `vtable+0x28` of the mixer at `0x7e0b3b`).

**Outer level.**
- `0x6ede50` re-runs `AddToChoreInst` on the nested agent's mixer `Animation`, with a **copy of the outer info block**. So `info.resource` = the outer `Chore` resource and `info.ctrl` = the outer resource controller (`0x6ee26a`..`0x6ee310`).
- Each nested mixer is therefore filtered and masked by the **outer resource's include**, weighted against the parent agent's skeleton, and entered into the parent's per-name mixer as one entry.
- The same outer-level pass also applies:
  - outer `r.mFlags & 1` (mover/kind-4 and 0x400000-flagged values skipped, `0x569bc7`);
  - outer `mbNoPose` (`0x569baa`).

**How the two levels combine.**
- Weights are computed and clamped to [0, 1] separately at each level (`0x4706a0` clamp, `0x7e015a`..`0x7e017b`). They are never summed across levels, and the outer map does not replace the inner one.
- A large negative weight at either level removes those bones at that level only.
- If the outer weight is 0 on every bone, the whole nested mixer for that value name is dropped for the parent agent.
- INFERRED: the effective per-bone factor is inner mask × outer mask. This assumes the skeleton mixer scales each entry per bone by its mask, which is PROVEN only for the float mixer.

**`mFlags & 2` exemption.**
- At `0x7e04f6`..`0x7e050a` (no skeleton, or the value type is not the pose type `0x8000000`), a value under a non-empty include is kept only if the global flag (`0x4036c0`) is set or `[this+0xc]->mFlags & 2`.
- `this` is the receiving `ChoreAgentInst` (`[ebp-0x78]`).
- So the **nested `ChoreAgent`'s flags** apply at the inner level, and the **parent `ChoreAgent`'s flags** at the outer level.
- `mFlags & 1` (`0x7df9b1`: skip mover / 0x400000 values) follows the same receiving-agent rule.

**Side notes.**
- `info.nestedAgentInst` (+0x04) is read only on the mover path, at `0x7e06b8`. That path checks the nested agent's `mAttachment` (`mbDoAttach`, `mAttachTo != "nothing"`) as well as the receiving agent's.
- Treehouse data: 1,023 nested-`Chore` resources and 2,533 `Animation` resources carry resource `mFlags & 1`; no resource has `mbNoPose`.

## 3. Agent remap

**`Chore- Agent Name Remap`.**
- It is a static Symbol initialised at `0xc10fd0` → `0xe08300`.
- It is read at `0x6ee00f` (nested chores) and `0x823f29` (the `Procedural_LookAt` instancer `0x823c40`, called from the `.look` `AddToChoreInst` `0x825670` via `0x8247d0`, which has its own `default` fallback).
- It is fetched as a typed `Map<String,String>` (`0x6f3d10`) and searched with `Map<String,String>::find` (`0x614b10`):
  - lower_bound `0x424440`, then compare `0x402c50` / `0x402ba0`;
  - a plain byte compare, so **case-sensitive**.

**How it is applied (PROVEN):**
1. **Selection (forward).** `name = rm[parentChoreAgent.mAgentName]` if present. The nested agent with that name, else `default`, is instantiated for this parent agent.
2. **Nested `ChoreInst` remap (inverted).**
   - `0x7dd140` first sets `remap[nca.mAgentName] = agent.name`;
   - then, for each `(parentName → nestedName)` in the property, it sets `remap[nestedName] = parentCI.remap.find(parentName) ?? parentName` (one level, `recurse = 0`).
   - So the nested remap maps nested-chore names to the parent level's names. A later entry wins over the agent entry when they share a key.

**Top-level remap (PROVEN).**
- `ChorePlay` builds `{from: to}`. `0x7dd560` uses it directly: `remap.find(ca.mAgentName)` gives the scene name.
- It then inverts the map once (`0x7de2b0`), and `0x7dd140` inverts it back. So `ChoreInst.remap` is always `{chore agent name → outer name}`.

**`0x7dce00 ChoreInst::Resolve(name, recurse)` (PROVEN):**
```
loop: r = this.remap.find(name) ?? name
      if !recurse || !this.parent: return r
      name = r; this = this.parent; recurse = true; goto loop
```
- **Scene agents are not resolved here.** A nested agent is bound by `Agent` pointer, taken from `parentAgentInst+0x10`.
- **Callers with `recurse = 1`:**
  - `0x569eec` and `0x569fe0`. Values flagged 0x400000 whose type matches `0x56e710()` have their per-key agent-name strings resolved up the chain. If a name changes, the value is cloned and rewritten (INFERRED: string tracks naming agents, e.g. look-at targets).
  - `0x7ded65` (the controller callback `0x7deb10`), and the `LookAt` code (`0x82418e`, `0x826e05`, `0x828021`).
- **Callers with `recurse = 0`:** only `0x6ee1bf`.

**Case.**
- **Case-insensitive:**
  - chore-agent lookup `0x6eb6c0` (Symbol CRC64 at `0x64a620` with the lowercase table `0xc484b0`);
  - scene-agent lookup (`0x4ec9d0`, Symbol argument; its internals were not read, so INFERRED).
- **Case-sensitive:** every remap map lookup (`ChorePlay` remap, `ChoreInst.remap`, the resource property).

**`default`.**
- **Nested (PROVEN):** fallback when the (remapped) parent name isn't a nested agent. It binds to the parent's scene agent.
- **Top-level `CreateAgents` (PROVEN):** no special case. A `default` agent needs a `ChorePlay` pair `("default", X)`, or a scene agent named `default`. Otherwise it is skipped, unless `ChoreAgent mFlags & 4` or `force`.
- **Other `default` fallbacks:** `0x810080` (a procedural agent-instancer using `Field of View`) and `0x823c40` (`LookAt`).

## 4. Time-synced resources (PROVEN)

**`0x5fc4a0 SetTimeSynced`:**
```
flags |= 0x80
if evalTime != parent.evalTime: evalTime = parent.evalTime; push it to children with 0x80
```

**`0x5fc440 SetEvalTime(t)`:**
```
if evalTime != t: evalTime = t; for child in children: if child.flags & 0x80: child.SetEvalTime(t)
```

**`0x5fc7b0 SetTime(t)`:**
- clamps (unless looping 0x40) or fmod-wraps, then stores the result in `+0x40`;
- it then calls `SetEvalTime(+0x40)` only when **0x80 is clear** (`0x5fc8b1`).

**`SetParent` (`0x5fdfb0`)** also pushes the parent's eval time into a child that is already synced (`0x5fe0d1`).

**Consequences for a resource with no `time` curve:**
- Its controller's +0x18 is exactly the chore controller's +0x18 (chore seconds) on every frame where the chore's `SetTime` changes it. This includes the time-curve `SetTimePercent` path for nested `rc`, because `rc`'s `SetTime` propagates to its synced children.
- No clamp to `mResLength`, no wrap, and no end flag apply to the child.
- The chore controller's own clamp/loop/end-pause (in its `SetTime` and `Advance` `0x5fd790`) is the only limit.

**Other notes.**
- `0x80` is set only by `0x5fc4a0` (callers `0x6ed44d` and `0x7fc096` in `0x7fbe10`, a second recursive controller builder that was not identified).
- No code clears it on a `PlaybackController`.
- `ControllerDisableTimeSync` does **not** touch 0x80. It sets 0x8000 (§6).

## 5. Embedded chores and other instancing paths

**AddToChoreInst (meta-op 3) implementations** (registrations found as `[x]=3; [x+4]=fn`):

| Type | Implementation |
|---|---|
| `.anm` Animation | `0x569ab0` (`0x413505`) |
| `.wav` | `0x624e60` |
| `.lang` | `0x626e20` (forwards op 3) |
| `.langres` | `0x62f640` (forwards) |
| `.d3dtx` | `0x6694f0` |
| `.chore` | `0x6ede50` (`0x521287`) |
| type at `0x581dc0` | `0x7afa60` |
| type at `0x7b07d0` | `0x7b0370` |
| `.look` | `0x825670` |
| `.eyes` | `0x8457a0` (wraps `0x569ab0`) |
| IK types | `0x849930` (forwards) |

The default implementation `0x966cc0` returns 0 and does nothing.

**Call sites of meta-op 3:**
- `0x6ed6b3` and `0x6ed6f3` (in `0x6ed1a0`);
- `0x6ee2fb` (in `0x6ede50`);
- forwarders inside `0x626e20`, `0x62f640` and `0x849930`.

**Who reaches the instancing functions:**
- `0x6ed1a0` is reached only from `0x6ed840` and `0x7dd560`.
- `0x6ed840` is reached from `0x7dd140` and `0x810080`.
- `0x7dd140` is reached from `0x63e100`, `0x6ede50`, `0x7dd560` and `0x823c40`.
- All of these walk one `ChoreAgent`'s resource list.

**Functions that loop over all of a chore's resources** (callers of `GetResource` `0x6eb9f0`):

| Address | Note |
|---|---|
| `0x6ec1b0` | |
| `0x6edc40` | finds the next block start after a time |
| `0x6f4b60` | |
| `0x6f4e50` | ` blocking` |
| `0x6f5160` | ` path blocking` |
| `0x76ffe0` | `ChoreResourceRemoveAnimatedValue` |
| `0x770a30` | `ChoreAgentEnableRandomSFX` |
| `0x7d4220` | `Chore Crossfade` |
| `0x7facb0` | |
| `0x854620` | |
| `0x955310` | |
| `0x955ed0` | `Dialog System` |

None of these calls meta-op 3 or the instancers.

**So:**
- **PROVEN:** an embedded resource that no agent lists is never instantiated as part of its parent chore.
- **PROVEN:** the two self-including embedded chores cannot recurse through the play path.

**Loading (PROVEN, `0x854b90`, `ChoreResource` serialize op `0x4a`).**
- When `mbEmbedded`, the object is serialized inline.
- On load, it is registered with the object cache (`0x5aa240`) and becomes the `mhObject` handle:
  - under the resource's `mResName` if `mFlags & 0x1000` (`0x854f57`..`0x854fea`);
  - with an empty name otherwise (`0x855007`).
- Treehouse data: all 40 embedded chores are unlisted and all have `0x1000`. The 18 listed embedded resources are anonymous non-chore objects (`Procedural_LookAt`).

**Where they are used (INFERRED).** Only through a `Handle<Chore>` resolved by name, which is why they are registered by name:
- `ChoreScrubber` (`Chore Scrubber - Chore`);
- `Struggle - Scrubbable Chore`;
- Lua `ChorePlay` on such a handle.

**Editor-only embedded chores (INFERRED).** The `(Trimming Pass)` / `(Post Ratings)` ones look editor-only. They would play only if some script asks for them by name.

## 6. `PlaybackController` flags (+0x2c)

| Bit | Meaning | Evidence |
|---|---|---|
| 0x1 | NoPose: during Animation `AddToChoreInst`, a value whose vtable slot 12 (+0x30) returns true is skipped. For `KeyframedValue<float>` that slot is `numKeys < 2` (`0x8af140`); the pose compound value returns false (`0xa05c40`). INFERRED: "don't apply static/single-key values". | set from `ChoreResource.mbNoPose` `0x6ed330`; used `0x569baa` (PROVEN). Treehouse: no resource has `mbNoPose`. |
| 0x2 | manual time: `Advance` skips the controller | `0x6ed2d2`, `0x5fd7aa` (PROVEN) |
| 0x4 | play requested: `UpdateAll` clears it instead of advancing, so the first frame shows t=0 | `Play` `0x5fc2e0`, `Pause` `0x5fc300`, `0x5fdc61` (PROVEN) |
| 0x8 | reached end: the next `UpdateAll` fires the +0x8c callbacks, clears 0x8, then stops/deactivates unless paused | `0x5fd92f`, `0x5fd94c`, `0x5fdc74`..`0x5fdd68` (PROVEN) |
| 0x10 | playing | `0x5fd750`, `0x5fd79e` (PROVEN) |
| 0x20 | paused: `Advance` skips | `Pause` 0x24, `Play` clears it, end-pause sets 0x28 (PROVEN) |
| 0x40 | looping | `ControllerSetLooping` `0x74c888`; `Advance` wrap `0x5fd8a6`; `SetTime` skips the clamp `0x5fc7e1`; `ChorePlay` clears it (PROVEN) |
| 0x80 | eval time follows the parent (time-synced) | §4 (PROVEN) |
| 0x100, 0x200, 0x400, 0x800000 | fade state | `0x5fd02d`..`0x5fd17c`; fade evaluation `0x5fd520` gated by 0x400 (PROVEN that they are fade bits; per-bit roles not mapped) |
| 0x1000 | finished/stopped | `0x5fc352`, `0x5fdd68` (PROVEN) |
| 0x8000 | `ControllerDisableTimeSync(ctrl, bool)` | `0x74d1d8` (PROVEN). `Advance` then takes its second dt argument (`0x5fd846`) and, as read, passes 0 to `SetTime` (`0x5fd88a`..`0x5fd892`). Unverified, and not used by the treehouse. |
| 0x10000 | set when resource `mFlags & 4` | `0x6ed38b` (PROVEN). No consumer found cheaply (`0xa03be0` tests 0x90000 on some controller). Treehouse: no resource has `mFlags & 4`. |
| 0x20000 | end pause: on overrun, clamp to length and set 0x28 | `Chore::Play` `0x6edc01` (`Chore.mFlags & 8`); `ControllerSetEndPause` `0x74cad8`; `Advance` `0x5fd91b`..`0x5fd92f` (PROVEN) |
| 0x200000 | contribution forced to 0 / excluded from propagation | `0x5fc9d0`, `0x5fc983` (PROVEN mechanics) |
| 0x1000000 | active in mixers (recursive) | `0x5fc6a0`; `ChoreInst::UpdateAll` requires it, `0x7dcdd3` (PROVEN) |
| 0x8000000 | mirrored | `ControllerSetMirrored` `0x74c9a8`; from resource `mFlags & 0x10000` `0x6ed34e`; read and passed as a bool into pose evaluation at `0x7e475d` (compound pose value), `0x83c6de`, `0x84396a` (PROVEN). INFERRED: it mirrors the pose. Treehouse: 3 Animation resources. |
| 0x10000000 | relative node | from resource `mFlags & 0x20000` `0x6ed366`; tested next to compares with `absoluteNode` at `0x7da88c` and `0x9eddd0` (PROVEN); `0x7df970` also renames `absoluteNode` → `relativeNode` for such resources (`0x7e08e7`). Treehouse: 0 resources. |

## 7. Corrections to `REPORT-chores.md`

- **Animation's AddToChoreInst** is `0x569ab0` itself, registered in the `anm` type init `0x4134a0`. `0x8457a0` is the `.eyes` type's op 3, which wraps `0x569ab0`.
- **§6 "nested chore competes at agent level with its resource's priority" is now PROVEN.** Nested per-name mixers are entries in the parent's per-name mixers under the resource controller (`0x6ee2fb`).
- **§11:**
  - the remap inversion is PROVEN, both in the nested path and in the top-level double inversion;
  - the `default` behaviour is PROVEN for nested chores, and absent at top level;
  - case: lookups are case-insensitive, remap maps are case-sensitive.
- **`exe_address_map.txt`:**
  - 0x8000 is `ControllerDisableTimeSync`, not just "use real dt";
  - 0x1 is NoPose.

## 8. What `mcsm_chore` should do

- **Nested instances.**
  - Instantiate a nested chore once per (parent agent instance, chore resource).
  - Inside it, create exactly one agent instance: the remapped-or-`default` match, bound to the parent's scene agent.
  - Its controller is the resource controller: length `mResLength`, priority `mPriority`, no end-pause, no loop.
- **Nested remap.** Keep a remap per `ChoreInst` with a parent link. Build the nested remap as in §3, and resolve string-valued agent references up the chain.
- **Masks.** Apply resource-group masks and the agent-flag exemptions at both levels, each against its own resource and receiving agent.
- **Time sync.** Model it as "eval time = parent eval time", pushed on change, with no clamp.
- **Embedded chores.** Never auto-play them. Index named ones (`mFlags & 0x1000`) by `mResName`, so they resolve as `Handle<Chore>` targets.

## 9. Open items

- **Double contribution:** whether the mixer cancels the nested `c_outer` that appears both through parentage and on the outer entry (§1). This needs the skeleton/float mixer's group-weight math for a mixer-of-mixers.
- **Skeleton mixer masks:** per-bone mask application in the skeleton mixer, which is the last step of the "product of masks" inference.
- **Unidentified paths:** `0x7fbe10` / `0x7fc1a0` (second time-sync caller) and `0x63e100` / `0x63e6e0` (another `ChoreInst` creator using `SkeletonPose`).
- **Unmapped bits:** consumers of controller bit 0x10000, and the exact 0x8000 path in `Advance`.

## Files (off-repo, `/Volumes/external/mcsm-data/research/2026-10-10/sp3b/`)

- **Disassembly excerpts:**
  - `fn_6ede50.asm`, `fn_6ed1a0.asm`, `fn_6ed840.asm`, `fn_6eda60.asm`;
  - `fn_7dd140.asm`, `fn_7dd560.asm`, `fn_7dce00.asm`, `fn_7df970.asm`, `fn_569ab0.asm`;
  - `fn_pc_time.asm`, `fn_5fd790.asm`, `fn_5fdc00.asm`, `pc_small_methods.asm`, `pc_region_5fc000_5fe900.asm`;
  - `lua_controller_flags.asm`, `lua_controllersetmirrored_74c8b0.asm`;
  - `res_iter_*.asm`, `op3_*.asm`, `fn_823c40.asm`, `fn_810080.asm`, `fn_embedded_users.asm`, and others.
- **Analysis output:** `flagscan.txt`, the controller-flag bit-test census.
- **Helper scripts:**
  - `fstart.py`, `fstart2.py` (function-start finder);
  - `flagscan.py`;
  - `embedded_flags.py`, `res_flag_bits.py` (counts over the slice JSON; they print counts only).
