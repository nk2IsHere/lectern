---
name: status-sp3a
description: SP3a (converter gaps) is done — skeleton bone groups, project banks (Common) via the bank map, .ambience/.soundeventbankmap records, events.json mixer graph + snapshots; every slice event symbol resolves
type: project
---

As of 2026-10-10 on branch `sp3-runtime`, the treehouse slice (Ep101) carries:
- per-joint `resourceGroups` in the skeleton JSON;
- the project banks from `_Project.soundeventbankmap`, so Common and Common Streaming are in the slice: all 154 referenced event symbols resolve, 124 of them in Common;
- `.ambience` and `.soundeventbankmap` records;
- `events.json` with a `mixer` section (buses no event owns, VCAs, sidechains), per-event `returns` (RBUSes feeding the event's master track), effect `parameters` (type 1 = INT as i32) / `properties` / `bypass`, `sends`, sidechain effects, and `snapshot` data.
- The bank map never fails a slice: `projectBanks()` turns every problem into a manifest warning. The manifest converter tag is `3a`.

Report: `docs/reports/2026-10-10-sp3a-converter-gaps.md`.

**Why:** the inputs that plans 3b (chore mixer masks) and 3d (event player and mixer) need.

**How to apply:**
- `.probe` and `.style` readers still fail. The probe is plan 3e's job; styles are off in the treehouse.

Related: [[status-sp2h]], [[decision-sp3-runtime]].
