---
id: Q-ep201-spider-leap-knockback-snap
title: A leaping spider that lands its hit snaps to the ground, and a swing past its damage window passes through it
where: Ep201 adv_caveWondersTunnels, the spider fight (skM0_action_spiderAttack, skM0_spiderReadytoJump_knockBackSuccess)
kind: faithful
added: 2026-11-11
evidence: [LOCAL CombatSpiderAI.lua, skM0_action_spiderAttack.chore, skM1_jesseHoldSwordReady_quickAttackC1.chore]
---

**Shipped behaviour.**
When a leaping spider hits Jesse, it jumps from mid-leap to standing on the ground in one frame, and Jesse's sword, still mid-swing, passes through it without a hit.

**Evidence.**
`CombatSpider_DealtDamage` (CombatSpiderAI.lua) kills the leap's controller and plays `skM0_spiderReadytoJump_knockBackSuccess.chore` at once; that chore's first frame has the spider standing (its root joint 0.42 m above the floor, against 1.68 m mid-leap), and nothing blends the two.
`Combat Character - Can Deal Damage` is true in `skM0_action_spiderAttack` from 0.912 to 1.553 s and in `skM1_jesseHoldSwordReady_quickAttackC1` only from 0.205 to 0.25 s, and WeaponMelee.lua's `EvalHit` deals damage only while it is true.
In the playtest the spider's leap hit at its 1.33 s, 0.5 s after the swing's window had closed (that window had already hit another spider), so the swing could not hit it; the next swing (`quickAttackA`) killed it 0.3 s later.

**Patch idea.**
A short crossfade into the knockback chore, and a damage window that lasts as long as the swing's blade crosses the screen.
The mod Original Game Fixes leaves it. The hit is meant to be abrupt. The fight's own times decide about it.
