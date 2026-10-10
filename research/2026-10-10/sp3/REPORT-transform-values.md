# Transform animation values: keyframes, mixing, mover

S1 `GameApp.exe`. Research subagent report, saved by the executor. The disassembly dumps and tools are off-repo, in `/Volumes/external/mcsm-data/research/2026-10-10/sp3b/transform/`. This file holds RE notes only.

Tags:
- **P (PROVEN):** read in code, with addresses.
- **I (INFERRED):** a reading that fits the code but whose last step wasn't traced.

## Summary

- **Keyframed Transform tracks (P, 0x5bdde0):**
  - step → hold the previous key;
  - linear → lerp translation, slerp rotation;
  - smooth / flat / mixed → uniform Catmull-Rom. Translation is evaluated per component. Rotation uses a Barry–Goldman nlerp pyramid, then is renormalised.
  - Control points follow the same rule as the float spline (REPORT-chores §9). Key times are ignored: the spline is uniform.
- **Transform mixer (P, 0x9ed610):**
  - the same group structure as the float mixer;
  - two weight channels (translation, rotation);
  - quaternion sums aligned to one hemisphere, with nlerp across groups;
  - additive layers composed as rigid transforms.
- **Mover (P, 0x7da840 / 0x7daf10):**
  - chore `absoluteNode` values end up as the agent node's **local (parent-relative) transform**. They are absolute in that space;
  - at weights below 1, a persistent anchor is lerped toward the value every frame;
  - `relativeNode` is a translation velocity integrated with dt in the node's frame. Its rotation is dropped.

## 1. KeyframedValue<Transform>::ComputeValue (0x5bdde0, P)

**Locations.**
- RTTI `.?AV?$KeyframedValue@VTransform@@@@`. The AnimatedValueInterface subobject is at offset 8, vtable 0xc43af4, slot +0x20 = 0x5bdde0.
- Also present: `CompressedKeys<Transform>` (vtable 0xc5d754, +0x20 = 0x8a3aa0) and `SingleValue<Transform>` (0xc58d14, +0x20 = 0x816a30). These were not read.
- Arguments: `(out, controller, time, &w)`, `ret 0x10`.

**Layout** (offsets from the subobject).
- `+0x10`: flags.
- `+0x5c`: key count.
- `+0x64`: sample array.
- Each sample is 0x30 bytes:

  | Offset | Field |
  |---|---|
  | +0x00 | time |
  | +0x04 | 1/(next.time − time) |
  | +0x08 | (I: interpolate-to-next flag, unread) |
  | +0x0c | tangent mode |
  | +0x10 | quaternion x, y, z, w |
  | +0x20 | translation x, y, z |
  | +0x2c | padding |

**The output `ComputedValue<Transform>`** (0x4c bytes, as the mixer allocates it):

| Offset | Field |
|---|---|
| +0x00 | value Transform (quaternion, translation, padding) |
| +0x20 | additive Transform |
| +0x40 | translation contribution |
| +0x44 | rotation contribution |
| +0x48 | additiveMix |

The +0x40 = translation / +0x44 = rotation reading is P from how the mixer uses them (§3). The names are I.

**Evaluation.** The flags bit 0x8000 triggers a lazy fix-up, 0x7dc310, as in the float and String versions.
```
n == 0:
    value := quat(0,0,0,0), trans 0
    contributions(+0x40, +0x44) := 0
    // additive: additive slot := slerp(identity, 0, 0) = identity
t < key0.time or n == 1:  v := key0
t >= key[n-1].time:       v := key[n-1]
otherwise:
    binary search: lo/hi with key[lo].time <= t < key[hi].time
    u := (t - key[lo].time) * key[lo].invSpan
    if key[hi].mode in {1,2} and key[lo].mode == 2:        // LINEAR
        v.t := lerp(lo.t, hi.t, u)
        v.q := slerp(lo.q, hi.q, u)                         // 0x675b10, no renorm
    elif key[lo].mode == 1:                                 // STEP
        v := key[lo]
    else:                                                   // CATMULL-ROM (0x5bdc30)
        p0 := lo.mode==4 ? hi
            : lo.mode==3 ? (lo>0 ? key[lo-1] : lo)
            : reflect(lo about hi)
        p3 := hi.mode==4 ? lo
            : hi.mode==3 ? (hi+1<n ? key[hi+1] : hi)
            : reflect(hi about lo)
        // reflect(a about b): t = 2a.t - b.t ; q = slerp(b.q, a.q, 2.0)
        v.t := uniformCR(p0.t, lo.t, hi.t, p3.t, clamp(u,0,1))    // 0x56ad80 coefficients
        v.q := pyramidCR(p0.q, lo.q, hi.q, p3.q, clamp(u,0,1))    // 0x677420
        v.q := normalize(v.q)   // |q|^2 < 1e-20 -> identity (0x5be655..0x5be6ed)
```

**The translation spline** (0x56ad80 builds the coefficients; the evaluation is in 0x5bdc30, Horner form):
- a = −½p0 + 1.5p1 − 1.5p2 + ½p3
- b = p0 − 2.5p1 + 2p2 − ½p3
- c = −½p0 + ½p2
- d = p1
- result = ((a·u + b)·u + c)·u + d

The key times are pushed to 0x5bdc30 but never read. The float spline 0x5bd090 also reads only the points and u.

**The rotation spline (0x677420).**
- `nlerp(a, b, s) = normalize(sgn(a·b)·a + (b − sgn(a·b)·a)·s)`, where `sgn` is +1 when the dot product is ≥ 0. A degenerate result becomes the identity.
- Steps:
  - A1 = nlerp(q0, q1, u+1), A2 = nlerp(q1, q2, u), A3 = nlerp(q2, q3, u−1)
  - B1 = nlerp(A1, A2, (u+1)/2), B2 = nlerp(A2, A3, u/2)
  - result = nlerp(B1, B2, u)
- This is uniform Catmull-Rom on knots −1, 0, 1, 2, evaluated with renormalised linear blends. It is not squad, and not slerp.

**Contribution and the additive flag (P).**
- **Non-additive:** `out.value = v`; +0x40 = +0x44 = `*w`.
- **Additive** (value flags 0x10000, byte +0x12 bit 0):
  - `out.additive = v`;
  - if `*w < 0.99999` (0xc43764): `additive.q = slerp(identity(0xd894c4), q, w)` (0x675830) and `additive.t *= w`;
  - +0x40 = +0x44 = 0.

  So an additive value has no weight in the main blend, and its size is already scaled by w.

## 2. Math helpers (P)

**0x675b10:** `Quaternion::Slerp(this=a, b, t, out)`, thiscall, `ret 0xc`.
```
c = a·b; if c < 0: b = -b, c = -c
if 1 - c > 1e-6: ω = acos c; s0 = sin((1-t)ω)/sin ω; s1 = sin(tω)/sin ω
else:            s0 = 1-t; s1 = t
out = s0·a + s1·b
```
- 0xb56196 and 0xb50782 are CRT float routines (I: acosf, sinf, from their shape).
- t = 2 extrapolates. That's how the reflected control points are made.

**Other helpers:**
- **0x675830:** the same slerp, as cdecl `(out, a, b, t)`.
- **0x675a00:** `(out, v, q)` = rotate v by q (v + w·t + q×t, where t = 2·q×v).
- **Quaternion product:** Hamilton, written inline (e.g. 0x7db56c, 0x9edaff).

**Node composition (0x494c50):**
- `global.q = parent.global.q * local.q`;
- `global.t = parent.global.t + parent.global.q·local.t`;
- there is no scale.

## 3. AnimationMixer<Transform> (0x9ed610, P)

**Location.** Vtable 0xc60adc; slot +0x20 = thunk 0x92eec0 → `0x9ed610(mixer, out, &wParent)`. The controller and time arguments are ignored. Each entry uses its own controller.

**Algorithm.** The rebuild (0x6b3710, flag 0x8000), the sorting, the inactive list and `mixer+0x34` are shared with the String and float mixers (REPORT-mouth-mixing §2).
```
if count == 0: out.wt = out.wr = 0; return               // value untouched
remAdd = 1; grpAddMin = 1; maxWt = maxWr = 0; groups = []
acc = identity (q (0,0,0,1), t 0)                         // additive accumulator
for e in active entries (priority desc):
  on priority change:
      remAdd *= grpAddMin; grpAddMin = 1
      if group has entries:
          g = blendGroup(...)                              // 0x9ecb30
          groups.push(g)
          maxWt = max(maxWt, g.wt); maxWr = max(maxWr, g.wr)
          stop if maxWt > 0.99999 and maxWr > 0.99999
                  and (in additive section ? remAdd < 1e-5 : true)
  w = *e.mask * (ctrl.flags & 0x1000000 ? ctrl.effContribution(+0x48) : 0) * wParent
  if mixer.flags & 0x40000 and ctrl paused: skip
  r = {value: q(0,0,0,·)/t 0, additive: identity, wt: 0, wr: 0, additiveMix: 1}
  ADDITIVE SECTION (e.prio >= mixer+0x34):
      e.value.ComputeValue(&r, ctrl, ctrl.time, &w)               // vtable +0x20
      keep r only if r.wt > 1e-5 or r.wr > 1e-5 (adds to Σwt, Σwr)
      grpAddMin = min(grpAddMin, 1 + (r.additiveMix * ctrl.additiveMix(+0x4c) - 1) * w)
      if remAdd > 1e-5:
          a.t = r.additive.t * remAdd
          a.q = nlerp(identity, r.additive.q, remAdd)
          acc.t += acc.q · a.t
          acc.q  = acc.q * a.q                             // 0x675a00 + Hamilton
  PLAIN SECTION (e.prio < mixer+0x34):
      if ctrl.flags & 0x10000000 and e.value.name == "absoluteNode":
          call vtable +0x24 instead       // 0x56a0f0 = no-op: contributes nothing
      else: vtable +0x20
      always kept; Σwt += r.wt; Σwr += r.wr
after the loop: close the last group (no stop test)
if groups: combine(out, groups, maxWt, maxWr)                // 0x9ed2d0
out.wt = maxWt; out.wr = maxWr
out.additiveMix = grpAddMin * remAdd; out.additive = acc
```

**`blendGroup` (0x9ecb30):**
- `t = Σ (wtᵢ / max(Σwt, 1e-6)) · tᵢ`.
- `q = Σ ±(wrᵢ / max(Σwr, 1e-6)) · qᵢ`. Each term is negated if its dot product with the running sum is < 0. The sum is **not** normalised.
- group wt = max wtᵢ; group wr = max wrᵢ; group additive = identity; additiveMix = 1.

**`combine` (0x9ed2d0):**
- `out = groups[last]`, the lowest priority processed.
- With one group, q is normalised (identity if |q|² < 1e-20).
- Otherwise, for k = last−1 down to 0:
  - `out.t = lerp(out.t, g_k.t, g_k.wt / max(maxWt, 1e-6))`;
  - `out.q = nlerp(out.q, g_k.q, g_k.wr / max(maxWr, 1e-6))`. Here out.q is flipped when dot < 0, and the result is normalised.

**Compared with the float mixer 0x926aa0 (P):** the structure is the same: groups, normalised weights within a group, group weight = maximum, the lowest group as the base, w/maxW lerps upward, and the remAdd/grpAddMin additive section. The differences:
1. Weights are tracked per channel.
2. The stop test uses the running maximum of both channels. The float mixer tests the group's own weight (0x926cf3 / 0x926fe3).
   - I: this changes nothing visible. Any group with weight ≥ 0.99999 already overrides everything below it, because it is lerped at t = 1.
3. The plain section doesn't filter entries with contribution ≤ 1e-5. The float mixer does (0x9270a3).
4. Additive values are composed as rigid transforms in priority order, not summed.
5. `absoluteNode` values under a controller flagged 0x10000000 are muted.
   - That controller flag is copied from resource `mFlags & 0x20000` (0x6ed366..0x6ed370). The same resource bit renames absoluteNode → relativeNode (0x7e08ea).

## 4. Kind-4 (mover) values reaching an agent (P)

**Routing.**
- **ChoreAgentInst level (0x7df970).** Values go into per-name Transform mixers named `absoluteNode` / `relativeNode` / `pathDistanceNode` (Symbols 0xdf8c90 / 0xdf8c98 / 0xdf8ca0).
- **Targeted blocking.** For `absoluteNode`, if the AddToChoreInst info has a targeted-blocking value (info+0x14), the value is wrapped in a `BlockingValue` (vtable 0xc64674, 0x7e07ec..0x7e087c). The pref "Legacy- Enable Targeted Blocking on Attachments" (0xc2fe2c) and an attachment check can suppress the wrap.
- **Agent level.** 0x95fae0 sends every kind-4 mixer to the agent's `Mover` component (getter 0x5665b0, RTTI `.?AVMover@@`) through 0x7da840:

  | Value | Mover mixer |
  |---|---|
  | `absoluteNode` (controller without 0x10000000), or `pathDistanceNode` | +0x70; or +0x74 if the value has flag 0x100000 |
  | `relativeNode`, or any value under a controller flagged 0x10000000 | +0x78 (flags 0x40000) |

  A value must have type Transform to be routed.

**Mover update (0x7daf10).**
- State:
  - Mover+0x50 = anchor;
  - Mover+0x30 = anchor before the additive part;
  - Mover+0x10 = last written transform;
  - node = `agent+0x50`.
- `dtS = [0xd892e4] · [0xdd3cec] · [agent+0x54]+0x20`. I: 0xdd3cec is the frame dt, written at 0x5ab348; the last factor is the agent's scene time scale.
- If dtS == 0 and dirty bit Mover+8&8 is clear, the update returns.
```
1  rel = mix(+0x78)
   d = (lerp(0, rel.t, rel.wt), slerp(id, rel.q, rel.wr)) ∘ rel.additive
   anchor.t += node.local.q · d.t · dtS         // rotation of d is discarded
2  if node.local != Mover+0x10 (exact quaternion compare, or |Δt|² ≥ 1e-8):
       anchor := node.local                     // re-base after an external move
3  abs = mix(+0x70)
   anchor.t = lerp(anchor.t, abs.t, abs.wt)
   anchor.q = slerp(anchor.q, abs.q, abs.wr)    // 0x675b10
   Mover+0x30 = anchor
   anchor = anchor ∘ abs.additive               // persisted
4  v = mix(+0x74)
   final = (lerp(anchor.t, v.t, v.wt), slerp(anchor.q, v.q, v.wr)) ∘ v.additive   // not persisted
5  if final != node.local:
       node.local(+0x1c q, +0x2c t) := final
       invalidate the node's globals and its children (0x7db9be.., same as 0x493550)
   Mover+0x10 = final
```

**Answer.** The mixed absolute Transform is written as the agent node's local transform, so it is absolute in the parent's space (scene space when the node has no parent; 0x494c50). It is not relative to the agent's initial transform or to the chore's start.
- At full weight the node equals the value exactly.
- At partial weight it blends from the anchor. The anchor is last frame's result, or the node's current transform if something else moved it. Because the anchor persists, fades are frame-coherent (frame-rate dependent) rather than `lerp(start, value, w)`.

**BlockingValue::ComputeValue (0x9e5110).**
1. It evaluates the wrapped clip value.
2. It then evaluates a reference value (+0x1c) on another controller (+0x24), and uses that result's **additive** slot as a frame T.
3. If the agent's current Symbol (from +0x28 via 0x9e4e90) matches the value of a Symbol track (+0x20), it returns `T ∘ clip`: `t = T.q·clip.t + T.t`, `q = T.q·clip.q`. Otherwise it returns the clip unchanged.

I: this is "targeted blocking", i.e. blocking relative to a target agent ("Chore Resource- Targeted Blocking Agent Names"). Callback 0x9e5440 unhooks the wrapper when the reference controller goes away.

## 5. What mcsm_chore / the runtime should do

- **Keyframed Transform tracks:** implement §1 exactly:
  - step / linear (lerp + shortest-arc slerp, no renormalisation) / uniform Catmull-Rom;
  - for rotation, use the nlerp pyramid then normalise;
  - reflected control points; no key times in the spline;
  - edge holds; no keys → contribution 0;
  - additive values are pre-scaled by w and carry contribution 0.
- **Transform mixer:** implement §3:
  - two weight channels;
  - hemisphere-aligned weighted quaternion sum per group, with no normalisation inside the group;
  - nlerp across groups, from the lowest group up;
  - additive values composed as transforms;
  - mute `absoluteNode` under relative (0x20000) resources.
- **Mover:** keep a persistent anchor per agent. Each frame:
  1. integrate relativeNode translation × dt in the node's frame;
  2. re-base on an external move;
  3. lerp/slerp the anchor toward the absolute mix by its weights;
  4. write the result as the node's local transform.

  Don't express blocking relative to the agent's start position.
- **Frames:** these formulas don't depend on the coordinate frame as long as quaternion product order is kept. Our left-handed mirroring (SP2d-2) has to be applied consistently to keys and node transforms.

## 6. Open items

- **CompressedKeys<Transform> (0x8a3aa0) and SingleValue<Transform> (0x816a30)** weren't read. I: they share the output layout and probably set the two contributions independently when a channel is missing.
- **Mover+0x74** (values flagged 0x100000) and **pathDistanceNode** routing: no treehouse data was checked.
- **The early gate in 0x7daf10:** Mover+8 bit 0 (a component of type 0x4d6800 named 0xdd47e8, flag +0x3a) and the global 0xd892d8/0xd892d9 bytes weren't identified.
- **Additive mover values:** they are baked into the persistent anchor (step 3), so a fading additive would compound. No such data has been seen.
- **BlockingValue:** which agent and Symbol are compared (0x6f4870, 0x4ec9d0, 0x9e4e90) wasn't traced.

## Files (off-repo, `/Volumes/external/mcsm-data/research/2026-10-10/sp3b/transform/`)

- **KeyframedValue and spline:** `fn_5bdde0.asm`, `fn_5bdc30.asm`, `fn_56ad80.asm`, `fn_56b0c0.asm`, `fn_677420.asm`.
- **Math helpers:** `fn_675b10.asm`, `fn_675830.asm`, `fn_675a00.asm`.
- **Float comparison:** `fn_5bd1c0.asm`, `fn_5bd090.asm`.
- **Mixer:** `fn_9ed610.asm`, `fn_9ecb30.asm`, `fn_9ed2d0.asm`.
- **Mover:** `fn_7df970.asm`, `fn_95fae0.asm`, `fn_7da840.asm`, `fn_7daf10.asm`, `fn_9e5110.asm`, `fn_9e5440.asm`.
- **Side reads:** `fn_7deb10.asm`, `fn_80f990.asm`, `fn_810080.asm`, `fn_9c77e0.asm`.
- **Tools:** `tools/rtti.py` (vtable → class name and slots). It is used with the existing `sp3b/mouth/tools/vtbl.py` and `cs.py`.
