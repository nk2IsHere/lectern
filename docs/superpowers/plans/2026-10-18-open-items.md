# Open items, 2026-10-18: everything left on the list

The user, 2026-10-18: "plan all of these out now, lets not stack up issues in the fridge and fix them". Every open item from the 10-18 summary has an owner task below. Two agents run at a time; the `oracle` (the real game in the Windows VM under cdb, docs/memory once it lands) runs alongside and answers questions the tasks can't settle statically.

Each task follows the standing rules: fix the general cause, sweep the episodes for the same cause, verify in real time and against footage where it exists, keep captures and fingerprints identical unless a fix is meant to change them.

## Task A: animation and camera leftovers (`leftovers-anim`)

| Item | Where | Outcome (2026-10-18, `fix-lanim`) |
|---|---|---|
| The pig's near-rest idle pose | Ep102 dumps 3, 6 | **Done (3d28074).** Not the pig: `skM5_idle_reubenStandA` is a static 2-key clip equal to the rest pose in the data, and every Reuben layer plays. Both dumps fall on chore switches (cs_arrival_29→1 at 87.53 s, runJesseRunSuccess→ghastEscape_1 at 121.67 s) whose frames the game holds (popped Chore camera layer); a rebuild during the hold (F12's pause) and the dump's offscreen screenshot drew the next shot's poses through the old camera. The painter now keeps its last layer while a frame is held, and a dump in one saves the window's image. |
| The bow-draw animation | Ep102 dump 10 | **Partly (e267e9d).** A short click plays `combatDrawBow` (nested FireDrawBow from 0.618 × 1.1 s) and AttackRelease plays it backwards to 0: sfx_Bow_Draw restarted on every reversed frame; now only a forward chore's falling time is a wrap. The pose (snap up to the drawn pose, back to the 50/50 HoldBow/AimsBowAndArrow idle) follows the data; oracle question below. |
| The middle cart's tilt | Ep102 dumps 12, 13 | **Open, oracle question.** No zero keys involved. In `getinCart_12` the turn clips (res 43/44, T∘clip) end 2.4–2.8 m ahead of the blocking that takes over at 7.312 s (cart 1: T∘clip at clip time 1.333 s equals the blocking key; at 1.7 s it is at x −4.9 vs −8.04), so both carts jump back at 178.41 s; cart 2's 5-key T also tilts it 8–9°. |
| Camera clipping in the Nether | Ep102 dumps 7, 16, 19, 20 | **Fixed by 2eb9a31** (re-checked in real time on this build: 16/19/20 show the chore cameras; 7 shows no clipping). Dump 20's "snapped after walk" is the held-frame repaint above. |
| The white frame at the Nether station open | Ep101 dump 40 | **Likely the held-frame repaint (3d28074).** The first NetherStation frame (2128.74 s) has `cam_cutsceneChore` at its scene placement before the chore moves it; that frame is held (not presented) on this build. Not verified past 2128.74 (the recorder stops at the host switch). |
| The camera inside the Wither Storm | Ep101 dump 12 | **Open, oracle question.** Reproduces on this build. At chore time 2.5 s the storm's mover mixes its blocking (res 17, pri 100000, contribution 1→0 over 0.86–3.04 s) with `moveLeft` (res 44, pri 2, T∘clip, 0→1 over 2.13–2.81 s). |
| The golem's eyes | Ep101 dump 8 | **Open; likely look, not animation.** The face layer plays (`Walk Animation - Idle Face` = `ironGolem_face_default.anm`, all 11 face bones at their rest values, as the data has them), so the lids sit at rest. The eyes mesh samples texel (38–40, 122–124) = #8c1431 (dark red), and the lids' rest bounds lie 1 cm in front of it, covering it. Not settled whether the exe shows the eyes through lighting/material (glow, unlit) or a lid pose; the scene's dim green lighting also makes the red near black. |
| Released transient attach (oracle) | both episodes | **Done (746ccdc).** Snap to the fallback and hold; Ep102 dump 2's amulet returns to group_Nether. Zero rotations (17beb82): the mixer gives identity. |
| `episode_chase_data_test` | mcsm_game | **Done (664127e).** The route never steered in the WildernessTile free run; Jesse stayed in the tractor beam's lane and died. A 1.5 s D hold after cs_veerLeft_2 clears it. |

## Task B: look leftovers (`leftovers-look`)

| Item | Approach | Outcome (fix-llook, 2026-10-18) |
|---|---|---|
| Normal maps | Trace S1's normal-map shading in the exe's shaders (the `.fmat` variants that bind a normal map; the "S2 §5" note says the maths is untraced); implement in TtMesh for Metal and GLES; verify against footage on surfaces that use them | **Done** (c457e75): traced from vs 294 / ps 295/299/1175 (visual.md "Normal maps"); TtMesh `aux`/`aux_map`, one fmat source for Metal and GLES; GPU test passes. All users are water (Ep101 15 sets, Ep102 18); no footage clip shows water, so checked by the GPU test and the CPU reference only |
| Environment maps | Trace and implement the env-map term the same way | **Done** (c457e75): ps 645/655/716/723/1413, sampler slot 20 sReflectionMap; Ep101 123 sets in 52 meshes, Ep102 207 in 69 (glass, beacons, town fair windows). TownFair route 30/45 s: the glass panes take a pale reflection, as the footage's panes (ep101-gamezard-4k-3042-3047s) |
| The colour-gobo pass (light type 6) | Traced in visual.md (effect 50 ProjectedTextureColor, ps 5633, after Main_Alpha, before Glow); build it so later episodes with a real gobo texture draw it; unit-test with a synthetic texture | **Done** (c457e75): `TtGoboColor` after tone mapping, before the glow; synthetic-gobo GPU test (inside multiplies, outside the gutter leaves the colour) |
| The remaining z-fighting flicker | Ep102 dump 14: compare with the exe's depth bias/slope settings per material, and with footage | **Not changed.** S1 has no per-material depth bias key; the main pass sets no DEPTHBIAS/SLOPESCALEDEPTHBIAS (only the caster pass, 0x987e1f); the port's float depth already has D24's step past 2× near. The footage (ep102-73aYGk1s8x4 100–250 s) has the cart shots under heavy depth of field, so it can't show whether the exe flickers there. Needs the oracle at NetherTransition with a matching camera |
| The red screen | Ep101 dump 24: exact replay with `--record-frames` (UI layers); the panic meter's red overlay is the suspect | **Diagnosed, not fixed.** The panic meter (ui_panicMeter.scene, opened 1550.9 s) is a full-screen red fill (ui_fill, Render Constant Alpha 0→0.2 over the 11 s timer; ≤ 0.0097 here) and six square groups on the screen's sides (vertex alpha 0 in the middle, Render Diffuse Color (0.67, 0, 0), instance Alpha/Light Color Diffuse pulsing from ui_panicMeter_groupAlpha/groupColor, Group - Alpha from Group.lua). On sp4 the replay draws none of it (UI layer 4 empty in a real-time recording at 1551.2–1551.7 s although the sim has the squares visible), and a capture diverges (the scene never opens). The user's red screen was most likely those squares drawn without their vertex alpha (whole screen) in c59e6c1; now they are missing instead. Next: find why the panic meter's draws produce nothing (alpha chain: vertex alpha × instance Alpha × Render Constant Alpha from Group.lua) |
| Per-set `CastShadows` flag (mFlags 0x100) and the light-sphere radius ×1.1 flag | Port both (traced; unused in Ep101/102) | **Done** (c457e75): `TtShadows.nonCasting` (no Ep101/102 set lacks 0x100); the 1.1 factor is render object +0x334 = any mesh with D3DMesh flag 0x800000 (skinned), checked with the oracle (35/60 TownFair spheres) — it is used by every character; D1 and the TownFair frames unchanged by it |
| Golem (coordinator, Ep101 dump 8) | Eyes and lighting | **Diagnosed, not fixed.** The eye boxes sit 3 mm in front of the socket at rest (the face pose probe agrees) and are not shadowed (back-facing to the shadow light: N·L clamps the occlusion to 0); the sockets render (32, 37, 16), i.e. no red at all, while a lit eye texel should come out about (74, 13, 22) before post. The scene has FX_PostColor (RGB tonemap, signs (1, −1, −1)) and no FX Color plane; the golem's lantern light (light_CHAR_lantern_golem) stays at its scene place 7 m away (confrontation_7 keys it by absoluteNode only until 5.1 s). No footage of the golem; the oracle could log the eye draw's constants (Backstage via the debug menu) |

## Task C: FMOD leftovers (`leftovers-fmod`)

| Item | Approach |
|---|---|
| Voice stealing / polyphony | FMOD 1.06's event `max_polyphony` and `polyphony_limit_behavior` (steal oldest/quietest/none), virtualisation by audibility; in both mixers, bit-identical; pools keep their limits but steal as FMOD does instead of refusing |
| Chorus | Measured partly in fmod-bank.md; finish against the oracle (Ep104/107) |
| AHDSR on instrument pitch, the random modulator on property 9, the event cone parameter, snapshot event instruments | Implement as FMOD 1.06 does, oracle-checked |

## Order

1. Task A (gameplay-visible) — starts now.
2. Task B, then Task C, as slots free.
3. The oracle answers questions from A–C as they come up.
