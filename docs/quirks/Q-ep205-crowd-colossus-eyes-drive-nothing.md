---
id: Q-ep205-crowd-colossus-eyes-drive-nothing
title: The crowd's and the colossi's eye and face idles drive no agent
where: Ep205 adv_towerTwisted (GenericFemale02–07, GenericMale02–08), adv_towerOfficeTwisted (BeaconPerson1–20), adv_beaconTownTwisted (BeaconPerson9–13 and 25–30, RivalPerson1), adv_terminalControlCenter (Colossus01–04, ColossusGlitch)
kind: faithful
added: 2026-11-22
evidence: [EXE 0x6dcde0, 0x7dd6ac] [EXE2 0x140439866–0x140439bc8] [LOCAL adv_towerTwisted, adv_towerOfficeTwisted, adv_beaconTownTwisted, adv_terminalControlCenter scenes]
---

**Shipped behaviour.**
The WalkAnimator plays `Walk Animation - Eyes` and `- Idle Face` through the agent's `Idle Agent Remap`, with `default` → the agent written last ([chore](../formats/telltale/chore.md) "Animations owned by props").
The crowd's chores (`beaconPerson_lookAt_eyes`, `beaconPerson_face_default`, `rivalPerson_*`) name their agent `BeaconPerson` or `RivalPerson`, and the colossi's `skM1_prismarineColossi_eyeGlowLowIdle` names `Colossus`, not `default`.
The shipped scenes leave these agents without a working pair: some have no `Idle Agent Remap` (Tower Office's BeaconPerson1–12, Beacon Town's RivalPerson1, ColossusGlitch), others map `BeaconPerson` → `BeaconPerson` (Tower Twisted's GenericFemale02–07 and GenericMale02–08, Tower Office's BeaconPerson13–20, Beacon Town's BeaconPerson9–13 and 25–30), and the colossi map `Colossus` → `Colossus_01` … `Colossus_04`, where the agents are `Colossus01` … `Colossus04`.
No scene has an agent named `BeaconPerson`, `RivalPerson`, `Colossus` or `Colossus_0n`, so `CreateAgents` finds none, the bottom-scene fallback takes only `.scene` and audio-interface names, and the chore instance drives nothing.
Agents whose pair names themselves (Tower Twisted's GenericFemale01 and GenericMale01, Beacon Town's BeaconPerson1, 3–8 and 14–23) play their eyes and faces.
The port logs each `… drives no agent`.

**Evidence.**
The remap and the skip of an agent no scene has are traced in GameApp.exe (0x6dcde0, 0x7dd6ac) and Ep107's shuffled townspeople remaps behave so on the exe ([chore](../formats/telltale/chore.md) "A target that doesn't exist when its chore plays stays missing"); Minecraft2.exe's `CreateAgents` fallback (0x140439866–0x140439bc8) is the same, with the camel-case audio interfaces added.
The scenes' `Idle Agent Remap` values and agent lists were read from the Ep205 slice.

**Patch idea.**
Map `BeaconPerson`, `RivalPerson` and `Colossus` to the agent when the scene's pair misses, so the crowd blinks and looks and the colossi's eyes glow.
The mod Original Game Fixes corrects it.
