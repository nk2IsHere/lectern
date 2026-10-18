# Open items, 2026-10-18: everything left on the list

The user, 2026-10-18: "plan all of these out now, lets not stack up issues in the fridge and fix them". Every open item from the 10-18 summary has an owner task below. Two agents run at a time; the `oracle` (the real game in the Windows VM under cdb, docs/memory once it lands) runs alongside and answers questions the tasks can't settle statically.

Each task follows the standing rules: fix the general cause, sweep the episodes for the same cause, verify in real time and against footage where it exists, keep captures and fingerprints identical unless a fix is meant to change them.

## Task A: animation and camera leftovers (`leftovers-anim`)

| Item | Where | Outcome (2026-10-18, `fix-lanim`) |
|---|---|---|
| The pig's near-rest idle pose | Ep102 dumps 3, 6 | **Done (3d28074).** Not the pig: `skM5_idle_reubenStandA` is a static 2-key clip equal to the rest pose in the data, and every Reuben layer plays. Both dumps fall on chore switches (cs_arrival_29→1 at 87.53 s, runJesseRunSuccess→ghastEscape_1 at 121.67 s) whose frames the game holds (popped Chore camera layer); a rebuild during the hold (F12's pause) and the dump's offscreen screenshot drew the next shot's poses through the old camera. The painter now keeps its last layer while a frame is held, and a dump in one saves the window's image. |
| The bow-draw animation | Ep102 dump 10 | **Partly (e267e9d).** A short click plays `combatDrawBow` (nested FireDrawBow from 0.618 × 1.1 s) and AttackRelease plays it backwards to 0: sfx_Bow_Draw restarted on every reversed frame; now only a forward chore's falling time is a wrap. The pose (snap up to the drawn pose, back to the 50/50 HoldBow/AimsBowAndArrow idle) follows the data; oracle question below. |
| The middle cart's tilt | Ep102 dumps 12, 13 | **Faithful (fix-timing, d97ddb9).** The oracle's re-read logs put cart 1 on our T∘clip path frame by frame (≤1 cm, ≤1°), including the ~9° roll and the 2.62 m jump back at the same chore time (7.3121 s); cart 2 shares the clip and mechanism (inferred, not measured). Earlier reading: No zero keys involved. In `getinCart_12` the turn clips (res 43/44, T∘clip) end 2.4–2.8 m ahead of the blocking that takes over at 7.312 s (cart 1: T∘clip at clip time 1.333 s equals the blocking key; at 1.7 s it is at x −4.9 vs −8.04), so both carts jump back at 178.41 s; cart 2's 5-key T also tilts it 8–9°. |
| Camera clipping in the Nether | Ep102 dumps 7, 16, 19, 20 | **Fixed by 2eb9a31** (re-checked in real time on this build: 16/19/20 show the chore cameras; 7 shows no clipping). Dump 20's "snapped after walk" is the held-frame repaint above. |
| The white frame at the Nether station open | Ep101 dump 40 | **Likely the held-frame repaint (3d28074).** The first NetherStation frame (2128.74 s) has `cam_cutsceneChore` at its scene placement before the chore moves it; that frame is held (not presented) on this build. Not verified past 2128.74 (the recorder stops at the host switch). |
| The camera inside the Wither Storm | Ep101 dump 12 | **Faithful positions (fix-timing).** The exe's storm path matches ours (holds until ~2.1 s, moveLeft 2.165 m/s, snaps back at ~4.9 s); the rendered frame wasn't compared. Side finding: S1's QuickTimeEvent.lua slows a scene to ~0.9 for good when a QTE starts on a frame over 34 ms — our QTE-start frame spikes trigger it (to fix as perf). Earlier reading: Reproduces on this build. At chore time 2.5 s the storm's mover mixes its blocking (res 17, pri 100000, contribution 1→0 over 0.86–3.04 s) with `moveLeft` (res 44, pri 2, T∘clip, 0→1 over 2.13–2.81 s). |
| The golem's eyes | Ep101 dump 8 | **Closed by the user: fine** — the eyes show when the golem's eye-open animation plays. Earlier notes: The face layer plays (`Walk Animation - Idle Face` = `ironGolem_face_default.anm`, all 11 face bones at their rest values, as the data has them), so the lids sit at rest. The eyes mesh samples texel (38–40, 122–124) = #8c1431 (dark red), and the lids' rest bounds lie 1 cm in front of it, covering it. Not settled whether the exe shows the eyes through lighting/material (glow, unlit) or a lid pose; the scene's dim green lighting also makes the red near black. |
| Released transient attach (oracle) | both episodes | **Done (746ccdc).** Snap to the fallback and hold; Ep102 dump 2's amulet returns to group_Nether. Zero rotations (17beb82): the mixer gives identity. |
| `episode_chase_data_test` | mcsm_game | **Done (664127e).** The route never steered in the WildernessTile free run; Jesse stayed in the tractor beam's lane and died. A 1.5 s D hold after cs_veerLeft_2 clears it. |

## Task B: look leftovers (`leftovers-look`)

| Item | Approach | Outcome (fix-llook, 2026-10-18) |
|---|---|---|
| Normal maps | Trace S1's normal-map shading in the exe's shaders (the `.fmat` variants that bind a normal map; the "S2 §5" note says the maths is untraced); implement in TtMesh for Metal and GLES; verify against footage on surfaces that use them | **Done** (c457e75): traced from vs 294 / ps 295/299/1175 (visual.md "Normal maps"); TtMesh `aux`/`aux_map`, one fmat source for Metal and GLES; GPU test passes. All users are water (Ep101 15 sets, Ep102 18); no footage clip shows water, so checked by the GPU test and the CPU reference only |
| Environment maps | Trace and implement the env-map term the same way | **Done** (c457e75): ps 645/655/716/723/1413, sampler slot 20 sReflectionMap; Ep101 123 sets in 52 meshes, Ep102 207 in 69 (glass, beacons, town fair windows). TownFair route 30/45 s: the glass panes take a pale reflection, as the footage's panes (ep101-gamezard-4k-3042-3047s) |
| The colour-gobo pass (light type 6) | Traced in visual.md (effect 50 ProjectedTextureColor, ps 5633, after Main_Alpha, before Glow); build it so later episodes with a real gobo texture draw it; unit-test with a synthetic texture | **Done** (c457e75): `TtGoboColor` after tone mapping, before the glow; synthetic-gobo GPU test (inside multiplies, outside the gutter leaves the colour) |
| The remaining z-fighting flicker | Ep102 dump 14: compare with the exe's depth bias/slope settings per material, and with footage | **Fixed (fix-uifix 74e6385).** Not depth: the tunnel pieces (`obj_tunnelXXLTheNetherTransitionB`, the rooms, tracks and lava grounds of `group_netherTrainTile`) stayed drawn after the tunnel, over the real walls. Our step-16 apply wrote chore values in the chore's agent order, so Group.lua's AgentHide(true) at the tunnel end found tunnelXXLB already hidden and wrote nothing; the exe writes them in agent creation order (its AnimationManager list), checked with oracle breakpoints on SetVisible/AgentHide (Axel branch). User run 20261018-153222 and dumps 8/9/11/14 re-checked in recorded frames and captures; the cart shot after "THE MINECARTS!" now matches the exe's frame of the same shot |
| The red screen | Ep101 dump 24: exact replay with `--record-frames` (UI layers); the panic meter's red overlay is the suspect | **Not a bug on this build.** The meter's alpha follows `Panic Meter - Timer` (env_wildernessTile_amb_timerLightIt_1 keys it 0→1 over 0.75–7 s; ui_panicMeter_timer maps it to Render Constant Alpha 0→0.4 on the squares and 0→0.2 on the fill). The user paused (space) at 3 % and chose "Light" at 1555.7 s, so the meter never got past ~0.012 alpha; `use_portal_1` then keys Group - Visible false on the squares. With the timer left to run (route cut at 1550 s, idle) the UI layer shows the red squares at the edges and the red fill at ~0.16 (recorded frames, run 20261018-154924). The old build's whole-screen red came from drawing without the alpha chain (fixed earlier). The "capture never opens it" note was wrong: the capture opens ui_panicMeter at 1550.908 s too |
| Per-set `CastShadows` flag (mFlags 0x100) and the light-sphere radius ×1.1 flag | Port both (traced; unused in Ep101/102) | **Done** (c457e75): `TtShadows.nonCasting` (no Ep101/102 set lacks 0x100); the 1.1 factor is render object +0x334 = any mesh with D3DMesh flag 0x800000 (skinned), checked with the oracle (35/60 TownFair spheres) — it is used by every character; D1 and the TownFair frames unchanged by it |
| Golem (coordinator, Ep101 dump 8) | Eyes and lighting | **Closed — the user judged it fine**: the red eyes show when the golem's eye-open animation plays; dump 8's moment is without it |

## Task C: FMOD leftovers (`leftovers-fmod`)

| Item | Approach |
|---|---|
| Voice stealing / polyphony | **Done (fix-fmod2).** Oracle with patched banks: event behaviour 0 fails a start, 2 cuts the oldest one block later (1 silences the quietest, 3 no limit: unused in S1); instrument limits count per event instance; scatterer spawn behaviour 0 skips, 2 stops the oldest spawn. Both mixers, bit-identical (Ep101/Ep102/spatial/synthetic sessions; new synthetic cases). Native pools unchanged: steals happen inside them. Low-level virtualisation past 64 channels not modelled; `peakChannels` measures it |
| Chorus | **Measured, not built.** Gains (dry 1/(1 + mix/200), tap weights), delay range (∝ depth²) and the right tap's phase measured; fmod.dll addresses for the read loop (0x1005a860) in fmod-bank.md. Next: transcribe the read loop |
| AHDSR on instrument pitch, the random modulator on property 9, the event cone parameter, snapshot event instruments | **Cone angle done** (oracle: angle from the default +z forward to the listener; bridge → `SetSpatial` → type 2 parameters, both mixers). **Property 9 measured as a start offset, law not found; AHDSR pitch and snapshot instruments not started** (data in fmod-bank.md "Still unknown") |

## Order

1. Task A (gameplay-visible) — starts now.
2. Task B, then Task C, as slots free.
3. The oracle answers questions from A–C as they come up.

## Task D: Render Quality as a setting (`renderquality`)

The user, 2026-10-18: "we do settings - A setting, like the original's Render Quality option." Depth of field has a top and a lower exe path (the lower one: `MCSM_DOF_QUALITY=1`, branch at 0x659c21); the setting replaces that env switch.

| Step | Approach |
|---|---|
| Trace | Where S1 keeps Render Quality (the prefs key, its levels and default), how its options menu Lua sets it, and every exe path that reads it (DOF, and any others: shadow map sizes, glow, particles, LOD). Oracle where static reading is unsure |
| Menu | The game's own options menu shows and changes it in our player (UI from the game's assets, S1's menu Lua) |
| Persist | Saved with the game's preferences, read at startup |
| Apply | The look applies every traced switch; `--render-quality=` for tests and captures (captures pin a value so they stay deterministic); default top |
