# Open items, 2026-10-18: everything left on the list

The user, 2026-10-18: "plan all of these out now, lets not stack up issues in the fridge and fix them". Every open item from the 10-18 summary has an owner task below. Two agents run at a time; the `oracle` (the real game in the Windows VM under cdb, docs/memory once it lands) runs alongside and answers questions the tasks can't settle statically.

Each task follows the standing rules: fix the general cause, sweep the episodes for the same cause, verify in real time and against footage where it exists, keep captures and fingerprints identical unless a fix is meant to change them.

## Task A: animation and camera leftovers (`leftovers-anim`)

| Item | Where | Approach |
|---|---|---|
| The pig's near-rest idle pose | Ep102 NetherTransition (run 20261017-144809 dumps 3, 6) | Compare with the Ep102 footage (data/reference/footage/ep102); check every layer that should drive Reuben (idle, style, additive, look-at) |
| The bow-draw animation | Ep102 dump 10 | `combatDrawBow` (0.29 s, nests `combatFireDrawBow`): trace the nested-chore timing and the bow prop's clip binding |
| The middle cart's tilt | Ep102 dumps 12, 13 (`getinCart_12`) | Per-cart blocking and attachments; ask the oracle if it hinges on zero-rotation keys |
| Camera clipping in the Nether | Ep102 dumps 7, 16, 19, 20 | Re-check on the current build (the chore camera layer fix 2eb9a31 likely fixed it); trace Group.lua's hidden children vs chore-held visibility if not |
| The white frame at the Nether station open | Ep101 run 20261015-185315 dump 40 | Scene-open frame order: the exe's RenderDelay / first-frame camera when a dialog starts the same frame |
| The camera inside the Wither Storm | Ep101 dump 12 (`cs_saveGabriel_1`) | The storm's pose and animation timing (debrisSpin / moveLeft clips, the scene's timeScale 0.951) |
| The golem's eyes | Ep101 dump 8 | Eyelids not posed by `ironGolem_face_default`: face/eye chore binding |
| `episode_chase_data_test` | mcsm_game | The one failing test (TownFairDestroyed → WildernessTile → NetherArrival chase route): fix the cause or update the route |

## Task B: look leftovers (`leftovers-look`)

| Item | Approach |
|---|---|
| Normal maps | Trace S1's normal-map shading in the exe's shaders (the `.fmat` variants that bind a normal map; the "S2 §5" note says the maths is untraced); implement in TtMesh for Metal and GLES; verify against footage on surfaces that use them |
| Environment maps | Trace and implement the env-map term the same way |
| The colour-gobo pass (light type 6) | Traced in visual.md (effect 50 ProjectedTextureColor, ps 5633, after Main_Alpha, before Glow); build it so later episodes with a real gobo texture draw it; unit-test with a synthetic texture |
| The remaining z-fighting flicker | Ep102 dump 14: compare with the exe's depth bias/slope settings per material, and with footage |
| The red screen | Ep101 dump 24: exact replay with `--record-frames` (UI layers); the panic meter's red overlay is the suspect |
| Per-set `CastShadows` flag (mFlags 0x100) and the light-sphere radius ×1.1 flag | Port both (traced; unused in Ep101/102) |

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
