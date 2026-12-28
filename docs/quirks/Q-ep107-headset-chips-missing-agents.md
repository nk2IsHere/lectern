---
id: Q-ep107-headset-chips-missing-agents
title: Two headset chips attach to agents their scenes don't have
where: Ep107, obj_headsetChipGM01 and obj_headsetChip_skeleton6
kind: faithful
added: 2026-10-27
evidence: [EXE 0x4ebfa0]
---

**Shipped behaviour.**
The chips' Location Info attaches them to agents their scenes don't have (GenericMaleBadlands01, Skeleton6).
The exe detaches them and keeps the given transform (0x4ebfa0), as with Ep106's "Select an agent..." placeholder: authoring slips.

**Evidence.**
The attachment rule traced at 0x4ebfa0; the missing agents read from the scenes' data.

**Patch idea.**
Point the attachments at the intended agents, so the chips sit on their wearers.
The mod Original Game Fixes leaves it. The scenes have no such wearers. The chips stand outside of the shots.
