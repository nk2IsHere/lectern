---
name: status-sp3a
description: SP3a (converter gaps) is done — skeleton bone groups, project banks (Common) via the bank map, .ambience/.soundeventbankmap records, events.json mixer graph + snapshots; every slice event symbol resolves
type: project
---

As of 2026-10-10 on branch `sp3-runtime`, the treehouse slice (Ep101) carries:
- per-joint `resourceGroups` in the skeleton JSON;
- the project banks from `_Project.soundeventbankmap`, so Common and Common Streaming are in the slice: all 154 referenced event symbols resolve, 124 of them in Common;
- `.ambience` and `.soundeventbankmap` records;
- `events.json` with a `mixer` section (unowned buses, VCAs, sidechains), effect `parameters`/`properties`/`bypass`, `sends`, sidechain effects, and `snapshot` data.

Report: `docs/reports/2026-10-10-sp3a-converter-gaps.md`.

**Why:** the inputs that plans 3b (chore mixer masks) and 3d (event player and mixer) need.

**How to apply:**
- `.probe` and `.style` readers still fail. The probe is plan 3e's job; styles are off in the treehouse.

Related: [[status-sp2h]], [[decision-sp3-runtime]].
