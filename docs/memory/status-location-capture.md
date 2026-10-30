---
name: status-location-capture
description: The chore engine's Location Info rules as the exe has them (held transient keys, AddAnimation's capture into R with R's own attachment) and the 2026-10-30 fix of the cutscene/dialog cameras anim5's capture broke in Ep102–106; what the corpus showed and which side effects are faithful
type: project
---

Since 2026-10-30 (branch `fix-loc1`). Facts with addresses and evidence: docs/formats/engine-api.md "Chore-written values" (the held keys, the capture, its attachment, the bottle).

**The rules (all [ORACLE]):**
- Every transient (0x100000) kind-5 value of a playing chore holds its E key, keys or not; while it gives nothing E mirrors R, and the key leaves E (firing the Location Info callback) only when the chore goes (2920ef26, crown dump 55 on VM 3).
- AddAnimation (0x960164–0x96026f) first writes R's "Scene: Location Info" as R's own attachment + the node's local transform (174517f6, Ep101 portal room).
- That attachment is **R's** (agent +0xac with its scene props), not the shown value E-over-R. When another chore holds an attach in E, R gets (R's attachment, a transform relative to E's parent). Port: `GameSession._captureLocation` reads `runtime.agentRuntimeSet(…)`.

**Why it mattered:** 174517f6 read the attachment from the shown value. Cameras that a blocker chore keeps on a character (`cam_cutscene` on Jesse in Ep106 torqueDawgDies, `cam_jesse_MED` in Ep105 doItAgain, Ep104 chasm `cam_cutsceneChore`, Ep102 SorenInterior, Ep103 SorenGrinder `cam_cutsceneChore_drift`) kept that parent in R for good, and later absolute camera keys played relative to it: Ep106 dialog-choice shots black or empty, Ep105 jungle empty, Ep103 8.5 s black. The fix puts every listed camera back at its pre-174517f6 placement and matches the exe exactly (mansion cam_cutscene (−31.497, 1.239, −34.679), jungle cam_jesse_MED (−3.805, 1.422, 4.930)); the cam_cutscene attach/detach timeline through torqueDawgDies matches the exe frame for frame.

**Exe checks (Wine oracle, 2026-10-30):** the cam_cutscene log through torqueDawgDies (parent none when blocker02/linearBlocker04 let go, exe frame 4935; the old rule would have left it on Jesse); the Ep106 swamp free run with no input (Jesse unattached at (−29.96, 0, −65.27) when tilingStageOne ends, as the fix's (−29.96, 0, −65.48); the old rule kept him on `group_freerunJesseRig`, out of the free-run camera); cameras at the mansion choice shots, Ep105 doItAgain_5 / aidenGangArrival_5 and Ep104 rideOn_3 equal to the fix's to ≤ 1.3 cm.

**One-frame pops that come back (faithful by the same rule):** where R holds a persistent attachment and another chore's E holds none, the frame between the old chore's end and the new chore's first apply shows R's parent: Ep101 treehouse Jesse at y −97.3 under the floor for one frame at t 592.63 and 604.27 (R on `obj_montageStonePunchingMineForestTreehouseBlocks` from its buildOrder chore's persistent key), Ep102 MagnusInterior `obj_medallionOrder` turned 180° for one frame at chore switches. 174517f6 removed them only because it read the shown value; the exe has the same kind of pop (swamp free run, exe frame 1801: Jesse at (0, 0, 0) for one frame). Not frame-checked in the exe at those exact moments (the forced repro didn't set up the persistent attach; the Magnus debug start takes another branch).

**Faithful, not regressions:** props whose nested clip detaches them with an identity transform go to the scene origin at the chore's end (the crown, Ep102's slowness bottle: exe checked 2026-10-30, the bottle shows at (0,0,0) when everyoneArrives_56 ends). Off-screen in both cases.

**How to check this area:** the regression corpus (`tool/corpus.dart`), per-commit fingerprints and `corpus.dart diff --all`; oracle probes that log an agent's `AgentGetParent`/world position from a `Callback_OnPostUpdate` (scripts under data/work/loc1/oracle, not committed). The `waitframes` harness command needs an explicit timeout for long waits (`waitframes 2100 900`), or it errors after ~30 s and the script stops.
