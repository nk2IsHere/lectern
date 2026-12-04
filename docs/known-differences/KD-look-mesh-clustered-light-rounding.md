---
id: KD-look-mesh-clustered-light-rounding
title: The main pass of a standard material by mesh_clustered rounds the clustered lights' sum in other pixels than the slice's program
where: S2's main pass of the standard materials; the treasure room at 12, 30 and 50 s and Ep201 at 300 and 381 s
size: 4 to 23 isolated pixels a frame, by 1 or 2 levels of the backbuffer and once by 5
added: 2026-12-04
evidence: [LOCAL $MCSM_DATA/evidence/shaders/c5m/ replays_clustered.log, tr12_backbuffer_1062_888.png, scripts/probe.sh]
---

**Difference.**
`mesh_clustered` draws a standard material's main pass with the same GLSL as the slicer's Mesh effect, compiled in another program.
The compile sums the clustered environment lights in another order of roundings, and a few pixels of the HDR target move by one unit of R11G11B10's last mantissa bit.

**Evidence.**
The plans of the five acceptance moments replay against the slice's programs with 34, 13, 7, 16 and 9 HDR pixels and 23, 12, 4, 4 and 6 backbuffer pixels changed, isolated and in the dark parts of the frame (the zoomed side-by-side of the treasure room at 12 s).
On the A/B harness the interior's pair at ENV_LIGHTING and ENV_KEY_LIGHT differs by at most 3.4e-7 and is equal bit for bit with the environment lights' term at zero; the shadows, the key light, the UV transform's place and the alpha test leave the difference as it is.

**Status.**
Not chased: invisible, within the sweep's tolerance.
