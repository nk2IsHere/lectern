---
id: KD-look-library-fast-math-order
title: A library form of mesh_clustered rounds a water or unlit surface otherwise than the slice's program
where: S2's main pass of the materials with a custom surface; Ep201's three water surfaces and one unlit surface
size: on the A/B harness about 400 of 2 million values by up to 0.02 of their value; not yet measured in frames
added: 2026-12-05
evidence: [LOCAL $MCSM_DATA/evidence/shaders/c5p/ safe-math.log, scripts/safe_math_check.sh, scripts/fold_diff_math.swift, scripts/probe.sh]
---

**Difference.**
A library form draws a custom surface with the same GLSL as the slicer's Mesh program, compiled in another program.
Metal's fast math orders and fuses the operations of the two programs otherwise.
The mapped normal of the water surfaces (`5ccbdcd4b05bc2bb`, `a91206d772b6741a`, `f3fb37db983be86a`) samples a
normal map at coordinates that move with the scene's time, and its rounding reaches the specular lobe, whose power
at a high gloss is in the thousands.

**Evidence.**
On the A/B harness 106 pixel stages of the three water surfaces and 2 of the unlit `044ed569e689ee6e` differ by up to
0.02 and 1.1e-3 of a value with fast math.
Compiled without fast math, the same 108 pairs are equal bit for bit in 92 stages and within 3e-7 in the others.
With the mapped normal held flat, the water pair `5ccbdcd4b05bc2bb/q0.s0000000000110.d10000220` falls from 130 values
over 1e-4 to 7, all under 4e-4.

**Status.**
Not chased: the order of a compile's roundings, as KD-look-mesh-clustered-light-rounding.
